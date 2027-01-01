//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use teacell_core::error::AppResult;
use teacell_core::services::platform::{self, PlatformCapabilities};
use teacell_core::state::AppState;

#[tauri::command]
pub fn get_platform_capabilities() -> AppResult<PlatformCapabilities> {
    teacell_core::usecases::platform_cmd::get_platform_capabilities()
}
