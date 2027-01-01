//! Thin FRB command wrappers for the `agent` domain.
//!
//! Every function forwards directly to `teacell_core::usecases::*` (no command body is
//! re-implemented here). Arguments and results use canonical serde JSON so the wire
//! contract stays identical to the former Tauri IPC DTOs.

use crate::error::BridgeError;

/// Bridges `teacell_core::usecases::agent_host_cmd::agent_host_start`.
pub fn agent_host_start(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        recover_stranded_host: Option<bool>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::agent_host_cmd::agent_host_start(
        __state,
        __args.recover_stranded_host,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::agent_host_cmd::agent_host_open_conversation`.
pub fn agent_host_open_conversation(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        conversation_ref: teacell_core::contracts::agent::ResourceRef,
        mode: String,
        permission: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::agent_host_cmd::agent_host_open_conversation(
        __state,
        __args.conversation_ref,
        __args.mode,
        __args.permission,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::agent_host_cmd::agent_host_send`.
pub fn agent_host_send(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        conversation_ref: teacell_core::contracts::agent::ResourceRef,
        text: String,
        thinking_level: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::agent_host_cmd::agent_host_send(
        __state,
        __args.conversation_ref,
        __args.text,
        __args.thinking_level,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::agent_host_cmd::agent_host_cancel_run`.
pub fn agent_host_cancel_run(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        conversation_ref: teacell_core::contracts::agent::ResourceRef,
        run_id: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::agent_host_cmd::agent_host_cancel_run(
        __state,
        __args.conversation_ref,
        __args.run_id,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::agent_host_cmd::agent_host_close_conversation`.
pub fn agent_host_close_conversation(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        conversation_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::agent_host_cmd::agent_host_close_conversation(
        __state,
        __args.conversation_ref,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::agent_host_cmd::agent_host_conversation_history`.
pub fn agent_host_conversation_history(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        conversation_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::agent_host_cmd::agent_host_conversation_history(
        __state,
        __args.conversation_ref,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::agent_proxy_cmd::get_agent_model_proxy`.
pub fn get_agent_model_proxy(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::agent_proxy_cmd::get_agent_model_proxy(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::agent_proxy_cmd::set_agent_model_proxy`.
pub fn set_agent_model_proxy(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        proxy: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::agent_proxy_cmd::set_agent_model_proxy(__state, __args.proxy);
    crate::support::encode_result(__result)
}
