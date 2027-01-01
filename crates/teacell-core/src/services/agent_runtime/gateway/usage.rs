use super::*;

pub(crate) fn is_event_stream_content_type(value: &str) -> bool {
    value
        .split(';')
        .next()
        .is_some_and(|media_type| media_type.trim().eq_ignore_ascii_case("text/event-stream"))
}

/// Sanitized usage snapshot produced only by Rust from supported provider SSE
/// events. Missing counters remain null; malformed or incomplete accounting
/// makes the whole snapshot unavailable instead of reporting a false zero.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct UsageSnapshot {
    pub input_tokens: Option<u64>,
    pub output_tokens: Option<u64>,
    pub cache_read_tokens: Option<u64>,
    pub cache_write_tokens: Option<u64>,
}

/// Incremental SSE accounting parser. It sees the same bytes that are streamed
/// to Pi, but retains only one bounded line/event and a four-counter snapshot.
/// Unknown provider events and malformed JSON are ignored for accounting; a
/// malformed supported usage value invalidates the final snapshot.
pub struct SseUsageTracker {
    route: Route,
    line: Vec<u8>,
    event_data: Vec<Vec<u8>>,
    event_bytes: usize,
    dropping_line: bool,
    usage: UsageSnapshot,
    saw_input: bool,
    saw_output: bool,
    invalid: bool,
}

impl SseUsageTracker {
    pub fn new(route: Route) -> Self {
        Self {
            route,
            line: Vec::new(),
            event_data: Vec::new(),
            event_bytes: 0,
            dropping_line: false,
            usage: UsageSnapshot {
                input_tokens: None,
                output_tokens: None,
                cache_read_tokens: None,
                cache_write_tokens: None,
            },
            saw_input: false,
            saw_output: false,
            invalid: false,
        }
    }

