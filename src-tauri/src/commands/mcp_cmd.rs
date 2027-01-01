//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use serde_json::Value;
use std::sync::Arc;
use teacell_core::db::mcp_pairings;
use teacell_core::db::settings;
use teacell_core::error::{AppError, AppErrorCode, AppResult};
use teacell_core::services::mcp_bridge::{self, BridgeRuntimeStatus, MAX_SESSIONS};
use teacell_core::state::AppState;

#[tauri::command]
pub fn mcp_bridge_status(state: tauri::State<'_, Arc<AppState>>) -> AppResult<Value> {
    teacell_core::usecases::mcp_cmd::mcp_bridge_status(state.inner().clone())
}

#[tauri::command]
pub fn set_mcp_bridge_enabled(
    state: tauri::State<'_, Arc<AppState>>,
    enabled: bool,
) -> AppResult<Value> {
    teacell_core::usecases::mcp_cmd::set_mcp_bridge_enabled(state.inner().clone(), enabled)
}

#[tauri::command]
pub fn create_mcp_pairing(
    state: tauri::State<'_, Arc<AppState>>,
    label: String,
    capabilities: Vec<String>,
) -> AppResult<Value> {
    teacell_core::usecases::mcp_cmd::create_mcp_pairing(state.inner().clone(), label, capabilities)
}

#[tauri::command]
pub fn update_mcp_pairing(
    state: tauri::State<'_, Arc<AppState>>,
    connection_id: String,
    label: String,
    capabilities: Vec<String>,
) -> AppResult<Value> {
    teacell_core::usecases::mcp_cmd::update_mcp_pairing(
        state.inner().clone(),
        connection_id,
        label,
        capabilities,
    )
}

#[tauri::command]
pub fn revoke_mcp_pairing(
    state: tauri::State<'_, Arc<AppState>>,
    connection_id: String,
) -> AppResult<Value> {
    teacell_core::usecases::mcp_cmd::revoke_mcp_pairing(state.inner().clone(), connection_id)
}
