#![allow(unused_imports)]
use crate::error::{AppError, AppResult};
use crate::services::agent_runtime::gateway::{
    GatewayBroker, GatewayReplySink, GatewayTransport, GatewayTransportResponse,
    GatewayUpstreamRequest,
};
use crate::services::agent_runtime::gateway_http::SwitchableGatewayTransport;
use crate::services::agent_runtime::permission::AgentPermission;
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
pub(crate) const STDERR_BUDGET: usize = 64 * 1024;
/// 冷启动预算：杀软扫描、首次解压 node_modules 都会让 READY 明显晚于热身态。
/// 5s 在干净机器上够用，在普通用户机上会把能启动的 Host 判成失败，因此放宽到 15s。
/// 性能验收仍按 5s 档位度量（scripts/measure-agent-host-idle.mjs），预算与超时分开。
#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
pub(crate) const READY_TIMEOUT: Duration = Duration::from_secs(15);
#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
pub(crate) const REQUEST_TIMEOUT: Duration = Duration::from_secs(10);
#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
pub(crate) const SEND_ACK_TIMEOUT: Duration = Duration::from_secs(2);
#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
pub(crate) const SHUTDOWN_TIMEOUT: Duration = Duration::from_secs(1);

pub type EventSink = Arc<dyn Fn(Value) + Send + Sync + 'static>;

/// UI 专用的 Host 状态帧判别值。
///
/// 它**不是**协议帧：由本进程的 stdout 读线程在 Host 流结束时自己生成，只用于让界面
/// 立刻看见「Host 已中断」，而不是等下一次 IPC 失败才发现。协议 §7 规定 v1 的
/// `delta`/`settled`/`error` 事件集合是冻结的，新增帧类型必须升级协议版本，所以这条
/// 状态不进入协议通道、不参与 sequence 校验，也不会被 `validate_host_frame` 接受；
/// 它只沿同一条 Tauri 事件带自己的判别值出行，前端据 `type` 分流。
pub const HOST_STATUS_TYPE: &str = "host.status";

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AgentHostStatus {
    pub host_instance_id: String,
    pub protocol_version: u32,
    pub sdk_version: String,
    pub recovered_stranded_host: bool,
    pub model_network_enabled: bool,
}

/// 「设置 → AI 服务 → Agent 代理」的读写视图。
///
/// 只有代理：外发不再有用户可见的开关，绑定服务且凭据可用即视为就绪。
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AgentModelProxyView {
    pub proxy: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AgentConversationStatus {
    pub host_instance_id: String,
    pub conversation_ref: String,
    pub session_id: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub enum AgentRunDispatchState {
    Accepted,
    OutcomeUnknown,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AgentRunDispatch {
    pub run_id: String,
    pub state: AgentRunDispatchState,
}
