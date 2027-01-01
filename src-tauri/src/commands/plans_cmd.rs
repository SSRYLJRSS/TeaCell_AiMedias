//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use std::sync::Arc;
use teacell_core::contracts::agent::{ApprovalResult, OperationSnapshot, PlanPreview, ResourceRef};
use teacell_core::contracts::caller::CallerContext;
use teacell_core::error::AppResult;
use teacell_core::services::authorization::{self, TrustedAdapterIdentity};
use teacell_core::services::plans;
use teacell_core::state::AppState;

#[tauri::command]
pub fn list_pending_plans(state: tauri::State<'_, Arc<AppState>>) -> AppResult<Vec<PlanPreview>> {
    teacell_core::usecases::plans_cmd::list_pending_plans(state.inner().clone())
}

#[tauri::command]
pub fn approve_plan(
    state: tauri::State<'_, Arc<AppState>>,
    plan_ref: ResourceRef,
    review_ref: ResourceRef,
) -> AppResult<ApprovalResult> {
    teacell_core::usecases::plans_cmd::approve_plan(state.inner().clone(), plan_ref, review_ref)
}

#[tauri::command]
pub fn reject_plan(
    state: tauri::State<'_, Arc<AppState>>,
    plan_ref: ResourceRef,
    review_ref: ResourceRef,
) -> AppResult<ApprovalResult> {
    teacell_core::usecases::plans_cmd::reject_plan(state.inner().clone(), plan_ref, review_ref)
}

#[tauri::command]
pub fn get_operation(
    state: tauri::State<'_, Arc<AppState>>,
    operation_ref: ResourceRef,
) -> AppResult<OperationSnapshot> {
    teacell_core::usecases::plans_cmd::get_operation(state.inner().clone(), operation_ref)
}
