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

pub(crate) struct ActiveRun {
    pub(super) conversation_id: String,
    pub(super) run_id: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum RequestDelivery {
    NotSent,
    Rejected,
    Unknown,
}

pub(crate) struct RequestFailure {
    pub(super) delivery: RequestDelivery,
    pub(super) error: AppError,
}

impl RequestFailure {
    pub(crate) fn not_sent(error: AppError) -> Self {
        Self {
            delivery: RequestDelivery::NotSent,
            error,
        }
    }

    pub(crate) fn rejected(error: AppError) -> Self {
        Self {
            delivery: RequestDelivery::Rejected,
            error,
        }
    }

    pub(crate) fn unknown(error: AppError) -> Self {
        Self {
            delivery: RequestDelivery::Unknown,
            error,
        }
    }
}

pub(crate) fn dispatch_run(
    host: &ManagedHost,
    conversation_ref: &str,
    text: &str,
    thinking_level: Option<&str>,
    timeout: Duration,
) -> AppResult<AgentRunDispatch> {
    // 发送前先把「开关/绑定/密钥」三类可操作问题退回界面：否则用户会先看到
    // 一条已经开始、又必然失败的回答，而不知道真正原因。
    if let Some(gateway) = host.gateway.as_ref() {
        gateway.preflight()?;
    }
    let run_id = format!("run_{}", uuid::Uuid::new_v4().simple());
    host.start_run(conversation_ref, &run_id)?;
    let gateway_lease = match host.gateway.as_ref() {
        Some(gateway) => {
            match gateway.issue_run_lease_with_thinking(conversation_ref, &run_id, thinking_level) {
                Ok(lease) => Some(lease),
                Err(error) => {
                    host.clear_run(&run_id);
                    return Err(error);
                }
            }
        }
        None => None,
    };
    let mut payload = json!({
        "conversationId": conversation_ref,
        "runId": run_id,
        "text": text,
    });
    if let (Some(lease), Some(object)) = (gateway_lease, payload.as_object_mut()) {
        object.insert("gatewayLease".to_string(), lease);
    }
    match host.request_with_delivery("conversation.send", payload, "ack", timeout) {
        Ok(_) => Ok(AgentRunDispatch {
            run_id,
            state: AgentRunDispatchState::Accepted,
        }),
        Err(failure) if failure.delivery == RequestDelivery::Unknown => {
            // Keep the run identity so the GUI can attempt an exact cancellation. Never replay.
            Ok(AgentRunDispatch {
                run_id,
                state: AgentRunDispatchState::OutcomeUnknown,
            })
        }
        Err(failure) => {
            if let Some(gateway) = host.gateway.as_ref() {
                gateway.revoke_run(conversation_ref, &run_id);
            }
            host.clear_run(&run_id);
            Err(failure.error)
        }
    }
}

pub(crate) struct ManagedHost {
    pub(super) instance_id: String,
    pub(super) child: Arc<Mutex<Child>>,
    pub(super) stdin: Arc<Mutex<ChildStdin>>,
    pub(super) pending: Arc<Mutex<HashMap<String, SyncSender<PendingResponse>>>>,
    pub(super) active_run: Arc<Mutex<Option<ActiveRun>>>,
    pub(super) gateway: Option<Arc<GatewayBroker>>,
    /// A3-10：会话 → 权限档位。只活在内存里，关闭会话即删除表项。
    /// 安全门缺项时拒绝一切能力调用（见 `capabilities::execute`）。
    pub(super) permissions: Arc<Mutex<HashMap<String, AgentPermission>>>,
    pub(super) failed: Arc<AtomicBool>,
    pub(super) shutting_down: AtomicBool,
    pub(super) request_lock: Mutex<()>,
    #[cfg(windows)]
    pub(super) job: Mutex<Option<windows::OwnedJob>>,
    #[cfg(windows)]
    pub(super) directory_guards: Mutex<Option<Vec<File>>>,
    #[cfg(windows)]
    pub(super) session_file_pins: Arc<Mutex<HashMap<(String, String), File>>>,
}

pub(crate) enum PendingResponse {
    Frame(Value),
    Rejected(HostErrorCode),
    Interrupted,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum HostErrorCode {
    InvalidConversationId,
    InvalidOpenMode,
    RunBusy,
    ConversationExists,
    SessionLimit,
    SessionOpenFailed,
    InvalidPrompt,
    InvalidRunId,
    ConversationNotOpen,
    RunMismatch,
    VersionMismatch,
    InvalidCommand,
    InvalidModelLease,
    HostStartFailed,
    RunFailed,
    SessionFileInvalid,
    /// A3-02 修订：会话在 Host 上已不存在（会话文件被清理/总仓重建）。
    SessionNotFound,
}

impl HostErrorCode {
    pub(crate) fn parse(value: &str) -> Option<Self> {
        Some(match value {
            "INVALID_CONVERSATION_ID" => Self::InvalidConversationId,
            "INVALID_OPEN_MODE" => Self::InvalidOpenMode,
            "RUN_BUSY" => Self::RunBusy,
            "CONVERSATION_EXISTS" => Self::ConversationExists,
            "SESSION_LIMIT" => Self::SessionLimit,
            "SESSION_OPEN_FAILED" => Self::SessionOpenFailed,
            "INVALID_PROMPT" => Self::InvalidPrompt,
            "INVALID_RUN_ID" => Self::InvalidRunId,
            "CONVERSATION_NOT_OPEN" => Self::ConversationNotOpen,
            "RUN_MISMATCH" => Self::RunMismatch,
            "VERSION_MISMATCH" => Self::VersionMismatch,
            "INVALID_COMMAND" => Self::InvalidCommand,
            "INVALID_MODEL_LEASE" => Self::InvalidModelLease,
            "HOST_START_FAILED" => Self::HostStartFailed,
            "RUN_FAILED" => Self::RunFailed,
            "SESSION_FILE_INVALID" => Self::SessionFileInvalid,
            "SESSION_NOT_FOUND" => Self::SessionNotFound,
            _ => return None,
        })
    }

