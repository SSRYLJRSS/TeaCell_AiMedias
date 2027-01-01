//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use serde::Serialize;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use teacell_core::db::assets;
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::media_refill;
use teacell_core::state::AppState;
use teacell_core::usecases::media_cmd::{PaletteRescanResult, RescanResult};

#[tauri::command]
pub async fn rescan_asset_metadata(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    ids: Option<Vec<i64>>,
    scope: Option<String>,
) -> AppResult<RescanResult> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::media_cmd::rescan_asset_metadata(
        host,
        state.inner().clone(),
        ids,
        scope,
    )
    .await
}

#[tauri::command]
pub async fn rescan_asset_palette(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    ids: Option<Vec<i64>>,
    scope: Option<String>,
) -> AppResult<PaletteRescanResult> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::media_cmd::rescan_asset_palette(host, state.inner().clone(), ids, scope)
        .await
}

#[tauri::command]
pub async fn rescan_palette_colors(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<i64> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::media_cmd::rescan_palette_colors(host, state.inner().clone()).await
}

#[tauri::command]
pub async fn rescan_asset_geo_taken(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    ids: Option<Vec<i64>>,
    scope: Option<String>,
) -> AppResult<RescanResult> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::media_cmd::rescan_asset_geo_taken(
        host,
        state.inner().clone(),
        ids,
        scope,
    )
    .await
}

#[tauri::command]
pub async fn rescan_image_dimensions(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    ids: Option<Vec<i64>>,
    scope: Option<String>,
) -> AppResult<RescanResult> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::media_cmd::rescan_image_dimensions(
        host,
        state.inner().clone(),
        ids,
        scope,
    )
    .await
}

#[tauri::command]
pub fn get_palette_status(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<assets::PaletteStatus> {
    teacell_core::usecases::media_cmd::get_palette_status(state.inner().clone())
}

#[tauri::command]
pub async fn rescan_asset_phash(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    ids: Option<Vec<i64>>,
    scope: Option<String>,
) -> AppResult<RescanResult> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::media_cmd::rescan_asset_phash(host, state.inner().clone(), ids, scope)
        .await
}

#[tauri::command]
pub fn get_asset_palette_patches(
    state: tauri::State<'_, Arc<AppState>>,
    ids: Vec<i64>,
) -> AppResult<Vec<assets::AssetPalettePatch>> {
    teacell_core::usecases::media_cmd::get_asset_palette_patches(state.inner().clone(), ids)
}

#[tauri::command]
pub fn cancel_media_refill(state: tauri::State<'_, Arc<AppState>>) -> AppResult<()> {
    teacell_core::usecases::media_cmd::cancel_media_refill(state.inner().clone())
}
