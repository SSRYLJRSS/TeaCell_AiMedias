use super::*;

/// Validate a Pi request body against the leased model identity and the
/// conversation-layer blacklist policy.
///
/// The conversation layer is now a **denylist + passthrough**: unknown message
/// and generation parameters are forwarded to the user's own provider, while
/// credentials/endpoints/headers, cost amplifiers and legacy function shapes are
/// rejected, and message `content` stays text-only so the untrusted Node host can
/// never base64-exfiltrate arbitrary local bytes. Capability safety is enforced
/// downstream (`capabilities::execute` + permission + approval), not here.
///
/// The caller owns the original bytes and must send those bytes only after it
/// rechecks the lease, binding, connection revision, cancellation, and budget.
pub fn validate_request(
    route: Route,
    leased_model: &str,
    bytes: &[u8],
) -> Result<(), &'static str> {
    if bytes.len() > MAX_REQUEST_BYTES {
        return Err("REQUEST_LIMIT");
    }
    if leased_model.is_empty() || leased_model.len() > 256 {
        return Err("REQUEST_INVALID");
    }
    let value: Value = serde_json::from_slice(bytes).map_err(|_| "REQUEST_INVALID")?;
    match route {
        Route::OpenAiChat => validate_openai(&value, leased_model),
        Route::AnthropicMessages => validate_anthropic(&value, leased_model),
    }
}

fn validate_openai(value: &Value, leased_model: &str) -> Result<(), &'static str> {
    let object = value.as_object().ok_or("REQUEST_INVALID")?;
    // Denylist + passthrough: no top-level allowlist. Required identity/stream
    // fields are checked by `require_model_stream`, `messages` by
    // `validate_messages`, and the token budget by `validate_token_limit`.
    reject_blacklisted_keys(object)?;
    reject_cost_or_legacy(object)?;
    require_model_stream(object, leased_model)?;
    validate_messages(object.get("messages").ok_or("REQUEST_INVALID")?, true)?;
    if let Some(tools) = object.get("tools") {
        validate_declared_tools(tools, Route::OpenAiChat)?;
    }

    if let Some(options) = object.get("stream_options") {
        let options = options.as_object().ok_or("REQUEST_INVALID")?;
        require_fields(options, &["include_usage"], &["include_usage"])?;
        if options.get("include_usage") != Some(&Value::Bool(true)) {
            return Err("REQUEST_INVALID");
        }
    }
    validate_token_limit(object, &["max_tokens", "max_completion_tokens"])?;
    if let Some(temperature) = object.get("temperature") {
        validate_temperature(temperature, 2.0)?;
    }
    Ok(())
}

fn validate_anthropic(value: &Value, leased_model: &str) -> Result<(), &'static str> {
    let object = value.as_object().ok_or("REQUEST_INVALID")?;
    // Denylist + passthrough, same policy as the OpenAI route. `max_tokens` is
    // still required (checked by `validate_token_limit`), and `system` stays
    // text-only.
    reject_blacklisted_keys(object)?;
    reject_cost_or_legacy(object)?;
    require_model_stream(object, leased_model)?;
    validate_token_limit(object, &["max_tokens"])?;
    validate_messages(object.get("messages").ok_or("REQUEST_INVALID")?, false)?;
    if let Some(tools) = object.get("tools") {
        validate_declared_tools(tools, Route::AnthropicMessages)?;
    }
    if let Some(system) = object.get("system") {
        validate_text_blocks(system, MAX_SYSTEM_BLOCKS)?;
    }
    if let Some(temperature) = object.get("temperature") {
        validate_temperature(temperature, 1.0)?;
    }
    Ok(())
}

