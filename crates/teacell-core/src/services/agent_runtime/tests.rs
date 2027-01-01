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

use super::*;

#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
#[test]
fn eof_before_ready_is_treated_as_failure() {
    assert!(eof_before_ready_is_failure(false));
    assert!(!eof_before_ready_is_failure(true));
}

#[test]
fn handshake_requires_exact_build_sdk_gateway_schema_tools_and_offline_mode() {
    let good = json!({
        "type":"ready", "protocol":1, "schemaVersion":6, "sdk":"1.0.4",
        "appBuild": env!("CARGO_PKG_VERSION"), "modelNetwork":false,
        "gatewayProtocol":1, "tools":["tea_assets_move_prepare", "tea_assets_move_submit", "tea_assets_restore_prepare", "tea_assets_restore_submit", "tea_assets_search", "tea_assets_trash_prepare", "tea_assets_trash_submit", "tea_exports_prepare", "tea_exports_submit", "tea_operations_cancel", "tea_operations_get", "tea_tagging_prepare", "tea_tagging_submit", "tea_workflows_load", "tea_workflows_prepare", "tea_workflows_submit"]
    });
    assert!(validate_ready(&good).is_ok());
    for (key, value) in [
        ("protocol", json!(2)),
        ("schemaVersion", json!(3)),
        ("sdk", json!("1.1.0")),
        ("modelNetwork", json!(true)),
        ("gatewayProtocol", json!(2)),
        ("tools", json!([])),
        (
            "tools",
            json!([
                "tea_assets_search",
                "tea_assets_trash_prepare",
                "tea_assets_trash_submit",
                "tea_operations_cancel",
                "tea_operations_get",
                "tea_plans_approve"
            ]),
        ),
        (
            "tools",
            json!([
                "tea_assets_search",
                "tea_assets_trash_prepare",
                "tea_assets_trash_submit",
                "tea_operations_cancel",
                "tea_operations_get",
                "tea_operations_get"
            ]),
        ),
        (
            "tools",
            json!([
                "tea_assets_search",
                "tea_assets_trash_prepare",
                "tea_assets_trash_submit",
                "tea_operations_cancel"
            ]),
        ),
        ("tools", json!(["tea_assets_search", "tea_operations_get"])),
        ("tools", json!(["read"])),
    ] {
        let mut changed = good.clone();
        changed[key] = value;
        assert!(validate_ready(&changed).is_err(), "{key}");
    }
}

#[test]
fn capability_requests_require_ready_exact_fields_and_bounded_payloads() {
    let valid = json!({
        "protocol": 1,
        "instance": "instance_0123456789abcdef",
        "sequence": 3,
        "type": "capability.request",
        "requestId": "request_0123456789abcdef",
        "capabilityId": "assets.search",
        "payload": "e30=",
    });
    assert!(validate_host_frame(&valid, true).is_ok());
    assert_eq!(
        validate_host_frame(&valid, false),
        Err("invalid_capability_request")
    );
    for (key, value) in [
        ("capabilityId", json!("../assets.search")),
        ("capabilityId", json!("assets search")),
        ("capabilityId", json!("ASSETS.SEARCH")),
        ("payload", json!("")),
        ("payload", json!("a".repeat(50_000))),
        ("requestId", json!("short")),
        ("payload", json!(7)),
    ] {
        let mut changed = valid.clone();
        changed[key] = value;
        assert_eq!(
            validate_host_frame(&changed, true),
            Err("invalid_capability_request"),
            "{key}"
        );
    }
}

