//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use std::sync::atomic::AtomicBool;
use std::sync::Arc;
use teacell_core::contracts::agent::{
    ExportLayout, OperationState, PrepareExportInput, ProtocolVersion, ResourceRef, SubmitPlanInput,
};
use teacell_core::contracts::caller::CallerContext;
use teacell_core::db::export::{self, ExportTask};
use teacell_core::db::export_items::{self, ExportCounts, ExportItem};
use teacell_core::db::operations as operations_db;
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::authorization::{self, TrustedAdapterIdentity};
use teacell_core::services::export_local::{self, ExportProgress, ExportRun};
use teacell_core::services::{agent_tools, operations, plans, selections};
use teacell_core::state::AppState;
use teacell_core::usecases::export_cmd::ExportReport;

#[tauri::command]
pub async fn export_local_files(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    asset_ids: Vec<i64>,
    directory_ref: String,
    mode: String,
    layout: Option<String>,
) -> AppResult<ExportTask> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::export_cmd::export_local_files(
        host,
        state.inner().clone(),
        asset_ids,
        directory_ref,
        mode,
        layout,
    )
    .await
}

#[tauri::command]
pub fn list_export_tasks(state: tauri::State<'_, Arc<AppState>>) -> AppResult<Vec<ExportTask>> {
    teacell_core::usecases::export_cmd::list_export_tasks(state.inner().clone())
}

#[tauri::command]
pub fn export_report(
    state: tauri::State<'_, Arc<AppState>>,
    task_id: i64,
) -> AppResult<ExportReport> {
    teacell_core::usecases::export_cmd::export_report(state.inner().clone(), task_id)
}

#[tauri::command]
pub fn export_csv_manifest(
    state: tauri::State<'_, Arc<AppState>>,
    asset_ids: Vec<i64>,
    directory_ref: String,
) -> AppResult<String> {
    teacell_core::usecases::export_cmd::export_csv_manifest(
        state.inner().clone(),
        asset_ids,
        directory_ref,
    )
}

#[tauri::command]
pub fn cancel_export(state: tauri::State<'_, Arc<AppState>>, task_id: i64) -> AppResult<()> {
    teacell_core::usecases::export_cmd::cancel_export(state.inner().clone(), task_id)
}
