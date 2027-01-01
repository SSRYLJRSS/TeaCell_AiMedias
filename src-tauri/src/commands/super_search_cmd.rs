//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use serde::Serialize;
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Instant;
use teacell_core::db::search_plan::PlanDiagnostics;
use teacell_core::db::settings;
use teacell_core::db::tag_facets;
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::super_search_ai;
use teacell_core::services::super_search_ai::{AiSearchParseResult, AiSearchStage, SearchIntentV3};
use teacell_core::state::{AppState, Database, DbConnectionGuard};

#[tauri::command]
pub async fn ai_parse_search_query(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    text: String,
    request_id: String,
) -> AppResult<AiSearchParseResult> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::super_search_cmd::ai_parse_search_query(
        host,
        state.inner().clone(),
        text,
        request_id,
    )
    .await
}

#[tauri::command]
pub fn cancel_ai_search(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    request_id: String,
) -> AppResult<()> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::super_search_cmd::cancel_ai_search(
        host,
        state.inner().clone(),
        request_id,
    )
}

#[tauri::command]
pub fn list_assets_by_plan(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    plan: Option<teacell_core::db::search_plan::SearchPlanV3>,
    offset: Option<i64>,
    limit: Option<i64>,
) -> AppResult<teacell_core::db::search_plan::PlanAssetPage> {
    let page = teacell_core::usecases::super_search_cmd::list_assets_by_plan(
        state.inner().clone(),
        plan,
        offset,
        limit,
    )?;
    for a in &page.items {
        crate::host::allow_asset(&app, &a.file_path);
    }
    Ok(page)
}

#[tauri::command]
pub fn list_asset_ids_by_plan(
    state: tauri::State<'_, Arc<AppState>>,
    plan: Option<teacell_core::db::search_plan::SearchPlanV3>,
) -> AppResult<teacell_core::db::search_plan::PlanIdsResult> {
    teacell_core::usecases::super_search_cmd::list_asset_ids_by_plan(state.inner().clone(), plan)
}

#[tauri::command]
pub fn diagnose_search_plan_cmd(
    state: tauri::State<'_, Arc<AppState>>,
    plan: Option<teacell_core::db::search_plan::SearchPlanV3>,
    plan_revision: i64,
) -> AppResult<PlanDiagnostics> {
    teacell_core::usecases::super_search_cmd::diagnose_search_plan_cmd(
        state.inner().clone(),
        plan,
        plan_revision,
    )
}