/// Tool declarations keep the capability gate (registered names, unique, bounded
/// description) but the argument schema is forwarded as an arbitrary JSON object
/// (`parameters`/`input_schema`); real safety lives in `capabilities::execute`.
/// An empty `tools` array is allowed because pi emits `tools: []` when a turn has
/// tool history but no request tools.
fn validate_declared_tools(value: &Value, route: Route) -> Result<(), &'static str> {
    let tools = value.as_array().ok_or("REQUEST_INVALID")?;
    if tools.len() > MAX_DECLARED_TOOLS {
        return Err("REQUEST_INVALID");
    }
    let registered = crate::services::agent_runtime::capabilities::supported_tool_names();
    let mut seen: Vec<&str> = Vec::with_capacity(tools.len());
    for tool in tools {
        let object = tool.as_object().ok_or("REQUEST_INVALID")?;
        let (name, description, schema) = match route {
            Route::OpenAiChat => {
                require_fields(object, &["type", "function"], &["type", "function"])?;
                if object.get("type").and_then(Value::as_str) != Some("function") {
                    return Err("REQUEST_INVALID");
                }
                let function = object
                    .get("function")
                    .and_then(Value::as_object)
                    .ok_or("REQUEST_INVALID")?;
                require_fields(
                    function,
                    &["name", "description", "parameters"],
                    &["name", "description", "parameters"],
                )?;
                (
                    function.get("name").and_then(Value::as_str),
                    function.get("description").and_then(Value::as_str),
                    function.get("parameters"),
                )
            }
            Route::AnthropicMessages => {
                require_fields(
                    object,
                    &[
                        "name",
                        "description",
                        "eager_input_streaming",
                        "input_schema",
                    ],
                    &["name", "description", "input_schema"],
                )?;
                (
                    object.get("name").and_then(Value::as_str),
                    object.get("description").and_then(Value::as_str),
                    object.get("input_schema"),
                )
            }
        };
        let name = name.ok_or("REQUEST_INVALID")?;
        let description = description.ok_or("REQUEST_INVALID")?;
        let schema = schema.and_then(Value::as_object).ok_or("REQUEST_INVALID")?;
        if !registered.contains(&name) || seen.contains(&name) {
            return Err("REQUEST_INVALID");
        }
        seen.push(name);
        if description.is_empty()
            || description.len() > MAX_TOOL_DESCRIPTION_BYTES
            || description.contains('\0')
        {
            return Err("REQUEST_INVALID");
        }
        let encoded = serde_json::to_vec(schema).map_err(|_| "REQUEST_INVALID")?;
        if encoded.len() > MAX_TOOL_SCHEMA_BYTES {
            return Err("REQUEST_LIMIT");
        }
    }
    Ok(())
}

fn require_model_stream(
    object: &Map<String, Value>,
    leased_model: &str,
) -> Result<(), &'static str> {
    if object.get("model").and_then(Value::as_str) != Some(leased_model)
        || object.get("stream") != Some(&Value::Bool(true))
    {
        return Err("REQUEST_INVALID");
    }
    Ok(())
}

fn validate_messages(value: &Value, openai_roles: bool) -> Result<(), &'static str> {
    let messages = value.as_array().ok_or("REQUEST_INVALID")?;
    if messages.is_empty() || messages.len() > MAX_MESSAGES {
        return Err("REQUEST_LIMIT");
    }
    for message in messages {
        let object = message.as_object().ok_or("REQUEST_INVALID")?;
        if openai_roles {
            validate_openai_message(object)?;
        } else {
            validate_anthropic_message(object)?;
        }
    }
    Ok(())
}

/// OpenAI Chat messages: `system`/`developer`/`user`/`assistant`, plus the
/// `tool` result role that Pi sends after a capability call. Message-level extra
/// keys are forwarded (denylist-filtered) so reasoning metadata such as
/// `reasoning_details`/`reasoning`/`reasoning_content` can be replayed, but
/// `content` stays text-only and tool calls still go through the capability gate.
fn validate_openai_message(object: &Map<String, Value>) -> Result<(), &'static str> {
    let role = object
        .get("role")
        .and_then(Value::as_str)
        .ok_or("REQUEST_INVALID")?;
    if !matches!(role, "system" | "developer" | "user" | "assistant" | "tool") {
        return Err("REQUEST_INVALID");
    }
    if !object.contains_key("content") {
        return Err("REQUEST_INVALID");
    }
    reject_blacklisted_keys(object)?;
    match role {
        "system" | "developer" => {
            if !object.get("content").is_some_and(Value::is_string) {
                return Err("REQUEST_INVALID");
            }
        }
        "user" => {
            let content = object.get("content").ok_or("REQUEST_INVALID")?;
            if !content.is_string() {
                validate_text_blocks(content, MAX_MESSAGES)?;
            }
        }
        "assistant" => validate_openai_assistant(object)?,
        "tool" => validate_openai_tool_result(object)?,
        _ => return Err("REQUEST_INVALID"),
    }
    Ok(())
}

