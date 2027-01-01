//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use teacell_core::db::library_migration;
use teacell_core::error::{AppError, AppResult};
use teacell_core::services::library_migration::{
    self as migration, MigrationPreflight, MigrationReport,
};
use teacell_core::state::AppState;
use teacell_core::usecases::library_maintenance_cmd::{
    LibraryMaintenanceStatusView, LibraryMigrationPreflightView, MigrationTaskImpactView,
};

#[tauri::command]
pub fn preflight_library_migration(
    state: tauri::State<'_, Arc<AppState>>,
    target_root: String,
    kind: String,
) -> AppResult<LibraryMigrationPreflightView> {
    teacell_core::usecases::library_maintenance_cmd::preflight_library_migration(
        state.inner().clone(),
        target_root,
        kind,
    )
}

#[tauri::command]
pub fn library_task_impact(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<MigrationTaskImpactView> {
    teacell_core::usecases::library_maintenance_cmd::library_task_impact(state.inner().clone())
}

#[tauri::command]
pub async fn start_library_migration(
    state: tauri::State<'_, Arc<AppState>>,
    target_root: String,
    kind: String,
) -> AppResult<MigrationReport> {
    teacell_core::usecases::library_maintenance_cmd::start_library_migration(
        state.inner().clone(),
        target_root,
        kind,
    )
    .await
}

#[tauri::command]
pub fn cancel_library_migration(
    state: tauri::State<'_, Arc<AppState>>,
    target_root: String,
) -> AppResult<bool> {
    teacell_core::usecases::library_maintenance_cmd::cancel_library_migration(
        state.inner().clone(),
        target_root,
    )
}

#[tauri::command]
pub fn library_maintenance_status(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<LibraryMaintenanceStatusView> {
    teacell_core::usecases::library_maintenance_cmd::library_maintenance_status(
        state.inner().clone(),
    )
}

#[tauri::command]
pub fn library_migration_report(
    state: tauri::State<'_, Arc<AppState>>,
    run_id: String,
) -> AppResult<MigrationReport> {
    teacell_core::usecases::library_maintenance_cmd::library_migration_report(
        state.inner().clone(),
        run_id,
    )
}

#[tauri::command]
pub async fn resume_library_migration(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<Vec<String>> {
    teacell_core::usecases::library_maintenance_cmd::resume_library_migration(state.inner().clone())
        .await
}
