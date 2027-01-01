//! Application bootstrap: data directory, logging, database, startup maintenance
//! and ordered shutdown. Shared by the Tauri shell and future Flutter host.

use std::path::{Path, PathBuf};
use std::sync::Arc;

use crate::db::settings;
use crate::error::AppError;
use crate::host::{CoreHost, FatalErrorNotifier, NativeFatalErrorNotifier, NoopEventSink};
use crate::observability::{self, LoggingGuard};
use crate::services::thumbnail::ThumbnailService;
use crate::state::AppState;

pub struct Startup {
    pub data_dir: PathBuf,
    pub log_guard: LoggingGuard,
    pub state: Arc<AppState>,
}

/// Data directory used for the SQLite database, thumbnails and logs.
pub fn default_data_dir() -> PathBuf {
    dirs::data_dir()
        .unwrap_or_else(|| PathBuf::from("."))
        .join("bagertea_ai_media_v2")
}

/// Migration/initialization failure must give release users a visible path.
pub fn fatal_db_error(db_path: &Path, logs_dir: &Path, e: &AppError) -> ! {
    fatal_db_error_with(&NativeFatalErrorNotifier::new(), db_path, logs_dir, e)
}

/// Route a fatal database error through the injected notifier before exiting.
pub fn fatal_db_error_with(
    notifier: &dyn FatalErrorNotifier,
    db_path: &Path,
    logs_dir: &Path,
    e: &AppError,
) -> ! {
    let _ = report_fatal_db_error(notifier, db_path, logs_dir, e);
    std::process::exit(1);
}

/// Report a fatal database initialization failure through `notifier`, write a
/// synchronous diagnostic record, and return the user-facing message.
pub fn report_fatal_db_error(
    notifier: &dyn FatalErrorNotifier,
    db_path: &Path,
    logs_dir: &Path,
    e: &AppError,
) -> String {
    let msg = format!(
        "数据库升级失败：{e}。\n\n请把日志目录打包发给支持：\n{}",
        logs_dir.display()
    );
    tracing::error!(?db_path, "数据库初始化失败: {e}");
    observability::write_sync_diagnostic(logs_dir, &format!("database_init_failed: {e}"));
    notifier.notify("数据库升级失败", &msg);
    msg
}

/// Named background thread for non-critical startup maintenance.
pub fn spawn_maintenance(name: &'static str, f: impl FnOnce() + Send + 'static) {
    let builder = std::thread::Builder::new().name(format!("maintenance::{name}"));
    match builder.spawn(move || {
        if let Err(e) = std::panic::catch_unwind(std::panic::AssertUnwindSafe(f)) {
            tracing::warn!("后台维护任务 {name} panic: {e:?}");
        }
    }) {
        Ok(_) => tracing::info!("后台维护任务已启动: {name}"),
        Err(e) => tracing::warn!("后台维护任务 {name} 启动失败: {e}"),
    }
}

/// Initialize logging, open/migrate the database and build shared state.
pub fn prepare_startup() -> Startup {
    let host = CoreHost::new(
        crate::host::platform_resource_dir(),
        Arc::new(NoopEventSink),
    );
    prepare_startup_with_host(&host)
}

/// Initialize startup using the injected host's fatal-error notifier.
pub fn prepare_startup_with_host(host: &CoreHost) -> Startup {
    let data_dir = default_data_dir();
    let log_guard = observability::init_logging(&data_dir);
    let db_path = data_dir.join("library.db");
    let installation_id = crate::services::installation::installed_tutorial_id();
    let conn = match crate::db::init(&db_path) {
        Ok(c) => c,
        Err(e) => fatal_db_error_with(host.fatal_notifier(), &db_path, &data_dir.join("logs"), &e),
    };
    if let Err(error) = crate::services::managed_library::initialize_runtime(&conn) {
        tracing::error!("总仓身份初始化失败，受管素材将保持不可见: {error}");
    }
    if let Some(id) = installation_id {
        if let Err(error) = settings::normalize_tutorial_installation(&conn, &id) {
            tracing::warn!("安装后的教程提示状态同步失败，下次启动将重试: {error}");
        }
    }
    if let Ok(saved) = settings::get_settings(&conn) {
        if let Err(e) = observability::set_log_level(&saved.log_level) {
            tracing::warn!("应用已保存的日志级别失败: {e}");
        }
    }
    if let Err(e) = crate::db::ensure_default_taxonomy(&conn) {
        tracing::warn!("核心标签词表补齐失败（不影响启动，可在设置页重置标签后重试）: {e}");
    }
    let state = Arc::new(AppState::new(conn, data_dir.clone()));
    state.refresh_schema_features();
    Startup {
        data_dir,
        log_guard,
        state,
    }
}

