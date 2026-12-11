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

pub(crate) fn is_active_run(
    active_run: &Mutex<Option<ActiveRun>>,
    conversation_id: &str,
    run_id: &str,
) -> bool {
    active_run.lock().ok().is_some_and(|active| {
        active.as_ref().is_some_and(|active| {
            active.conversation_id == conversation_id && active.run_id == run_id
        })
    })
}

pub(crate) fn resolve_agent_directory(agent_dir: &Path, package_root: &Path) -> AppResult<PathBuf> {
    let parent = agent_dir
        .parent()
        .ok_or_else(|| AppError::internal("Agent Host数据目录不可用"))?;
    let name = agent_dir
        .file_name()
        .ok_or_else(|| AppError::internal("Agent Host数据目录不可用"))?;
    let parent = std::fs::canonicalize(parent)
        .map_err(|_| AppError::internal("Agent Host数据目录不可用"))?;
    let candidate = parent.join(name);

    match std::fs::symlink_metadata(&candidate) {
        Ok(metadata) => {
            if is_reparse_point(&metadata) {
                return Err(AppError::unsupported("Agent Host数据目录不能是目录链接"));
            }
            if !metadata.is_dir() {
                return Err(AppError::unsupported("Agent Host数据路径必须是目录"));
            }
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
            match std::fs::create_dir(&candidate) {
                Ok(()) => {}
                Err(error) if error.kind() == std::io::ErrorKind::AlreadyExists => {}
                Err(_) => return Err(AppError::internal("Agent Host数据目录不可用")),
            }
            let metadata = std::fs::symlink_metadata(&candidate)
                .map_err(|_| AppError::internal("Agent Host数据目录不可用"))?;
            if is_reparse_point(&metadata) {
                return Err(AppError::unsupported("Agent Host数据目录不能是目录链接"));
            }
            if !metadata.is_dir() {
                return Err(AppError::unsupported("Agent Host数据路径必须是目录"));
            }
        }
        Err(_) => return Err(AppError::internal("Agent Host数据目录不可用")),
    }

    let canonical = std::fs::canonicalize(&candidate)
        .map_err(|_| AppError::internal("Agent Host数据目录不可用"))?;
    validate_agent_directory_child(&canonical, &parent, name)?;
    if canonical == package_root || canonical.starts_with(package_root) {
        return Err(AppError::internal("Agent Host会话目录与只读资源目录冲突"));
    }
    // 与 `AgentHostPaths::resolve` 同理：这个目录会作为 `agent_dir` 传给 Node 子进程，
    // 保留 `\\?\` verbatim 前缀会让子进程里的路径运算出现同类异常。
    Ok(canonical)
}

pub(crate) fn validate_agent_directory_child(
    canonical: &Path,
    expected_parent: &Path,
    expected_name: &std::ffi::OsStr,
) -> AppResult<()> {
    if canonical.parent() != Some(expected_parent) || canonical.file_name() != Some(expected_name) {
        return Err(AppError::unsupported(
            "Agent Host数据目录必须是应用数据目录的直接子目录",
        ));
    }
    Ok(())
}

pub(crate) fn is_reparse_point(metadata: &std::fs::Metadata) -> bool {
    let symbolic_link = metadata.file_type().is_symlink();
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        symbolic_link || metadata.file_attributes() & 0x400 != 0
    }
    #[cfg(not(windows))]
    {
        symbolic_link
    }
}

