//! Bridge runtime: owns the `CoreHost`, `AppState` and logging guard created by
//! `bootstrap()` and released by `shutdown()` (the Dart `AppLifecycleContract`
//! implementation calls these two functions).

use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Instant;

use serde_json::{json, Value};
use teacell_core::bootstrap;
use teacell_core::error::AppError;
use teacell_core::host::{platform_resource_dir, CoreHost, EventSink};
use teacell_core::observability::LoggingGuard;
use teacell_core::state::AppState;
use teacell_core::usecases::platform_cmd;

use crate::error::BridgeError;
use crate::restart::{default_restarter, AppRestarter};

pub(crate) struct HubEventSink;

impl EventSink for HubEventSink {
    fn emit(&self, event: &str, payload: Value) {
        crate::events::hub().publish(event, payload);
    }
}

pub struct BridgeRuntime {
    host: CoreHost,
    state: Arc<AppState>,
    data_dir: PathBuf,
    restarter: Arc<dyn AppRestarter>,
    _log_guard: Option<LoggingGuard>,
}

static RUNTIME: OnceLock<Mutex<Option<BridgeRuntime>>> = OnceLock::new();

fn slot() -> &'static Mutex<Option<BridgeRuntime>> {
    RUNTIME.get_or_init(|| Mutex::new(None))
}

/// Host used for commands that only need dialogs/opener (works before bootstrap).
pub fn build_host() -> CoreHost {
    CoreHost::new(platform_resource_dir(), Arc::new(HubEventSink))
}

fn bridge_runtime(
    host: CoreHost,
    data_dir: PathBuf,
    state: Arc<AppState>,
    log_guard: Option<LoggingGuard>,
    run_startup_maintenance: bool,
    restarter: Arc<dyn AppRestarter>,
) -> BridgeRuntime {
    let agent_sink: teacell_core::services::agent_runtime::EventSink = Arc::new(|frame| {
        crate::events::hub().publish("agent-host-event", frame);
    });
    state.agent_runtime.configure_for_host(
        &host,
        &data_dir,
        Arc::clone(&state.db),
        Arc::clone(&state.library_maintenance),
        agent_sink,
    );
    if run_startup_maintenance {
        bootstrap::spawn_startup_maintenance(&state);
    }
    BridgeRuntime {
        host,
        state,
        data_dir,
        restarter,
        _log_guard: log_guard,
    }
}

impl BridgeRuntime {
    fn describe(&self, already_running: bool) -> Result<String, BridgeError> {
        let capabilities =
            platform_cmd::get_platform_capabilities().map_err(BridgeError::from_app_error)?;
        let capabilities = serde_json::to_value(capabilities)
            .map_err(|error| BridgeError::internal(format!("平台能力序列化失败: {error}")))?;
        let payload = json!({
            "dataDir": self.data_dir.to_string_lossy(),
            "platformCapabilities": capabilities,
            "eventChannels": crate::events::EVENT_CHANNELS,
            "alreadyRunning": already_running,
        });
        serde_json::to_string(&payload)
            .map_err(|error| BridgeError::internal(format!("bootstrap 结果序列化失败: {error}")))
    }
}

fn bootstrap_runtime(
    explicit_data_dir: Option<PathBuf>,
    restarter: Arc<dyn AppRestarter>,
) -> Result<String, BridgeError> {
    let mut guard = slot()
        .lock()
        .map_err(|_| BridgeError::internal("桥接运行时锁中毒"))?;
    if let Some(runtime) = guard.as_ref() {
        return runtime.describe(true);
    }
    let host = build_host();
    let (data_dir, state, log_guard) = match explicit_data_dir {
        Some(data_dir) => {
            let (state, log_guard) = prepare_isolated_startup(&data_dir)?;
            (data_dir, state, Some(log_guard))
        }
        None => {
            let startup = bootstrap::prepare_startup_with_host(&host);
            (startup.data_dir, startup.state, Some(startup.log_guard))
        }
    };
    let runtime = bridge_runtime(host, data_dir, state, log_guard, true, restarter);
    let info = runtime.describe(false)?;
    *guard = Some(runtime);
    Ok(info)
}

/// Initialize the bridge runtime through the core `CoreHost` + bootstrap path.
pub fn bootstrap() -> Result<String, BridgeError> {
    bootstrap_runtime(None, default_restarter())
}

/// Initialize the bridge runtime in an explicit data directory.
///
/// Mirrors `teacell_core::bootstrap::prepare_startup_with_host` for isolated
/// tests and development runs. The packaged application calls [`bootstrap`],
/// which uses the core default data directory.
pub fn bootstrap_with_data_dir(data_dir: PathBuf) -> Result<String, BridgeError> {
    bootstrap_runtime(Some(data_dir), default_restarter())
}

