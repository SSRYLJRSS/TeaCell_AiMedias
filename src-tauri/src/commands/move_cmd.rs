//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use std::sync::Arc;
use std::time::{SystemTime, UNIX_EPOCH};
use teacell_core::contracts::agent::{
    OperationState, PrepareMoveInput, ProtocolVersion, ResourceRef, SubmitPlanInput,
};
use teacell_core::contracts::caller::CallerContext;
use teacell_core::db::libraries::{self, LibraryHealth, LibrarySnapshot};
use teacell_core::db::move_journal::{self, MoveJournalEntry};
use teacell_core::db::operations as operations_db;
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::authorization::{self, TrustedAdapterIdentity};
use teacell_core::services::collection_targets::{self, CollectionTarget};
use teacell_core::services::library_move::{self, MoveExecution};
use teacell_core::services::{agent_tools, operations, plans, selections};
use teacell_core::state::AppState;
use teacell_core::usecases::move_cmd::MoveReport;

#[tauri::command]
pub fn list_move_targets(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<Vec<CollectionTarget>> {
    teacell_core::usecases::move_cmd::list_move_targets(state.inner().clone())
}

#[tauri::command]
pub async fn move_assets(
    state: tauri::State<'_, Arc<AppState>>,
    asset_ids: Vec<i64>,
    collection_ref: String,
) -> AppResult<MoveReport> {
    teacell_core::usecases::move_cmd::move_assets(state.inner().clone(), asset_ids, collection_ref)
        .await
}