#[test]
fn host_event_frames_require_fixed_fields_and_typed_values() {
    let valid_delta = json!({
        "protocol": 1,
        "instance": "instance_0123456789abcdef",
        "sequence": 1,
        "type": "delta",
        "conversationId": "conversation_0123456789abcdef",
        "runId": "run_0123456789abcdef",
        "text": "安全文本",
    });
    assert!(validate_host_frame(&valid_delta, true).is_ok());

    let mut unexpected_path = valid_delta.clone();
    unexpected_path["path"] = json!("C:\\Users\\private");
    assert_eq!(
        validate_host_frame(&unexpected_path, true),
        Err("invalid_delta")
    );

    let invalid_settled = json!({
        "protocol": 1,
        "instance": "instance_0123456789abcdef",
        "sequence": 2,
        "type": "settled",
        "conversationId": "conversation_0123456789abcdef",
        "runId": "run_0123456789abcdef",
        "aborted": "false",
    });
    assert_eq!(
        validate_host_frame(&invalid_settled, true),
        Err("invalid_settled_event")
    );

    let invalid_error = json!({
        "protocol": 1,
        "instance": "instance_0123456789abcdef",
        "sequence": 3,
        "type": "error",
        "code": "RUN_FAILED",
        "conversationId": "conversation_0123456789abcdef",
        "runId": "run_0123456789abcdef",
        "message": "private path C:\\Users\\private",
    });
    assert_eq!(
        validate_host_frame(&invalid_error, true),
        Err("invalid_error_event")
    );

    let gateway_error = json!({
        "protocol": 1,
        "instance": "instance_0123456789abcdef",
        "sequence": 4,
        "type": "error",
        "code": "RUN_FAILED",
        "conversationId": "conversation_0123456789abcdef",
        "runId": "run_0123456789abcdef",
        "gatewayError": { "code": "UPSTREAM_HTTP", "status": 429 },
    });
    assert!(validate_host_frame(&gateway_error, true).is_ok());

    let mut unsafe_gateway_error = gateway_error.clone();
    unsafe_gateway_error["gatewayError"]["endpoint"] = json!("https://private.invalid");
    assert_eq!(
        validate_host_frame(&unsafe_gateway_error, true),
        Err("invalid_error_event")
    );

    let mut invalid_gateway_status = gateway_error;
    invalid_gateway_status["gatewayError"]["status"] = json!(700);
    assert_eq!(
        validate_host_frame(&invalid_gateway_status, true),
        Err("invalid_error_event")
    );

    let unknown_code = json!({
        "protocol": 1,
        "instance": "instance_0123456789abcdef",
        "sequence": 5,
        "type": "error",
        "requestId": "request_0123456789abcdef",
        "code": "C:\\Users\\private",
    });
    assert_eq!(
        validate_host_frame(&unknown_code, true),
        Err("invalid_error_code")
    );

    let pin_request = json!({
        "protocol": 1,
        "instance": "instance_0123456789abcdef",
        "sequence": 5,
        "type": "session.pin_request",
        "pinId": "pin_0123456789abcdef",
        "conversationId": "conversation_0123456789abcdef",
        "fileName": "2026-10-11T12-00-00-000Z_conversation_0123456789abcdef.jsonl",
    });
    assert!(validate_host_frame(&pin_request, true).is_ok());
    assert!(valid_session_file_name(
        "2026-10-11T12-00-00-000Z_conversation_0123456789abcdef.jsonl"
    ));
    assert!(valid_session_file_for_conversation(
        "2026-10-11T12-00-00-000Z_conversation_0123456789abcdef.jsonl",
        "conversation_0123456789abcdef"
    ));
    assert!(!valid_session_file_name(r"..\\outside.jsonl"));

    let mut invalid_pin = pin_request;
    invalid_pin["fileName"] = json!(r"..\\outside.jsonl");
    assert_eq!(
        validate_host_frame(&invalid_pin, true),
        Err("invalid_session_pin_request")
    );

    let unpin_request = json!({
        "protocol": 1,
        "instance": "instance_0123456789abcdef",
        "sequence": 6,
        "type": "session.unpin_request",
        "conversationId": "conversation_0123456789abcdef",
        "fileName": "2026-10-11T12-00-00-000Z_conversation_0123456789abcdef.jsonl",
    });
    assert!(validate_host_frame(&unpin_request, true).is_ok());
    let mut wrong_owner = unpin_request;
    wrong_owner["conversationId"] = json!("conversation_other_123456789");
    assert_eq!(
        validate_host_frame(&wrong_owner, true),
        Err("invalid_session_unpin_request")
    );

    let gateway_open = json!({
        "protocol": 1,
        "instance": "instance_0123456789abcdef",
        "sequence": 7,
        "type": "gateway.request.open",
        "requestId": "request_0123456789abcdef",
        "conversationId": "conversation_0123456789abcdef",
        "runId": "run_0123456789abcdef",
        "leaseId": "lease_0123456789abcdef",
        "gatewayRequestId": "gateway_0123456789abcdef",
        "route": "openai_chat",
        "method": "POST"
    });
    assert!(validate_host_frame(&gateway_open, true).is_ok());
    assert_eq!(
        validate_host_frame(&gateway_open, false),
        Err("invalid_gateway_frame")
    );

    let mut arbitrary_url = gateway_open;
    arbitrary_url["url"] = json!("https://example.invalid/collect");
    assert_eq!(
        validate_host_frame(&arbitrary_url, true),
        Err("invalid_gateway_frame")
    );
}

