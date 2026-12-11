use super::*;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Route {
    OpenAiChat,
    AnthropicMessages,
}

impl Route {
    pub fn from_wire(value: &str) -> Result<Self, &'static str> {
        match value {
            "openai_chat" => Ok(Self::OpenAiChat),
            "anthropic_messages" => Ok(Self::AnthropicMessages),
            _ => Err("ROUTE_DENIED"),
        }
    }

    fn from_connection_protocol(value: &str) -> Result<Self, &'static str> {
        match value {
            "openai_chat" => Ok(Self::OpenAiChat),
            "anthropic_messages" => Ok(Self::AnthropicMessages),
            _ => Err("ROUTE_DENIED"),
        }
    }

    fn provider(self) -> &'static str {
        match self {
            Self::OpenAiChat => "openai",
            Self::AnthropicMessages => "anthropic",
        }
    }

    pub(super) fn protocol(self) -> &'static str {
        match self {
            Self::OpenAiChat => "openai_chat",
            Self::AnthropicMessages => "anthropic_messages",
        }
    }

    pub fn endpoint_url(self, base_url: &str) -> Result<String, &'static str> {
        let mut url = reqwest::Url::parse(base_url).map_err(|_| "ROUTE_DENIED")?;
        if !matches!(url.scheme(), "http" | "https")
            || url.host_str().is_none()
            || !url.username().is_empty()
            || url.password().is_some()
            || url.query().is_some()
            || url.fragment().is_some()
        {
            return Err("ROUTE_DENIED");
        }
        let path = url.path().trim_end_matches('/');
        let suffix = match self {
            Self::OpenAiChat => "/chat/completions",
            Self::AnthropicMessages => "/messages",
        };
        // 与连接测试、打标、超级搜索同一规则：用户填写的 base URL 就是连接
        // 测试验证过的地址，接口路径直接追加，不再自行补 `/v1`。自动补 `/v1`
        // 会让智谱（`/api/paas/v4`）、火山方舟（`/api/v3`）等非 `/v1` 路径的
        // 服务在助手里 404，而同一服务在打标里却正常。
        let path = format!("{path}{suffix}");
        url.set_path(&path);
        Ok(url.to_string())
    }
}

/// Rust-owned run lease. Only `wire_payload()` crosses into Node; the
/// connection identity and revision remain private so the Host cannot select
/// a destination or claim that a stale run belongs to a newly bound service.
/// The type intentionally has no `Serialize` or `Debug` implementation.
pub struct AgentGatewayLease {
    pub(super) host_instance_id: String,
    pub(super) conversation_id: String,
    pub(super) run_id: String,
    pub(super) lease_id: String,
    pub(super) connection_id: String,
    pub(super) config_revision: String,
    pub(super) route: Route,
    pub(super) model: String,
    /// Real model context window from the connection (Host declares it to Pi so
    /// pi-ai clamps the reply budget against the true window, not a guess).
    pub(super) context_window: u32,
    /// Adaptive per-turn reply budget for this model (never above MAX_OUTPUT_TOKENS).
    pub(super) max_output_tokens: u32,
    /// Whether the connection declares reasoning support; gates thinking-level passthrough.
    pub(super) reasoning: bool,
    /// Optional per-run thinking level (off/minimal/low/medium/high/xhigh). Only
    /// forwarded when the connection supports reasoning; else dropped.
    pub(super) thinking_level: Option<String>,
    pub(super) budget: RunBudget,
}

