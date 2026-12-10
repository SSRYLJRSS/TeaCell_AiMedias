#![allow(unused_imports)]
use crate::error::{AppError, AppResult};
use crate::services::agent_runtime::gateway::{
    GatewayBroker, GatewayReplySink, GatewayTransport, GatewayTransportResponse,
    GatewayUpstreamRequest,
};
use crate::services::agent_runtime::gateway_http::SwitchableGatewayTransport;
use crate::services::agent_runtime::permission::AgentPermission;
use crate::services::agent_runtime::protocol::{
    encode_frame, valid_token, FrameDecoder, MAX_FRAME_BYTES, MAX_PROMPT_BYTES,
};
use crate::services::credentials::{CredentialBackend, SystemCredentialBackend};
use crate::state::Database;
use base64::engine::general_purpose::STANDARD as BASE64;
use base64::Engine;
use serde::Serialize;
use serde_json::{json, Value};
use std::collections::HashMap;
use std::fs::File;
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::process::{Child, ChildStdin, Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, SyncSender};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};
use tauri::Manager;

use super::*;

pub(crate) fn fields_match(frame: &Value, allowed: &[&str], required: &[&str]) -> bool {
    let Some(object) = frame.as_object() else {
        return false;
    };
    object.keys().all(|key| allowed.contains(&key.as_str()))
        && required.iter().all(|key| object.contains_key(*key))
}

pub(crate) fn valid_request_id(frame: &Value) -> bool {
    frame["requestId"].as_str().is_some_and(valid_token)
}

/// Validates the read-only `messages` payload returned by `conversation.history`.
/// Each item is exactly `{id,role,text}` plus an optional `stopReason`; text is
/// plain text (never HTML), role is one of the two transcript roles, and the whole
/// array is bounded so a corrupted transcript cannot blow up the frame budget.
pub(crate) fn valid_history_messages(value: Option<&Value>) -> bool {
    let Some(Value::Array(items)) = value else {
        return false;
    };
    if items.len() > 4096 {
        return false;
    }
    items.iter().all(|item| {
        let Some(object) = item.as_object() else {
            return false;
        };
        object.len() <= 4
            && object
                .get("id")
                .and_then(Value::as_str)
                .is_some_and(|id| !id.is_empty() && id.len() <= 128)
            && object
                .get("role")
                .and_then(Value::as_str)
                .is_some_and(|role| matches!(role, "user" | "assistant"))
            && object.get("text").and_then(Value::as_str).is_some()
            && object
                .get("stopReason")
                .is_none_or(|reason| reason.as_str().is_some())
    })
}

/// Validates the optional `usage` field on a settled frame. The Host reports the
/// provider's own token accounting; this never accepts negative/NaN values and
/// never fabricates zeroes (an absent block simply means "provider did not
/// report usage").
pub(crate) fn valid_settled_usage(value: &Value) -> bool {
    let Some(object) = value.as_object() else {
        return false;
    };
    const KEYS: [&str; 5] = ["input", "output", "cacheRead", "cacheWrite", "totalTokens"];
    object.len() == KEYS.len()
        && KEYS.iter().all(|key| {
            object
                .get(*key)
                .and_then(Value::as_f64)
                .is_some_and(|number| number.is_finite() && number >= 0.0)
        })
}

pub(crate) fn valid_gateway_error_details(value: &Value) -> bool {
    if !fields_match(value, &["code", "status"], &["code"])
        || !value["code"]
            .as_str()
            .is_some_and(gateway::is_allowed_gateway_error)
    {
        return false;
    }
    value.get("status").is_none_or(|status| {
        status
            .as_u64()
            .is_some_and(|status| (100..=599).contains(&status))
    })
}

pub(crate) fn ack_matches_request(frame: &Value, command: &str, payload: &Value) -> bool {
    if frame["command"].as_str() != Some(command) {
        return false;
    }
    match command {
        "conversation.open" | "conversation.close" => {
            frame["conversationId"] == payload["conversationId"]
        }
        "conversation.send" | "conversation.cancel_run" => {
            frame["conversationId"] == payload["conversationId"]
                && frame["runId"] == payload["runId"]
        }
        "conversation.history" => frame["conversationId"] == payload["conversationId"],
        "host.shutdown" => true,
        _ => false,
    }
}

