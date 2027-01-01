//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use std::sync::Arc;
use teacell_core::db::ai_connections;
use teacell_core::db::settings;
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::credentials;
use teacell_core::services::ollama_runtime;
use teacell_core::state::AppState;
use teacell_core::usecases::ai_connections_cmd::{
    AiConnectionView, SuperSearchServiceResolutionView,
};

#[tauri::command]
pub async fn list_ai_connections(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<Vec<AiConnectionView>> {
    teacell_core::usecases::ai_connections_cmd::list_ai_connections(state.inner().clone()).await
}

#[tauri::command]
pub async fn save_ai_connection(
    state: tauri::State<'_, Arc<AppState>>,
    id: String,
    name: String,
    deployment: String,
    protocol: String,
    base_url: String,
    model: String,
    api_key: Option<String>,
    max_concurrency: Option<i64>,
    requests_per_minute: Option<i64>,
    requests_per_hour: Option<i64>,
) -> AppResult<AiConnectionView> {
    teacell_core::usecases::ai_connections_cmd::save_ai_connection(
        state.inner().clone(),
        id,
        name,
        deployment,
        protocol,
        base_url,
        model,
        api_key,
        max_concurrency,
        requests_per_minute,
        requests_per_hour,
    )
    .await
}

#[tauri::command]
pub async fn delete_ai_connection(
    state: tauri::State<'_, Arc<AppState>>,
    id: String,
) -> AppResult<()> {
    teacell_core::usecases::ai_connections_cmd::delete_ai_connection(state.inner().clone(), id)
        .await
}

#[tauri::command]
pub fn set_ai_usage_binding(
    state: tauri::State<'_, Arc<AppState>>,
    usage: String,
    connection_id: Option<String>,
) -> AppResult<()> {
    teacell_core::usecases::ai_connections_cmd::set_ai_usage_binding(
        state.inner().clone(),
        usage,
        connection_id,
    )
}

#[tauri::command]
pub async fn get_super_search_service_resolution(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<SuperSearchServiceResolutionView> {
    teacell_core::usecases::ai_connections_cmd::get_super_search_service_resolution(
        state.inner().clone(),
    )
    .await
}

#[tauri::command]
pub fn get_ai_usage_bindings(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<std::collections::HashMap<String, Option<String>>> {
    teacell_core::usecases::ai_connections_cmd::get_ai_usage_bindings(state.inner().clone())
}

#[tauri::command]
pub fn get_legacy_active_profile(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<Option<String>> {
    teacell_core::usecases::ai_connections_cmd::get_legacy_active_profile(state.inner().clone())
}

#[tauri::command]
pub async fn test_ai_connection(
    state: tauri::State<'_, Arc<AppState>>,
    connection_id: String,
) -> AppResult<teacell_core::services::ai_cloud::AiConnectionTestResult> {
    teacell_core::usecases::ai_connections_cmd::test_ai_connection(
        state.inner().clone(),
        connection_id,
    )
    .await
}

#[tauri::command]
pub async fn discover_ai_models(
    state: tauri::State<'_, Arc<AppState>>,
    connection_id: Option<String>,
    deployment: Option<String>,
    protocol: Option<String>,
    base_url: Option<String>,
    api_key: Option<String>,
) -> AppResult<Vec<String>> {
    teacell_core::usecases::ai_connections_cmd::discover_ai_models(
        state.inner().clone(),
        connection_id,
        deployment,
        protocol,
        base_url,
        api_key,
    )
    .await
}