    pub(crate) fn as_str(self) -> &'static str {
        match self {
            Self::InvalidConversationId => "INVALID_CONVERSATION_ID",
            Self::InvalidOpenMode => "INVALID_OPEN_MODE",
            Self::RunBusy => "RUN_BUSY",
            Self::ConversationExists => "CONVERSATION_EXISTS",
            Self::SessionLimit => "SESSION_LIMIT",
            Self::SessionOpenFailed => "SESSION_OPEN_FAILED",
            Self::InvalidPrompt => "INVALID_PROMPT",
            Self::InvalidRunId => "INVALID_RUN_ID",
            Self::ConversationNotOpen => "CONVERSATION_NOT_OPEN",
            Self::RunMismatch => "RUN_MISMATCH",
            Self::VersionMismatch => "VERSION_MISMATCH",
            Self::InvalidCommand => "INVALID_COMMAND",
            Self::InvalidModelLease => "INVALID_MODEL_LEASE",
            Self::HostStartFailed => "HOST_START_FAILED",
            Self::RunFailed => "RUN_FAILED",
            Self::SessionFileInvalid => "SESSION_FILE_INVALID",
            Self::SessionNotFound => "SESSION_NOT_FOUND",
        }
    }

    pub(crate) fn is_command_rejection(self) -> bool {
        !matches!(self, Self::HostStartFailed | Self::RunFailed)
    }

