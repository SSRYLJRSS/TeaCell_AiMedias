#![allow(unused_imports)]
use crate::error::{AppError, AppResult};
use crate::services::agent_runtime::gateway::{
    GatewayBroker, GatewayReplySink, GatewayTransport, GatewayTransportResponse,
    GatewayUpstreamRequest,
};
use crate::services::agent_runtime::gateway_http::SwitchableGatewayTransport;
use crate::services::agent_runtime::permission::AgentPermission;
use crate::services::agent_runtime::protocol::valid_token;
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

#[derive(Default)]

pub(crate) struct RuntimeState {
    #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
    pub(super) paths: Option<AgentHostPaths>,
    #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
    pub(super) event_sink: Option<EventSink>,
    #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
    pub(super) gateway_config: Option<GatewayRuntimeConfig>,
    #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
    pub(super) host: Option<Arc<ManagedHost>>,
    #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
    pub(super) starting: bool,
    /// 生产联网传输句柄。设置命令通过它在运行中切换代理，
    /// 不重启 Host、不重装 broker。
    pub(super) model_network: Option<Arc<SwitchableGatewayTransport>>,
}

#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
#[derive(Clone)]
pub(crate) struct GatewayRuntimeConfig {
    pub(super) db: Arc<Database>,
    pub(super) credential_backend: Arc<dyn CredentialBackend>,
    pub(super) transport: Arc<dyn GatewayTransport>,
    /// 该 transport 是否会真的打开网络连接。测试替身与关断传输为 false。
    pub(super) real_network: bool,
    /// 总仓维护门：Host 的写入能力必须与 GUI、MCP 一样被它挡住（A4-05）。
    pub(super) maintenance: Option<Arc<crate::services::library_migration::LibraryMaintenanceGate>>,
}

pub struct AgentRuntime {
    pub(super) state: Mutex<RuntimeState>,
    pub(super) exiting: AtomicBool,
}

impl Default for AgentRuntime {
    fn default() -> Self {
        Self {
            state: Mutex::new(RuntimeState::default()),
            exiting: AtomicBool::new(false),
        }
    }
}

/// 生产模型外发传输装配（A3-02 修订，2026-11-01 去掉联网开关）。
///
/// 只有代理来自**用户设置**（设置 → AI 服务 → Agent 代理）。外发不再需要用户
/// 另外打开一个开关：绑定服务、服务启用且凭据可用即视为就绪（判定在
/// `GatewayBroker::preflight`）。
///
/// 返回的 `SwitchableGatewayTransport` 同时被 broker 使用、被
/// `RuntimeState::model_network` 持有：设置命令因此能在运行中即时切换代理，
/// 不需要重启 Host。代理非法或 client 构建失败时退回“直连”，绝不 panic，
/// 也绝不带着错误代理外发。
pub(crate) fn production_transport(db: &Database) -> Arc<SwitchableGatewayTransport> {
    let proxy = match db.lock() {
        // 只在短锁块内读设置；构建 client 必须在锁外完成。
        Ok(conn) => match crate::db::settings::get_settings(&conn) {
            Ok(settings) => settings.agent_model_proxy,
            Err(error) => {
                tracing::warn!(
                    operation = "agent_model_proxy_configure",
                    error_code = "settings_unavailable",
                    message = %error,
                    "读取 Agent 代理设置失败，退回直连"
                );
                String::new()
            }
        },
        Err(error) => {
            tracing::warn!(
                operation = "agent_model_proxy_configure",
                error_code = "database_unavailable",
                message = %error,
                "读取 Agent 代理设置失败，退回直连"
            );
            String::new()
        }
    };
    match SwitchableGatewayTransport::new(&proxy, Duration::from_secs(120)) {
        Ok(transport) => Arc::new(transport),
        Err(code) => {
            tracing::warn!(
                operation = "agent_model_proxy_configure",
                error_code = code,
                "Agent 代理配置无效，退回直连"
            );
            // 空代理一定可以构建成功；这里不退化成 panic。
            Arc::new(
                SwitchableGatewayTransport::new("", Duration::from_secs(120))
                    .unwrap_or_else(|_| unreachable!("空代理必须可构建")),
            )
        }
    }
}