pub(crate) fn validate_host_frame(frame: &Value, ready_seen: bool) -> Result<(), &'static str> {
    let base = ["protocol", "instance", "sequence", "type"];
    let Some(kind) = frame["type"].as_str() else {
        return Err("missing_event_type");
    };
    let has_base = base.iter().all(|key| frame.get(*key).is_some());
    if !has_base {
        return Err("missing_frame_base_field");
    }
    match kind {
        "session.pin_request" => {
            let valid_session_identity = frame["conversationId"]
                .as_str()
                .zip(frame["fileName"].as_str())
                .is_some_and(|(conversation_id, file_name)| {
                    valid_session_file_for_conversation(file_name, conversation_id)
                });
            if !ready_seen
                || !fields_match(
                    frame,
                    &[
                        "protocol",
                        "instance",
                        "sequence",
                        "type",
                        "pinId",
                        "conversationId",
                        "fileName",
                    ],
                    &[
                        "protocol",
                        "instance",
                        "sequence",
                        "type",
                        "pinId",
                        "conversationId",
                        "fileName",
                    ],
                )
                || !frame["pinId"].as_str().is_some_and(valid_token)
                || !valid_session_identity
            {
                return Err("invalid_session_pin_request");
            }
        }
        "session.unpin_request" => {
            let valid_session_identity = frame["conversationId"]
                .as_str()
                .zip(frame["fileName"].as_str())
                .is_some_and(|(conversation_id, file_name)| {
                    valid_session_file_for_conversation(file_name, conversation_id)
                });
            if !ready_seen
                || !fields_match(
                    frame,
                    &[
                        "protocol",
                        "instance",
                        "sequence",
                        "type",
                        "conversationId",
                        "fileName",
                    ],
                    &[
                        "protocol",
                        "instance",
                        "sequence",
                        "type",
                        "conversationId",
                        "fileName",
                    ],
                )
                || !valid_session_identity
            {
                return Err("invalid_session_unpin_request");
            }
        }
        "capability.request" => {
            let fields = [
                "protocol",
                "instance",
                "sequence",
                "type",
                "requestId",
                "capabilityId",
                "payload",
            ];
            let valid_capability = frame["capabilityId"].as_str().is_some_and(|value| {
                (3..=64).contains(&value.len())
                    && value.bytes().all(|byte| {
                        byte.is_ascii_lowercase() || byte.is_ascii_digit() || byte == b'.'
                    })
            });
            let max_payload = protocol::MAX_CAPABILITY_PAYLOAD_BYTES.div_ceil(3) * 4;
            let valid_payload = frame["payload"]
                .as_str()
                .is_some_and(|value| !value.is_empty() && value.len() <= max_payload);
            if !ready_seen
                || !fields_match(frame, &fields, &fields)
                || !valid_request_id(frame)
                || !valid_capability
                || !valid_payload
            {
                return Err("invalid_capability_request");
            }
        }
        "ready" => {
            if !fields_match(
                frame,
                &[
                    "protocol",
                    "instance",
                    "sequence",
                    "type",
                    "requestId",
                    "schemaVersion",
                    "sdk",
                    "appBuild",
                    "tools",
                    "modelNetwork",
                    "gatewayProtocol",
                ],
                &[
                    "protocol",
                    "instance",
                    "sequence",
                    "type",
                    "requestId",
                    "schemaVersion",
                    "sdk",
                    "appBuild",
                    "tools",
                    "modelNetwork",
                    "gatewayProtocol",
                ],
            ) || !valid_request_id(frame)
                || validate_ready(frame).is_err()
            {
                return Err("invalid_ready_frame");
            }
        }
        "gateway.request.open"
        | "gateway.request.chunk"
        | "gateway.request.commit"
        | "gateway.response.pull"
        | "gateway.request.cancel" => {
            if !ready_seen || gateway::parse_host_gateway_frame(frame).is_err() {
                return Err("invalid_gateway_frame");
            }
        }
        "ack" => {
            if !valid_request_id(frame) || frame["command"].as_str().is_none() {
                return Err("invalid_ack_frame");
            }
            let command = frame["command"].as_str().unwrap_or_default();
            let common = [
                "protocol",
                "instance",
                "sequence",
                "type",
                "requestId",
                "command",
            ];
            let (allowed, required): (&[&str], &[&str]) = match command {
                // A3-10：`tools` 是 Host 回读的「本次会话实际注册的工具集合」。
                // 允许但不在必需集合里——没有它时 `open_conversation` 自己会拒绝
                // （见 `accepts_tool_names`），这里不重复建立第二条判据。
                "conversation.open" => (
                    &[
                        "protocol",
                        "instance",
                        "sequence",
                        "type",
                        "requestId",
                        "command",
                        "conversationId",
                        "sessionId",
                        "tools",
                    ],
                    &[
                        "protocol",
                        "instance",
                        "sequence",
                        "type",
                        "requestId",
                        "command",
                        "conversationId",
                        "sessionId",
                    ],
                ),
                "conversation.send" | "conversation.cancel_run" => (
                    &[
                        "protocol",
                        "instance",
                        "sequence",
                        "type",
                        "requestId",
                        "command",
                        "conversationId",
                        "runId",
                    ],
                    &[
                        "protocol",
                        "instance",
                        "sequence",
                        "type",
                        "requestId",
                        "command",
                        "conversationId",
                        "runId",
                    ],
                ),
                "conversation.close" => (
                    &[
                        "protocol",
                        "instance",
                        "sequence",
                        "type",
                        "requestId",
                        "command",
                        "conversationId",
                    ],
                    &[
                        "protocol",
                        "instance",
                        "sequence",
                        "type",
                        "requestId",
                        "command",
                        "conversationId",
                    ],
                ),
                "conversation.history" => (
                    &[
                        "protocol",
                        "instance",
                        "sequence",
                        "type",
                        "requestId",
                        "command",
                        "conversationId",
                        "messages",
                    ],
                    &[
                        "protocol",
                        "instance",
                        "sequence",
                        "type",
                        "requestId",
                        "command",
                        "conversationId",
                        "messages",
                    ],
                ),
                "host.shutdown" => (&common, &common),
                _ => return Err("unknown_ack_command"),
            };
            if !fields_match(frame, allowed, required)
                || (command == "conversation.history"
                    && !valid_history_messages(frame.get("messages")))
                || frame
                    .get("conversationId")
                    .is_some_and(|value| value.as_str().is_none_or(|id| !valid_token(id)))
                || frame
                    .get("runId")
                    .is_some_and(|value| value.as_str().is_none_or(|id| !valid_token(id)))
                || frame
                    .get("sessionId")
                    .is_some_and(|value| value.as_str().is_none_or(|id| !valid_token(id)))
            {
                return Err("invalid_ack_frame");
            }
        }
        "error" => {
            let code = frame["code"]
                .as_str()
                .and_then(HostErrorCode::parse)
                .ok_or("invalid_error_code")?;
            if frame.get("requestId").is_some() {
                if !code.is_command_rejection()
                    || !valid_request_id(frame)
                    || !fields_match(
                        frame,
                        &[
                            "protocol",
                            "instance",
                            "sequence",
                            "type",
                            "requestId",
                            "code",
                        ],
                        &[
                            "protocol",
                            "instance",
                            "sequence",
                            "type",
                            "requestId",
                            "code",
                        ],
                    )
                {
                    return Err("invalid_rejection_frame");
                }
            } else if code == HostErrorCode::HostStartFailed && !ready_seen {
                if !fields_match(
                    frame,
                    &["protocol", "instance", "sequence", "type", "code"],
                    &["protocol", "instance", "sequence", "type", "code"],
                ) {
                    return Err("invalid_start_error_frame");
                }
            } else if code == HostErrorCode::RunFailed
                && fields_match(
                    frame,
                    &[
                        "protocol",
                        "instance",
                        "sequence",
                        "type",
                        "code",
                        "conversationId",
                        "runId",
                        "gatewayError",
                    ],
                    &[
                        "protocol",
                        "instance",
                        "sequence",
                        "type",
                        "code",
                        "conversationId",
                        "runId",
                    ],
                )
                && frame["conversationId"].as_str().is_some_and(valid_token)
                && frame["runId"].as_str().is_some_and(valid_token)
                && frame
                    .get("gatewayError")
                    .is_none_or(valid_gateway_error_details)
            {
            } else {
                return Err("invalid_error_event");
            }
        }
        "delta" => {
            if !fields_match(
                frame,
                &[
                    "protocol",
                    "instance",
                    "sequence",
                    "type",
                    "conversationId",
                    "runId",
                    "text",
                ],
                &[
                    "protocol",
                    "instance",
                    "sequence",
                    "type",
                    "conversationId",
                    "runId",
                    "text",
                ],
            ) || !frame["conversationId"].as_str().is_some_and(valid_token)
                || !frame["runId"].as_str().is_some_and(valid_token)
                || frame["text"]
                    .as_str()
                    .is_none_or(|text| text.len() > MAX_FRAME_BYTES)
            {
                return Err("invalid_delta");
            }
        }
        "settled" => {
            // `stopReason`/`rawStopReason`/`usage` are additive optional fields
            // (schema v6): a normal end is "stop", a max-token truncation is
            // "length" (the UI may offer to continue), a failure is "error".
            if !fields_match(
                frame,
                &[
                    "protocol",
                    "instance",
                    "sequence",
                    "type",
                    "conversationId",
                    "runId",
                    "aborted",
                    "stopReason",
                    "rawStopReason",
                    "usage",
                ],
                &[
                    "protocol",
                    "instance",
                    "sequence",
                    "type",
                    "conversationId",
                    "runId",
                    "aborted",
                ],
            ) || !frame["conversationId"].as_str().is_some_and(valid_token)
                || !frame["runId"].as_str().is_some_and(valid_token)
                || !frame["aborted"].is_boolean()
                || !frame.get("stopReason").is_none_or(|value| {
                    value.as_str().is_some_and(|reason| {
                        matches!(
                            reason,
                            "stop"
                                | "length"
                                | "toolUse"
                                | "error"
                                | "aborted"
                                | "deferred"
                                | "pending"
                        )
                    })
                })
                || !frame
                    .get("rawStopReason")
                    .is_none_or(|value| value.as_str().is_some_and(|reason| reason.len() <= 64))
                || !frame.get("usage").is_none_or(valid_settled_usage)
            {
                return Err("invalid_settled_event");
            }
        }
        _ => return Err("unknown_event_type"),
    }
    Ok(())
}