#[test]
fn host_rejections_map_to_safe_classified_errors() {
    let code = HostErrorCode::parse("CONVERSATION_EXISTS").unwrap();
    let error = code.app_error();
    assert_eq!(error.code(), "CONFLICT");
    assert_eq!(error.to_string(), "Agent Host会话已存在");

    let untrusted = r"C:\Users\private\prompt";
    assert!(HostErrorCode::parse(untrusted).is_none());
    assert!(!error.to_string().contains(untrusted));

    let invalid_lease = HostErrorCode::parse("INVALID_MODEL_LEASE").unwrap();
    assert_eq!(invalid_lease.as_str(), "INVALID_MODEL_LEASE");
    assert_eq!(invalid_lease.app_error().code(), "CONFLICT");
}

#[test]
fn agent_directory_canonicalized_outside_expected_parent_is_rejected() {
    let directory = tempfile::tempdir().unwrap();
    let expected_parent = directory.path().join("app-data");
    let outside = directory.path().join("outside");
    std::fs::create_dir(&expected_parent).unwrap();
    std::fs::create_dir(&outside).unwrap();
    let expected_parent = std::fs::canonicalize(expected_parent).unwrap();
    let outside = std::fs::canonicalize(outside).unwrap();

    let result = validate_agent_directory_child(
        &outside,
        &expected_parent,
        std::ffi::OsStr::new("agent-runtime"),
    );
    assert_eq!(result.unwrap_err().code(), "UNSUPPORTED");
}

/// 探测当前环境是否允许创建 junction / 符号链接。
///
/// 这不是“放宽测试”：某些受限执行环境（容器、受控沙箱、无 SeCreateSymbolicLink
/// 权限的会话）会直接返回 `EPERM` / `拒绝访问`，此时**根本走不到**被测的安全判定。
/// 这两个用例测的是「应用拒绝跟随 reparse point」这一产品行为，前提是环境能造出
/// reparse point。造不出来时跳过并打印原因，避免把环境限制误报成产品缺陷。
///
/// 跳过是**可审计**的：默认只打印原因，但设置 `TEACELL_REQUIRE_JUNCTION_TESTS=1`
/// 后跳过会直接 panic。交付验收必须在具备该权限的机器上带这个变量跑一次，
/// 否则这两条安全用例等于从未执行——那是另一种假绿色。
#[cfg(windows)]
pub(super) fn junction_supported(repository: &std::path::Path) -> bool {
    let node = repository
        .join("artifacts")
        .join("agent-runtime")
        .join("node-v24.19.0-win-x64")
        .join("node.exe");
    let probe_dir = match std::env::temp_dir().canonicalize() {
        Ok(path) => path,
        Err(error) => {
            report_missing_junction(&format!("无法解析临时目录：{error}"));
            return false;
        }
    };
    let target = probe_dir.join(format!(
        "teacell-junction-probe-target-{}",
        std::process::id()
    ));
    let link = probe_dir.join(format!(
        "teacell-junction-probe-link-{}",
        std::process::id()
    ));
    let _ = std::fs::remove_dir_all(&target);
    let _ = std::fs::remove_dir_all(&link);
    if let Err(error) = std::fs::create_dir_all(&target) {
        report_missing_junction(&format!("无法创建探测目录：{error}"));
        return false;
    }
    let output = std::process::Command::new(&node)
            .arg("-e")
            .arg("const fs=require('node:fs');const [target,link]=process.argv.slice(1);fs.symlinkSync(target,link,'junction')")
            .arg(&target)
            .arg(&link)
            .output();
    let supported = matches!(&output, Ok(out) if out.status.success());
    if !supported {
        let detail = match &output {
            Ok(out) => String::from_utf8_lossy(&out.stderr).trim().to_string(),
            Err(error) => error.to_string(),
        };
        report_missing_junction(detail.lines().next().unwrap_or("<无输出>"));
    }
    let _ = std::fs::remove_dir_all(&link);
    let _ = std::fs::remove_dir_all(&target);
    supported
}

