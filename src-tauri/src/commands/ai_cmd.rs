//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};
use teacell_core::contracts::agent::ResourceRef;
use teacell_core::contracts::caller::CallerContext;
use teacell_core::db::ai::{AiBatch, AiSuggestion, AiSuggestionItem, CategorizedTags};
use teacell_core::db::{ai, ai_connections, settings};
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::ai_cloud::{self, AiProgress, RequestBudget};
use teacell_core::services::{authorization, ollama_runtime, operations, tagging};
use teacell_core::state::AppState;

#[tauri::command]
pub fn ai_create_batch(
    state: tauri::State<'_, Arc<AppState>>,
    asset_ids: Vec<i64>,
    mode: String,
    retag_mode: Option<String>,
) -> AppResult<AiBatch> {
    teacell_core::usecases::ai_cmd::ai_create_batch(
        state.inner().clone(),
        asset_ids,
        mode,
        retag_mode,
    )
}

#[tauri::command]
pub fn ai_prepare_batch(
    state: tauri::State<'_, Arc<AppState>>,
    batch_id: i64,
    limit: Option<u32>,
) -> AppResult<tagging::TaggingPreparation> {
    teacell_core::usecases::ai_cmd::ai_prepare_batch(state.inner().clone(), batch_id, limit)
}

#[tauri::command]
pub fn ai_prepare_import_batch(
    state: tauri::State<'_, Arc<AppState>>,
    source_operation_id: ResourceRef,
    source_step_id: ResourceRef,
    included_duplicate_item_ids: Vec<String>,
) -> AppResult<tagging::TaggingPreparation> {
    teacell_core::usecases::ai_cmd::ai_prepare_import_batch(
        state.inner().clone(),
        source_operation_id,
        source_step_id,
        included_duplicate_item_ids,
    )
}

#[tauri::command]
pub fn ai_submit_tagging_plan(
    state: tauri::State<'_, Arc<AppState>>,
    plan_ref: ResourceRef,
    idempotency_key: ResourceRef,
) -> AppResult<tagging::TaggingOperation> {
    teacell_core::usecases::ai_cmd::ai_submit_tagging_plan(
        state.inner().clone(),
        plan_ref,
        idempotency_key,
    )
}

#[tauri::command]
pub async fn ai_start_tagging(
    app: tauri::AppHandle,
    state: tauri::State<'_, Arc<AppState>>,
    operation_id: ResourceRef,
    step_id: ResourceRef,
) -> AppResult<AiBatch> {
    let host = crate::host::core_host(&app);
    teacell_core::usecases::ai_cmd::ai_start_tagging(
        host,
        state.inner().clone(),
        operation_id,
        step_id,
    )
    .await
}

#[tauri::command]
pub fn ai_cancel_batch(state: tauri::State<'_, Arc<AppState>>, batch_id: i64) -> AppResult<()> {
    teacell_core::usecases::ai_cmd::ai_cancel_batch(state.inner().clone(), batch_id)
}

#[tauri::command]
pub fn ai_list_batches(state: tauri::State<'_, Arc<AppState>>) -> AppResult<Vec<AiBatch>> {
    teacell_core::usecases::ai_cmd::ai_list_batches(state.inner().clone())
}

#[tauri::command]
pub fn ai_list_suggestions(
    state: tauri::State<'_, Arc<AppState>>,
    batch_id: i64,
) -> AppResult<Vec<AiSuggestion>> {
    teacell_core::usecases::ai_cmd::ai_list_suggestions(state.inner().clone(), batch_id)
}

#[tauri::command]
pub fn ai_list_suggestion_items(
    state: tauri::State<'_, Arc<AppState>>,
    suggestion_id: i64,
) -> AppResult<Vec<AiSuggestionItem>> {
    teacell_core::usecases::ai_cmd::ai_list_suggestion_items(state.inner().clone(), suggestion_id)
}

#[tauri::command]
pub fn ai_list_new_word_candidates(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<Vec<AiSuggestionItem>> {
    teacell_core::usecases::ai_cmd::ai_list_new_word_candidates(state.inner().clone())
}

#[tauri::command]
pub fn ai_decide_suggestion_item(
    state: tauri::State<'_, Arc<AppState>>,
    item_id: i64,
    decision: String,
    replacement_tag_id: Option<i64>,
    replacement_name: Option<String>,
    reason: Option<String>,
) -> AppResult<()> {
    teacell_core::usecases::ai_cmd::ai_decide_suggestion_item(
        state.inner().clone(),
        item_id,
        decision,
        replacement_tag_id,
        replacement_name,
        reason,
    )
}

#[tauri::command]
pub fn ai_confirm_suggestion(
    state: tauri::State<'_, Arc<AppState>>,
    id: i64,
    tags: CategorizedTags,
    description: Option<String>,
) -> AppResult<()> {
    teacell_core::usecases::ai_cmd::ai_confirm_suggestion(
        state.inner().clone(),
        id,
        tags,
        description,
    )
}

#[tauri::command]
pub fn ai_restore_suggestion(state: tauri::State<'_, Arc<AppState>>, id: i64) -> AppResult<()> {
    teacell_core::usecases::ai_cmd::ai_restore_suggestion(state.inner().clone(), id)
}

#[tauri::command]
pub fn ai_reject_suggestion(state: tauri::State<'_, Arc<AppState>>, id: i64) -> AppResult<()> {
    teacell_core::usecases::ai_cmd::ai_reject_suggestion(state.inner().clone(), id)
}

#[tauri::command]
pub fn ai_apply_tags(
    state: tauri::State<'_, Arc<AppState>>,
    asset_ids: Vec<i64>,
    tags: CategorizedTags,
) -> AppResult<()> {
    teacell_core::usecases::ai_cmd::ai_apply_tags(state.inner().clone(), asset_ids, tags)
}

#[tauri::command]
pub fn ai_confirm_all(state: tauri::State<'_, Arc<AppState>>, batch_id: i64) -> AppResult<()> {
    teacell_core::usecases::ai_cmd::ai_confirm_all(state.inner().clone(), batch_id)
}
