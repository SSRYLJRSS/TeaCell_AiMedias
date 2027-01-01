//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use std::sync::Arc;
use teacell_core::contracts::agent::ResourceRef;
use teacell_core::contracts::caller::CallerContext;
use teacell_core::error::AppResult;
use teacell_core::services::authorization::{self, TrustedAdapterIdentity};
use teacell_core::services::selections::{self, SelectionPage, SelectionSummary, SelectionView};
use teacell_core::state::AppState;

#[tauri::command]
pub fn snapshot_selection(
    state: tauri::State<'_, Arc<AppState>>,
    query: String,
    asset_ids: Vec<i64>,
    total: i64,
) -> AppResult<SelectionView> {
    teacell_core::usecases::selections_cmd::snapshot_selection(
        state.inner().clone(),
        query,
        asset_ids,
        total,
    )
}

#[tauri::command]
pub fn summary_selection(
    state: tauri::State<'_, Arc<AppState>>,
    selection_ref: ResourceRef,
) -> AppResult<SelectionSummary> {
    teacell_core::usecases::selections_cmd::summary_selection(state.inner().clone(), selection_ref)
}

#[tauri::command]
pub fn page_selection(
    state: tauri::State<'_, Arc<AppState>>,
    selection_ref: ResourceRef,
    offset: u32,
    limit: u32,
) -> AppResult<SelectionPage> {
    teacell_core::usecases::selections_cmd::page_selection(
        state.inner().clone(),
        selection_ref,
        offset,
        limit,
    )
}
