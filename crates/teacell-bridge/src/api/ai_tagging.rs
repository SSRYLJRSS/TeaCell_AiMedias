//! Thin FRB command wrappers for the `ai_tagging` domain.
//!
//! Every function forwards directly to `teacell_core::usecases::*` (no command body is
//! re-implemented here). Arguments and results use canonical serde JSON so the wire
//! contract stays identical to the former Tauri IPC DTOs.

use crate::error::BridgeError;

/// Bridges `teacell_core::usecases::ai_cmd::ai_create_batch`.
pub fn ai_create_batch(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_ids: Vec<i64>,
        mode: String,
        retag_mode: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::ai_cmd::ai_create_batch(
        __state,
        __args.asset_ids,
        __args.mode,
        __args.retag_mode,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_cmd::ai_prepare_batch`.
pub fn ai_prepare_batch(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        batch_id: i64,
        limit: Option<u32>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::ai_cmd::ai_prepare_batch(__state, __args.batch_id, __args.limit);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_cmd::ai_prepare_import_batch`.
pub fn ai_prepare_import_batch(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        source_operation_id: teacell_core::contracts::agent::ResourceRef,
        source_step_id: teacell_core::contracts::agent::ResourceRef,
        included_duplicate_item_ids: Vec<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::ai_cmd::ai_prepare_import_batch(
        __state,
        __args.source_operation_id,
        __args.source_step_id,
        __args.included_duplicate_item_ids,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_cmd::ai_submit_tagging_plan`.
pub fn ai_submit_tagging_plan(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        plan_ref: teacell_core::contracts::agent::ResourceRef,
        idempotency_key: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::ai_cmd::ai_submit_tagging_plan(
        __state,
        __args.plan_ref,
        __args.idempotency_key,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_cmd::ai_start_tagging`.
pub fn ai_start_tagging(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        operation_id: teacell_core::contracts::agent::ResourceRef,
        step_id: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result =
        teacell_core::runtime::block_on(teacell_core::usecases::ai_cmd::ai_start_tagging(
            __host,
            __state,
            __args.operation_id,
            __args.step_id,
        ));
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_cmd::ai_cancel_batch`.
pub fn ai_cancel_batch(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        batch_id: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::ai_cmd::ai_cancel_batch(__state, __args.batch_id);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_cmd::ai_list_batches`.
pub fn ai_list_batches(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::ai_cmd::ai_list_batches(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_cmd::ai_list_suggestions`.
pub fn ai_list_suggestions(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        batch_id: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::ai_cmd::ai_list_suggestions(__state, __args.batch_id);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_cmd::ai_list_suggestion_items`.
pub fn ai_list_suggestion_items(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        suggestion_id: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::ai_cmd::ai_list_suggestion_items(__state, __args.suggestion_id);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_cmd::ai_list_new_word_candidates`.
pub fn ai_list_new_word_candidates(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::ai_cmd::ai_list_new_word_candidates(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_cmd::ai_decide_suggestion_item`.
pub fn ai_decide_suggestion_item(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        item_id: i64,
        decision: String,
        replacement_tag_id: Option<i64>,
        replacement_name: Option<String>,
        reason: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::ai_cmd::ai_decide_suggestion_item(
        __state,
        __args.item_id,
        __args.decision,
        __args.replacement_tag_id,
        __args.replacement_name,
        __args.reason,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_cmd::ai_confirm_suggestion`.
pub fn ai_confirm_suggestion(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        id: i64,
        tags: teacell_core::db::ai::CategorizedTags,
        description: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::ai_cmd::ai_confirm_suggestion(
        __state,
        __args.id,
        __args.tags,
        __args.description,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_cmd::ai_restore_suggestion`.
pub fn ai_restore_suggestion(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        id: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::ai_cmd::ai_restore_suggestion(__state, __args.id);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_cmd::ai_reject_suggestion`.
pub fn ai_reject_suggestion(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        id: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::ai_cmd::ai_reject_suggestion(__state, __args.id);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_cmd::ai_apply_tags`.
pub fn ai_apply_tags(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_ids: Vec<i64>,
        tags: teacell_core::db::ai::CategorizedTags,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::ai_cmd::ai_apply_tags(__state, __args.asset_ids, __args.tags);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_cmd::ai_confirm_all`.
pub fn ai_confirm_all(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        batch_id: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::ai_cmd::ai_confirm_all(__state, __args.batch_id);
    crate::support::encode_result(__result)
}
