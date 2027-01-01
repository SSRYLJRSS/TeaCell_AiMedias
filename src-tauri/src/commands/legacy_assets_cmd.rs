//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use std::sync::Arc;
use teacell_core::contracts::agent::ResourceRef;
use teacell_core::contracts::caller::CallerContext;
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::authorization::{self, TrustedAdapterIdentity};
use teacell_core::services::legacy_assets::{
    self, PendingLegacyAssetPage, ResolutionPreview, ResolutionResult,
};
use teacell_core::state::AppState;
use teacell_core::usecases::legacy_assets_cmd::LegacyBatchReport;

#[tauri::command]
pub fn list_legacy_assets(
    state: tauri::State<'_, Arc<AppState>>,
    after_asset_id: i64,
    limit: usize,
) -> AppResult<PendingLegacyAssetPage> {
    teacell_core::usecases::legacy_assets_cmd::list_legacy_assets(
        state.inner().clone(),
        after_asset_id,
        limit,
    )
}

#[tauri::command]
pub fn list_unlinked_legacy_assets(
    state: tauri::State<'_, Arc<AppState>>,
    after_asset_id: i64,
    limit: usize,
) -> AppResult<Vec<teacell_core::db::legacy_assets::PendingLegacyAsset>> {
    teacell_core::usecases::legacy_assets_cmd::list_unlinked_legacy_assets(
        state.inner().clone(),
        after_asset_id,
        limit,
    )
}

#[tauri::command]
pub fn prepare_legacy_unlink(
    state: tauri::State<'_, Arc<AppState>>,
    asset_id: i64,
) -> AppResult<ResolutionPreview> {
    teacell_core::usecases::legacy_assets_cmd::prepare_legacy_unlink(
        state.inner().clone(),
        asset_id,
    )
}

#[tauri::command]
pub async fn prepare_legacy_copy_back(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    asset_id: i64,
) -> AppResult<Option<ResolutionPreview>> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::legacy_assets_cmd::prepare_legacy_copy_back(
        host,
        state.inner().clone(),
        asset_id,
    )
    .await
}

#[tauri::command]
pub fn cancel_legacy_asset_resolution(
    state: tauri::State<'_, Arc<AppState>>,
    resolution_id: ResourceRef,
) -> AppResult<()> {
    teacell_core::usecases::legacy_assets_cmd::cancel_legacy_asset_resolution(
        state.inner().clone(),
        resolution_id,
    )
}

#[tauri::command]
pub async fn confirm_legacy_asset_resolution(
    state: tauri::State<'_, Arc<AppState>>,
    resolution_id: ResourceRef,
) -> AppResult<ResolutionResult> {
    teacell_core::usecases::legacy_assets_cmd::confirm_legacy_asset_resolution(
        state.inner().clone(),
        resolution_id,
    )
    .await
}

#[tauri::command]
pub fn reopen_unlinked_legacy_asset(
    state: tauri::State<'_, Arc<AppState>>,
    asset_id: i64,
) -> AppResult<()> {
    teacell_core::usecases::legacy_assets_cmd::reopen_unlinked_legacy_asset(
        state.inner().clone(),
        asset_id,
    )
}

#[tauri::command]
pub fn prepare_legacy_unlink_batch(
    state: tauri::State<'_, Arc<AppState>>,
    asset_ids: Vec<i64>,
) -> AppResult<LegacyBatchReport> {
    teacell_core::usecases::legacy_assets_cmd::prepare_legacy_unlink_batch(
        state.inner().clone(),
        asset_ids,
    )
}

#[tauri::command]
pub async fn prepare_legacy_copy_back_batch(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    asset_ids: Vec<i64>,
) -> AppResult<LegacyBatchReport> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::legacy_assets_cmd::prepare_legacy_copy_back_batch(
        host,
        state.inner().clone(),
        asset_ids,
    )
    .await
}

#[tauri::command]
pub async fn confirm_legacy_resolutions_batch(
    state: tauri::State<'_, Arc<AppState>>,
    resolutions: Vec<ResourceRef>,
) -> AppResult<LegacyBatchReport> {
    teacell_core::usecases::legacy_assets_cmd::confirm_legacy_resolutions_batch(
        state.inner().clone(),
        resolutions,
    )
    .await
}
