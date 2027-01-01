//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use serde::Serialize;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use teacell_core::db::assets::{self, Asset, AssetFilter, AssetPage, MetadataFacet};
use teacell_core::db::dedup::{self, DupGroup};
use teacell_core::db::search_query;
use teacell_core::db::settings;
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::thumbnail::ThumbnailService;
use teacell_core::state::{AppState, Database};
use teacell_core::usecases::assets_cmd::{ContentDescription, DeleteResult};

#[tauri::command]
pub fn list_assets(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    filter: AssetFilter,
) -> AppResult<AssetPage> {
    let page = teacell_core::usecases::assets_cmd::list_assets(state.inner().clone(), filter)?;
    for a in &page.items {
        crate::host::allow_asset(&app, &a.file_path);
    }
    Ok(page)
}

#[tauri::command]
pub fn dedup_scan(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<Vec<DupGroup>> {
    let groups = teacell_core::usecases::assets_cmd::dedup_scan(state.inner().clone())?;
    for g in &groups {
        for a in &g.assets {
            crate::host::allow_asset(&app, &a.file_path);
        }
    }
    Ok(groups)
}

#[tauri::command]
pub async fn dedup_scan_similar(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    threshold: u32,
    exclude_kinship: bool,
) -> AppResult<Vec<DupGroup>> {
    let host = crate::host::core_host(&app);
    let groups = teacell_core::usecases::assets_cmd::dedup_scan_similar(
        host,
        state.inner().clone(),
        threshold,
        exclude_kinship,
    )
    .await?;
    for g in &groups {
        for a in &g.assets {
            crate::host::allow_asset(&app, &a.file_path);
        }
    }
    Ok(groups)
}

#[tauri::command]
pub fn dedup_cancel_scan() -> AppResult<bool> {
    teacell_core::usecases::assets_cmd::dedup_cancel_scan()
}

#[tauri::command]
pub fn list_asset_ids(
    state: tauri::State<'_, Arc<AppState>>,
    filter: AssetFilter,
) -> AppResult<Vec<i64>> {
    teacell_core::usecases::assets_cmd::list_asset_ids(state.inner().clone(), filter)
}

#[tauri::command]
pub fn list_metadata_facets(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<Vec<MetadataFacet>> {
    teacell_core::usecases::assets_cmd::list_metadata_facets(state.inner().clone())
}

#[tauri::command]
pub fn get_numeric_domains(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<Vec<search_query::NumericDomain>> {
    teacell_core::usecases::assets_cmd::get_numeric_domains(state.inner().clone())
}

#[tauri::command]
pub fn get_asset(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    id: i64,
) -> AppResult<Asset> {
    let asset = teacell_core::usecases::assets_cmd::get_asset(state.inner().clone(), id)?;
    crate::host::allow_asset(&app, &asset.file_path);
    Ok(asset)
}

#[tauri::command]
pub async fn delete_assets(
    state: tauri::State<'_, Arc<AppState>>,
    ids: Vec<i64>,
    strategy: String,
) -> AppResult<DeleteResult> {
    teacell_core::usecases::assets_cmd::delete_assets(state.inner().clone(), ids, strategy).await
}

#[tauri::command]
pub fn set_favorite(
    state: tauri::State<'_, Arc<AppState>>,
    ids: Vec<i64>,
    favorite: bool,
) -> AppResult<u64> {
    teacell_core::usecases::assets_cmd::set_favorite(state.inner().clone(), ids, favorite)
}

#[tauri::command]
pub fn set_rating(
    state: tauri::State<'_, Arc<AppState>>,
    ids: Vec<i64>,
    rating: i64,
) -> AppResult<u64> {
    teacell_core::usecases::assets_cmd::set_rating(state.inner().clone(), ids, rating)
}

#[tauri::command]
pub fn set_user_rotation(
    state: tauri::State<'_, Arc<AppState>>,
    ids: Vec<i64>,
    rotation: i64,
) -> AppResult<u64> {
    teacell_core::usecases::assets_cmd::set_user_rotation(state.inner().clone(), ids, rotation)
}

#[tauri::command]
pub fn get_asset_urls(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    ids: Vec<i64>,
) -> AppResult<Vec<String>> {
    let paths = teacell_core::usecases::assets_cmd::get_asset_urls(state.inner().clone(), ids)?;
    for path in &paths {
        crate::host::allow_asset(&app, path);
    }
    Ok(paths)
}

#[tauri::command]
pub fn reveal_in_folder(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    path: String,
) -> AppResult<()> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::assets_cmd::reveal_in_folder(host, state.inner().clone(), path)
}

#[tauri::command]
pub fn list_content_descriptions(
    state: tauri::State<'_, Arc<AppState>>,
    limit: Option<i64>,
) -> AppResult<Vec<ContentDescription>> {
    teacell_core::usecases::assets_cmd::list_content_descriptions(state.inner().clone(), limit)
}