#[cfg(windows)]
pub(crate) fn open_pinned_directory(path: &Path) -> AppResult<File> {
    use std::os::windows::fs::OpenOptionsExt;

    const FILE_READ_ATTRIBUTES: u32 = 0x0080;
    const FILE_SHARE_READ: u32 = 0x0001;
    const FILE_SHARE_WRITE: u32 = 0x0002;
    const FILE_FLAG_BACKUP_SEMANTICS: u32 = 0x0200_0000;
    const FILE_FLAG_OPEN_REPARSE_POINT: u32 = 0x0020_0000;

    let file = std::fs::OpenOptions::new()
        .access_mode(FILE_READ_ATTRIBUTES)
        .share_mode(FILE_SHARE_READ | FILE_SHARE_WRITE)
        .custom_flags(FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT)
        .open(path)
        .map_err(|_| AppError::internal("Agent Host数据目录无法固定"))?;
    let metadata = file
        .metadata()
        .map_err(|_| AppError::internal("Agent Host数据目录不可用"))?;
    if !metadata.is_dir() || is_reparse_point(&metadata) {
        return Err(AppError::unsupported(
            "Agent Host数据目录不能是链接或重解析点",
        ));
    }
    Ok(file)
}

#[cfg(windows)]
pub(crate) fn pin_agent_directory(agent_dir: &Path, package_root: &Path) -> AppResult<File> {
    let guard = open_pinned_directory(agent_dir)?;
    let canonical = std::fs::canonicalize(agent_dir)
        .map_err(|_| AppError::internal("Agent Host数据目录不可用"))?;
    if canonical != agent_dir {
        return Err(AppError::unsupported(
            "Agent Host数据目录必须是应用数据目录的直接子目录",
        ));
    }
    if canonical == package_root || canonical.starts_with(package_root) {
        return Err(AppError::internal("Agent Host会话目录与只读资源目录冲突"));
    }
    Ok(guard)
}

#[cfg(windows)]
pub(crate) fn pin_sessions_directory(agent_dir: &Path, package_root: &Path) -> AppResult<File> {
    let sessions_dir = agent_dir.join("sessions");
    match std::fs::symlink_metadata(&sessions_dir) {
        Ok(_) => {}
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
            match std::fs::create_dir(&sessions_dir) {
                Ok(()) => {}
                Err(error) if error.kind() == std::io::ErrorKind::AlreadyExists => {}
                Err(_) => return Err(AppError::internal("Agent Host会话目录不可用")),
            }
        }
        Err(_) => return Err(AppError::internal("Agent Host会话目录不可用")),
    }

    let guard = open_pinned_directory(&sessions_dir)?;
    let canonical = std::fs::canonicalize(&sessions_dir)
        .map_err(|_| AppError::internal("Agent Host会话目录不可用"))?;
    if canonical.parent() != Some(agent_dir)
        || canonical == package_root
        || canonical.starts_with(package_root)
    {
        return Err(AppError::unsupported("Agent Host会话目录必须位于数据根内"));
    }
    Ok(guard)
}

pub(crate) fn valid_session_file_name(value: &str) -> bool {
    value.len() <= 240
        && value.ends_with(".jsonl")
        && value
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'.' | b'_' | b'-'))
}

pub(crate) fn valid_session_file_for_conversation(file_name: &str, conversation_id: &str) -> bool {
    valid_session_file_name(file_name)
        && valid_token(conversation_id)
        && file_name.ends_with(&format!("_{conversation_id}.jsonl"))
}