impl AgentGatewayLease {
    pub fn issue(
        host_instance_id: &str,
        conversation_id: &str,
        run_id: &str,
        connection: &crate::db::ai_connections::AiConnection,
    ) -> Result<Self, &'static str> {
        Self::issue_at(
            host_instance_id,
            conversation_id,
            run_id,
            connection,
            Instant::now(),
        )
    }

    pub(super) fn issue_at(
        host_instance_id: &str,
        conversation_id: &str,
        run_id: &str,
        connection: &crate::db::ai_connections::AiConnection,
        now: Instant,
    ) -> Result<Self, &'static str> {
        for value in [host_instance_id, conversation_id, run_id] {
            if !crate::services::agent_runtime::protocol::valid_token(value) {
                return Err("REQUEST_INVALID");
            }
        }
        if !connection.enabled {
            return Err("LEASE_REVOKED");
        }
        let route = Route::from_connection_protocol(&connection.protocol)?;
        if connection.id.is_empty()
            || connection.config_revision.is_empty()
            || connection.model.trim().is_empty()
            || connection.model.len() > 256
            || connection.model.contains('\0')
        {
            return Err("REQUEST_INVALID");
        }

        Ok(Self {
            host_instance_id: host_instance_id.to_string(),
            conversation_id: conversation_id.to_string(),
            run_id: run_id.to_string(),
            lease_id: format!("lease_{}", uuid::Uuid::new_v4().simple()),
            connection_id: connection.id.clone(),
            config_revision: connection.config_revision.clone(),
            route,
            model: connection.model.clone(),
            context_window: normalized_context_window(connection.context_window),
            max_output_tokens: normalized_output_budget(connection.max_output_tokens),
            reasoning: connection.reasoning_supported,
            thinking_level: None,
            budget: RunBudget::new_at(now, RUN_TIMEOUT),
        })
    }

    /// The exact metadata the Pi SDK needs to select its registered codec and
    /// configure its window/reply budget. Credentials, URL, connection ID, and
    /// config revision never cross stdio.
    pub fn wire_payload(&self) -> Value {
        let mut payload = json!({
            "leaseId": self.lease_id,
            "provider": self.route.provider(),
            "protocol": self.route.protocol(),
            "model": self.model,
            "contextWindow": self.context_window,
            "maxOutputTokens": self.max_output_tokens,
            "reasoning": self.reasoning,
        });
        if self.reasoning {
            if let (Some(level), Some(object)) =
                (self.thinking_level.as_ref(), payload.as_object_mut())
            {
                object.insert("thinkingLevel".to_string(), Value::String(level.clone()));
            }
        }
        payload
    }

    pub fn matches_scope(
        &self,
        host_instance_id: &str,
        conversation_id: &str,
        run_id: &str,
        lease_id: &str,
    ) -> Result<(), &'static str> {
        if self.host_instance_id != host_instance_id
            || self.conversation_id != conversation_id
            || self.run_id != run_id
            || self.lease_id != lease_id
        {
            return Err("LEASE_REVOKED");
        }
        Ok(())
    }

    /// Recheck the current Agent binding snapshot before a request is committed
    /// to transport. The caller obtains `connection` from the DB without
    /// holding its lock over network I/O; no request budget is consumed here.
    pub fn revalidate_connection(
        &self,
        connection: &crate::db::ai_connections::AiConnection,
    ) -> Result<(), &'static str> {
        if connection.id != self.connection_id || connection.config_revision != self.config_revision
        {
            return Err("CONNECTION_CHANGED");
        }
        if !connection.enabled {
            return Err("LEASE_REVOKED");
        }
        if Route::from_connection_protocol(&connection.protocol)? != self.route
            || connection.model != self.model
        {
            return Err("CONNECTION_CHANGED");
        }
        Ok(())
    }

    /// Final local gate after the shared connection permit has been acquired.
    /// The caller must read `cancelled` and mutate this lease under the same
    /// run-state mutex used by cancellation, so a cancel cannot race the slot
    /// consumption. Stale, cancelled, or expired attempts consume no allowance.
    pub fn consume_attempt_if_current(
        &mut self,
        connection: &crate::db::ai_connections::AiConnection,
        cancelled: bool,
        now: Instant,
    ) -> Result<u8, &'static str> {
        if cancelled {
            return Err("CANCELLED");
        }
        self.revalidate_connection(connection)?;
        self.budget.consume_attempt_at(now)
    }

    pub fn route(&self) -> Route {
        self.route
    }

    pub fn model(&self) -> &str {
        &self.model
    }

    pub fn lease_id(&self) -> &str {
        &self.lease_id
    }

    pub fn connection_snapshot(&self) -> (&str, &str) {
        (&self.connection_id, &self.config_revision)
    }

    pub fn deadline(&self) -> Instant {
        self.budget.deadline()
    }
}