pub(crate) fn validate_ready(frame: &Value) -> AppResult<()> {
    if frame["type"] != "ready"
        || frame["protocol"].as_u64() != Some(protocol::PROTOCOL_VERSION)
        || frame["schemaVersion"].as_u64() != Some(protocol::SCHEMA_VERSION)
        || frame["sdk"].as_str() != Some(protocol::SDK_VERSION)
        || frame["appBuild"].as_str() != Some(env!("CARGO_PKG_VERSION"))
        || frame["modelNetwork"] != false
        || frame["gatewayProtocol"].as_u64() != Some(1)
    {
        return Err(AppError::unsupported("Agent Host协议或版本不兼容"));
    }
    let Some(tools) = frame["tools"].as_array() else {
        return Err(AppError::unsupported("Agent Host协议或版本不兼容"));
    };
    if !capabilities::declared_tools_match(tools) {
        return Err(AppError::unsupported("Agent Host协议或版本不兼容"));
    }
    Ok(())
}

#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
pub(crate) fn spawn_stderr_drain(
    mut stderr: impl Read + Send + 'static,
    child: Arc<Mutex<Child>>,
    failed: Arc<AtomicBool>,
    startup_diagnostic: Arc<Mutex<Option<String>>>,
) {
    thread::Builder::new()
        .name("agent-host-stderr".to_string())
        .spawn(move || {
            let mut total = 0usize;
            let mut buffer = [0u8; 4096];
            let mut line = Vec::new();
            loop {
                match stderr.read(&mut buffer) {
                    Ok(0) | Err(_) => break,
                    Ok(read) => {
                        total = total.saturating_add(read);
                        if total > STDERR_BUDGET {
                            tracing::warn!(operation = "agent_host", error_code = "stderr_limit");
                            failed.store(true, Ordering::Release);
                            if let Ok(mut process) = child.lock() {
                                let _ = process.kill();
                            }
                            break;
                        }
                        for byte in &buffer[..read] {
                            if *byte == b'\n' {
                                tracing::info!(
                                    operation = "agent_host",
                                    phase = "stderr",
                                    line = %String::from_utf8_lossy(&line),
                                    "agent host stderr"
                                );
                                record_start_diagnostic(&line, &startup_diagnostic);
                                line.clear();
                            } else if line.len() < 128 {
                                line.push(*byte);
                            }
                        }
                    }
                }
            }
            record_start_diagnostic(&line, &startup_diagnostic);
        })
        .ok();
}

#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
pub(crate) fn record_start_diagnostic(line: &[u8], destination: &Mutex<Option<String>>) {
    const PREFIX: &str = "agent_host_start_failed error_code=";
    let Ok(line) = std::str::from_utf8(line) else {
        return;
    };
    let Some(code) = line.strip_prefix(PREFIX) else {
        return;
    };
    if code.is_empty()
        || code.len() > 48
        || !code
            .bytes()
            .all(|byte| byte.is_ascii_uppercase() || byte.is_ascii_digit() || byte == b'_')
    {
        return;
    }
    if let Ok(mut current) = destination.lock() {
        *current = Some(code.to_string());
    }
}

/// 启动期 Host 在握手 ready 之前就干净退出（EOF）应视为失败，
/// 以便立即走错误收尾分支、解开 `host.request` 的等待，而不是空等 READY_TIMEOUT。
#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
pub(crate) fn eof_before_ready_is_failure(ready_seen: bool) -> bool {
    !ready_seen
}
