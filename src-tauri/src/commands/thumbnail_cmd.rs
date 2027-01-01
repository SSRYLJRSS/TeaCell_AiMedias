//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use std::sync::Arc;
use teacell_core::db::assets;
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::preview::PreviewService;
use teacell_core::services::thumbnail::ThumbnailService;
use teacell_core::state::AppState;

#[tauri::command]
pub async fn get_thumbnail(
    state: tauri::State<'_, Arc<AppState>>,
    asset_id: i64,
    kind: String,
    size: Option<u32>,
) -> AppResult<String> {
    teacell_core::usecases::thumbnail_cmd::get_thumbnail(
        state.inner().clone(),
        asset_id,
        kind,
        size,
    )
    .await
}

#[tauri::command]
pub async fn get_preview(
    state: tauri::State<'_, Arc<AppState>>,
    path: String,
) -> AppResult<Option<String>> {
    teacell_core::usecases::thumbnail_cmd::get_preview(state.inner().clone(), path).await
}

#[tauri::command]
pub fn clear_thumbnail_cache(
    state: tauri::State<'_, Arc<AppState>>,
    kind: Option<String>,
) -> AppResult<()> {
    teacell_core::usecases::thumbnail_cmd::clear_thumbnail_cache(state.inner().clone(), kind)
}
