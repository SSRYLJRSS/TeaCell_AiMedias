//! Thin FRB command wrappers for the `import` domain.
//!
//! Every function forwards directly to `teacell_core::usecases::*` (no command body is
//! re-implemented here). Arguments and results use canonical serde JSON so the wire
//! contract stays identical to the former Tauri IPC DTOs.

use crate::error::BridgeError;

/// Bridges `teacell_core::usecases::authorization_cmd::pick_directory_grant`.
pub fn pick_directory_grant(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        purpose: String,
        remembered: bool,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::authorization_cmd::pick_directory_grant(
            __host,
            __state,
            __args.purpose,
            __args.remembered,
        ),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::authorization_cmd::list_directory_grants`.
pub fn list_directory_grants(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::authorization_cmd::list_directory_grants(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::authorization_cmd::reissue_directory_grant`.
pub fn reissue_directory_grant(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        grant_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::authorization_cmd::reissue_directory_grant(
        __state,
        __args.grant_ref,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::authorization_cmd::revoke_directory_grant`.
pub fn revoke_directory_grant(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        grant_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::authorization_cmd::revoke_directory_grant(
        __state,
        __args.grant_ref,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::authorization_cmd::revoke_all_directory_grants`.
pub fn revoke_all_directory_grants(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::authorization_cmd::revoke_all_directory_grants(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::authorization_cmd::page_authorized_directory`.
pub fn page_authorized_directory(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        directory_ref: teacell_core::contracts::agent::ResourceRef,
        cursor: Option<u32>,
        limit: Option<u32>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::authorization_cmd::page_authorized_directory(
        __state,
        __args.directory_ref,
        __args.cursor,
        __args.limit,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::import_cmd::inspect_import`.
pub fn inspect_import(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        paths: Vec<String>,
        task_id: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result =
        teacell_core::runtime::block_on(teacell_core::usecases::import_cmd::inspect_import(
            __host,
            __state,
            __args.paths,
            __args.task_id,
        ));
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::import_cmd::preview_rename`.
pub fn preview_rename(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        template: String,
        collection: String,
        orig_stem: String,
        seq: Option<usize>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __result = teacell_core::usecases::import_cmd::preview_rename(
        __args.template,
        __args.collection,
        __args.orig_stem,
        __args.seq,
    );
    crate::support::encode_ok(__result)
}

/// Bridges `teacell_core::usecases::import_cmd::open_file_external`.
pub fn open_file_external(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        path: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result =
        teacell_core::usecases::import_cmd::open_file_external(__host, __state, __args.path);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::import_cmd::prepare_import`.
pub fn prepare_import(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        task_id: teacell_core::contracts::agent::ResourceRef,
        request: teacell_core::services::import_prepare::PrepareImportRequest,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result =
        teacell_core::runtime::block_on(teacell_core::usecases::import_cmd::prepare_import(
            __host,
            __state,
            __args.task_id,
            __args.request,
        ));
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::import_cmd::cancel_prepare_import`.
pub fn cancel_prepare_import(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        task_id: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::import_cmd::cancel_prepare_import(__state, __args.task_id);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::import_cmd::get_import_plan`.
pub fn get_import_plan(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        plan_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::import_cmd::get_import_plan(__state, __args.plan_ref);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::import_cmd::get_import_plan_preview_paths`.
pub fn get_import_plan_preview_paths(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        plan_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::import_cmd::get_import_plan_preview_paths(__state, __args.plan_ref);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::import_cmd::get_import_result`.
pub fn get_import_result(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        operation_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::import_cmd::get_import_result(__state, __args.operation_ref),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::import_cmd::get_import_result_assets`.
pub fn get_import_result_assets(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        operation_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::import_cmd::get_import_result_assets(__state, __args.operation_ref),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::import_cmd::verify_import_plan`.
pub fn verify_import_plan(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        plan_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::import_cmd::verify_import_plan(__state, __args.plan_ref),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::import_cmd::confirm_import`.
pub fn confirm_import(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        plan_ref: teacell_core::contracts::agent::ResourceRef,
        idempotency_key: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result =
        teacell_core::runtime::block_on(teacell_core::usecases::import_cmd::confirm_import(
            __host,
            __state,
            __args.plan_ref,
            __args.idempotency_key,
        ));
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::import_cmd::pick_files`.
pub fn pick_files(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        title: Option<String>,
        extensions: Option<Vec<String>>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __host = crate::runtime::require_host();
    let __result =
        teacell_core::usecases::import_cmd::pick_files(__host, __args.title, __args.extensions);
    crate::support::encode_ok(__result)
}

/// Bridges `teacell_core::usecases::legacy_assets_cmd::list_legacy_assets`.
pub fn list_legacy_assets(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        after_asset_id: i64,
        limit: usize,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::legacy_assets_cmd::list_legacy_assets(
        __state,
        __args.after_asset_id,
        __args.limit,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::legacy_assets_cmd::list_unlinked_legacy_assets`.
pub fn list_unlinked_legacy_assets(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        after_asset_id: i64,
        limit: usize,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::legacy_assets_cmd::list_unlinked_legacy_assets(
        __state,
        __args.after_asset_id,
        __args.limit,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::legacy_assets_cmd::prepare_legacy_unlink`.
pub fn prepare_legacy_unlink(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_id: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::legacy_assets_cmd::prepare_legacy_unlink(__state, __args.asset_id);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::legacy_assets_cmd::prepare_legacy_copy_back`.
pub fn prepare_legacy_copy_back(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_id: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::legacy_assets_cmd::prepare_legacy_copy_back(
            __host,
            __state,
            __args.asset_id,
        ),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::legacy_assets_cmd::cancel_legacy_asset_resolution`.
pub fn cancel_legacy_asset_resolution(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        resolution_id: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::legacy_assets_cmd::cancel_legacy_asset_resolution(
        __state,
        __args.resolution_id,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::legacy_assets_cmd::confirm_legacy_asset_resolution`.
pub fn confirm_legacy_asset_resolution(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        resolution_id: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::legacy_assets_cmd::confirm_legacy_asset_resolution(
            __state,
            __args.resolution_id,
        ),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::legacy_assets_cmd::reopen_unlinked_legacy_asset`.
pub fn reopen_unlinked_legacy_asset(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_id: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::legacy_assets_cmd::reopen_unlinked_legacy_asset(
        __state,
        __args.asset_id,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::legacy_assets_cmd::prepare_legacy_unlink_batch`.
pub fn prepare_legacy_unlink_batch(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_ids: Vec<i64>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::legacy_assets_cmd::prepare_legacy_unlink_batch(
        __state,
        __args.asset_ids,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::legacy_assets_cmd::prepare_legacy_copy_back_batch`.
pub fn prepare_legacy_copy_back_batch(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_ids: Vec<i64>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::legacy_assets_cmd::prepare_legacy_copy_back_batch(
            __host,
            __state,
            __args.asset_ids,
        ),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::legacy_assets_cmd::confirm_legacy_resolutions_batch`.
pub fn confirm_legacy_resolutions_batch(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        resolutions: Vec<teacell_core::contracts::agent::ResourceRef>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::legacy_assets_cmd::confirm_legacy_resolutions_batch(
            __state,
            __args.resolutions,
        ),
    );
    crate::support::encode_result(__result)
}
