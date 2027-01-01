//! Thin FRB command wrappers for the `bootstrap` domain.
//!
//! Every function forwards directly to `teacell_core::usecases::*` (no command body is
//! re-implemented here). Arguments and results use canonical serde JSON so the wire
//! contract stays identical to the former Tauri IPC DTOs.

use crate::error::BridgeError;

/// Bridges `teacell_core::usecases::observability_cmd::log_frontend`.
pub fn log_frontend(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        level: String,
        message: String,
        context: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    teacell_core::usecases::observability_cmd::log_frontend(
        __args.level,
        __args.message,
        __args.context,
    );
    crate::support::encode_ok(())
}

/// Bridges `teacell_core::usecases::observability_cmd::export_diagnostics`.
pub fn export_diagnostics(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        target: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::observability_cmd::export_diagnostics(__state, __args.target),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::platform_cmd::get_platform_capabilities`.
pub fn get_platform_capabilities(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __result = teacell_core::usecases::platform_cmd::get_platform_capabilities();
    crate::support::encode_result(__result)
}

/// Starts the bridge runtime through `teacell_core::bootstrap` and the native
/// `CoreHost` (resource_dir / emitter / fatal notifier / dialogs / opener).
pub fn bootstrap() -> Result<String, BridgeError> {
    crate::runtime::bootstrap()
}

/// Starts the bridge runtime in an explicit data directory (isolated tests and
/// development runs). Production startup calls [`bootstrap`].
pub fn bootstrap_with_data_dir(data_dir: String) -> Result<String, BridgeError> {
    crate::runtime::bootstrap_with_data_dir(std::path::PathBuf::from(data_dir))
}

/// Stops owned background services (including the Agent Host Node child),
/// closes event streams and releases the runtime. Idempotent; safe to await
/// from the window-close path (`AppLifecycleContract.shutdown`).
pub fn shutdown() -> Result<String, BridgeError> {
    crate::runtime::shutdown()
}
