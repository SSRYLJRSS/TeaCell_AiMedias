//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use std::sync::Arc;
use teacell_core::contracts::agent::ResourceRef;
use teacell_core::contracts::caller::CallerContext;
use teacell_core::error::AppResult;
use teacell_core::services::agent_runtime::permission::AgentPermission;
use teacell_core::services::agent_runtime::{
    AgentConversationStatus, AgentHostStatus, AgentRunDispatch,
};
use teacell_core::services::authorization::{self, TrustedAdapterIdentity};
use teacell_core::services::conversations;
use teacell_core::state::AppState;

#[tauri::command]
pub fn agent_host_start(
    state: tauri::State<'_, Arc<AppState>>,
    recover_stranded_host: Option<bool>,
) -> AppResult<AgentHostStatus> {
    teacell_core::usecases::agent_host_cmd::agent_host_start(
        state.inner().clone(),
        recover_stranded_host,
    )
}

#[tauri::command]
pub fn agent_host_open_conversation(
    state: tauri::State<'_, Arc<AppState>>,
    conversation_ref: ResourceRef,
    mode: String,
    permission: String,
) -> AppResult<AgentConversationStatus> {
    teacell_core::usecases::agent_host_cmd::agent_host_open_conversation(
        state.inner().clone(),
        conversation_ref,
        mode,
        permission,
    )
}

#[tauri::command]
pub fn agent_host_send(
    state: tauri::State<'_, Arc<AppState>>,
    conversation_ref: ResourceRef,
    text: String,
    thinking_level: Option<String>,
) -> AppResult<AgentRunDispatch> {
    teacell_core::usecases::agent_host_cmd::agent_host_send(
        state.inner().clone(),
        conversation_ref,
        text,
        thinking_level,
    )
}

#[tauri::command]
pub fn agent_host_cancel_run(
    state: tauri::State<'_, Arc<AppState>>,
    conversation_ref: ResourceRef,
    run_id: ResourceRef,
) -> AppResult<()> {
    teacell_core::usecases::agent_host_cmd::agent_host_cancel_run(
        state.inner().clone(),
        conversation_ref,
        run_id,
    )
}

#[tauri::command]
pub fn agent_host_close_conversation(
    state: tauri::State<'_, Arc<AppState>>,
    conversation_ref: ResourceRef,
) -> AppResult<()> {
    teacell_core::usecases::agent_host_cmd::agent_host_close_conversation(
        state.inner().clone(),
        conversation_ref,
    )
}

#[tauri::command]
pub fn agent_host_conversation_history(
    state: tauri::State<'_, Arc<AppState>>,
    conversation_ref: ResourceRef,
) -> AppResult<serde_json::Value> {
    teacell_core::usecases::agent_host_cmd::agent_host_conversation_history(
        state.inner().clone(),
        conversation_ref,
    )
}
