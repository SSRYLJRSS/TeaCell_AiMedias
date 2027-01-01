//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use serde::Serialize;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Arc;
use teacell_core::contracts::agent::ResourceRef;
use teacell_core::contracts::caller::CallerContext;
use teacell_core::db::settings;
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::authorization::{self as auth_service, TrustedAdapterIdentity};
use teacell_core::services::import_prepare::{
    self, ImportPlanVerification, ImportPlanView, PrepareImportRequest,
};
use teacell_core::services::importer::{self, ImportProgress};
use teacell_core::services::{import_execute, media_refill, thumbnail::ThumbnailService};
use teacell_core::state::AppState;

#[tauri::command]
pub async fn inspect_import(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    paths: Vec<String>,
    task_id: String,
) -> AppResult<importer::ImportPlan> {
    let host = crate::host::core_host(&app);
    let plan = teacell_core::usecases::import_cmd::inspect_import(
        host,
        state.inner().clone(),
        paths,
        task_id,
    )
    .await?;
    for item in &plan.items {
        crate::host::allow_asset(&app, &item.path);
    }
    Ok(plan)
}

#[tauri::command]
pub fn preview_rename(
    template: String,
    collection: String,
    orig_stem: String,
    seq: Option<usize>,
) -> String {
    teacell_core::usecases::import_cmd::preview_rename(template, collection, orig_stem, seq)
}

#[tauri::command]
pub fn open_file_external(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    path: String,
) -> AppResult<()> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::import_cmd::open_file_external(host, state.inner().clone(), path)
}

#[tauri::command]
pub async fn prepare_import(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    task_id: ResourceRef,
    request: PrepareImportRequest,
) -> AppResult<ImportPlanView> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::import_cmd::prepare_import(
        host,
        state.inner().clone(),
        task_id,
        request,
    )
    .await
}

#[tauri::command]
pub fn cancel_prepare_import(
    state: tauri::State<'_, Arc<AppState>>,
    task_id: ResourceRef,
) -> AppResult<()> {
    teacell_core::usecases::import_cmd::cancel_prepare_import(state.inner().clone(), task_id)
}

#[tauri::command]
pub fn get_import_plan(
    state: tauri::State<'_, Arc<AppState>>,
    plan_ref: ResourceRef,
) -> AppResult<ImportPlanView> {
    teacell_core::usecases::import_cmd::get_import_plan(state.inner().clone(), plan_ref)
}

#[tauri::command]
pub fn get_import_plan_preview_paths(
    state: tauri::State<'_, Arc<AppState>>,
    plan_ref: ResourceRef,
) -> AppResult<std::collections::BTreeMap<String, String>> {
    teacell_core::usecases::import_cmd::get_import_plan_preview_paths(
        state.inner().clone(),
        plan_ref,
    )
}

#[tauri::command]
pub async fn get_import_result(
    state: tauri::State<'_, Arc<AppState>>,
    operation_ref: ResourceRef,
) -> AppResult<import_execute::ImportResultView> {
    teacell_core::usecases::import_cmd::get_import_result(state.inner().clone(), operation_ref)
        .await
}

#[tauri::command]
pub async fn get_import_result_assets(
    state: tauri::State<'_, Arc<AppState>>,
    operation_ref: ResourceRef,
) -> AppResult<import_execute::ImportResultAssetsView> {
    teacell_core::usecases::import_cmd::get_import_result_assets(
        state.inner().clone(),
        operation_ref,
    )
    .await
}

#[tauri::command]
pub async fn verify_import_plan(
    state: tauri::State<'_, Arc<AppState>>,
    plan_ref: ResourceRef,
) -> AppResult<ImportPlanVerification> {
    teacell_core::usecases::import_cmd::verify_import_plan(state.inner().clone(), plan_ref).await
}

#[tauri::command]
pub async fn confirm_import(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    plan_ref: ResourceRef,
    idempotency_key: ResourceRef,
) -> AppResult<teacell_core::contracts::agent::SubmissionResult> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::import_cmd::confirm_import(
        host,
        state.inner().clone(),
        plan_ref,
        idempotency_key,
    )
    .await
}

#[tauri::command]
pub fn pick_files(
    app: tauri::AppHandle,
    title: Option<String>,
    extensions: Option<Vec<String>>,
) -> Option<Vec<String>> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::import_cmd::pick_files(host, title, extensions)
}
