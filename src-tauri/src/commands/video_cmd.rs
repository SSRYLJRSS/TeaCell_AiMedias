//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use std::sync::atomic::AtomicBool;
use std::sync::Arc;
use teacell_core::db::video_proxy::VideoProxy;
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::{video, video_proxy};
use teacell_core::state::AppState;

#[tauri::command]
pub async fn ensure_video_proxy(
    state: tauri::State<'_, Arc<AppState>>,
    asset_id: i64,
    variant: Option<String>,
) -> AppResult<VideoProxy> {
    teacell_core::usecases::video_cmd::ensure_video_proxy(state.inner().clone(), asset_id, variant)
        .await
}

#[tauri::command]
pub fn get_video_proxy_status(
    state: tauri::State<'_, Arc<AppState>>,
    asset_id: i64,
    variant: Option<String>,
) -> AppResult<Option<VideoProxy>> {
    teacell_core::usecases::video_cmd::get_video_proxy_status(
        state.inner().clone(),
        asset_id,
        variant,
    )
}

#[tauri::command]
pub fn cancel_video_proxy(
    state: tauri::State<'_, Arc<AppState>>,
    asset_id: i64,
    variant: Option<String>,
) -> AppResult<()> {
    teacell_core::usecases::video_cmd::cancel_video_proxy(state.inner().clone(), asset_id, variant)
}

#[tauri::command]
pub fn clear_video_proxy(state: tauri::State<'_, Arc<AppState>>, asset_id: i64) -> AppResult<()> {
    teacell_core::usecases::video_cmd::clear_video_proxy(state.inner().clone(), asset_id)
}

#[tauri::command]
pub fn video_proxy_cache_stats(state: tauri::State<'_, Arc<AppState>>) -> AppResult<(i64, u64)> {
    teacell_core::usecases::video_cmd::video_proxy_cache_stats(state.inner().clone())
}

#[tauri::command]
pub fn clear_all_video_proxies(state: tauri::State<'_, Arc<AppState>>) -> AppResult<u64> {
    teacell_core::usecases::video_cmd::clear_all_video_proxies(state.inner().clone())
}