    pub(crate) fn app_error(self) -> AppError {
        match self {
            Self::InvalidConversationId
            | Self::InvalidOpenMode
            | Self::InvalidPrompt
            | Self::InvalidRunId => AppError::invalid_arg("Agent Host拒绝了无效命令参数"),
            Self::ConversationExists => AppError::conflict("Agent Host会话已存在"),
            Self::SessionLimit => AppError::conflict("Agent Host已达到同时打开会话上限"),
            Self::RunBusy => AppError::conflict("Agent Host当前已有运行中的回答"),
            Self::ConversationNotOpen => {
                AppError::agent_conversation_not_open("Agent Host会话当前未打开，请重新打开后重试")
            }
            Self::RunMismatch => AppError::conflict("Agent Host运行引用已变化，请检查当前状态"),
            Self::SessionOpenFailed => AppError::internal("Agent Host无法打开会话；请检查脱敏日志"),
            Self::VersionMismatch => AppError::unsupported("Agent Host版本或协议不兼容"),
            Self::InvalidCommand => AppError::unsupported("Agent Host拒绝了不支持的命令"),
            Self::InvalidModelLease => AppError::conflict("Agent Host拒绝了无效模型租约"),
            Self::HostStartFailed => AppError::internal("Agent Host启动失败；请检查脱敏日志"),
            Self::RunFailed => AppError::internal("Agent Host回答失败；请检查脱敏日志"),
            Self::SessionFileInvalid => AppError::conflict("Agent Host会话文件无法安全打开"),
            Self::SessionNotFound => {
                AppError::agent_session_not_found("Agent Host上已不存在这个会话，请新建会话后继续")
            }
        }
    }
}

impl ManagedHost {
    pub(crate) fn status(&self, recovered_stranded_host: bool) -> AgentHostStatus {
        AgentHostStatus {
            host_instance_id: self.instance_id.clone(),
            protocol_version: protocol::PROTOCOL_VERSION as u32,
            sdk_version: protocol::SDK_VERSION.to_string(),
            recovered_stranded_host,
            // 「是否真的会访问外网」必须由生产传输选择结果决定，不能等同于
            // `GatewayTransport::enabled()`：后者表达的是「这条传输能否承载一次
            // 尝试」（本地测试替身同样返回 true，但全程不开 socket）。
            // 只有真正注入 `HttpGatewayTransport` 时才算开启模型外发。
            model_network_enabled: self
                .gateway
                .as_ref()
                .map(|gateway| gateway.uses_real_network_transport())
                .unwrap_or(false),
        }
    }

    pub(crate) fn is_healthy(&self) -> bool {
        if self.failed.load(Ordering::Acquire) || self.shutting_down.load(Ordering::Acquire) {
            return false;
        }
        match self.child.lock() {
            Ok(mut child) => matches!(child.try_wait(), Ok(None)),
            Err(_) => false,
        }
    }

    pub(crate) fn request(
        &self,
        command: &str,
        payload: Value,
        expected_type: &str,
        timeout: Duration,
    ) -> AppResult<Value> {
        self.request_with_delivery(command, payload, expected_type, timeout)
            .map_err(|failure| failure.error)
    }

    pub(crate) fn request_with_delivery(
        &self,
        command: &str,
        payload: Value,
        expected_type: &str,
        timeout: Duration,
    ) -> Result<Value, RequestFailure> {
        if !self.is_healthy() {
            return Err(RequestFailure::not_sent(AppError::conflict(
                "Agent Host当前不可用",
            )));
        }
        self.request_with_delivery_inner(command, payload, expected_type, timeout, false)
    }