fn validate_openai_assistant(object: &Map<String, Value>) -> Result<(), &'static str> {
    if !object.contains_key("content") {
        return Err("REQUEST_INVALID");
    }
    let content = object.get("content").ok_or("REQUEST_INVALID")?;
    let tool_calls = object.get("tool_calls");
    match content {
        Value::Null => {
            if tool_calls.is_none() {
                return Err("REQUEST_INVALID");
            }
        }
        Value::String(_) => {}
        other => validate_text_blocks(other, MAX_MESSAGES)?,
    }
    if let Some(reasoning) = object.get("reasoning_content") {
        if !reasoning.is_string() {
            return Err("REQUEST_INVALID");
        }
    }
    if let Some(details) = object.get("reasoning_details") {
        validate_reasoning_details(details)?;
    }
    if let Some(calls) = tool_calls {
        validate_tool_calls(calls)?;
    }
    Ok(())
}

/// Replayed provider reasoning metadata (Pi stores Anthropic thinking signatures
/// and OpenAI `reasoning_details` here and replays them on the assistant turn).
/// It is opaque; only bound its size and require each element be an object with a
/// string `type`, so no unbounded blob or opaque non-JSON payload slips through.
fn validate_reasoning_details(value: &Value) -> Result<(), &'static str> {
    let items = value.as_array().ok_or("REQUEST_INVALID")?;
    if items.len() > MAX_REASONING_DETAILS {
        return Err("REQUEST_LIMIT");
    }
    for item in items {
        let object = item.as_object().ok_or("REQUEST_INVALID")?;
        if object.get("type").and_then(Value::as_str).is_none() {
            return Err("REQUEST_INVALID");
        }
        let encoded = serde_json::to_vec(item).map_err(|_| "REQUEST_INVALID")?;
        if encoded.len() > MAX_REASONING_DETAIL_BYTES {
            return Err("REQUEST_LIMIT");
        }
    }
    Ok(())
}

fn validate_openai_tool_result(object: &Map<String, Value>) -> Result<(), &'static str> {
    for required in ["content", "tool_call_id"] {
        if !object.contains_key(required) {
            return Err("REQUEST_INVALID");
        }
    }
    let content = object
        .get("content")
        .and_then(Value::as_str)
        .ok_or("REQUEST_INVALID")?;
    if content.len() > MAX_TOOL_RESULT_BYTES {
        return Err("REQUEST_LIMIT");
    }
    let call_id = object
        .get("tool_call_id")
        .and_then(Value::as_str)
        .ok_or("REQUEST_INVALID")?;
    if !is_bounded_identifier(call_id, MAX_TOOL_CALL_ID_BYTES) {
        return Err("REQUEST_INVALID");
    }
    // The result `name` is informational; a restored/retired tool must not break
    // replay, so only require a bounded identifier here.
    if let Some(name) = object.get("name") {
        let Some(name) = name.as_str() else {
            return Err("REQUEST_INVALID");
        };
        if !is_bounded_identifier(name, MAX_TOOL_CALL_ID_BYTES) {
            return Err("REQUEST_INVALID");
        }
    }
    Ok(())
}

