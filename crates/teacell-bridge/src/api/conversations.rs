//! Thin FRB command wrappers for the `conversations` domain.
//!
//! Every function forwards directly to `teacell_core::usecases::*` (no command body is
//! re-implemented here). Arguments and results use canonical serde JSON so the wire
//! contract stays identical to the former Tauri IPC DTOs.

use crate::error::BridgeError;

/// Bridges `teacell_core::usecases::conversations_cmd::create_conversation`.
pub fn create_conversation(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        title: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::conversations_cmd::create_conversation(__state, __args.title);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::conversations_cmd::list_conversations`.
pub fn list_conversations(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        include_archived: Option<bool>,
        query: Option<String>,
        limit: Option<i64>,
        offset: Option<i64>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::conversations_cmd::list_conversations(
        __state,
        __args.include_archived,
        __args.query,
        __args.limit,
        __args.offset,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::conversations_cmd::get_conversation`.
pub fn get_conversation(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        conversation_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::conversations_cmd::get_conversation(
        __state,
        __args.conversation_ref,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::conversations_cmd::rename_conversation`.
pub fn rename_conversation(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        conversation_ref: teacell_core::contracts::agent::ResourceRef,
        title: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::conversations_cmd::rename_conversation(
        __state,
        __args.conversation_ref,
        __args.title,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::conversations_cmd::set_conversation_archived`.
pub fn set_conversation_archived(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        conversation_ref: teacell_core::contracts::agent::ResourceRef,
        archived: bool,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::conversations_cmd::set_conversation_archived(
        __state,
        __args.conversation_ref,
        __args.archived,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::conversations_cmd::delete_conversation`.
pub fn delete_conversation(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        conversation_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::conversations_cmd::delete_conversation(
        __state,
        __args.conversation_ref,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::conversations_cmd::set_conversation_pinned`.
pub fn set_conversation_pinned(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        conversation_ref: teacell_core::contracts::agent::ResourceRef,
        pinned: bool,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::conversations_cmd::set_conversation_pinned(
        __state,
        __args.conversation_ref,
        __args.pinned,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::conversations_cmd::touch_conversation_activity`.
pub fn touch_conversation_activity(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        conversation_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::conversations_cmd::touch_conversation_activity(
        __state,
        __args.conversation_ref,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::conversations_cmd::save_conversation_draft`.
pub fn save_conversation_draft(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        conversation_ref: teacell_core::contracts::agent::ResourceRef,
        kind: String,
        payload: serde_json::Value,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::conversations_cmd::save_conversation_draft(
        __state,
        __args.conversation_ref,
        __args.kind,
        __args.payload,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::conversations_cmd::attach_conversation_asset`.
pub fn attach_conversation_asset(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        conversation_ref: teacell_core::contracts::agent::ResourceRef,
        asset_id: i64,
        display_name: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::conversations_cmd::attach_conversation_asset(
        __state,
        __args.conversation_ref,
        __args.asset_id,
        __args.display_name,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::conversations_cmd::link_conversation`.
pub fn link_conversation(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        conversation_ref: teacell_core::contracts::agent::ResourceRef,
        kind: String,
        reference: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::conversations_cmd::link_conversation(
        __state,
        __args.conversation_ref,
        __args.kind,
        __args.reference,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::conversations_cmd::get_conversation_work`.
pub fn get_conversation_work(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        conversation_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::conversations_cmd::get_conversation_work(
        __state,
        __args.conversation_ref,
    );
    crate::support::encode_result(__result)
}