impl AgentRuntime {
    pub fn configure_for_app(
        &self,
        app: &tauri::AppHandle,
        data_dir: &Path,
        db: Arc<Database>,
        maintenance: Arc<crate::services::library_migration::LibraryMaintenanceGate>,
        sink: EventSink,
    ) {
        if self.exiting.load(Ordering::Acquire) {
            return;
        }
        // 路径解析与传输构建都是 IO/CPU，必须在状态锁外完成：合并成一次加锁，
        // 避免“网关配置已写入但路径还没写”的中间态被并发启动看到。
        #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
        let paths = match AgentHostPaths::resolve(app, data_dir) {
            Ok(paths) => Some(paths),
            Err(error) => {
                // 平台不支持是预期状态；资源缺失（安装包不全/开发资源未准备）是
                // 需要运维看见的配置故障，不能同样按 info 埋掉。
                if error.code() == "UNSUPPORTED" {
                    tracing::info!(
                        operation = "agent_host_configure",
                        error_code = "unsupported_platform",
                        message = %error,
                        "Agent Host未在此平台启用"
                    );
                } else {
                    tracing::warn!(
                        operation = "agent_host_configure",
                        error_code = "resources_missing",
                        message = %error,
                        "Agent Host运行资源缺失，Agent 功能将不可用"
                    );
                }
                None
            }
        };
        #[cfg(not(all(target_os = "windows", target_arch = "x86_64")))]
        {
            let _ = (app, data_dir);
            tracing::info!(
                operation = "agent_host_configure",
                error_code = "unsupported_platform",
                "Agent Host未在此平台启用"
            );
        }
        let transport = production_transport(&db);
        match self.state.lock() {
            Ok(mut state) => {
                #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
                {
                    state.gateway_config = Some(GatewayRuntimeConfig {
                        db,
                        credential_backend: Arc::new(SystemCredentialBackend),
                        transport: Arc::clone(&transport) as Arc<dyn GatewayTransport>,
                        real_network: true,
                        maintenance: Some(maintenance),
                    });
                    if let Some(paths) = paths {
                        state.paths = Some(paths);
                        state.event_sink = Some(sink);
                    }
                }
                #[cfg(not(all(target_os = "windows", target_arch = "x86_64")))]
                {
                    // Host 子树不在此平台编译；代理传输仍按同一装配路径保留，
                    // 使设置的校验与热切换语义与 Windows 一致，但不会启动 Host。
                    let _ = (sink, maintenance);
                }
                state.model_network = Some(transport);
            }
            Err(_) => {
                tracing::error!("operation = agent_host_configure error_code = state_lock_poisoned")
            }
        }
    }

    #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
    pub fn start(&self, recover_stranded: bool) -> AppResult<AgentHostStatus> {
        if self.exiting.load(Ordering::Acquire) {
            return Err(AppError::conflict("应用正在退出，不能启动Agent Host"));
        }
        let (paths, sink, gateway_config) = {
            let mut state = self
                .state
                .lock()
                .map_err(|_| AppError::internal("Agent Host状态锁不可用"))?;
            if self.exiting.load(Ordering::Acquire) {
                return Err(AppError::conflict("应用正在退出，不能启动Agent Host"));
            }
            if let Some(host) = state.host.as_ref() {
                if host.is_healthy() {
                    return Ok(host.status(false));
                }
                host.kill_and_reap();
                state.host = None;
                if !recover_stranded {
                    // 用户可见的机器可判状态：界面据此显示「恢复 Agent 服务」按钮，
                    // 而不是把「中断」当成一次失败启动。
                    return Err(AppError::agent_host_interrupted(
                        "Agent 服务上次是被强制结束的。请确认没有正在进行的对话后恢复服务。",
                    ));
                }
            }
            if state.starting {
                // 并发启动不是错误：调用方（前端 ensureHost）按此码做短重试。
                return Err(AppError::agent_host_starting(
                    "Agent 服务正在启动，请稍候重试。",
                ));
            }
            let paths = state.paths.clone().ok_or_else(|| {
                AppError::agent_host_unavailable(
                    "Agent 服务在此平台不可用，或运行资源缺失；请重新安装完整版本后再试。",
                )
            })?;
            let sink = state.event_sink.clone().unwrap_or_else(|| Arc::new(|_| {}));
            let gateway_config = state.gateway_config.clone();
            state.starting = true;
            (paths, sink, gateway_config)
        };

        let mut launched = ManagedHost::launch(
            paths.clone(),
            sink.clone(),
            recover_stranded,
            gateway_config.clone(),
        )
        .map(Arc::new);
        // 崩溃/强杀后 `agent-runtime/host.lock` 会残留，Host 以 `fresh` 启动会立刻
        // `BOOTSTRAP_FAILED`，于是「非正常退出一次，Agent Host 就永久起不来」，界面
        // 只显示「Agent Host启动失败」且没有任何自助恢复入口。
        // Host 自己的恢复通道 `lease.mjs acquireLease(..., recover=true)` 会用
        // `process.kill(owner.pid, 0)` 判断持有者是否存活，**绝不会驱逐活着的持有者**
        // （活着则抛 `LOCK_OWNER_ALIVE`，仍然失败，语义正确）。因此这里在检测到
        // 「有残留锁 + 首次以 fresh 启动报 BOOTSTRAP_FAILED」时重试一次是安全的。
        if launched.is_err() {
            let lock_present = paths.agent_dir.join("host.lock").exists();
            if !recover_stranded && lock_present {
                tracing::warn!(
                    operation = "agent_host",
                    phase = "retry_recover_stranded",
                    "agent host 存在残留 host.lock，改用恢复模式重试一次"
                );
                launched = ManagedHost::launch(paths, sink, true, gateway_config).map(Arc::new);
            }
        }
        let mut state = self
            .state
            .lock()
            .map_err(|_| AppError::internal("Agent Host状态锁不可用"))?;
        state.starting = false;
        let host = launched?;
        if self.exiting.load(Ordering::Acquire) {
            host.kill_and_reap();
            return Err(AppError::conflict("应用正在退出，Agent Host已停止"));
        }
        let status = host.status(recover_stranded);
        state.host = Some(host);
        Ok(status)
    }

