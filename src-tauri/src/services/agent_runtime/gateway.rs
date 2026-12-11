//! Strict request-body validation and lease-bound brokering for A3-02.
//!
//! The broker validates Pi 1.0.4 text routes, resolves credentials only inside
//! Rust, and sends requests through an injected transport. Production installs a
//! `SwitchableGatewayTransport` that always forwards once a service is bound and
//! its credential resolves — there is no user-visible online/offline switch
//! (2026-11-01 ruling); only Rust-owned proxy configuration can be swapped live.
//! Tests inject deterministic in-memory fixtures.

use base64::Engine;
use serde::Serialize;
use serde_json::{json, Map, Value};
use std::collections::HashMap;
use std::io::Read;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

use crate::error::{AppError, AppResult};
use crate::services::ai_rate_limit::OwnedRequestPermit;
use crate::services::credentials::{self, CredentialBackend};
use crate::state::Database;

pub const MAX_REQUEST_BYTES: usize = 2 * 1024 * 1024;
pub const MAX_CHUNK_BYTES: usize = 44 * 1024;
pub const MAX_RESPONSE_BYTES: usize = 1024 * 1024;
pub const MAX_ACTIVE_ATTEMPTS: usize = 8;
pub const MAX_RUN_ATTEMPTS: u8 = 8;
pub const RUN_TIMEOUT: Duration = Duration::from_secs(180);
const MAX_MESSAGES: usize = 512;
const MAX_SYSTEM_BLOCKS: usize = 64;
/// Upper bound (ceiling) for a single turn's `max_tokens`. The Host requests an
/// adaptive budget (default 4096) that fails safe under long contexts; 8192 is
/// the hard ceiling a leased request may ever declare. Raise together with
/// docs (plans/v2/06-permissions-and-data-safety.md §8.1).
pub const MAX_OUTPUT_TOKENS: u64 = 8192;
const MAX_DECLARED_TOOLS: usize = 20;
const MAX_TOOL_DESCRIPTION_BYTES: usize = 4096;
const MAX_TOOL_CALLS: usize = 20;
const MAX_TOOL_CALL_ID_BYTES: usize = 128;
const MAX_TOOL_ARGUMENTS_BYTES: usize = 32 * 1024;
const MAX_TOOL_RESULT_BYTES: usize = 64 * 1024;
const MAX_TOOL_SCHEMA_BYTES: usize = 32 * 1024;
const MAX_REASONING_DETAILS: usize = 64;
const MAX_REASONING_DETAIL_BYTES: usize = 64 * 1024;
const MAX_SSE_LINE_BYTES: usize = 64 * 1024;

/// Conservative model-window default when a connection has no sane value.
const DEFAULT_CONTEXT_WINDOW: i64 = 32768;
/// Adaptive per-turn reply budget default (must stay ≤ MAX_OUTPUT_TOKENS).
const DEFAULT_OUTPUT_BUDGET: i64 = 4096;
const MAX_CONTEXT_WINDOW: i64 = 4_000_000;

fn normalized_context_window(value: i64) -> u32 {
    if (1024..=MAX_CONTEXT_WINDOW).contains(&value) {
        value as u32
    } else {
        DEFAULT_CONTEXT_WINDOW as u32
    }
}

fn normalized_output_budget(value: i64) -> u32 {
    let ceiling = MAX_OUTPUT_TOKENS as i64;
    if (1..=ceiling).contains(&value) {
        value as u32
    } else {
        DEFAULT_OUTPUT_BUDGET.min(ceiling) as u32
    }
}

/// Thinking levels recognized end-to-end (`off`..`xhigh`). Anything else is
/// dropped rather than forwarded, so an invalid UI value cannot reach a provider.
const THINKING_LEVELS: &[&str] = &["off", "minimal", "low", "medium", "high", "xhigh"];

fn normalized_thinking_level(level: Option<&str>) -> Option<String> {
    level
        .map(str::trim)
        .filter(|value| THINKING_LEVELS.contains(value))
        .map(str::to_ascii_lowercase)
}

/// Keys that must never appear in a chat request body, compared after
/// normalization (lowercase + strip every non-alphanumeric character) so that
/// `Authorization`, `api-key`, `api_key`, `x-api-key` and provider-prefixed
/// variants all collapse onto a covered token. The scan is deliberately shallow
/// (only the direct keys of the top-level object, each message, each content
/// block and each tool envelope), never descending into tool
/// `parameters`/`input_schema` so that legitimate argument names are not
/// false-positived.
const BLACKLIST_KEYS: &[&str] = &[
    "apikey",
    "xapikey",
    "openaiapikey",
    "anthropicapikey",
    "authorization",
    "auth",
    "headers",
    "header",
    "url",
    "endpoint",
    "baseurl",
    "baseuri",
    "proxy",
    "httpproxy",
    "httpsproxy",
    "noproxy",
    "secret",
    "password",
    "passwd",
    "credential",
    "credentials",
    "token",
    "accesstoken",
    "refreshtoken",
    "bearer",
];

fn normalize_key(key: &str) -> String {
    key.chars()
        .filter(|c| c.is_ascii_alphanumeric())
        .map(|c| c.to_ascii_lowercase())
        .collect()
}

fn reject_blacklisted_keys(object: &Map<String, Value>) -> Result<(), &'static str> {
    for key in object.keys() {
        if BLACKLIST_KEYS.contains(&normalize_key(key).as_str()) {
            return Err("REQUEST_INVALID");
        }
    }
    Ok(())
}

/// Reject parameters that amplify cost beyond the per-attempt token budget or
/// legacy function-calling shapes that would bypass the registered tool names.
fn reject_cost_or_legacy(object: &Map<String, Value>) -> Result<(), &'static str> {
    if object.contains_key("functions") || object.contains_key("function_call") {
        return Err("REQUEST_INVALID");
    }
    if object.contains_key("best_of") {
        return Err("REQUEST_INVALID");
    }
    if let Some(n) = object.get("n") {
        if n.as_u64() != Some(1) {
            return Err("REQUEST_INVALID");
        }
    }
    Ok(())
}

const MAX_ENCODED_CHUNK_BYTES: usize = MAX_CHUNK_BYTES.div_ceil(3) * 4;

mod broker;
mod frames;
mod usage;
mod validation;

pub use broker::*;
pub use frames::*;
pub(crate) use usage::is_event_stream_content_type;
pub use usage::*;
pub use validation::validate_request;

#[cfg(test)]
use broker::{base36, gateway_host_request_sequence};

#[cfg(test)]
mod tests;
