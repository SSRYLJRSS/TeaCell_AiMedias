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

#[derive(Debug, Clone)]

pub(crate) struct AgentHostPaths {
    pub(super) node: PathBuf,
    pub(super) bootstrap: PathBuf,
    pub(super) package_root: PathBuf,
    pub(super) agent_dir: PathBuf,
}

/// 去掉 Windows `canonicalize` 产生的 verbatim 前缀（`\\?\`）。
///
/// 直接原因（2026-10-28 真机定位）：`std::fs::canonicalize` 在 Windows 上返回
/// `\\?\C:\...` 形式，而 Node.js 的 CommonJS 加载器会把这个前缀误解析成 `C:`，
/// 于是启动即抛 `Error: EISDIR: illegal operation on a directory, lstat 'C:'`
/// （栈：`run_main` → `resolveMainPath` → `toRealPath` → `realpathSync`）。
/// 结果是 Host 子进程立刻退出、`host.hello` 永远等不到 `ready`，应用侧表现为
/// 5 秒后 `[TIMEOUT]`「Agent Host响应超时」。开发模式不受影响，因为
/// `CARGO_MANIFEST_DIR` 拼出来的路径不带 verbatim 前缀——这也是它只出现在安装版的原因。
pub(crate) fn strip_verbatim_prefix(path: PathBuf) -> PathBuf {
    // 复用 `utils::path` 里的唯一实现，避免两处前缀规则漂移。
    PathBuf::from(crate::utils::path::strip_verbatim_prefix(
        &path.to_string_lossy(),
    ))
}

impl AgentHostPaths {
    pub(crate) fn resolve(app: &tauri::AppHandle, data_dir: &Path) -> AppResult<Self> {
        #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
        {
            let (node, bootstrap, package_root) = if cfg!(debug_assertions) {
                let repository = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
                    .parent()
                    .ok_or_else(|| AppError::internal("Agent Host开发资源目录无效"))?
                    .to_path_buf();
                let runtime = repository
                    .join("artifacts")
                    .join("agent-runtime")
                    .join("node-v24.19.0-win-x64")
                    .join("node.exe");
                let package = repository.join("packages").join("agent-host");
                (runtime, package.join("src").join("bootstrap.mjs"), package)
            } else {
                let resource = app
                    .path()
                    .resource_dir()
                    .map_err(|_| AppError::internal("Agent Host打包资源目录不可用"))?;
                let root = resource.join("agent-host");
                let runtime = root
                    .join("runtime")
                    .join("node-v24.19.0-win-x64")
                    .join("node.exe");
                let package = root.join("host");
                (runtime, package.join("src").join("bootstrap.mjs"), package)
            };
            let agent_dir = data_dir.join("agent-runtime");
            for path in [&node, &bootstrap] {
                if !path.is_file() {
                    return Err(AppError::internal(
                        "Agent Host运行资源缺失；请检查安装包或开发资源准备",
                    ));
                }
            }
            if !package_root.join("node_modules").is_dir() {
                return Err(AppError::internal(
                    "Agent Host依赖资源缺失；请重新准备开发或打包资源",
                ));
            }
            Ok(Self {
                node: strip_verbatim_prefix(
                    std::fs::canonicalize(&node)
                        .map_err(|_| AppError::internal("Agent Host Node运行时路径不可用"))?,
                ),
                bootstrap: strip_verbatim_prefix(
                    std::fs::canonicalize(&bootstrap)
                        .map_err(|_| AppError::internal("Agent Host启动脚本路径不可用"))?,
                ),
                package_root: strip_verbatim_prefix(
                    std::fs::canonicalize(&package_root)
                        .map_err(|_| AppError::internal("Agent Host包路径不可用"))?,
                ),
                agent_dir: strip_verbatim_prefix(agent_dir),
            })
        }
        #[cfg(not(all(target_os = "windows", target_arch = "x86_64")))]
        {
            let _ = (app, data_dir);
            Err(AppError::unsupported(
                "Pi Agent Host当前只支持Windows x64；此平台入口保持禁用",
            ))
        }
    }
}