/// A strictly decoded Host-to-Rust frame. Identity validation is kept separate
/// from the active-lease/state lookup, which must happen before a reply is sent.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum HostGatewayFrame {
    Open {
        request_id: String,
        conversation_id: String,
        run_id: String,
        lease_id: String,
        gateway_request_id: String,
        route: Route,
    },
    Chunk {
        request_id: String,
        conversation_id: String,
        run_id: String,
        lease_id: String,
        gateway_request_id: String,
        chunk_sequence: u64,
        bytes: Vec<u8>,
    },
    Commit {
        request_id: String,
        conversation_id: String,
        run_id: String,
        lease_id: String,
        gateway_request_id: String,
        chunk_count: u64,
        byte_length: usize,
    },
    Pull {
        request_id: String,
        conversation_id: String,
        run_id: String,
        lease_id: String,
        gateway_request_id: String,
        pull_sequence: u64,
    },
    Cancel {
        request_id: String,
        conversation_id: String,
        run_id: String,
        lease_id: String,
        gateway_request_id: String,
    },
}

/// Parse an exact Host-to-Rust gateway frame envelope and its local fields.
/// This function performs no I/O and does not imply that its lease is valid.
pub fn parse_host_gateway_frame(frame: &Value) -> Result<HostGatewayFrame, &'static str> {
    let kind = frame["type"].as_str().ok_or("REQUEST_INVALID")?;
    let base = [
        "protocol",
        "instance",
        "sequence",
        "type",
        "requestId",
        "conversationId",
        "runId",
        "leaseId",
        "gatewayRequestId",
    ];
    let mut allowed = base.to_vec();
    let extra: &[&str] = match kind {
        "gateway.request.open" => &["route", "method"],
        "gateway.request.chunk" => &["chunkSequence", "base64"],
        "gateway.request.commit" => &["chunkCount", "byteLength"],
        "gateway.response.pull" => &["pullSequence"],
        "gateway.request.cancel" => &[],
        _ => return Err("REQUEST_INVALID"),
    };
    allowed.extend_from_slice(extra);
    if !exact_fields(frame, &allowed)
        || frame["protocol"].as_u64() != Some(1)
        || !frame["instance"]
            .as_str()
            .is_some_and(crate::services::agent_runtime::protocol::valid_token)
        || !frame["sequence"].as_u64().is_some_and(|value| value > 0)
    {
        return Err("REQUEST_INVALID");
    }
    let identity = GatewayFrameIdentity {
        request_id: token_field(frame, "requestId")?,
        conversation_id: token_field(frame, "conversationId")?,
        run_id: token_field(frame, "runId")?,
        lease_id: token_field(frame, "leaseId")?,
        gateway_request_id: token_field(frame, "gatewayRequestId")?,
    };
    match kind {
        "gateway.request.open" => {
            if frame["method"].as_str() != Some("POST") {
                return Err("ROUTE_DENIED");
            }
            let route = Route::from_wire(frame["route"].as_str().ok_or("ROUTE_DENIED")?)?;
            Ok(HostGatewayFrame::Open {
                request_id: identity.request_id,
                conversation_id: identity.conversation_id,
                run_id: identity.run_id,
                lease_id: identity.lease_id,
                gateway_request_id: identity.gateway_request_id,
                route,
            })
        }
        "gateway.request.chunk" => {
            let encoded = frame["base64"].as_str().ok_or("REQUEST_INVALID")?;
            if encoded.is_empty() || encoded.len() > MAX_ENCODED_CHUNK_BYTES {
                return Err("REQUEST_LIMIT");
            }
            let bytes = base64::engine::general_purpose::STANDARD
                .decode(encoded)
                .map_err(|_| "REQUEST_INVALID")?;
            if bytes.is_empty() || bytes.len() > MAX_CHUNK_BYTES {
                return Err("REQUEST_LIMIT");
            }
            Ok(HostGatewayFrame::Chunk {
                request_id: identity.request_id,
                conversation_id: identity.conversation_id,
                run_id: identity.run_id,
                lease_id: identity.lease_id,
                gateway_request_id: identity.gateway_request_id,
                chunk_sequence: frame["chunkSequence"].as_u64().ok_or("REQUEST_INVALID")?,
                bytes,
            })
        }
        "gateway.request.commit" => {
            let chunk_count = frame["chunkCount"].as_u64().ok_or("REQUEST_INVALID")?;
            let byte_length = frame["byteLength"].as_u64().ok_or("REQUEST_INVALID")?;
            if chunk_count == 0 || byte_length == 0 || byte_length > MAX_REQUEST_BYTES as u64 {
                return Err("REQUEST_LIMIT");
            }
            Ok(HostGatewayFrame::Commit {
                request_id: identity.request_id,
                conversation_id: identity.conversation_id,
                run_id: identity.run_id,
                lease_id: identity.lease_id,
                gateway_request_id: identity.gateway_request_id,
                chunk_count,
                byte_length: byte_length as usize,
            })
        }
        "gateway.response.pull" => Ok(HostGatewayFrame::Pull {
            request_id: identity.request_id,
            conversation_id: identity.conversation_id,
            run_id: identity.run_id,
            lease_id: identity.lease_id,
            gateway_request_id: identity.gateway_request_id,
            pull_sequence: frame["pullSequence"].as_u64().ok_or("REQUEST_INVALID")?,
        }),
        "gateway.request.cancel" => Ok(HostGatewayFrame::Cancel {
            request_id: identity.request_id,
            conversation_id: identity.conversation_id,
            run_id: identity.run_id,
            lease_id: identity.lease_id,
            gateway_request_id: identity.gateway_request_id,
        }),
        _ => Err("REQUEST_INVALID"),
    }
}

