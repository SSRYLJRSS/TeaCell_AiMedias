//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use std::sync::Arc;
use teacell_core::contracts::agent::ResourceRef;
use teacell_core::contracts::caller::CallerContext;
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::authorization::{self, TrustedAdapterIdentity};
use teacell_core::services::workflow_run::{
    self, WorkflowInstanceInputs, WorkflowInstancePreviewView, WorkflowRunReport, WorkflowRunStart,
};
use teacell_core::state::AppState;

#[tauri::command]
pub async fn prepare_workflow_instance(
    state: tauri::State<'_, Arc<AppState>>,
    workflow_ref: String,
    version: i64,
    inputs: WorkflowInstanceInputs,
) -> AppResult<WorkflowInstancePreviewView> {
    teacell_core::usecases::workflow_run_cmd::prepare_workflow_instance(
        state.inner().clone(),
        workflow_ref,
        version,
        inputs,
    )
    .await
}

#[tauri::command]
pub async fn run_workflow_instance(
    state: tauri::State<'_, Arc<AppState>>,
    plan_id: String,
) -> AppResult<WorkflowRunStart> {
    teacell_core::usecases::workflow_run_cmd::run_workflow_instance(state.inner().clone(), plan_id)
        .await
}

#[tauri::command]
pub async fn workflow_run_instance_report(
    state: tauri::State<'_, Arc<AppState>>,
    plan_id: String,
) -> AppResult<WorkflowRunReport> {
    teacell_core::usecases::workflow_run_cmd::workflow_run_instance_report(
        state.inner().clone(),
        plan_id,
    )
    .await
}

#[tauri::command]
pub async fn cancel_workflow_instance(
    state: tauri::State<'_, Arc<AppState>>,
    operation_id: String,
) -> AppResult<()> {
    teacell_core::usecases::workflow_run_cmd::cancel_workflow_instance(
        state.inner().clone(),
        operation_id,
    )
    .await
}