    /// 打开会话并按档位裁剪模型能看见的工具。
    ///
    /// A3-10：参数校验在这里，档位语义与工具回读校验在
    /// [`ManagedHost::open_conversation`]。
    #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
    pub fn open_conversation(
        &self,
        conversation_ref: &str,
        mode: &str,
        permission: AgentPermission,
    ) -> AppResult<AgentConversationStatus> {
        if !valid_token(conversation_ref) || !matches!(mode, "new" | "open" | "resume") {
            return Err(AppError::invalid_arg("会话引用或打开方式无效"));
        }
        let host = self.lock_running()?;
        host.open_conversation(conversation_ref, mode, permission)
    }

    #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
    pub fn send(
        &self,
        conversation_ref: &str,
        text: &str,
        thinking_level: Option<&str>,
    ) -> AppResult<AgentRunDispatch> {
        if !valid_token(conversation_ref)
            || text.len() > protocol::MAX_PROMPT_BYTES
            || text.contains('\0')
        {
            return Err(AppError::invalid_arg("消息格式或长度无效"));
        }
        let host = self.lock_running()?;
        dispatch_run(
            &host,
            conversation_ref,
            text,
            thinking_level,
            SEND_ACK_TIMEOUT,
        )
    }

    #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
    pub fn cancel_run(&self, conversation_ref: &str, run_id: &str) -> AppResult<()> {
        if !valid_token(conversation_ref) || !valid_token(run_id) {
            return Err(AppError::invalid_arg("会话或运行引用无效"));
        }
        let host = self.lock_running()?;
        host.ensure_active_run(conversation_ref, run_id)?;
        if let Some(gateway) = host.gateway.as_ref() {
            gateway.revoke_run(conversation_ref, run_id);
        }
        host.request(
            "conversation.cancel_run",
            json!({ "conversationId": conversation_ref, "runId": run_id }),
            "ack",
            REQUEST_TIMEOUT,
        )?;
        Ok(())
    }

    #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
    pub fn close_conversation(&self, conversation_ref: &str) -> AppResult<()> {
        if !valid_token(conversation_ref) {
            return Err(AppError::invalid_arg("会话引用无效"));
        }
        let host = self.lock_running()?;
        if let Some(gateway) = host.gateway.as_ref() {
            gateway.revoke_conversation(conversation_ref);
        }
        host.request(
            "conversation.close",
            json!({ "conversationId": conversation_ref }),
            "ack",
            REQUEST_TIMEOUT,
        )?;
        host.clear_conversation_run(conversation_ref);
        // A3-10：会话关闭即删档位表项，安全门随之拒绝一切能力调用，
        // 不会因为「上一轮的宽档」在下一个会话里被沿用。
        host.forget_permission(conversation_ref);
        Ok(())
    }

    /// 只读读取一段会话的历史投影（来自 Pi JSONL，唯一事实源）。
    /// 不写会话文件、不产生任何副作用、不回放业务收据；会话未打开时由 Host
    /// 以只读方式打开文件后投影。返回 `messages` 数组（每项 {id,role,text,stopReason?}）。
    #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
    pub fn conversation_history(&self, conversation_ref: &str) -> AppResult<Value> {
        if !valid_token(conversation_ref) {
            return Err(AppError::invalid_arg("会话引用无效"));
        }
        let host = self.lock_running()?;
        let ack = host.request(
            "conversation.history",
            json!({ "conversationId": conversation_ref }),
            "ack",
            REQUEST_TIMEOUT,
        )?;
        Ok(ack
            .get("messages")
            .cloned()
            .unwrap_or_else(|| Value::Array(Vec::new())))
    }