    /// Consume an arbitrary network chunk. Chunk boundaries may split UTF-8,
    /// SSE fields, CRLF pairs, or JSON values.
    pub fn push(&mut self, bytes: &[u8]) -> Result<(), &'static str> {
        for byte in bytes {
            if *byte == b'\n' {
                if !self.dropping_line {
                    self.finish_line()?;
                }
                self.line.clear();
                self.dropping_line = false;
                continue;
            }
            if self.dropping_line {
                continue;
            }
            if self.line.len() >= MAX_SSE_LINE_BYTES {
                self.line.clear();
                self.dropping_line = true;
                self.invalid = true;
                return Err("STREAM_FAILED");
            }
            self.line.push(*byte);
        }
        Ok(())
    }

    /// Flush a final unterminated line and dispatch its event at EOF.
    pub fn finish(&mut self) -> Result<(), &'static str> {
        if !self.line.is_empty() {
            self.finish_line()?;
            self.line.clear();
        }
        self.dispatch_event();
        Ok(())
    }

    pub fn snapshot(&self) -> Option<UsageSnapshot> {
        if self.invalid || !self.saw_input || !self.saw_output {
            None
        } else {
            Some(self.usage)
        }
    }

    fn finish_line(&mut self) -> Result<(), &'static str> {
        if self.line.last() == Some(&b'\r') {
            self.line.pop();
        }
        if self.line.is_empty() {
            self.dispatch_event();
            return Ok(());
        }
        if self.line[0] == b':' {
            return Ok(());
        }
        let Some(separator) = self.line.iter().position(|byte| *byte == b':') else {
            return Ok(());
        };
        let (field, value_with_separator) = self.line.split_at(separator);
        if field != b"data" {
            return Ok(());
        }
        let value = &value_with_separator[1..];
        let value = value.strip_prefix(b" ").unwrap_or(value);
        self.event_bytes = self
            .event_bytes
            .checked_add(value.len())
            .ok_or("REQUEST_LIMIT")?;
        if self.event_bytes > MAX_SSE_LINE_BYTES || self.event_data.len() >= 16 {
            return Err("REQUEST_LIMIT");
        }
        self.event_data.push(value.to_vec());
        Ok(())
    }

    fn dispatch_event(&mut self) {
        if self.event_data.is_empty() {
            self.event_bytes = 0;
            return;
        }
        let payload = self.event_data.iter().enumerate().fold(
            Vec::with_capacity(self.event_bytes),
            |mut joined, (index, line)| {
                if index > 0 {
                    joined.push(b'\n');
                }
                joined.extend_from_slice(line);
                joined
            },
        );
        self.event_data.clear();
        self.event_bytes = 0;
        if payload == b"[DONE]" {
            return;
        }
        let Ok(value) = serde_json::from_slice::<Value>(&payload) else {
            return;
        };
        match self.route {
            Route::OpenAiChat => self.observe_openai_usage(&value),
            Route::AnthropicMessages => self.observe_anthropic_usage(&value),
        }
    }

    fn observe_openai_usage(&mut self, value: &Value) {
        let Some(usage) = value.get("usage").filter(|usage| !usage.is_null()) else {
            return;
        };
        let Some(usage) = usage.as_object() else {
            self.invalid = true;
            return;
        };
        self.saw_input = true;
        self.saw_output = true;
        self.usage.input_tokens = usage.get("prompt_tokens").and_then(Value::as_u64);
        self.usage.output_tokens = usage.get("completion_tokens").and_then(Value::as_u64);
        self.usage.cache_read_tokens = None;
        self.usage.cache_write_tokens = None;
        if self.usage.input_tokens.is_none() || self.usage.output_tokens.is_none() {
            self.invalid = true;
        }
    }

    fn observe_anthropic_usage(&mut self, value: &Value) {
        match value.get("type").and_then(Value::as_str) {
            Some("message_start") => {
                let Some(usage) = value.pointer("/message/usage") else {
                    return;
                };
                self.saw_input = true;
                self.usage.input_tokens = usage.get("input_tokens").and_then(Value::as_u64);
                self.usage.cache_read_tokens =
                    usage.get("cache_read_input_tokens").and_then(Value::as_u64);
                self.usage.cache_write_tokens = usage
                    .get("cache_creation_input_tokens")
                    .and_then(Value::as_u64);
                if self.usage.input_tokens.is_none()
                    || invalid_present_counter(usage, "cache_read_input_tokens")
                    || invalid_present_counter(usage, "cache_creation_input_tokens")
                {
                    self.invalid = true;
                }
            }
            Some("message_delta") => {
                let Some(usage) = value.get("usage") else {
                    return;
                };
                self.saw_output = true;
                self.usage.output_tokens = usage.get("output_tokens").and_then(Value::as_u64);
                if self.usage.output_tokens.is_none() {
                    self.invalid = true;
                }
            }
            _ => {}
        }
    }
}

fn invalid_present_counter(object: &Value, key: &str) -> bool {
    object
        .get(key)
        .is_some_and(|value| value.as_u64().is_none())
}

/// The mutable budget is intended to live behind one run-level mutex. Waiting
/// for the shared connection limiter does not call `consume_attempt`; callers
/// invoke it only after permit acquisition and the final lease/revision check.
pub struct RunBudget {
    deadline: Instant,
    attempts_used: u8,
}

impl RunBudget {
    pub fn new_at(now: Instant, timeout: Duration) -> Self {
        Self {
            deadline: now + timeout.min(RUN_TIMEOUT),
            attempts_used: 0,
        }
    }

    pub fn deadline(&self) -> Instant {
        self.deadline
    }

    pub fn attempts_used(&self) -> u8 {
        self.attempts_used
    }

    pub fn consume_attempt(&mut self) -> Result<u8, &'static str> {
        self.consume_attempt_at(Instant::now())
    }

    pub fn consume_attempt_at(&mut self, now: Instant) -> Result<u8, &'static str> {
        if now >= self.deadline {
            return Err("TIMEOUT");
        }
        if self.attempts_used >= MAX_RUN_ATTEMPTS {
            return Err("BUDGET_EXCEEDED");
        }
        self.attempts_used += 1;
        Ok(self.attempts_used)
    }
}
