//! Thin FRB command wrappers for the `library_maintenance` domain.
//!
//! Every function forwards directly to `teacell_core::usecases::*` (no command body is
//! re-implemented here). Arguments and results use canonical serde JSON so the wire
//! contract stays identical to the former Tauri IPC DTOs.

use crate::error::BridgeError;

/// Bridges `teacell_core::usecases::library_maintenance_cmd::preflight_library_migration`.
pub fn preflight_library_migration(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        target_root: String,
        kind: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::library_maintenance_cmd::preflight_library_migration(
        __state,
        __args.target_root,
        __args.kind,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::library_maintenance_cmd::library_task_impact`.
pub fn library_task_impact(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::library_maintenance_cmd::library_task_impact(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::library_maintenance_cmd::start_library_migration`.
pub fn start_library_migration(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        target_root: String,
        kind: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::library_maintenance_cmd::start_library_migration(
            __state,
            __args.target_root,
            __args.kind,
        ),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::library_maintenance_cmd::cancel_library_migration`.
pub fn cancel_library_migration(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        target_root: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::library_maintenance_cmd::cancel_library_migration(
        __state,
        __args.target_root,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::library_maintenance_cmd::library_maintenance_status`.
pub fn library_maintenance_status(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::library_maintenance_cmd::library_maintenance_status(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::library_maintenance_cmd::library_migration_report`.
pub fn library_migration_report(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        run_id: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::library_maintenance_cmd::library_migration_report(
        __state,
        __args.run_id,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::library_maintenance_cmd::resume_library_migration`.
pub fn resume_library_migration(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::library_maintenance_cmd::resume_library_migration(__state),
    );
    crate::support::encode_result(__result)
}