/// 记录/强制 junction 前置缺失。`TEACELL_REQUIRE_JUNCTION_TESTS=1` 时直接失败。
#[cfg(windows)]
fn report_missing_junction(detail: &str) {
    const REQUIRE: &str = "TEACELL_REQUIRE_JUNCTION_TESTS";
    let required = std::env::var(REQUIRE)
        .map(|value| matches!(value.trim(), "1" | "on" | "true" | "yes"))
        .unwrap_or(false);
    if required {
        panic!(
                "当前环境不允许创建 junction（reparse point），但已设置 {REQUIRE}=1 要求这些用例真实执行：{detail}\n\
                 交付验收需在具备 SeCreateSymbolicLinkPrivilege 的机器上运行，或去掉该变量以允许跳过（跳过必须写入验收记录）。"
            );
    }
    eprintln!(
        "跳过：当前环境不允许创建 junction（reparse point），无法构造该用例的前置条件：{detail}\n\
             （该跳过需写入验收记录；设置 {REQUIRE}=1 可把跳过变成失败）"
    );
}

#[test]
fn agent_directory_symlink_is_rejected_before_following_or_writing() {
    let directory = tempfile::tempdir().unwrap();
    let outside = directory.path().join("outside");
    let agent_dir = directory.path().join("agent-runtime");
    let package_root = directory.path().join("package");
    std::fs::create_dir(&outside).unwrap();
    std::fs::create_dir(&package_root).unwrap();

    #[cfg(windows)]
    {
        let repository = std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .expect("crates directory")
            .parent()
            .expect("repository root")
            .to_path_buf();
        if !junction_supported(&repository) {
            return;
        }
        let node = repository
            .join("artifacts")
            .join("agent-runtime")
            .join("node-v24.19.0-win-x64")
            .join("node.exe");
        let output = std::process::Command::new(node)
                .arg("-e")
                .arg("const fs=require('node:fs');const [target,link]=process.argv.slice(1);fs.symlinkSync(target,link,'junction')")
                .arg(&outside)
                .arg(&agent_dir)
                .output()
                .unwrap();
        assert!(
            output.status.success(),
            "the bundled Node runtime should create a temp junction: {}",
            String::from_utf8_lossy(&output.stderr)
        );
    }
    #[cfg(unix)]
    std::os::unix::fs::symlink(&outside, &agent_dir).unwrap();

    let error = resolve_agent_directory(&agent_dir, &std::fs::canonicalize(package_root).unwrap())
        .unwrap_err();
    assert_eq!(error.code(), "UNSUPPORTED");
    assert_eq!(std::fs::read_dir(outside).unwrap().count(), 0);
}

#[test]
fn late_events_are_accepted_only_for_the_current_conversation_and_run() {
    let active = Mutex::new(Some(ActiveRun {
        conversation_id: "conversation_current_1234".to_string(),
        run_id: "run_current_1234567890".to_string(),
    }));
    assert!(is_active_run(
        &active,
        "conversation_current_1234",
        "run_current_1234567890"
    ));
    assert!(!is_active_run(
        &active,
        "conversation_previous_1234",
        "run_current_1234567890"
    ));
    assert!(!is_active_run(
        &active,
        "conversation_current_1234",
        "run_previous_1234567890"
    ));
    *active.lock().unwrap() = None;
    assert!(!is_active_run(
        &active,
        "conversation_current_1234",
        "run_current_1234567890"
    ));
}
