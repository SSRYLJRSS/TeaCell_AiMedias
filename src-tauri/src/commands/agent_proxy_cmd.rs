//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use std::sync::Arc;
use teacell_core::db::settings;
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::agent_runtime::gateway_http::validate_agent_proxy_url;
use teacell_core::services::agent_runtime::AgentModelProxyView;
use teacell_core::state::AppState;

#[tauri::command]
pub fn get_agent_model_proxy(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<AgentModelProxyView> {
    teacell_core::usecases::agent_proxy_cmd::get_agent_model_proxy(state.inner().clone())
}

#[tauri::command]
pub fn set_agent_model_proxy(
    state: tauri::State<'_, Arc<AppState>>,
    proxy: Option<String>,
) -> AppResult<AgentModelProxyView> {
    teacell_core::usecases::agent_proxy_cmd::set_agent_model_proxy(state.inner().clone(), proxy)
}