    pub fn shutdown(&self) {
        self.exiting.store(true, Ordering::Release);
        #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
        {
            let host = self
                .state
                .lock()
                .ok()
                .and_then(|mut state| state.host.take());
            if let Some(host) = host {
                host.shutdown();
            }
        }
    }

    /// 设置变更后立即生效：切换代理，不需要重启 Host。
    ///
    /// 只在锁内取句柄；校验与 client 构建都在锁外，失败时旧状态完全不变。
    pub fn apply_model_proxy(&self, proxy: &str) -> AppResult<()> {
        let transport = {
            let state = self
                .state
                .lock()
                .map_err(|_| AppError::internal("Agent Host状态锁不可用"))?;
            state.model_network.clone()
        };
        let transport = transport.ok_or_else(|| {
            AppError::agent_host_unavailable("Agent 服务在此平台不可用；代理设置无法生效。")
        })?;
        transport.reconfigure(proxy).map_err(|code| match code {
            "PROXY_INVALID" => AppError::invalid_arg(
                "代理地址无效：只支持 http:// 或 https://主机:端口，且不能包含账号密码、路径或查询参数。",
            ),
            _ => AppError::internal("保存 Agent 代理失败；请重启应用后重试。"),
        })
    }

    #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
    pub(crate) fn lock_running(&self) -> AppResult<Arc<ManagedHost>> {
        if self.exiting.load(Ordering::Acquire) {
            return Err(AppError::conflict("应用正在退出，不能继续使用Agent Host"));
        }
        let state = self
            .state
            .lock()
            .map_err(|_| AppError::internal("Agent Host状态锁不可用"))?;
        if self.exiting.load(Ordering::Acquire) {
            return Err(AppError::conflict("应用正在退出，不能继续使用Agent Host"));
        }
        // 「没在运行」是状态，不是用户操作错误：调用方据 AGENT_HOST_UNAVAILABLE
        // 决定「自动启动」还是「显示恢复入口」，不要让它退化成 CONFLICT。
        let host = state.host.as_ref().cloned().ok_or_else(|| {
            AppError::agent_host_unavailable("Agent 服务未运行，请先启动服务后重试。")
        })?;
        if !host.is_healthy() {
            return Err(AppError::agent_host_unavailable(
                "Agent 服务未运行或已中断，请先启动或恢复服务后重试。",
            ));
        }
        Ok(host)
    }
}

/// 非 Windows x64 上的显式降级实现。
///
/// 平台契约（`docs/PLATFORM.md` §9）规定其他平台的 Agent Host「未启用」：入口
/// 必须返回 `UNSUPPORTED`，且不得显示成可启动功能。这里保持与 Windows 完全
/// 相同的公开方法，让上层命令与状态在所有平台都能编译，在非支持平台得到明确
/// 错误，而不是依赖编译期缺项来“禁用”。
#[cfg(not(all(target_os = "windows", target_arch = "x86_64")))]
fn agent_host_unsupported() -> AppError {
    AppError::unsupported("Pi Agent Host 当前只支持 Windows x64；此平台入口保持禁用")
}

#[cfg(not(all(target_os = "windows", target_arch = "x86_64")))]
impl AgentRuntime {
    pub fn start(&self, _recover_stranded: bool) -> AppResult<AgentHostStatus> {
        Err(agent_host_unsupported())
    }

    pub fn open_conversation(
        &self,
        _conversation_ref: &str,
        _mode: &str,
        _permission: AgentPermission,
    ) -> AppResult<AgentConversationStatus> {
        Err(agent_host_unsupported())
    }

    pub fn send(
        &self,
        _conversation_ref: &str,
        _text: &str,
        _thinking_level: Option<&str>,
    ) -> AppResult<AgentRunDispatch> {
        Err(agent_host_unsupported())
    }

    pub fn cancel_run(&self, _conversation_ref: &str, _run_id: &str) -> AppResult<()> {
        Err(agent_host_unsupported())
    }

    pub fn close_conversation(&self, _conversation_ref: &str) -> AppResult<()> {
        Err(agent_host_unsupported())
    }

    pub fn conversation_history(&self, _conversation_ref: &str) -> AppResult<Value> {
        Err(agent_host_unsupported())
    }
}