    pub(crate) fn request_with_delivery_inner(
        &self,
        command: &str,
        payload: Value,
        expected_type: &str,
        timeout: Duration,
        allow_shutdown: bool,
    ) -> Result<Value, RequestFailure> {
        let _request_guard = if allow_shutdown {
            None
        } else {
            Some(self.request_lock.lock().map_err(|_| {
                RequestFailure::not_sent(AppError::internal("Agent Host请求锁不可用"))
            })?)
        };
        if !allow_shutdown && self.shutting_down.load(Ordering::Acquire) {
            return Err(RequestFailure::not_sent(AppError::conflict(
                "Agent Host正在退出",
            )));
        }
        let (sender, receiver) = mpsc::sync_channel(1);
        let request_id = format!("request_{}", uuid::Uuid::new_v4().simple());
        self.pending
            .lock()
            .map_err(|_| RequestFailure::not_sent(AppError::internal("Agent Host请求表不可用")))?
            .insert(request_id.clone(), sender);
        let mut frame = json!({
            "protocol": protocol::PROTOCOL_VERSION,
            "instance": self.instance_id,
            "requestId": request_id,
            "type": command,
        });
        if let (Some(target), Some(additions)) = (frame.as_object_mut(), payload.as_object()) {
            for (key, value) in additions {
                target.insert(key.clone(), value.clone());
            }
        }
        let result = self.write_frame(&frame, allow_shutdown).and_then(|()| {
            let response = receiver
                .recv_timeout(timeout)
                .map_err(|error| match error {
                    mpsc::RecvTimeoutError::Timeout => RequestFailure::unknown(AppError::timeout(
                        "Agent Host响应超时；命令结果未知，请勿自动重试",
                    )),
                    mpsc::RecvTimeoutError::Disconnected => RequestFailure::unknown(
                        AppError::conflict("Agent Host已退出；请由用户检查后恢复"),
                    ),
                })?;
            match response {
                PendingResponse::Frame(response) => {
                    if response["type"].as_str() != Some(expected_type) {
                        Err(RequestFailure::unknown(AppError::internal(
                            "Agent Host响应类型不匹配",
                        )))
                    } else if expected_type == "ack"
                        && !ack_matches_request(&response, command, &payload)
                    {
                        Err(RequestFailure::unknown(AppError::conflict(
                            "Agent Host响应身份不匹配；命令结果未知，请检查当前状态",
                        )))
                    } else {
                        Ok(response)
                    }
                }
                PendingResponse::Rejected(code) => {
                    tracing::warn!(
                        operation = "agent_host",
                        error_code = "command_rejected",
                        host_error_code = code.as_str()
                    );
                    Err(RequestFailure::rejected(code.app_error()))
                }
                PendingResponse::Interrupted => Err(RequestFailure::unknown(AppError::conflict(
                    "Agent Host请求因进程关闭而中断",
                ))),
            }
        });
        if let Ok(mut pending) = self.pending.lock() {
            pending.remove(&request_id);
        }
        result
    }

    pub(crate) fn write_frame(
        &self,
        frame: &Value,
        allow_shutdown: bool,
    ) -> Result<(), RequestFailure> {
        let bytes = encode_frame(frame).map_err(|_| {
            RequestFailure::not_sent(AppError::invalid_arg("Agent Host请求超过协议限制"))
        })?;
        let mut stdin = self.stdin.lock().map_err(|_| {
            RequestFailure::not_sent(AppError::conflict("Agent Host输入管道不可用"))
        })?;
        if !allow_shutdown && self.shutting_down.load(Ordering::Acquire) {
            return Err(RequestFailure::not_sent(AppError::conflict(
                "Agent Host正在退出",
            )));
        }
        stdin
            .write_all(&bytes)
            .and_then(|()| stdin.flush())
            .map_err(|_| RequestFailure::unknown(AppError::conflict("Agent Host输入管道已关闭")))
    }

    pub(crate) fn start_run(&self, conversation_id: &str, run_id: &str) -> AppResult<()> {
        let mut active = self
            .active_run
            .lock()
            .map_err(|_| AppError::internal("Agent Host运行状态不可用"))?;
        if active.is_some() {
            return Err(AppError::conflict("Agent Host已有活动回答"));
        }
        *active = Some(ActiveRun {
            conversation_id: conversation_id.to_string(),
            run_id: run_id.to_string(),
        });
        Ok(())
    }

    pub(crate) fn ensure_active_run(&self, conversation_id: &str, run_id: &str) -> AppResult<()> {
        let active = self
            .active_run
            .lock()
            .map_err(|_| AppError::internal("Agent Host运行状态不可用"))?;
        if active.as_ref().is_some_and(|active| {
            active.conversation_id == conversation_id && active.run_id == run_id
        }) {
            Ok(())
        } else {
            Err(AppError::conflict("运行已结束或引用不匹配"))
        }
    }

    pub(crate) fn clear_run(&self, run_id: &str) {
        if let Ok(mut active) = self.active_run.lock() {
            if active
                .as_ref()
                .is_some_and(|active| active.run_id == run_id)
            {
                *active = None;
            }
        }
    }

    pub(crate) fn clear_conversation_run(&self, conversation_id: &str) {
        if let Ok(mut active) = self.active_run.lock() {
            if active
                .as_ref()
                .is_some_and(|active| active.conversation_id == conversation_id)
            {
                *active = None;
            }
        }
    }