/// Queue non-critical startup maintenance on named background threads and start
/// settings-driven local services (MCP bridge).
pub fn spawn_startup_maintenance(state: &Arc<AppState>) {
    let scope_dir = state.data_dir.clone();

    let opt_db = Arc::clone(&state.db);
    spawn_maintenance("sqlite-optimize", move || {
        if let Ok(c) = opt_db.lock().map_err(|_| AppError::msg("数据库锁中毒")) {
            let _ = c.execute_batch(
                "SELECT COUNT(*) FROM assets WHERE deleted_at IS NULL;
                 SELECT id FROM assets WHERE dominant_hue BETWEEN 200 AND 250 AND dominant_hue IS NOT NULL LIMIT 1;
                 SELECT id FROM assets WHERE dominant_sat <= 10 LIMIT 1;
                 SELECT id FROM assets WHERE dominant_lum BETWEEN 10 AND 90 LIMIT 1;",
            );
            if let Err(e) = c.execute_batch("PRAGMA optimize;") {
                tracing::warn!("PRAGMA optimize 失败（不影响功能，仅查询计划可能次优）: {e}");
            }
        }
    });

    let preset_db = Arc::clone(&state.db);
    spawn_maintenance("preset-tags-cleanup", move || {
        if let Ok(c) = preset_db.lock().map_err(|_| AppError::msg("数据库锁中毒")) {
            if let Err(e) = crate::db::tags::retire_unused_presets(&c) {
                tracing::warn!("旧预置标签清理失败: {e}");
            }
        }
    });

    let reconcile_db = Arc::clone(&state.db);
    spawn_maintenance("library-reconcile", move || {
        match crate::services::managed_library::reconcile_pending(&reconcile_db) {
            Ok(report) => tracing::info!(
                inspected = report.inspected,
                classified = report.classified,
                "总仓旧记录分类完成"
            ),
            Err(error) => tracing::warn!("总仓旧记录分类失败: {error}"),
        }
    });

    let lru_db = Arc::clone(&state.db);
    let lru_dir = scope_dir.clone();
    spawn_maintenance("thumbnail-lru-cleanup", move || {
        let cache_mb = {
            let conn = lru_db.lock().map_err(|_| AppError::msg("数据库锁中毒"));
            match conn {
                Ok(c) => settings::get_settings(&c)
                    .ok()
                    .map(|s| s.thumbnail_cache_mb),
                Err(_) => None,
            }
        };
        if let Some(max_mb) = cache_mb {
            if let Ok(thumbs) = ThumbnailService::new(&lru_dir) {
                let _ = thumbs.cleanup_lru(max_mb);
            }
        }
    });

    let log_dir = scope_dir.join("logs");
    spawn_maintenance(
        "log-retention",
        move || match observability::prune_log_files(&log_dir) {
            Ok(report) if report.removed_files > 0 => tracing::info!(
                operation = "log_retention",
                removed_files = report.removed_files,
                removed_bytes = report.removed_bytes,
                kept_files = report.kept_files,
                "日志保留清理完成"
            ),
            Ok(_) => {}
            Err(e) => tracing::warn!(
                operation = "log_retention",
                error = %e,
                "日志保留清理失败，不影响应用启动"
            ),
        },
    );

    let ai_db = Arc::clone(&state.db);
    spawn_maintenance("batch-interrupt-mark", move || {
        if let Ok(c) = ai_db.lock().map_err(|_| AppError::msg("数据库锁中毒")) {
            if let Err(e) = crate::db::ai::mark_interrupted_batches(&c) {
                tracing::warn!("标记中断批次失败: {e}");
            }
        }
    });

    let operation_db = Arc::clone(&state.db);
    let trash_db = Arc::clone(&state.db);
    let trash_dir = scope_dir;
    let expiry_gate = Arc::clone(&state.library_maintenance);
    spawn_maintenance("operation-recovery", move || {
        if let Err(error) = crate::services::operations::reconcile_startup(&operation_db) {
            tracing::warn!("操作恢复对账失败: {error}");
        }
        if expiry_gate.is_active() {
            tracing::warn!(
                "回收站自动清理跳过：总仓维护进行中（{}）",
                expiry_gate
                    .reason()
                    .unwrap_or_else(|| "未知原因".to_string())
            );
            return;
        }
        let days = {
            let conn = trash_db.lock().map_err(|_| AppError::msg("数据库锁中毒"));
            match conn {
                Ok(c) => settings::get_settings(&c)
                    .ok()
                    .map(|s| s.trash_retention_days),
                Err(_) => None,
            }
        };
        if let Some(days) = days {
            if days > 0 {
                if let Err(e) =
                    crate::usecases::assets_cmd::purge_expired_trash(&trash_db, &trash_dir, days)
                {
                    tracing::warn!("回收站自动清理失败: {e}");
                }
            }
        }
    });

    crate::usecases::mcp_cmd::start_from_settings(state);
}

