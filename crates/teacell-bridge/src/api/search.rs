//! Thin FRB command wrappers for the `search` domain.
//!
//! Every function forwards directly to `teacell_core::usecases::*` (no command body is
//! re-implemented here). Arguments and results use canonical serde JSON so the wire
//! contract stays identical to the former Tauri IPC DTOs.

use crate::error::BridgeError;

/// Bridges `teacell_core::usecases::super_search_cmd::ai_parse_search_query`.
pub fn ai_parse_search_query(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        text: String,
        request_id: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::super_search_cmd::ai_parse_search_query(
            __host,
            __state,
            __args.text,
            __args.request_id,
        ),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::super_search_cmd::cancel_ai_search`.
pub fn cancel_ai_search(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        request_id: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result = teacell_core::usecases::super_search_cmd::cancel_ai_search(
        __host,
        __state,
        __args.request_id,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::super_search_cmd::list_assets_by_plan`.
pub fn list_assets_by_plan(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        plan: Option<teacell_core::db::search_plan::SearchPlanV3>,
        offset: Option<i64>,
        limit: Option<i64>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::super_search_cmd::list_assets_by_plan(
        __state,
        __args.plan,
        __args.offset,
        __args.limit,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::super_search_cmd::list_asset_ids_by_plan`.
pub fn list_asset_ids_by_plan(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        plan: Option<teacell_core::db::search_plan::SearchPlanV3>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::super_search_cmd::list_asset_ids_by_plan(__state, __args.plan);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::super_search_cmd::diagnose_search_plan_cmd`.
pub fn diagnose_search_plan_cmd(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        plan: Option<teacell_core::db::search_plan::SearchPlanV3>,
        plan_revision: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::super_search_cmd::diagnose_search_plan_cmd(
        __state,
        __args.plan,
        __args.plan_revision,
    );
    crate::support::encode_result(__result)
}
