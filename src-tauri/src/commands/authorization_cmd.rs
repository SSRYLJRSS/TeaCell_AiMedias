//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use std::sync::Arc;
use teacell_core::contracts::agent::ResourceRef;
use teacell_core::contracts::caller::CallerContext;
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::authorization::{
    self, DirectoryGrantView, DirectoryPage, DirectoryPurpose, TrustedAdapterIdentity,
};
use teacell_core::state::AppState;

#[tauri::command]
pub async fn pick_directory_grant(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    purpose: String,
    remembered: bool,
) -> AppResult<Option<DirectoryGrantView>> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::authorization_cmd::pick_directory_grant(
        host,
        state.inner().clone(),
        purpose,
        remembered,
    )
    .await
}

#[tauri::command]
pub fn list_directory_grants(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<Vec<DirectoryGrantView>> {
    teacell_core::usecases::authorization_cmd::list_directory_grants(state.inner().clone())
}

#[tauri::command]
pub fn reissue_directory_grant(
    state: tauri::State<'_, Arc<AppState>>,
    grant_ref: ResourceRef,
) -> AppResult<DirectoryGrantView> {
    teacell_core::usecases::authorization_cmd::reissue_directory_grant(
        state.inner().clone(),
        grant_ref,
    )
}

#[tauri::command]
pub fn revoke_directory_grant(
    state: tauri::State<'_, Arc<AppState>>,
    grant_ref: ResourceRef,
) -> AppResult<()> {
    teacell_core::usecases::authorization_cmd::revoke_directory_grant(
        state.inner().clone(),
        grant_ref,
    )
}

#[tauri::command]
pub fn revoke_all_directory_grants(state: tauri::State<'_, Arc<AppState>>) -> AppResult<()> {
    teacell_core::usecases::authorization_cmd::revoke_all_directory_grants(state.inner().clone())
}

#[tauri::command]
pub fn page_authorized_directory(
    state: tauri::State<'_, Arc<AppState>>,
    directory_ref: ResourceRef,
    cursor: Option<u32>,
    limit: Option<u32>,
) -> AppResult<DirectoryPage> {
    teacell_core::usecases::authorization_cmd::page_authorized_directory(
        state.inner().clone(),
        directory_ref,
        cursor,
        limit,
    )
}