fn validate_tool_calls(value: &Value) -> Result<(), &'static str> {
    let calls = value.as_array().ok_or("REQUEST_INVALID")?;
    if calls.is_empty() || calls.len() > MAX_TOOL_CALLS {
        return Err("REQUEST_LIMIT");
    }
    let registered = crate::services::agent_runtime::capabilities::supported_tool_names();
    for call in calls {
        let object = call.as_object().ok_or("REQUEST_INVALID")?;
        require_fields(
            object,
            &["id", "type", "function"],
            &["id", "type", "function"],
        )?;
        if object.get("type").and_then(Value::as_str) != Some("function") {
            return Err("REQUEST_INVALID");
        }
        let id = object
            .get("id")
            .and_then(Value::as_str)
            .ok_or("REQUEST_INVALID")?;
        if !is_bounded_identifier(id, MAX_TOOL_CALL_ID_BYTES) {
            return Err("REQUEST_INVALID");
        }
        let function = object
            .get("function")
            .and_then(Value::as_object)
            .ok_or("REQUEST_INVALID")?;
        require_fields(function, &["name", "arguments"], &["name", "arguments"])?;
        let name = function
            .get("name")
            .and_then(Value::as_str)
            .ok_or("REQUEST_INVALID")?;
        if !registered.contains(&name) {
            return Err("REQUEST_INVALID");
        }
        let arguments = function
            .get("arguments")
            .and_then(Value::as_str)
            .ok_or("REQUEST_INVALID")?;
        if arguments.is_empty() || arguments.len() > MAX_TOOL_ARGUMENTS_BYTES {
            return Err("REQUEST_LIMIT");
        }
        let parsed: Value = serde_json::from_str(arguments).map_err(|_| "REQUEST_INVALID")?;
        if !parsed.is_object() {
            return Err("REQUEST_INVALID");
        }
    }
    Ok(())
}

/// Anthropic messages: plain text content or blocks. A tool round trip is an
/// assistant `tool_use` block followed by a user `tool_result` block; both are
/// bounded and `tool_use` names must be registered tools.
fn validate_anthropic_message(object: &Map<String, Value>) -> Result<(), &'static str> {
    if !object.contains_key("role") || !object.contains_key("content") {
        return Err("REQUEST_INVALID");
    }
    reject_blacklisted_keys(object)?;
    let role = object
        .get("role")
        .and_then(Value::as_str)
        .ok_or("REQUEST_INVALID")?;
    if !matches!(role, "user" | "assistant") {
        return Err("REQUEST_INVALID");
    }
    let content = object.get("content").ok_or("REQUEST_INVALID")?;
    if content.is_string() {
        return Ok(());
    }
    let blocks = content.as_array().ok_or("REQUEST_INVALID")?;
    if blocks.len() > MAX_MESSAGES {
        return Err("REQUEST_LIMIT");
    }
    for block in blocks {
        let block = block.as_object().ok_or("REQUEST_INVALID")?;
        match block.get("type").and_then(Value::as_str) {
            Some("text") => {
                require_fields(block, &["type", "text"], &["type", "text"])?;
                if !block.get("text").is_some_and(Value::is_string) {
                    return Err("REQUEST_INVALID");
                }
            }
            Some("tool_use") if role == "assistant" => validate_anthropic_tool_use(block)?,
            Some("tool_result") if role == "user" => validate_anthropic_tool_result(block)?,
            Some("thinking") if role == "assistant" => validate_anthropic_thinking(block, false)?,
            Some("redacted_thinking") if role == "assistant" => {
                validate_anthropic_thinking(block, true)?
            }
            _ => return Err("REQUEST_INVALID"),
        }
    }
    Ok(())
}

/// Replayed Anthropic extended-thinking blocks. They are opaque reasoning
/// metadata (text + signature, or redacted `data`); bound their size, keep them
/// assistant-only, and never treat them as user-visible content.
fn validate_anthropic_thinking(
    object: &Map<String, Value>,
    redacted: bool,
) -> Result<(), &'static str> {
    if redacted {
        require_fields(object, &["type", "data"], &["type", "data"])?;
        let data = object
            .get("data")
            .and_then(Value::as_str)
            .ok_or("REQUEST_INVALID")?;
        if data.len() > MAX_REASONING_DETAIL_BYTES {
            return Err("REQUEST_LIMIT");
        }
    } else {
        require_fields(
            object,
            &["type", "thinking", "signature"],
            &["type", "thinking"],
        )?;
        if !object.get("thinking").is_some_and(Value::is_string) {
            return Err("REQUEST_INVALID");
        }
        if let Some(signature) = object.get("signature") {
            let signature = signature.as_str().ok_or("REQUEST_INVALID")?;
            if signature.len() > MAX_REASONING_DETAIL_BYTES {
                return Err("REQUEST_LIMIT");
            }
        }
    }
    Ok(())
}

