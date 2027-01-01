//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use std::sync::Arc;
use teacell_core::contracts::agent::{
    OperationState, ProtocolVersion, ResourceRef, SubmitPlanInput,
};
use teacell_core::contracts::caller::CallerContext;
use teacell_core::db::assets::{self, TrashRecord};
use teacell_core::db::libraries::{self, LibraryHealth, LibrarySnapshot};
use teacell_core::db::operations as operations_db;
use teacell_core::db::settings;
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::authorization::{self, TrustedAdapterIdentity};
use teacell_core::services::trash::{self, RestoreExecution, RestoreSummary};
use teacell_core::services::{agent_tools, operations, plans, selections};
use teacell_core::state::AppState;
use teacell_core::usecases::trash_cmd::{EmptyReport, RestoreReport, TrashEntryView};

#[tauri::command]
pub fn list_trash(state: tauri::State<'_, Arc<AppState>>) -> AppResult<Vec<TrashEntryView>> {
    teacell_core::usecases::trash_cmd::list_trash(state.inner().clone())
}

#[tauri::command]
pub fn trash_retention(
    state: tauri::State<'_, Arc<AppState>>,
    ids: Vec<i64>,
) -> AppResult<Vec<TrashEntryView>> {
    teacell_core::usecases::trash_cmd::trash_retention(state.inner().clone(), ids)
}

#[tauri::command]
pub async fn restore_assets(
    state: tauri::State<'_, Arc<AppState>>,
    asset_ids: Vec<i64>,
) -> AppResult<RestoreReport> {
    teacell_core::usecases::trash_cmd::restore_assets(state.inner().clone(), asset_ids).await
}

#[tauri::command]
pub async fn empty_trash(
    state: tauri::State<'_, Arc<AppState>>,
    asset_ids: Vec<i64>,
) -> AppResult<EmptyReport> {
    teacell_core::usecases::trash_cmd::empty_trash(state.inner().clone(), asset_ids).await
}
