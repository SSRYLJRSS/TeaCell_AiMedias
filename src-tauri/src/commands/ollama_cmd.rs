//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use serde::Serialize;
use std::sync::atomic::AtomicBool;
use std::sync::Arc;
use std::time::Duration;
use teacell_core::db::settings as db_settings;
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::ollama_installer as installer;
use teacell_core::services::ollama_runtime::{OllamaRuntimeSnapshot, ServiceOwnership};
use teacell_core::services::ollama_setup::{self, GpuInfo, ModelRec, OllamaStatus, PullProgress};
use teacell_core::state::AppState;
use teacell_core::usecases::ollama_cmd::{HardwareReport, InstallStatus, OllamaStopResult};
use teacell_core::usecases::platform_cmd::require_managed_ollama_supported;

#[tauri::command]
pub async fn ollama_ping(base_url: String) -> AppResult<OllamaStatus> {
    teacell_core::usecases::ollama_cmd::ollama_ping(base_url).await
}

#[tauri::command]
pub async fn ollama_probe_hardware() -> AppResult<HardwareReport> {
    teacell_core::usecases::ollama_cmd::ollama_probe_hardware().await
}

#[tauri::command]
pub async fn ollama_pull(app: tauri::AppHandle, base_url: String, model: String) -> AppResult<()> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::ollama_cmd::ollama_pull(host, base_url, model).await
}

#[tauri::command]
pub fn ollama_open_download_page(app: tauri::AppHandle) -> AppResult<()> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::ollama_cmd::ollama_open_download_page(host)
}

#[tauri::command]
pub async fn ollama_install_status() -> AppResult<InstallStatus> {
    teacell_core::usecases::ollama_cmd::ollama_install_status().await
}

#[tauri::command]
pub async fn ollama_installer_cache_info() -> AppResult<installer::InstallerCacheInfo> {
    teacell_core::usecases::ollama_cmd::ollama_installer_cache_info().await
}

#[tauri::command]
pub fn ollama_list_sources(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<Vec<installer::DownloadSource>> {
    teacell_core::usecases::ollama_cmd::ollama_list_sources(state.inner().clone())
}

#[tauri::command]
pub async fn ollama_probe_sources(
    state: tauri::State<'_, Arc<AppState>>,
    ids: Option<Vec<String>>,
) -> AppResult<Vec<installer::SourceProbe>> {
    teacell_core::usecases::ollama_cmd::ollama_probe_sources(state.inner().clone(), ids).await
}

#[tauri::command]
pub async fn ollama_download_install(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    preferred_source_id: String,
) -> AppResult<()> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::ollama_cmd::ollama_download_install(
        host,
        state.inner().clone(),
        preferred_source_id,
    )
    .await
}

#[tauri::command]
pub fn ollama_cancel_install() -> AppResult<bool> {
    teacell_core::usecases::ollama_cmd::ollama_cancel_install()
}

#[tauri::command]
pub fn ollama_add_custom_source(
    state: tauri::State<'_, Arc<AppState>>,
    label: String,
    url: String,
) -> AppResult<installer::DownloadSource> {
    teacell_core::usecases::ollama_cmd::ollama_add_custom_source(state.inner().clone(), label, url)
}

#[tauri::command]
pub fn ollama_remove_custom_source(
    state: tauri::State<'_, Arc<AppState>>,
    id: String,
) -> AppResult<()> {
    teacell_core::usecases::ollama_cmd::ollama_remove_custom_source(state.inner().clone(), id)
}

#[tauri::command]
pub async fn ollama_remove_installer() -> AppResult<bool> {
    teacell_core::usecases::ollama_cmd::ollama_remove_installer().await
}

#[tauri::command]
pub async fn ollama_list_local_models(
    base_url: String,
) -> AppResult<Vec<ollama_setup::LocalModelInfo>> {
    teacell_core::usecases::ollama_cmd::ollama_list_local_models(base_url).await
}

#[tauri::command]
pub async fn ollama_delete_model(base_url: String, model: String) -> AppResult<()> {
    teacell_core::usecases::ollama_cmd::ollama_delete_model(base_url, model).await
}

#[tauri::command]
pub fn ollama_model_dir() -> AppResult<String> {
    teacell_core::usecases::ollama_cmd::ollama_model_dir()
}

#[tauri::command]
pub fn ollama_open_model_dir(app: tauri::AppHandle) -> AppResult<()> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::ollama_cmd::ollama_open_model_dir(host)
}

#[tauri::command]
pub async fn ollama_start_service(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<OllamaRuntimeSnapshot> {
    teacell_core::usecases::ollama_cmd::ollama_start_service(state.inner().clone()).await
}

#[tauri::command]
pub async fn ollama_runtime_status(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<OllamaRuntimeSnapshot> {
    teacell_core::usecases::ollama_cmd::ollama_runtime_status(state.inner().clone()).await
}

#[tauri::command]
pub async fn ollama_stop_service(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<OllamaStopResult> {
    teacell_core::usecases::ollama_cmd::ollama_stop_service(state.inner().clone()).await
}
