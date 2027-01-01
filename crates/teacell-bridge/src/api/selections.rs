//! Thin FRB command wrappers for the `selections` domain.
//!
//! Every function forwards directly to `teacell_core::usecases::*` (no command body is
//! re-implemented here). Arguments and results use canonical serde JSON so the wire
//! contract stays identical to the former Tauri IPC DTOs.

use crate::error::BridgeError;

/// Bridges `teacell_core::usecases::export_cmd::export_local_files`.
pub fn export_local_files(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_ids: Vec<i64>,
        directory_ref: String,
        mode: String,
        layout: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result =
        teacell_core::runtime::block_on(teacell_core::usecases::export_cmd::export_local_files(
            __host,
            __state,
            __args.asset_ids,
            __args.directory_ref,
            __args.mode,
            __args.layout,
        ));
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::export_cmd::list_export_tasks`.
pub fn list_export_tasks(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::export_cmd::list_export_tasks(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::export_cmd::export_report`.
pub fn export_report(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        task_id: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::export_cmd::export_report(__state, __args.task_id);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::export_cmd::export_csv_manifest`.
pub fn export_csv_manifest(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_ids: Vec<i64>,
        directory_ref: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::export_cmd::export_csv_manifest(
        __state,
        __args.asset_ids,
        __args.directory_ref,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::export_cmd::cancel_export`.
pub fn cancel_export(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        task_id: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::export_cmd::cancel_export(__state, __args.task_id);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::move_cmd::list_move_targets`.
pub fn list_move_targets(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::move_cmd::list_move_targets(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::move_cmd::move_assets`.
pub fn move_assets(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_ids: Vec<i64>,
        collection_ref: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(teacell_core::usecases::move_cmd::move_assets(
        __state,
        __args.asset_ids,
        __args.collection_ref,
    ));
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::selections_cmd::snapshot_selection`.
pub fn snapshot_selection(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        query: String,
        asset_ids: Vec<i64>,
        total: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::selections_cmd::snapshot_selection(
        __state,
        __args.query,
        __args.asset_ids,
        __args.total,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::selections_cmd::summary_selection`.
pub fn summary_selection(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        selection_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::selections_cmd::summary_selection(__state, __args.selection_ref);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::selections_cmd::page_selection`.
pub fn page_selection(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        selection_ref: teacell_core::contracts::agent::ResourceRef,
        offset: u32,
        limit: u32,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::selections_cmd::page_selection(
        __state,
        __args.selection_ref,
        __args.offset,
        __args.limit,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::trash_cmd::list_trash`.
pub fn list_trash(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::trash_cmd::list_trash(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::trash_cmd::trash_retention`.
pub fn trash_retention(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        ids: Vec<i64>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::trash_cmd::trash_retention(__state, __args.ids);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::trash_cmd::restore_assets`.
pub fn restore_assets(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_ids: Vec<i64>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::trash_cmd::restore_assets(__state, __args.asset_ids),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::trash_cmd::empty_trash`.
pub fn empty_trash(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_ids: Vec<i64>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(teacell_core::usecases::trash_cmd::empty_trash(
        __state,
        __args.asset_ids,
    ));
    crate::support::encode_result(__result)
}