/// Stop AppOwned background services on application exit.
pub fn shutdown(state: &AppState) {
    state.agent_runtime.shutdown();
    state.mcp_bridge.stop();
    let rt = Arc::clone(&state.ollama_runtime);
    {
        let mut runtime = rt.lock().ok();
        if let Some(r) = runtime.as_mut() {
            r.stop_app_owned();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Mutex;

    #[derive(Default)]
    struct RecordingFatalNotifier {
        calls: Mutex<Vec<(String, String)>>,
    }

    impl FatalErrorNotifier for RecordingFatalNotifier {
        fn notify(&self, title: &str, message: &str) {
            self.calls
                .lock()
                .unwrap()
                .push((title.to_string(), message.to_string()));
        }
    }

    #[test]
    fn report_fatal_db_error_uses_notifier_and_writes_sync_diagnostic() {
        let dir = tempfile::tempdir().unwrap();
        let logs_dir = dir.path().join("logs");
        let notifier = RecordingFatalNotifier::default();
        let message = report_fatal_db_error(
            &notifier,
            Path::new("library.db"),
            &logs_dir,
            &AppError::msg("migration boom"),
        );
        assert!(message.contains("数据库升级失败"));
        assert!(message.contains("migration boom"));
        {
            let calls = notifier.calls.lock().unwrap();
            assert_eq!(calls.len(), 1);
            assert_eq!(calls[0].0, "数据库升级失败");
            assert_eq!(calls[0].1, message);
        }
        let fatal_log = std::fs::read_to_string(logs_dir.join("fatal.log")).unwrap();
        assert!(fatal_log.contains("database_init_failed: migration boom"));
    }

    #[test]
    fn fatal_db_error_headless_notifier_falls_back_to_stderr_and_log_without_dialog() {
        let dir = tempfile::tempdir().unwrap();
        let logs_dir = dir.path().join("logs");
        let notifier = NativeFatalErrorNotifier::headless();
        let message = report_fatal_db_error(
            &notifier,
            Path::new("library.db"),
            &logs_dir,
            &AppError::msg("headless boom"),
        );
        assert!(message.contains("headless boom"));
        let fatal_log = std::fs::read_to_string(logs_dir.join("fatal.log")).unwrap();
        assert!(fatal_log.contains("database_init_failed: headless boom"));
    }
}