fn validate_anthropic_tool_use(object: &Map<String, Value>) -> Result<(), &'static str> {
    require_fields(
        object,
        &["type", "id", "name", "input"],
        &["type", "id", "name", "input"],
    )?;
    let id = object
        .get("id")
        .and_then(Value::as_str)
        .ok_or("REQUEST_INVALID")?;
    if !is_bounded_identifier(id, MAX_TOOL_CALL_ID_BYTES) {
        return Err("REQUEST_INVALID");
    }
    let name = object
        .get("name")
        .and_then(Value::as_str)
        .ok_or("REQUEST_INVALID")?;
    if !crate::services::agent_runtime::capabilities::supported_tool_names().contains(&name) {
        return Err("REQUEST_INVALID");
    }
    let input = object.get("input").ok_or("REQUEST_INVALID")?;
    if !input.is_object() {
        return Err("REQUEST_INVALID");
    }
    let encoded = serde_json::to_vec(input).map_err(|_| "REQUEST_INVALID")?;
    if encoded.len() > MAX_TOOL_ARGUMENTS_BYTES {
        return Err("REQUEST_LIMIT");
    }
    Ok(())
}

fn validate_anthropic_tool_result(object: &Map<String, Value>) -> Result<(), &'static str> {
    require_fields(
        object,
        &["type", "tool_use_id", "content", "is_error"],
        &["type", "tool_use_id", "content"],
    )?;
    let id = object
        .get("tool_use_id")
        .and_then(Value::as_str)
        .ok_or("REQUEST_INVALID")?;
    if !is_bounded_identifier(id, MAX_TOOL_CALL_ID_BYTES) {
        return Err("REQUEST_INVALID");
    }
    if let Some(is_error) = object.get("is_error") {
        if !is_error.is_boolean() {
            return Err("REQUEST_INVALID");
        }
    }
    let content = object.get("content").ok_or("REQUEST_INVALID")?;
    if !content.is_string() {
        validate_text_blocks(content, MAX_MESSAGES)?;
    }
    let encoded = serde_json::to_vec(content).map_err(|_| "REQUEST_INVALID")?;
    if encoded.len() > MAX_TOOL_RESULT_BYTES {
        return Err("REQUEST_LIMIT");
    }
    Ok(())
}

fn is_bounded_identifier(value: &str, max_bytes: usize) -> bool {
    !value.is_empty()
        && value.len() <= max_bytes
        && value
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'_' | b'-' | b'.' | b':'))
}

fn validate_text_blocks(value: &Value, max_blocks: usize) -> Result<(), &'static str> {
    let blocks = value.as_array().ok_or("REQUEST_INVALID")?;
    if blocks.len() > max_blocks {
        return Err("REQUEST_LIMIT");
    }
    for block in blocks {
        let object = block.as_object().ok_or("REQUEST_INVALID")?;
        require_fields(object, &["type", "text"], &["type", "text"])?;
        if object.get("type").and_then(Value::as_str) != Some("text")
            || !object.get("text").is_some_and(Value::is_string)
        {
            return Err("REQUEST_INVALID");
        }
    }
    Ok(())
}

fn validate_token_limit(
    object: &Map<String, Value>,
    candidates: &[&str],
) -> Result<(), &'static str> {
    let present: Vec<_> = candidates
        .iter()
        .filter(|key| object.contains_key(**key))
        .collect();
    if present.len() != 1 {
        return Err("REQUEST_INVALID");
    }
    let value = object
        .get(*present[0])
        .and_then(Value::as_u64)
        .ok_or("REQUEST_INVALID")?;
    if !(1..=MAX_OUTPUT_TOKENS).contains(&value) {
        return Err("REQUEST_INVALID");
    }
    Ok(())
}

fn validate_temperature(value: &Value, max: f64) -> Result<(), &'static str> {
    let value = value.as_f64().ok_or("REQUEST_INVALID")?;
    if !value.is_finite() || !(0.0..=max).contains(&value) {
        return Err("REQUEST_INVALID");
    }
    Ok(())
}

fn require_fields(
    object: &Map<String, Value>,
    allowed: &[&str],
    required: &[&str],
) -> Result<(), &'static str> {
    if object.keys().any(|key| !allowed.contains(&key.as_str()))
        || required.iter().any(|key| !object.contains_key(*key))
    {
        return Err("REQUEST_INVALID");
    }
    Ok(())
}
