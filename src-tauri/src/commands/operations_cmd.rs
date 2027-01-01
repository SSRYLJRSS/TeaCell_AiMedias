//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use std::sync::Arc;
use teacell_core::contracts::agent::{
    OperationPhase, OperationSnapshot, OperationState, ResourceRef,
};
use teacell_core::contracts::caller::CallerContext;
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::authorization::{self, DirectoryPurpose, TrustedAdapterIdentity};
use teacell_core::services::operations::{self, RecoverySummaryView};
use teacell_core::services::tagging;
use teacell_core::state::AppState;

#[tauri::command]
pub fn cancel_operation(
    state: tauri::State<'_, Arc<AppState>>,
    operation_ref: ResourceRef,
) -> AppResult<OperationSnapshot> {
    teacell_core::usecases::operations_cmd::cancel_operation(state.inner().clone(), operation_ref)
}

#[tauri::command]
pub async fn resume_operation(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    operation_ref: ResourceRef,
) -> AppResult<OperationSnapshot> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::operations_cmd::resume_operation(
        host,
        state.inner().clone(),
        operation_ref,
    )
    .await
}

#[tauri::command]
pub fn list_operation_recovery(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<Vec<RecoverySummaryView>> {
    teacell_core::usecases::operations_cmd::list_operation_recovery(state.inner().clone())
}

#[tauri::command]
pub async fn start_operation(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    operation_ref: ResourceRef,
) -> AppResult<OperationSnapshot> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::operations_cmd::start_operation(
        host,
        state.inner().clone(),
        operation_ref,
    )
    .await
}