    /// 打开会话并按档位裁剪模型能看见的工具。
    ///
    /// A3-10：档位是会话属性，只活在 `permissions` 这张内存表里。Pi 会话的工具表
    /// 只在创建时裁剪，所以同一会话不允许中途换档——调用方必须先关闭再重开；
    /// 这里在发出 IPC 前就拒绝，避免出现「界面显示窄档、Host 里跑着宽档工具表」。
    pub(crate) fn open_conversation(
        &self,
        conversation_ref: &str,
        mode: &str,
        permission: AgentPermission,
    ) -> AppResult<AgentConversationStatus> {
        {
            let Ok(map) = self.permissions.lock() else {
                return Err(AppError::internal("会话档位状态不可用"));
            };
            if map
                .get(conversation_ref)
                .is_some_and(|current| *current != permission)
            {
                return Err(AppError::conflict("会话已打开，请先关闭再切换权限档位"));
            }
        }
        let response = self.request(
            "conversation.open",
            json!({
                "conversationId": conversation_ref,
                "mode": mode,
                "permission": permission.as_str(),
                // 档位语义只在这里落地一次：Host 不做档位判断，只注册这个集合。
                "tools": permission.tool_names(),
            }),
            "ack",
            REQUEST_TIMEOUT,
        )?;
        let session_id = response["sessionId"]
            .as_str()
            .filter(|value| valid_token(value))
            .ok_or_else(|| AppError::internal("Agent Host握手响应格式无效"))?;
        // 裁剪是否真的生效，以 Host 回读的注册集合为准：只看自己发出去的请求
        // 无法证明会话里装的确实是该档工具表。
        let declared = response["tools"]
            .as_array()
            .ok_or_else(|| AppError::internal("Agent Host握手响应格式无效"))?;
        if !permission.accepts_tool_names(declared) {
            return Err(AppError::unsupported(
                "Agent Host注册的工具集合与权限档位不一致",
            ));
        }
        // 只有 Host 确认会话已按该档位建好之后才记录档位：安全门随后就按它判，
        // 记录早于会话创建会让越档能力在窗口期被放行。
        self.permissions
            .lock()
            .map_err(|_| AppError::internal("会话档位状态不可用"))?
            .insert(conversation_ref.to_string(), permission);
        Ok(AgentConversationStatus {
            host_instance_id: self.instance_id.clone(),
            conversation_ref: conversation_ref.to_string(),
            session_id: session_id.to_string(),
        })
    }

    /// A3-10：会话关闭即删档位表项，安全门随之拒绝一切能力调用，
    /// 不会因为「上一轮的宽档」在下一个会话里被沿用。
    pub(crate) fn forget_permission(&self, conversation_ref: &str) {
        if let Ok(mut map) = self.permissions.lock() {
            map.remove(conversation_ref);
        }
    }

    pub(crate) fn interrupt_pending(&self) {
        if let Ok(mut pending) = self.pending.lock() {
            for (_, sender) in pending.drain() {
                let _ = sender.send(PendingResponse::Interrupted);
            }
        }
    }

    pub(crate) fn kill_and_reap(&self) {
        self.failed.store(true, Ordering::Release);
        self.shutting_down.store(true, Ordering::Release);
        if let Some(gateway) = self.gateway.as_ref() {
            gateway.revoke_all();
        }
        self.interrupt_pending();
        if let Ok(mut child) = self.child.lock() {
            let _ = child.kill();
            let _ = child.wait();
        }
        #[cfg(windows)]
        if let Ok(mut job) = self.job.lock() {
            job.take();
        }
        #[cfg(windows)]
        if let Ok(mut pins) = self.session_file_pins.lock() {
            pins.clear();
        }
        #[cfg(windows)]
        if let Ok(mut guards) = self.directory_guards.lock() {
            guards.take();
        }
    }

    pub(crate) fn shutdown(&self) {
        let deadline = Instant::now() + SHUTDOWN_TIMEOUT;
        self.shutting_down.store(true, Ordering::Release);
        if let Some(gateway) = self.gateway.as_ref() {
            gateway.revoke_all();
        }
        self.interrupt_pending();
        if !self.failed.load(Ordering::Acquire) {
            let _ = self.request_with_delivery_inner(
                "host.shutdown",
                json!({}),
                "ack",
                SHUTDOWN_TIMEOUT.min(Duration::from_millis(250)),
                true,
            );
            loop {
                if let Ok(mut child) = self.child.lock() {
                    if child.try_wait().ok().flatten().is_some() {
                        break;
                    }
                }
                if Instant::now() >= deadline {
                    break;
                }
                thread::sleep(Duration::from_millis(20));
            }
        }
        self.kill_and_reap();
    }