#[cfg(windows)]
pub(crate) fn open_pinned_session_file(sessions_dir: &Path, file_name: &str) -> AppResult<File> {
    use std::os::windows::fs::OpenOptionsExt;
    use std::os::windows::io::AsRawHandle;
    use windows_sys::Win32::Storage::FileSystem::{
        GetFileInformationByHandle, BY_HANDLE_FILE_INFORMATION,
    };

    const FILE_READ_ATTRIBUTES: u32 = 0x0080;
    const FILE_SHARE_READ: u32 = 0x0001;
    const FILE_SHARE_WRITE: u32 = 0x0002;
    const FILE_FLAG_OPEN_REPARSE_POINT: u32 = 0x0020_0000;

    if !valid_session_file_name(file_name) {
        return Err(AppError::invalid_arg("Agent Host会话文件名无效"));
    }
    let path = sessions_dir.join(file_name);
    let file = std::fs::OpenOptions::new()
        .access_mode(FILE_READ_ATTRIBUTES)
        .share_mode(FILE_SHARE_READ | FILE_SHARE_WRITE)
        .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT)
        .open(&path)
        .map_err(|_| AppError::conflict("Agent Host会话文件无法安全打开"))?;
    let metadata = file
        .metadata()
        .map_err(|_| AppError::conflict("Agent Host会话文件无法安全打开"))?;
    let mut info: BY_HANDLE_FILE_INFORMATION = unsafe { std::mem::zeroed() };
    let has_one_link = unsafe { GetFileInformationByHandle(file.as_raw_handle(), &mut info) } != 0
        && info.nNumberOfLinks == 1;
    if !metadata.is_file() || is_reparse_point(&metadata) || !has_one_link {
        return Err(AppError::conflict("Agent Host会话文件必须是单链接普通文件"));
    }
    Ok(file)
}

#[cfg(windows)]
pub(crate) fn write_session_pin_result(
    stdin: &Mutex<ChildStdin>,
    instance_id: &str,
    pin_id: &str,
    approved: bool,
) -> Result<(), &'static str> {
    let response = if approved {
        json!({
            "protocol": protocol::PROTOCOL_VERSION,
            "instance": instance_id,
            "type": "session.pin_result",
            "pinId": pin_id,
            "approved": true,
        })
    } else {
        json!({
            "protocol": protocol::PROTOCOL_VERSION,
            "instance": instance_id,
            "type": "session.pin_result",
            "pinId": pin_id,
            "approved": false,
            "code": HostErrorCode::SessionFileInvalid.as_str(),
        })
    };
    let bytes = encode_frame(&response)?;
    let mut writer = stdin.lock().map_err(|_| "stdin_lock_poisoned")?;
    writer
        .write_all(&bytes)
        .and_then(|()| writer.flush())
        .map_err(|_| "stdin_write_failed")
}

#[cfg(windows)]
pub(crate) fn handle_session_pin_request(
    frame: &Value,
    instance_id: &str,
    sessions_dir: &Path,
    stdin: &Mutex<ChildStdin>,
    pins: &Mutex<HashMap<(String, String), File>>,
) -> Result<(), &'static str> {
    let pin_id = frame["pinId"].as_str().ok_or("missing_pin_id")?;
    let conversation_id = frame["conversationId"]
        .as_str()
        .ok_or("missing_conversation_id")?;
    let file_name = frame["fileName"].as_str().ok_or("missing_session_file")?;
    if !valid_session_file_for_conversation(file_name, conversation_id) {
        return write_session_pin_result(stdin, instance_id, pin_id, false);
    }
    let key = (conversation_id.to_string(), file_name.to_string());
    let already_pinned = pins
        .lock()
        .map_err(|_| "session_pin_lock_poisoned")?
        .contains_key(&key);
    let approved = if already_pinned {
        true
    } else if let Ok(file) = open_pinned_session_file(sessions_dir, file_name) {
        pins.lock()
            .map_err(|_| "session_pin_lock_poisoned")?
            .insert(key, file);
        true
    } else {
        false
    };
    write_session_pin_result(stdin, instance_id, pin_id, approved)
}

#[cfg(windows)]
pub(crate) fn handle_session_unpin_request(
    frame: &Value,
    pins: &Mutex<HashMap<(String, String), File>>,
) -> Result<(), &'static str> {
    let conversation_id = frame["conversationId"]
        .as_str()
        .ok_or("missing_conversation_id")?;
    let file_name = frame["fileName"].as_str().ok_or("missing_session_file")?;
    if !valid_session_file_for_conversation(file_name, conversation_id) {
        return Err("invalid_session_file_identity");
    }
    pins.lock()
        .map_err(|_| "session_pin_lock_poisoned")?
        .remove(&(conversation_id.to_string(), file_name.to_string()));
    Ok(())
}
