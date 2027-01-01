//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use serde::Serialize;
use std::io::{Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use teacell_core::db::diagnostics::AiBatchSummary;
use teacell_core::error::{AppError, AppResult};
use teacell_core::observability;
use teacell_core::state::{AppState, Database};
use teacell_core::usecases::observability_cmd::DiagnosticsReport;

#[tauri::command]
pub fn log_frontend(level: String, message: String, context: Option<String>) {
    teacell_core::usecases::observability_cmd::log_frontend(level, message, context)
}

#[tauri::command]
pub async fn export_diagnostics(
    state: tauri::State<'_, Arc<AppState>>,
    target: String,
) -> AppResult<DiagnosticsReport> {
    teacell_core::usecases::observability_cmd::export_diagnostics(state.inner().clone(), target)
        .await
}