    #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
    pub(crate) fn launch(
        paths: AgentHostPaths,
        sink: EventSink,
        recover_stranded: bool,
        gateway_config: Option<GatewayRuntimeConfig>,
    ) -> AppResult<Self> {
        use std::os::windows::process::CommandExt;
        use windows::OwnedJob;

        let agent_dir = resolve_agent_directory(&paths.agent_dir, &paths.package_root)?;
        let agent_dir_guard = pin_agent_directory(&agent_dir, &paths.package_root)?;
        let sessions_dir_guard = pin_sessions_directory(&agent_dir, &paths.package_root)?;
        let started_at = Instant::now();

        // 诊断：界面提示用户「请检查脱敏诊断日志」，这里记录启动上下文，
        // 并把遗留锁的内容一并落盘，便于区分「启动慢」与「被旧锁阻塞」。
        let host_lock = agent_dir.join("host.lock");
        let host_lock_state = match std::fs::read_to_string(host_lock.join("owner.json")) {
            Ok(text) => format!(
                "present:{}",
                text.split_whitespace().collect::<Vec<_>>().join(" ")
            ),
            Err(_) if host_lock.exists() => "present:no-owner".to_string(),
            Err(_) => "absent".to_string(),
        };
        tracing::info!(
            operation = "agent_host",
            phase = "launch_begin",
            node = %paths.node.display(),
            bootstrap = %paths.bootstrap.display(),
            agent_dir = %agent_dir.display(),
            recover_stranded,
            host_lock = %host_lock_state,
            "agent host launch begin"
        );

        let instance_id = uuid::Uuid::new_v4().to_string();
        let gateway = gateway_config.map(|config| {
            Arc::new(
                GatewayBroker::with_real_network(
                    instance_id.clone(),
                    config.db,
                    config.credential_backend,
                    config.transport,
                    config.real_network,
                )
                .with_maintenance(config.maintenance),
            )
        });
        let job = OwnedJob::create()
            .map_err(|_| AppError::internal("Windows无法创建Agent Host进程所有权组"))?;
        let mut command = Command::new(&paths.node);
        command
            .arg(&paths.bootstrap)
            .arg(&agent_dir)
            .arg(&instance_id)
            .arg(env!("CARGO_PKG_VERSION"))
            .arg(if recover_stranded {
                "recover-stranded"
            } else {
                "fresh"
            })
            .current_dir(&agent_dir)
            .env_clear()
            .env("PATH", "")
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .creation_flags(0x0800_0000); // CREATE_NO_WINDOW
        for name in ["SystemRoot", "WINDIR", "TEMP", "TMP", "LANG", "LC_ALL"] {
            if let Some(value) = std::env::var_os(name) {
                command.env(name, value);
            }
        }
        let mut child = command.spawn().map_err(|error| {
            tracing::error!(
                operation = "agent_host",
                phase = "spawn_failed",
                error = %error,
                "agent host spawn failed"
            );
            AppError::internal("无法启动应用自带的Agent Host运行时")
        })?;
        tracing::info!(
            operation = "agent_host",
            phase = "spawned",
            pid = child.id(),
            "agent host process spawned"
        );
        if job.attach(&child).is_err() {
            let _ = child.kill();
            let _ = child.wait();
            return Err(AppError::internal("无法取得Agent Host进程所有权"));
        }
        let stdin = child
            .stdin
            .take()
            .ok_or_else(|| AppError::internal("Agent Host输入管道创建失败"))?;
        let stdin = Arc::new(Mutex::new(stdin));
        let stdout = child
            .stdout
            .take()
            .ok_or_else(|| AppError::internal("Agent Host输出管道创建失败"))?;
        let stderr = child
            .stderr
            .take()
            .ok_or_else(|| AppError::internal("Agent Host诊断管道创建失败"))?;
        let child = Arc::new(Mutex::new(child));
        let failed = Arc::new(AtomicBool::new(false));
        let startup_diagnostic = Arc::new(Mutex::new(None));
        let pending = Arc::new(Mutex::new(HashMap::new()));
        let active_run = Arc::new(Mutex::new(None));
        let session_file_pins = Arc::new(Mutex::new(HashMap::new()));
        let permissions: Arc<Mutex<HashMap<String, AgentPermission>>> =
            Arc::new(Mutex::new(HashMap::new()));
        let (ready_sender, ready_receiver) = mpsc::sync_channel(1);

        spawn_stderr_drain(
            stderr,
            Arc::clone(&child),
            Arc::clone(&failed),
            Arc::clone(&startup_diagnostic),
        );
        spawn_stdout_reader(
            stdout,
            instance_id.clone(),
            Arc::clone(&child),
            Arc::clone(&failed),
            Arc::clone(&pending),
            Arc::clone(&active_run),
            Arc::clone(&stdin),
            gateway.clone(),
            agent_dir.join("sessions"),
            Arc::clone(&session_file_pins),
            Arc::clone(&permissions),
            sink,
            ready_sender,
        );

        let start_written = stdin
            .lock()
            .map(|mut writer| writer.write_all(b"start\n").and_then(|()| writer.flush()))
            .is_ok_and(|result| result.is_ok());
        if !start_written {
            if let Ok(mut process) = child.lock() {
                let _ = process.kill();
                let _ = process.wait();
            }
            return Err(AppError::internal("Agent Host启动屏障未能解除"));
        }
        let host = Self {
            instance_id,
            child,
            stdin,
            pending,
            active_run,
            gateway,
            failed,
            shutting_down: AtomicBool::new(false),
            request_lock: Mutex::new(()),
            job: Mutex::new(Some(job)),
            directory_guards: Mutex::new(Some(vec![agent_dir_guard, sessions_dir_guard])),
            session_file_pins,
            permissions,
        };
        let handshake_deadline = Instant::now() + READY_TIMEOUT;
        let handshake = host.request(
            "host.hello",
            json!({
                "appBuild": env!("CARGO_PKG_VERSION"),
                "schemaVersion": protocol::SCHEMA_VERSION,
                "sdkVersion": protocol::SDK_VERSION,
            }),
            "ready",
            READY_TIMEOUT,
        );
        let response = match ready_receiver
            .recv_timeout(handshake_deadline.saturating_duration_since(Instant::now()))
        {
            Ok(Ok(response)) => Ok(response),
            Ok(Err(_)) => Err(AppError::internal("Agent Host握手失败，请检查脱敏诊断日志")),
            Err(_) => Err(AppError::timeout("Agent Host启动握手超时")),
        };
        let checked = match (handshake, response) {
            (Ok(handshake), Ok(response)) => {
                validate_ready(&handshake)?;
                validate_ready(&response)?;
                if handshake != response {
                    Err(AppError::internal("Agent Host握手响应不一致"))
                } else {
                    Ok(())
                }
            }
            (Err(error), _) | (_, Err(error)) => Err(error),
        };
        if let Err(error) = checked {
            let startup_code = startup_diagnostic
                .lock()
                .ok()
                .and_then(|diagnostic| diagnostic.clone());
            host.kill_and_reap();
            tracing::error!(
                operation = "agent_host",
                phase = "launch_failed",
                elapsed_ms = started_at.elapsed().as_millis() as u64,
                startup_code = startup_code.as_deref().unwrap_or(""),
                "agent host launch failed"
            );
            return Err(startup_code.map_or(error, |code| {
                AppError::internal(format!("Agent Host启动失败 error_code={code}"))
            }));
        }
        tracing::info!(
            operation = "agent_host",
            phase = "ready",
            elapsed_ms = started_at.elapsed().as_millis() as u64,
            "agent host ready"
        );
        Ok(host)
    }

    #[cfg(not(all(target_os = "windows", target_arch = "x86_64")))]
    pub(crate) fn launch(
        _paths: AgentHostPaths,
        _sink: EventSink,
        _recover_stranded: bool,
        _gateway_config: Option<GatewayRuntimeConfig>,
    ) -> AppResult<Self> {
        Err(AppError::unsupported("Pi Agent Host当前只支持Windows x64"))
    }
}