/// Stop owned background services (Agent Host child processes, MCP bridge,
/// managed Ollama), cancel event streams and drop the logging guard. Idempotent.
pub fn shutdown() -> Result<String, BridgeError> {
    let started = Instant::now();
    let runtime = {
        let mut guard = slot()
            .lock()
            .map_err(|_| BridgeError::internal("桥接运行时锁中毒"))?;
        guard.take()
    };
    let was_running = runtime.is_some();
    if let Some(runtime) = runtime {
        bootstrap::shutdown(&runtime.state);
        crate::events::hub().close_all();
        drop(runtime);
    } else {
        crate::events::hub().close_all();
    }
    let shutdown_ms = started.elapsed().as_millis() as u64;
    Ok(json!({ "shutdownMs": shutdown_ms, "wasRunning": was_running }).to_string())
}

pub fn require_state() -> Result<Arc<AppState>, BridgeError> {
    let guard = slot()
        .lock()
        .map_err(|_| BridgeError::internal("桥接运行时锁中毒"))?;
    match guard.as_ref() {
        Some(runtime) => Ok(Arc::clone(&runtime.state)),
        None => Err(BridgeError::not_initialized()),
    }
}

/// Returns the runtime state together with the restart strategy installed for
/// this runtime (`restore_db` uses it after a successful restore).
pub fn require_state_and_restarter() -> Result<(Arc<AppState>, Arc<dyn AppRestarter>), BridgeError>
{
    let guard = slot()
        .lock()
        .map_err(|_| BridgeError::internal("桥接运行时锁中毒"))?;
    match guard.as_ref() {
        Some(runtime) => Ok((Arc::clone(&runtime.state), Arc::clone(&runtime.restarter))),
        None => Err(BridgeError::not_initialized()),
    }
}

/// Returns the runtime host when bootstrapped, otherwise a fresh native host.
pub fn require_host() -> CoreHost {
    if let Ok(guard) = slot().lock() {
        if let Some(runtime) = guard.as_ref() {
            return runtime.host.clone();
        }
    }
    build_host()
}

pub fn require_host_and_state() -> Result<(CoreHost, Arc<AppState>), BridgeError> {
    let guard = slot()
        .lock()
        .map_err(|_| BridgeError::internal("桥接运行时锁中毒"))?;
    match guard.as_ref() {
        Some(runtime) => Ok((runtime.host.clone(), Arc::clone(&runtime.state))),
        None => Err(BridgeError::not_initialized()),
    }
}

fn prepare_isolated_startup(data_dir: &Path) -> Result<(Arc<AppState>, LoggingGuard), BridgeError> {
    use teacell_core::{db, observability, services};

    std::fs::create_dir_all(data_dir)
        .map_err(|error| BridgeError::from_app_error(AppError::Io(error)))?;
    let log_guard = observability::init_logging(data_dir);
    let db_path = data_dir.join("library.db");
    let conn = db::init(&db_path).map_err(BridgeError::from_app_error)?;
    if let Err(error) = services::managed_library::initialize_runtime(&conn) {
        eprintln!("isolated startup: initialize_runtime failed: {error}");
    }
    if let Some(id) = services::installation::installed_tutorial_id() {
        let _ = db::settings::normalize_tutorial_installation(&conn, &id);
    }
    if let Ok(saved) = db::settings::get_settings(&conn) {
        let _ = observability::set_log_level(&saved.log_level);
    }
    let _ = db::ensure_default_taxonomy(&conn);
    let state = Arc::new(AppState::new(conn, data_dir.to_path_buf()));
    state.refresh_schema_features();
    Ok((state, log_guard))
}

/// Test helper: bootstrap an isolated runtime with an injected `CoreHost`
/// (for example to verify dialogs route through `CoreHost.dialogs`).
#[cfg(test)]
pub(crate) fn bootstrap_isolated_with_host_for_test(
    host: CoreHost,
    data_dir: PathBuf,
) -> Result<String, BridgeError> {
    bootstrap_isolated_with_restarter_for_test(host, data_dir, default_restarter())
}

/// Test helper: bootstrap an isolated runtime with an injected `CoreHost` and
/// an injected [`AppRestarter`] (so `restore_db` tests never spawn or exit the
/// test runner).
#[cfg(test)]
pub(crate) fn bootstrap_isolated_with_restarter_for_test(
    host: CoreHost,
    data_dir: PathBuf,
    restarter: Arc<dyn AppRestarter>,
) -> Result<String, BridgeError> {
    let mut guard = slot()
        .lock()
        .map_err(|_| BridgeError::internal("桥接运行时锁中毒"))?;
    if let Some(runtime) = guard.as_ref() {
        return runtime.describe(true);
    }
    let (state, log_guard) = prepare_isolated_startup(&data_dir)?;
    let runtime = bridge_runtime(host, data_dir, state, Some(log_guard), false, restarter);
    let info = runtime.describe(false)?;
    *guard = Some(runtime);
    Ok(info)
}
