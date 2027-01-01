//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use serde_json::Value;
use std::sync::Arc;
use teacell_core::contracts::agent::ResourceRef;
use teacell_core::contracts::caller::CallerContext;
use teacell_core::error::AppResult;
use teacell_core::services::authorization::{self, TrustedAdapterIdentity};
use teacell_core::services::conversations::{
    self, AttachmentView, ConversationSummary, ConversationView, ConversationWorkView, DraftView,
};
use teacell_core::state::AppState;

#[tauri::command]
pub fn create_conversation(
    state: tauri::State<'_, Arc<AppState>>,
    title: String,
) -> AppResult<ConversationSummary> {
    teacell_core::usecases::conversations_cmd::create_conversation(state.inner().clone(), title)
}

#[tauri::command]
pub fn list_conversations(
    state: tauri::State<'_, Arc<AppState>>,
    include_archived: Option<bool>,
    query: Option<String>,
    limit: Option<i64>,
    offset: Option<i64>,
) -> AppResult<Vec<ConversationSummary>> {
    teacell_core::usecases::conversations_cmd::list_conversations(
        state.inner().clone(),
        include_archived,
        query,
        limit,
        offset,
    )
}

#[tauri::command]
pub fn get_conversation(
    state: tauri::State<'_, Arc<AppState>>,
    conversation_ref: ResourceRef,
) -> AppResult<ConversationView> {
    teacell_core::usecases::conversations_cmd::get_conversation(
        state.inner().clone(),
        conversation_ref,
    )
}

#[tauri::command]
pub fn rename_conversation(
    state: tauri::State<'_, Arc<AppState>>,
    conversation_ref: ResourceRef,
    title: String,
) -> AppResult<ConversationSummary> {
    teacell_core::usecases::conversations_cmd::rename_conversation(
        state.inner().clone(),
        conversation_ref,
        title,
    )
}

#[tauri::command]
pub fn set_conversation_archived(
    state: tauri::State<'_, Arc<AppState>>,
    conversation_ref: ResourceRef,
    archived: bool,
) -> AppResult<ConversationSummary> {
    teacell_core::usecases::conversations_cmd::set_conversation_archived(
        state.inner().clone(),
        conversation_ref,
        archived,
    )
}

#[tauri::command]
pub fn delete_conversation(
    state: tauri::State<'_, Arc<AppState>>,
    conversation_ref: ResourceRef,
) -> AppResult<()> {
    teacell_core::usecases::conversations_cmd::delete_conversation(
        state.inner().clone(),
        conversation_ref,
    )
}

#[tauri::command]
pub fn set_conversation_pinned(
    state: tauri::State<'_, Arc<AppState>>,
    conversation_ref: ResourceRef,
    pinned: bool,
) -> AppResult<ConversationSummary> {
    teacell_core::usecases::conversations_cmd::set_conversation_pinned(
        state.inner().clone(),
        conversation_ref,
        pinned,
    )
}

#[tauri::command]
pub fn touch_conversation_activity(
    state: tauri::State<'_, Arc<AppState>>,
    conversation_ref: ResourceRef,
) -> AppResult<()> {
    teacell_core::usecases::conversations_cmd::touch_conversation_activity(
        state.inner().clone(),
        conversation_ref,
    )
}

#[tauri::command]
pub fn save_conversation_draft(
    state: tauri::State<'_, Arc<AppState>>,
    conversation_ref: ResourceRef,
    kind: String,
    payload: Value,
) -> AppResult<DraftView> {
    teacell_core::usecases::conversations_cmd::save_conversation_draft(
        state.inner().clone(),
        conversation_ref,
        kind,
        payload,
    )
}

#[tauri::command]
pub fn attach_conversation_asset(
    state: tauri::State<'_, Arc<AppState>>,
    conversation_ref: ResourceRef,
    asset_id: i64,
    display_name: String,
) -> AppResult<AttachmentView> {
    teacell_core::usecases::conversations_cmd::attach_conversation_asset(
        state.inner().clone(),
        conversation_ref,
        asset_id,
        display_name,
    )
}

#[tauri::command]
pub fn link_conversation(
    state: tauri::State<'_, Arc<AppState>>,
    conversation_ref: ResourceRef,
    kind: String,
    reference: ResourceRef,
) -> AppResult<()> {
    teacell_core::usecases::conversations_cmd::link_conversation(
        state.inner().clone(),
        conversation_ref,
        kind,
        reference,
    )
}

#[tauri::command]
pub fn get_conversation_work(
    state: tauri::State<'_, Arc<AppState>>,
    conversation_ref: ResourceRef,
) -> AppResult<ConversationWorkView> {
    teacell_core::usecases::conversations_cmd::get_conversation_work(
        state.inner().clone(),
        conversation_ref,
    )
}
