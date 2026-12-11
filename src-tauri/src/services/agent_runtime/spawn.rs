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

#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
/// A3-10：从会话档位表读一个档位。锁中毒或没有表项都返回 `None`——
/// 调用方（安全门）把 `None` 当拒绝，所以这里任何异常都只能收紧不能放宽。
pub(crate) fn permission_of(
    map: &Arc<Mutex<HashMap<String, AgentPermission>>>,
    conversation_ref: &str,
) -> Option<AgentPermission> {
    map.lock()
        .ok()
        .and_then(|map| map.get(conversation_ref).copied())
}

// 本函数唯一调用方 `ManagedHost::launch` 是 Windows x64 专属（见 host.rs），
// 非 Windows 上 `AgentHostPaths::resolve` 直接返回 UNSUPPORTED。它引用的
// `permission_of` / `eof_before_ready_is_failure` / `handle_session_pin_request` /
// `handle_session_unpin_request` 也都建立在 Windows 专属的进程与会话文件固定机制上，
// 因此整个读者循环只在 Windows x64 编译；否则非 Windows 会报 E0425。
#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
#[allow(clippy::too_many_arguments)]
pub(crate) fn spawn_stdout_reader(
    mut stdout: impl Read + Send + 'static,
    instance_id: String,
    child: Arc<Mutex<Child>>,
    failed: Arc<AtomicBool>,
    pending: Arc<Mutex<HashMap<String, SyncSender<PendingResponse>>>>,
    active_run: Arc<Mutex<Option<ActiveRun>>>,
    stdin: Arc<Mutex<ChildStdin>>,
    gateway: Option<Arc<GatewayBroker>>,
    sessions_dir: PathBuf,
    session_file_pins: Arc<Mutex<HashMap<(String, String), File>>>,
    permissions: Arc<Mutex<HashMap<String, AgentPermission>>>,
    sink: EventSink,
    ready_sender: SyncSender<Result<Value, String>>,
) {
    let reply_stdin = Arc::clone(&stdin);
    let gateway_instance = instance_id.clone();
    let gateway_reply: GatewayReplySink = Arc::new(move |frame| {
        if frame["instance"].as_str() != Some(gateway_instance.as_str()) {
            return;
        }
        let Ok(bytes) = encode_frame(&frame) else {
            return;
        };
        if let Ok(mut writer) = reply_stdin.lock() {
            let _ = writer.write_all(&bytes).and_then(|()| writer.flush());
        }
    });
    thread::Builder::new()
        .name("agent-host-protocol".to_string())
        .spawn(move || {
            let mut decoder = FrameDecoder::default();
            let mut last_sequence = 0u64;
            let mut ready_seen = false;
            let mut ready_sender = Some(ready_sender);
            let mut buffer = [0u8; 8192];
            let result = 'reader: loop {
                match stdout.read(&mut buffer) {
                    Ok(0) => {
                        if eof_before_ready_is_failure(ready_seen) {
                            break 'reader Err("host_exited_before_ready".to_string());
                        }
                        break 'reader decoder.finish().map_err(str::to_string);
                    }
                    Err(_) => break 'reader Err("stdout_read_failed".to_string()),
                    Ok(read) => {
                        let frames = match decoder.push(&buffer[..read]) {
                            Ok(frames) => frames,
                            Err(code) => break 'reader Err(code.to_string()),
                        };
                        for frame in frames {
                            if frame["protocol"].as_u64() != Some(protocol::PROTOCOL_VERSION)
                                || frame["instance"].as_str() != Some(instance_id.as_str())
                            {
                                break 'reader Err("identity_or_version_mismatch".to_string());
                            }
                            let Some(sequence) = frame["sequence"].as_u64() else {
                                break 'reader Err("invalid_sequence".to_string());
                            };
                            if sequence <= last_sequence {
                                break 'reader Err("non_monotonic_sequence".to_string());
                            }
                            last_sequence = sequence;
                            let Some(kind) = frame["type"].as_str() else {
                                break 'reader Err("missing_event_type".to_string());
                            };
                            if let Err(code) = validate_host_frame(&frame, ready_seen) {
                                break 'reader Err(code.to_string());
                            }
                            if kind == "session.pin_request" {
                                if let Err(code) = handle_session_pin_request(
                                    &frame,
                                    &instance_id,
                                    &sessions_dir,
                                    &stdin,
                                    &session_file_pins,
                                ) {
                                    break 'reader Err(code.to_string());
                                }
                                continue;
                            }
                            if kind == "session.unpin_request" {
                                if let Err(code) =
                                    handle_session_unpin_request(&frame, &session_file_pins)
                                {
                                    break 'reader Err(code.to_string());
                                }
                                continue;
                            }
                            if kind == "capability.request" {
                                let Some(gateway) = gateway.as_ref() else {
                                    break 'reader Err("capability_unavailable".to_string());
                                };
                                let conversation_id = {
                                    let Ok(active) = active_run.lock() else {
                                        break 'reader Err(
                                            "capability_state_unavailable".to_string()
                                        );
                                    };
                                    let Some(run) = active.as_ref() else {
                                        break 'reader Err("capability_without_run".to_string());
                                    };
                                    run.conversation_id.clone()
                                };
                                let request_id =
                                    frame["requestId"].as_str().unwrap_or_default().to_string();
                                let capability_id = frame["capabilityId"]
                                    .as_str()
                                    .unwrap_or_default()
                                    .to_string();
                                let payload =
                                    frame["payload"].as_str().unwrap_or_default().to_string();
                                // A3-10 安全门：档位只在 Rust 侧由会话表给出。Host
                                // 帧里没有任何档位字段可用，缺表项即拒绝全部能力。
                                let permission = permission_of(&permissions, &conversation_id);
                                let db = Arc::clone(gateway.database());
                                // 维护门要带进工作线程：`&GatewayBroker` 不能跨线程借用，
                                // 复制一份 Arc 只是同一个门的另一个句柄。
                                let maintenance = gateway.maintenance().cloned();
                                let reply_instance = instance_id.clone();
                                let reply_stdin = Arc::clone(&stdin);
                                let spawned = thread::Builder::new()
                                    .name("agent-capability".to_string())
                                    .spawn(move || {
                                        let result = capabilities::execute(
                                            &db,
                                            maintenance.as_deref(),
                                            permission,
                                            &reply_instance,
                                            &conversation_id,
                                            &request_id,
                                            &capability_id,
                                            &payload,
                                        );
                                        let reply = match result {
                                            Ok(bytes) => json!({
                                                "protocol": protocol::PROTOCOL_VERSION,
                                                "instance": reply_instance,
                                                "type": "capability.result",
                                                "requestId": request_id,
                                                "capabilityId": capability_id,
                                                "ok": true,
                                                "payload": BASE64.encode(bytes),
                                            }),
                                            Err(code) => json!({
                                                "protocol": protocol::PROTOCOL_VERSION,
                                                "instance": reply_instance,
                                                "type": "capability.result",
                                                "requestId": request_id,
                                                "capabilityId": capability_id,
                                                "ok": false,
                                                "code": code.as_str(),
                                            }),
                                        };
                                        if let Ok(bytes) = encode_frame(&reply) {
                                            if let Ok(mut writer) = reply_stdin.lock() {
                                                let _ = writer
                                                    .write_all(&bytes)
                                                    .and_then(|()| writer.flush());
                                            }
                                        }
                                    });
                                if spawned.is_err() {
                                    break 'reader Err("capability_worker_unavailable".to_string());
                                }
                                continue;
                            }
                            if kind == "ready" {
                                if ready_seen || validate_ready(&frame).is_err() {
                                    break 'reader Err("invalid_ready_frame".to_string());
                                }
                                ready_seen = true;
                                if let Some(sender) = ready_sender.take() {
                                    let _ = sender.send(Ok(frame.clone()));
                                }
                            }
                            if kind.starts_with("gateway.") {
                                let Some(gateway) = gateway.as_ref() else {
                                    break 'reader Err("gateway_unavailable".to_string());
                                };
                                if gateway
                                    .handle_host_frame(frame, Arc::clone(&gateway_reply))
                                    .is_err()
                                {
                                    break 'reader Err("invalid_gateway_frame".to_string());
                                }
                                continue;
                            }
                            let request_id = frame["requestId"].as_str();
                            let response = matches!(kind, "ready" | "ack")
                                || (kind == "error" && request_id.is_some());
                            if response {
                                if let Some(request_id) = request_id {
                                    if let Ok(mut requests) = pending.lock() {
                                        if let Some(sender) = requests.remove(request_id) {
                                            let value = if kind == "error" {
                                                let Some(code) = frame["code"]
                                                    .as_str()
                                                    .and_then(HostErrorCode::parse)
                                                else {
                                                    break 'reader Err(
                                                        "invalid_error_code".to_string()
                                                    );
                                                };
                                                PendingResponse::Rejected(code)
                                            } else {
                                                PendingResponse::Frame(frame)
                                            };
                                            let _ = sender.send(value);
                                        }
                                    }
                                }
                                continue;
                            }
                            if kind == "error"
                                && frame["code"].as_str()
                                    == Some(HostErrorCode::HostStartFailed.as_str())
                            {
                                break 'reader Err("host_start_failed".to_string());
                            }
                            if !matches!(kind, "delta" | "settled" | "error") {
                                break 'reader Err("unknown_event_type".to_string());
                            }
                            let (Some(conversation_id), Some(run_id)) =
                                (frame["conversationId"].as_str(), frame["runId"].as_str())
                            else {
                                break 'reader Err("missing_event_identity".to_string());
                            };
                            if !is_active_run(&active_run, conversation_id, run_id) {
                                // Sequence is still consumed; stale output never reaches a new run.
                                continue;
                            }
                            if kind == "delta"
                                && frame["text"]
                                    .as_str()
                                    .is_none_or(|text| text.len() > MAX_FRAME_BYTES)
                            {
                                break 'reader Err("invalid_delta".to_string());
                            }
                            sink(frame.clone());
                            if matches!(kind, "settled" | "error") {
                                if let Some(gateway) = gateway.as_ref() {
                                    gateway.revoke_run(conversation_id, run_id);
                                }
                            }
                            if kind == "settled" {
                                if let Ok(mut active) = active_run.lock() {
                                    if active
                                        .as_ref()
                                        .is_some_and(|active| active.run_id == run_id)
                                    {
                                        *active = None;
                                    }
                                }
                            }
                        }
                    }
                }
            };
            if let Err(code) = result {
                tracing::warn!(operation = "agent_host", error_code = %code);
                failed.store(true, Ordering::Release);
                if let Some(gateway) = gateway.as_ref() {
                    gateway.revoke_all();
                }
                if let Some(sender) = ready_sender.take() {
                    let _ = sender.send(Err(code.clone()));
                }
                if let Ok(mut process) = child.lock() {
                    let _ = process.kill();
                }
                if let Ok(mut requests) = pending.lock() {
                    for (_, sender) in requests.drain() {
                        let _ = sender.send(PendingResponse::Interrupted);
                    }
                }
                // A3-04：Host 流已断，界面必须立刻可见，而不是等下一次 IPC 失败才发现。
                // 这不是协议帧（见 HOST_STATUS_TYPE 的说明），只在 Rust 与界面之间传播。
                let interrupted_conversation = active_run
                    .lock()
                    .ok()
                    .and_then(|mut active| active.take().map(|run| run.conversation_id));
                sink(serde_json::json!({
                    "type": HOST_STATUS_TYPE,
                    "instance": instance_id,
                    "state": "interrupted",
                    "reason": code,
                    "conversationId": interrupted_conversation,
                }));
            }
        })
        .ok();
}
