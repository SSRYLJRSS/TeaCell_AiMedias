//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use std::sync::Arc;
use teacell_core::contracts::agent::ResourceRef;
use teacell_core::contracts::caller::CallerContext;
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::authorization::{self, TrustedAdapterIdentity};
use teacell_core::services::workflows::{self, WorkflowDraft, WorkflowDraftInput, WorkflowView};
use teacell_core::state::AppState;
use teacell_core::usecases::workflows_cmd::{WorkflowInstantiationView, WorkflowStepCatalogView};

#[tauri::command]
pub fn workflow_step_catalog() -> Vec<WorkflowStepCatalogView> {
    teacell_core::usecases::workflows_cmd::workflow_step_catalog()
}

#[tauri::command]
pub fn draft_workflow_from_operation(
    state: tauri::State<'_, Arc<AppState>>,
    operation_id: String,
) -> AppResult<WorkflowDraft> {
    teacell_core::usecases::workflows_cmd::draft_workflow_from_operation(
        state.inner().clone(),
        operation_id,
    )
}

#[tauri::command]
pub fn create_workflow(
    state: tauri::State<'_, Arc<AppState>>,
    draft: WorkflowDraftInput,
) -> AppResult<WorkflowView> {
    teacell_core::usecases::workflows_cmd::create_workflow(state.inner().clone(), draft)
}

#[tauri::command]
pub fn update_workflow(
    state: tauri::State<'_, Arc<AppState>>,
    workflow_ref: String,
    expected_version: i64,
    draft: WorkflowDraftInput,
) -> AppResult<WorkflowView> {
    teacell_core::usecases::workflows_cmd::update_workflow(
        state.inner().clone(),
        workflow_ref,
        expected_version,
        draft,
    )
}

#[tauri::command]
pub fn rename_workflow(
    state: tauri::State<'_, Arc<AppState>>,
    workflow_ref: String,
    name: String,
) -> AppResult<WorkflowView> {
    teacell_core::usecases::workflows_cmd::rename_workflow(
        state.inner().clone(),
        workflow_ref,
        name,
    )
}

#[tauri::command]
pub fn set_workflow_archived(
    state: tauri::State<'_, Arc<AppState>>,
    workflow_ref: String,
    archived: bool,
) -> AppResult<WorkflowView> {
    teacell_core::usecases::workflows_cmd::set_workflow_archived(
        state.inner().clone(),
        workflow_ref,
        archived,
    )
}

#[tauri::command]
pub fn list_workflows(
    state: tauri::State<'_, Arc<AppState>>,
    include_archived: Option<bool>,
    name_query: Option<String>,
) -> AppResult<Vec<WorkflowView>> {
    teacell_core::usecases::workflows_cmd::list_workflows(
        state.inner().clone(),
        include_archived,
        name_query,
    )
}

#[tauri::command]
pub fn get_workflow(
    state: tauri::State<'_, Arc<AppState>>,
    workflow_ref: String,
    version: i64,
) -> AppResult<WorkflowView> {
    teacell_core::usecases::workflows_cmd::get_workflow(
        state.inner().clone(),
        workflow_ref,
        version,
    )
}

#[tauri::command]
pub fn workflow_for_plan(
    state: tauri::State<'_, Arc<AppState>>,
    plan_id: String,
) -> AppResult<Option<WorkflowInstantiationView>> {
    teacell_core::usecases::workflows_cmd::workflow_for_plan(state.inner().clone(), plan_id)
}
