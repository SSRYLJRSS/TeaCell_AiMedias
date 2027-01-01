//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use std::sync::Arc;
use teacell_core::db::reset as db_reset;
use teacell_core::db::settings::{self, Settings};
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::backup_restore;
use teacell_core::state::AppState;
use teacell_core::usecases::assets_cmd;

#[tauri::command]
pub fn get_settings(state: tauri::State<'_, Arc<AppState>>) -> AppResult<Settings> {
    teacell_core::usecases::settings_cmd::get_settings(state.inner().clone())
}

#[tauri::command]
pub fn save_settings(state: tauri::State<'_, Arc<AppState>>, s: Settings) -> AppResult<()> {
    teacell_core::usecases::settings_cmd::save_settings(state.inner().clone(), s)
}

#[tauri::command]
pub fn get_data_dir(state: tauri::State<'_, Arc<AppState>>) -> AppResult<String> {
    teacell_core::usecases::settings_cmd::get_data_dir(state.inner().clone())
}

#[tauri::command]
pub fn open_data_dir(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<()> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::settings_cmd::open_data_dir(host, state.inner().clone())
}

#[tauri::command]
pub fn open_logs_dir(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<()> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::settings_cmd::open_logs_dir(host, state.inner().clone())
}

#[tauri::command]
pub fn open_help_page(app: tauri::AppHandle) -> AppResult<()> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::settings_cmd::open_help_page(host)
}

#[tauri::command]
pub fn get_help_page_url() -> String {
    teacell_core::usecases::settings_cmd::get_help_page_url()
}

#[tauri::command]
pub fn open_project_page(app: tauri::AppHandle) -> AppResult<()> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::settings_cmd::open_project_page(host)
}

#[tauri::command]
pub fn get_project_page_url() -> String {
    teacell_core::usecases::settings_cmd::get_project_page_url()
}

#[tauri::command]
pub fn open_license_page(app: tauri::AppHandle) -> AppResult<()> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::settings_cmd::open_license_page(host)
}

#[tauri::command]
pub fn get_license_page_url() -> String {
    teacell_core::usecases::settings_cmd::get_license_page_url()
}

#[tauri::command]
pub fn open_author_page(app: tauri::AppHandle) -> AppResult<()> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::settings_cmd::open_author_page(host)
}

#[tauri::command]
pub fn get_author_page_url() -> String {
    teacell_core::usecases::settings_cmd::get_author_page_url()
}

#[tauri::command]
pub fn open_feedback_page(app: tauri::AppHandle) -> AppResult<()> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::settings_cmd::open_feedback_page(host)
}

#[tauri::command]
pub fn get_feedback_page_url() -> String {
    teacell_core::usecases::settings_cmd::get_feedback_page_url()
}

#[tauri::command]
pub fn open_agnes_api_key_docs(app: tauri::AppHandle) -> AppResult<()> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::settings_cmd::open_agnes_api_key_docs(host)
}

#[tauri::command]
pub async fn reset_app_data(
    state: tauri::State<'_, Arc<AppState>>,
    selection: db_reset::ResetSelection,
) -> AppResult<db_reset::ResetReport> {
    teacell_core::usecases::settings_cmd::reset_app_data(state.inner().clone(), selection).await
}

#[tauri::command]
pub async fn backup_db(state: tauri::State<'_, Arc<AppState>>, target: String) -> AppResult<()> {
    teacell_core::usecases::settings_cmd::backup_db(state.inner().clone(), target).await
}

#[tauri::command]
pub async fn restore_db(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    source: String,
) -> teacell_core::error::AppResult<()> {
    teacell_core::usecases::settings_cmd::restore_db(state.inner().clone(), source).await?;
    app.restart()
}

#[tauri::command]
pub fn save_file(
    app: tauri::AppHandle,
    title: Option<String>,
    default_path: Option<String>,
    extensions: Option<Vec<String>>,
) -> Option<String> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::settings_cmd::save_file(host, title, default_path, extensions)
}

#[tauri::command]
pub fn pick_folder_for_migration(app: tauri::AppHandle, title: Option<String>) -> Option<String> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::settings_cmd::pick_folder_for_migration(host, title)
}