struct GatewayFrameIdentity {
    request_id: String,
    conversation_id: String,
    run_id: String,
    lease_id: String,
    gateway_request_id: String,
}

fn token_field(frame: &Value, key: &str) -> Result<String, &'static str> {
    frame[key]
        .as_str()
        .filter(|value| crate::services::agent_runtime::protocol::valid_token(value))
        .map(ToOwned::to_owned)
        .ok_or("REQUEST_INVALID")
}

fn exact_fields(frame: &Value, allowed: &[&str]) -> bool {
    frame.as_object().is_some_and(|object| {
        object.keys().all(|key| allowed.contains(&key.as_str()))
            && allowed.iter().all(|key| object.contains_key(*key))
    })
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum AttemptPhase {
    Uploading,
    Committed,
    Streaming,
    Ended,
    Cancelled,
    Failed,
}

/// Per-attempt flow-control state. It owns at most one request body (2 MiB)
/// and does not perform transport work; callers must validate lease/revision
/// immediately before handing `commit_body()` to the Rust transport.
pub struct GatewayAttemptState {
    pub(super) route: Route,
    pub(super) model: String,
    pub(super) phase: AttemptPhase,
    pub(super) request_body: Vec<u8>,
    pub(super) next_chunk_sequence: u64,
    pub(super) chunk_credit_outstanding: bool,
    pub(super) next_pull_sequence: u64,
    pub(super) pull_outstanding: Option<u64>,
    pub(super) response_bytes: usize,
}

impl GatewayAttemptState {
    pub fn new(route: Route, model: impl Into<String>) -> Result<Self, &'static str> {
        let model = model.into();
        if model.is_empty() || model.len() > 256 {
            return Err("REQUEST_INVALID");
        }
        Ok(Self {
            route,
            model,
            phase: AttemptPhase::Uploading,
            request_body: Vec::new(),
            next_chunk_sequence: 0,
            chunk_credit_outstanding: false,
            next_pull_sequence: 0,
            pull_outstanding: None,
            response_bytes: 0,
        })
    }

    /// Issue the one allowed outstanding upload credit.
    pub fn issue_chunk_credit(&mut self) -> Result<(u64, usize), &'static str> {
        if self.phase != AttemptPhase::Uploading || self.chunk_credit_outstanding {
            return Err("REQUEST_INVALID");
        }
        self.chunk_credit_outstanding = true;
        Ok((self.next_chunk_sequence, MAX_CHUNK_BYTES))
    }

    /// Consume the current upload credit and append one bounded chunk.
    pub fn accept_chunk(&mut self, sequence: u64, bytes: &[u8]) -> Result<(), &'static str> {
        if self.phase != AttemptPhase::Uploading
            || !self.chunk_credit_outstanding
            || sequence != self.next_chunk_sequence
        {
            return Err("REQUEST_INVALID");
        }
        if bytes.is_empty() || bytes.len() > MAX_CHUNK_BYTES {
            return Err("REQUEST_LIMIT");
        }
        let next_len = self
            .request_body
            .len()
            .checked_add(bytes.len())
            .ok_or("REQUEST_LIMIT")?;
        if next_len > MAX_REQUEST_BYTES {
            return Err("REQUEST_LIMIT");
        }
        self.request_body.extend_from_slice(bytes);
        self.next_chunk_sequence = self
            .next_chunk_sequence
            .checked_add(1)
            .ok_or("REQUEST_LIMIT")?;
        self.chunk_credit_outstanding = false;
        Ok(())
    }

    /// Validate upload totals and the provider-specific strict JSON shape.
    /// The caller must still recheck the live lease, config revision, cancel
    /// state, deadline, shared limiter, and budget before network I/O.
    pub fn commit_body(
        &mut self,
        chunk_count: u64,
        byte_length: usize,
    ) -> Result<&[u8], &'static str> {
        if self.phase != AttemptPhase::Uploading
            || chunk_count != self.next_chunk_sequence
            || byte_length != self.request_body.len()
            || byte_length == 0
        {
            return Err("REQUEST_INVALID");
        }
        validate_request(self.route, &self.model, &self.request_body)?;
        // The Host receives the next chunk credit after every accepted chunk,
        // including the final one. A matching commit closes that unused credit.
        self.chunk_credit_outstanding = false;
        self.phase = AttemptPhase::Committed;
        Ok(&self.request_body)
    }

    pub fn begin_streaming(&mut self, status: u16, content_type: &str) -> Result<(), &'static str> {
        if self.phase != AttemptPhase::Committed {
            return Err("REQUEST_INVALID");
        }
        if status != 200 || !is_event_stream_content_type(content_type) {
            self.phase = AttemptPhase::Failed;
            return Err(if (300..400).contains(&status) {
                "REDIRECT_DENIED"
            } else {
                "UPSTREAM_HTTP"
            });
        }
        self.phase = AttemptPhase::Streaming;
        Ok(())
    }

    /// Request exactly one response block, preserving reader backpressure.
    pub fn issue_pull(&mut self, sequence: u64) -> Result<(), &'static str> {
        if self.phase != AttemptPhase::Streaming
            || self.pull_outstanding.is_some()
            || sequence != self.next_pull_sequence
        {
            return Err("REQUEST_INVALID");
        }
        self.pull_outstanding = Some(sequence);
        Ok(())
    }

    pub fn accept_response_chunk(
        &mut self,
        sequence: u64,
        bytes: &[u8],
    ) -> Result<(), &'static str> {
        if self.phase != AttemptPhase::Streaming || self.pull_outstanding != Some(sequence) {
            return Err("REQUEST_INVALID");
        }
        if bytes.is_empty() || bytes.len() > MAX_CHUNK_BYTES {
            return Err("REQUEST_LIMIT");
        }
        let next_len = self
            .response_bytes
            .checked_add(bytes.len())
            .ok_or("REQUEST_LIMIT")?;
        if next_len > MAX_RESPONSE_BYTES {
            return Err("REQUEST_LIMIT");
        }
        self.response_bytes = next_len;
        self.pull_outstanding = None;
        self.next_pull_sequence = self
            .next_pull_sequence
            .checked_add(1)
            .ok_or("REQUEST_LIMIT")?;
        Ok(())
    }

    pub fn finish(&mut self) -> Result<(), &'static str> {
        if self.phase != AttemptPhase::Streaming {
            return Err("REQUEST_INVALID");
        }
        // EOF fulfills the currently outstanding pull without a data chunk.
        self.pull_outstanding = None;
        self.phase = AttemptPhase::Ended;
        Ok(())
    }

    pub fn cancel(&mut self) -> Result<(), &'static str> {
        if matches!(
            self.phase,
            AttemptPhase::Ended | AttemptPhase::Cancelled | AttemptPhase::Failed
        ) {
            return Err("REQUEST_INVALID");
        }
        self.phase = AttemptPhase::Cancelled;
        self.chunk_credit_outstanding = false;
        self.pull_outstanding = None;
        self.request_body.clear();
        Ok(())
    }

    pub fn fail(&mut self) {
        if !matches!(self.phase, AttemptPhase::Ended | AttemptPhase::Cancelled) {
            self.phase = AttemptPhase::Failed;
        }
        self.chunk_credit_outstanding = false;
        self.pull_outstanding = None;
        self.request_body.clear();
    }
}
