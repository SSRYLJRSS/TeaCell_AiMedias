use std::collections::HashSet;
use std::path::PathBuf;
use std::sync::{Arc, Mutex, MutexGuard, OnceLock};
use std::time::Instant;

use serde_json::{json, Value};
use teacell_core::contracts::agent::AgentErrorCode;
use teacell_core::error::AppError;
use teacell_core::host::{CoreHost, FileDialogProvider};

use crate::api::{COMMAND_COUNT, COMMAND_DOMAINS};
use crate::error::BridgeError;
use crate::events::EventHub;
use crate::restart::{AppRestarter, SystemRestarter};

fn runtime_test_lock() -> MutexGuard<'static, ()> {
    static LOCK: OnceLock<Mutex<()>> = OnceLock::new();
    LOCK.get_or_init(|| Mutex::new(()))
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner)
}

struct RuntimeCleanup;

impl Drop for RuntimeCleanup {
    fn drop(&mut self) {
        let _ = crate::runtime::shutdown();
    }
}

fn api_source(domain: &str) -> &'static str {
    match domain {
        "bootstrap" => include_str!("api/bootstrap.rs"),
        "settings" => include_str!("api/settings.rs"),
        "library_maintenance" => include_str!("api/library_maintenance.rs"),
        "assets" => include_str!("api/assets.rs"),
        "tags" => include_str!("api/tags.rs"),
        "selections" => include_str!("api/selections.rs"),
        "import" => include_str!("api/import.rs"),
        "search" => include_str!("api/search.rs"),
        "conversations" => include_str!("api/conversations.rs"),
        "agent" => include_str!("api/agent.rs"),
        "plans_ops" => include_str!("api/plans_ops.rs"),
        "ai_tagging" => include_str!("api/ai_tagging.rs"),
        other => panic!("unknown bridge domain: {other}"),
    }
}

fn pub_fn_names(source: &str) -> Vec<String> {
    let mut names = Vec::new();
    for line in source.lines() {
        if let Some(rest) = line.strip_prefix("pub fn ") {
            if let Some((name, _)) = rest.split_once('(') {
                names.push(name.trim().to_string());
            }
        }
    }
    names
}

const NON_COMMAND_FUNCTIONS: [&str; 5] = [
    "bootstrap",
    "bootstrap_with_data_dir",
    "shutdown",
    "subscribe_events",
    "unsubscribe_events",
];

#[test]
fn command_catalog_exposes_exactly_240_unique_usecase_commands() {
    assert_eq!(COMMAND_COUNT, 240);
    let catalog_count: usize = COMMAND_DOMAINS
        .iter()
        .map(|(_, commands)| commands.len())
        .sum();
    assert_eq!(catalog_count, COMMAND_COUNT);
    assert_eq!(COMMAND_DOMAINS.len(), 12);

    let mut all = HashSet::new();
    let expected_counts = [
        ("bootstrap", 3usize),
        ("settings", 55),
        ("library_maintenance", 7),
        ("assets", 33),
        ("tags", 38),
        ("selections", 14),
        ("import", 28),
        ("search", 5),
        ("conversations", 12),
        ("agent", 8),
        ("plans_ops", 21),
        ("ai_tagging", 16),
    ];
    for (&(domain, listed), (expected_domain, expected_count)) in
        COMMAND_DOMAINS.iter().zip(expected_counts)
    {
        assert_eq!(domain, expected_domain);
        assert_eq!(listed.len(), expected_count, "domain {domain}");

        let mut actual: Vec<String> = pub_fn_names(api_source(domain))
            .into_iter()
            .filter(|name| !NON_COMMAND_FUNCTIONS.contains(&name.as_str()))
            .collect();
        actual.sort();
        let mut expected: Vec<String> = listed.iter().map(|name| (*name).to_string()).collect();
        expected.sort();
        assert_eq!(actual, expected, "catalog/source drift in domain {domain}");

        for &name in listed {
            assert!(
                all.insert(name.to_string()),
                "duplicate command name across domains: {name}"
            );
        }
    }
    assert_eq!(all.len(), 240);

    let events_source = include_str!("api/events.rs");
    let mut events_fns = pub_fn_names(events_source);
    events_fns.sort();
    assert_eq!(
        events_fns,
        vec![
            "event_channels".to_string(),
            "subscribe_events".to_string(),
            "unsubscribe_events".to_string(),
        ]
    );
}

#[test]
fn bridge_error_preserves_core_codes_and_causes_losslessly() {
    for (code, raw) in [
        (AgentErrorCode::MaintenanceActive, "MAINTENANCE_ACTIVE"),
        (AgentErrorCode::PlanChanged, "PLAN_CHANGED"),
        (AgentErrorCode::GrantRevoked, "GRANT_REVOKED"),
    ] {
        let app_error = AppError::from(code);
        let message = app_error.to_string();
        let bridge = BridgeError::from_app_error(app_error);
        assert_eq!(bridge.code, raw);
        assert_eq!(bridge.message, message);
        assert_eq!(bridge.cause, None);
    }

    let io_error = BridgeError::from_app_error(AppError::Io(std::io::Error::new(
        std::io::ErrorKind::PermissionDenied,
        "file is locked",
    )));
    assert_eq!(io_error.code, "IO");
    assert!(io_error.message.contains("file is locked"));
    assert_eq!(io_error.cause.as_deref(), Some("file is locked"));

    // The same envelope is used by every command result path.
    let via_result: Result<String, BridgeError> =
        crate::support::encode_result::<()>(Err(AppError::from(AgentErrorCode::PlanChanged)));
    let via_result = via_result.expect_err("plan change must stay an error");
    assert_eq!(via_result.code, "PLAN_CHANGED");
    assert_eq!(via_result.cause, None);

    let invalid_json = crate::api::settings::get_settings("not-json".to_string())
        .expect_err("malformed args JSON must be rejected");
    assert_eq!(invalid_json.code, "INVALID_ARG");

    let missing_field = crate::api::settings::save_ai_connection("{}".to_string())
        .expect_err("missing required arguments must be rejected");
    assert_eq!(missing_field.code, "INVALID_ARG");
}

#[test]
fn event_hub_forwards_all_12_channels_and_payloads_verbatim() {
    assert_eq!(crate::events::EVENT_CHANNELS.len(), 12);
    let expected_channels = [
        "agent-host-event",
        "ai://progress",
        "dedup://progress",
        "export://progress",
        "import://progress",
        "palette://updated",
        "media_refill://progress",
        "palette_colors://done",
        "ollama://pull-progress",
        "ollama://install-log",
        "ollama://install-progress",
        "super-search://progress",
    ];
    let mut unique = HashSet::new();
    for (index, channel) in expected_channels.iter().enumerate() {
        assert_eq!(crate::events::EVENT_CHANNELS[index], *channel);
        assert!(unique.insert(*channel));
    }
    assert_eq!(unique.len(), 12);

    let hub = EventHub::new();
    let (token, receiver, cancel) = hub.register(7);
    assert_eq!(token, 1);
    assert_eq!(hub.subscriber_count(), 1);

    let payloads: Vec<Value> = (0..12)
        .map(|index| {
            json!({
                "index": index,
                "channel": expected_channels[index],
                "nested": {"label": "茶馆", "items": [1, 2, 3]},
            })
        })
        .collect();
    for (index, channel) in expected_channels.iter().enumerate() {
        hub.publish(channel, payloads[index].clone());
    }

    for (index, channel) in expected_channels.iter().enumerate() {
        let event = receiver
            .recv_timeout(std::time::Duration::from_secs(1))
            .expect("published event must arrive");
        assert_eq!(event.channel, *channel);
        let decoded: Value = serde_json::from_str(&event.payload).expect("payload is JSON");
        assert_eq!(decoded, payloads[index]);
        assert_eq!(
            event.payload,
            serde_json::to_string(&payloads[index]).unwrap()
        );
    }

    assert!(hub.unsubscribe(7));
    assert!(!hub.unsubscribe(7));
    assert!(cancel.load(std::sync::atomic::Ordering::Acquire));
    assert_eq!(hub.subscriber_count(), 0);
    hub.publish("ai://progress", json!({"ignored": true}));
    assert!(receiver.try_recv().is_err());

    let (_token_a, receiver_a, cancel_a) = hub.register(11);
    let (token_b, receiver_b, cancel_b) = hub.register(11);
    assert_eq!(hub.subscriber_count(), 1);
    assert!(cancel_a.load(std::sync::atomic::Ordering::Acquire));
    hub.publish("export://progress", json!({"n": 1}));
    assert!(receiver_a.try_recv().is_err());
    assert_eq!(
        receiver_b
            .recv_timeout(std::time::Duration::from_secs(1))
            .unwrap()
            .channel,
        "export://progress"
    );
    assert_eq!(token_b, 3);
    assert!(!cancel_b.load(std::sync::atomic::Ordering::Acquire));

    hub.close_all();
    assert!(cancel_b.load(std::sync::atomic::Ordering::Acquire));
    assert_eq!(hub.subscriber_count(), 0);
    let channels = crate::api::events::event_channels().unwrap();
    assert_eq!(channels, expected_channels);
}

#[derive(Default)]
struct RecordingDialogs {
    calls: Mutex<Vec<String>>,
}

impl RecordingDialogs {
    fn calls(&self) -> Vec<String> {
        self.calls.lock().unwrap().clone()
    }
}

impl FileDialogProvider for RecordingDialogs {
    fn pick_folder(&self, title: &str) -> Option<PathBuf> {
        self.calls
            .lock()
            .unwrap()
            .push(format!("pick_folder:{title}"));
        Some(PathBuf::from("/picked/folder"))
    }

    fn pick_file(&self, title: &str) -> Option<PathBuf> {
        self.calls
            .lock()
            .unwrap()
            .push(format!("pick_file:{title}"));
        Some(PathBuf::from("/picked/file"))
    }

    fn pick_files(&self, title: &str) -> Option<Vec<PathBuf>> {
        self.calls
            .lock()
            .unwrap()
            .push(format!("pick_files:{title}"));
        Some(vec![PathBuf::from("/picked/a"), PathBuf::from("/picked/b")])
    }

    fn pick_files_with_extensions(
        &self,
        title: &str,
        extensions: &[String],
    ) -> Option<Vec<PathBuf>> {
        self.calls.lock().unwrap().push(format!(
            "pick_files_with_extensions:{title}:{}",
            extensions.join(",")
        ));
        Some(vec![
            PathBuf::from("/picked/a.png"),
            PathBuf::from("/picked/b.png"),
        ])
    }

    fn save_file(&self, title: &str) -> Option<PathBuf> {
        self.calls
            .lock()
            .unwrap()
            .push(format!("save_file:{title}"));
        Some(PathBuf::from("/picked/saved"))
    }

    fn save_file_as(
        &self,
        title: &str,
        default_name: &str,
        extensions: &[String],
    ) -> Option<PathBuf> {
        self.calls.lock().unwrap().push(format!(
            "save_file_as:{title}:{default_name}:{}",
            extensions.join(",")
        ));
        Some(PathBuf::from("/picked/saved.csv"))
    }
}

#[test]
fn new_dialog_commands_route_through_core_host_dialogs() {
    let _lock = runtime_test_lock();
    let _cleanup = RuntimeCleanup;
    let temp = tempfile::tempdir().unwrap();
    let dialogs = Arc::new(RecordingDialogs::default());
    let host = CoreHost::headless(PathBuf::from(".")).with_dialogs(dialogs.clone());
    crate::runtime::bootstrap_isolated_with_host_for_test(host, temp.path().to_path_buf())
        .expect("isolated bootstrap");

    let saved = crate::api::settings::save_file(
        r#"{"title":"导出","defaultPath":"out.csv","extensions":["csv"]}"#.to_string(),
    )
    .expect("save_file");
    assert_eq!(
        serde_json::from_str::<Option<String>>(&saved)
            .unwrap()
            .as_deref(),
        Some("/picked/saved.csv")
    );

    let folder =
        crate::api::settings::pick_folder_for_migration(r#"{"title":"迁移目录"}"#.to_string())
            .expect("pick_folder_for_migration");
    assert_eq!(
        serde_json::from_str::<Option<String>>(&folder)
            .unwrap()
            .as_deref(),
        Some("/picked/folder")
    );

    let picked =
        crate::api::import::pick_files(r#"{"title":"导入","extensions":["png"]}"#.to_string())
            .expect("pick_files");
    assert_eq!(
        serde_json::from_str::<Option<Vec<String>>>(&picked).unwrap(),
        Some(vec![
            "/picked/a.png".to_string(),
            "/picked/b.png".to_string()
        ])
    );

    assert_eq!(
        dialogs.calls(),
        vec![
            "save_file_as:导出:out.csv:csv".to_string(),
            "pick_folder:迁移目录".to_string(),
            "pick_files_with_extensions:导入:png".to_string(),
        ]
    );

    let shutdown = crate::runtime::shutdown().expect("shutdown");
    let shutdown: Value = serde_json::from_str(&shutdown).unwrap();
    assert_eq!(shutdown["wasRunning"], true);
    let again: Value =
        serde_json::from_str(&crate::runtime::shutdown().expect("idempotent shutdown")).unwrap();
    assert_eq!(again["wasRunning"], false);
    let state_error = match crate::runtime::require_state() {
        Ok(_) => panic!("runtime must be released after shutdown"),
        Err(error) => error,
    };
    assert_eq!(state_error.code, "NOT_INITIALIZED");
}

#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
fn windows_process_alive(pid: u32) -> bool {
    let filter = format!("PID eq {pid}");
    let Ok(output) = std::process::Command::new("tasklist")
        .args(["/FI", &filter, "/NH", "/FO", "CSV"])
        .output()
    else {
        return true;
    };
    let text = String::from_utf8_lossy(&output.stdout).to_ascii_lowercase();
    text.contains("node.exe") && text.contains(&pid.to_string())
}

#[test]
fn bootstrap_and_shutdown_are_isolated_fast_and_stop_agent_host() {
    let _lock = runtime_test_lock();
    let _cleanup = RuntimeCleanup;
    let temp = tempfile::tempdir().unwrap();
    let data_dir = temp.path().to_path_buf();

    let boot =
        crate::api::bootstrap::bootstrap_with_data_dir(data_dir.to_string_lossy().into_owned())
            .expect("bootstrap_with_data_dir");
    let boot_json: Value = serde_json::from_str(&boot).unwrap();
    assert_eq!(boot_json["alreadyRunning"], false);
    assert_eq!(boot_json["dataDir"], data_dir.to_string_lossy().as_ref());
    assert_eq!(boot_json["platformCapabilities"]["schemaVersion"], 1);
    assert_eq!(boot_json["eventChannels"].as_array().unwrap().len(), 12);

    // A second bootstrap (optionally with another path) reuses the live runtime
    // and never touches the user's default data directory.
    let second: Value =
        serde_json::from_str(&crate::api::bootstrap::bootstrap().expect("second bootstrap"))
            .unwrap();
    assert_eq!(second["alreadyRunning"], true);
    assert_eq!(second["dataDir"], data_dir.to_string_lossy().as_ref());

    let settings: Value =
        serde_json::from_str(&crate::api::settings::get_settings("{}".to_string()).unwrap())
            .unwrap();
    assert!(
        settings.is_object(),
        "get_settings returns the settings object"
    );
    let capabilities: Value = serde_json::from_str(
        &crate::api::bootstrap::get_platform_capabilities("{}".to_string()).unwrap(),
    )
    .unwrap();
    assert_eq!(capabilities["schemaVersion"], 1);

    #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
    let host_pid = {
        let started =
            crate::api::agent::agent_host_start(r#"{"recoverStrandedHost":false}"#.to_string())
                .expect("agent host should start with repository dev resources");
        assert!(serde_json::from_str::<Value>(&started).unwrap().is_object());
        let owner_path = data_dir
            .join("agent-runtime")
            .join("host.lock")
            .join("owner.json");
        let owner: Value =
            serde_json::from_str(&std::fs::read_to_string(&owner_path).unwrap()).unwrap();
        let pid = owner["pid"].as_u64().expect("owner pid") as u32;
        assert!(
            windows_process_alive(pid),
            "agent host node.exe must be running"
        );
        pid
    };

    let started = Instant::now();
    let shutdown = crate::api::bootstrap::shutdown().expect("shutdown");
    let elapsed = started.elapsed();
    let shutdown_json: Value = serde_json::from_str(&shutdown).unwrap();
    assert_eq!(shutdown_json["wasRunning"], true);
    assert!(
        elapsed.as_millis() <= 1000,
        "shutdown exceeded 1s budget: {} ms",
        elapsed.as_millis()
    );

    #[cfg(all(target_os = "windows", target_arch = "x86_64"))]
    {
        let deadline = Instant::now() + std::time::Duration::from_secs(2);
        while windows_process_alive(host_pid) && Instant::now() < deadline {
            std::thread::sleep(std::time::Duration::from_millis(20));
        }
        assert!(
            !windows_process_alive(host_pid),
            "agent host node.exe pid {host_pid} survived shutdown"
        );
    }

    let again: Value =
        serde_json::from_str(&crate::api::bootstrap::shutdown().expect("idempotent shutdown"))
            .unwrap();
    assert_eq!(again["wasRunning"], false);

    let not_initialized =
        crate::api::settings::get_settings("{}".to_string()).expect_err("runtime released");
    assert_eq!(not_initialized.code, "NOT_INITIALIZED");
}

struct RecordingRestarter {
    events: Arc<Mutex<Vec<String>>>,
    outcome: Result<(), BridgeError>,
}

impl RecordingRestarter {
    fn new(events: Arc<Mutex<Vec<String>>>) -> Self {
        Self {
            events,
            outcome: Ok(()),
        }
    }

    fn failing(events: Arc<Mutex<Vec<String>>>, error: BridgeError) -> Self {
        Self {
            events,
            outcome: Err(error),
        }
    }
}

impl AppRestarter for RecordingRestarter {
    fn restart(&self) -> Result<(), BridgeError> {
        self.events
            .lock()
            .unwrap()
            .push("restart:begin".to_string());
        // Follow the production restarter contract: shut the bridge runtime
        // down before launching the replacement process, then record what the
        // shutdown observed (runtime still live, within the 1s budget).
        let started = Instant::now();
        let report = crate::runtime::shutdown().expect("shutdown during restart");
        let elapsed_ms = started.elapsed().as_millis();
        let report: Value = serde_json::from_str(&report).expect("shutdown report json");
        self.events.lock().unwrap().push(format!(
            "shutdown:wasRunning={},underBudget={}",
            report["wasRunning"],
            elapsed_ms <= 1000
        ));
        self.events.lock().unwrap().push("restart:end".to_string());
        self.outcome.clone()
    }
}

fn make_valid_backup(temp: &tempfile::TempDir) -> PathBuf {
    let backup = temp.path().join("backup.db");
    let backup_result =
        crate::api::settings::backup_db(json!({ "target": backup.to_string_lossy() }).to_string())
            .expect("backup_db should succeed in the isolated data dir");
    assert_eq!(backup_result, "null");
    assert!(backup.is_file(), "backup file must exist before restoring");
    backup
}

#[test]
fn restore_db_success_triggers_restart_after_runtime_shutdown() {
    let _lock = runtime_test_lock();
    let _cleanup = RuntimeCleanup;
    let temp = tempfile::tempdir().unwrap();
    let events: Arc<Mutex<Vec<String>>> = Arc::new(Mutex::new(Vec::new()));
    let host = CoreHost::headless(PathBuf::from("."));
    crate::runtime::bootstrap_isolated_with_restarter_for_test(
        host,
        temp.path().to_path_buf(),
        Arc::new(RecordingRestarter::new(Arc::clone(&events))),
    )
    .expect("isolated bootstrap");

    let backup = make_valid_backup(&temp);
    let restored =
        crate::api::settings::restore_db(json!({ "source": backup.to_string_lossy() }).to_string())
            .expect("restore_db should succeed and invoke the injected restarter");
    assert_eq!(restored, "null");

    // Order: core restore succeeded -> restart hook began -> runtime shutdown
    // inside the restart step observed the live runtime and finished within
    // the <= 1s budget -> replacement launch (faked) -> restart returned.
    assert_eq!(
        *events.lock().unwrap(),
        vec![
            "restart:begin".to_string(),
            "shutdown:wasRunning=true,underBudget=true".to_string(),
            "restart:end".to_string(),
        ]
    );
    assert_eq!(
        crate::runtime::require_state()
            .err()
            .expect("runtime released after restart")
            .code,
        "NOT_INITIALIZED"
    );
    let again: Value = serde_json::from_str(&crate::runtime::shutdown().unwrap()).unwrap();
    assert_eq!(again["wasRunning"], false);
}

#[test]
fn restore_db_failure_does_not_restart_and_preserves_error_code() {
    let _lock = runtime_test_lock();
    let _cleanup = RuntimeCleanup;
    let temp = tempfile::tempdir().unwrap();
    let events: Arc<Mutex<Vec<String>>> = Arc::new(Mutex::new(Vec::new()));
    let host = CoreHost::headless(PathBuf::from("."));
    crate::runtime::bootstrap_isolated_with_restarter_for_test(
        host,
        temp.path().to_path_buf(),
        Arc::new(RecordingRestarter::new(Arc::clone(&events))),
    )
    .expect("isolated bootstrap");

    // 1. Missing backup file: core error code/message/cause pass through.
    let missing = temp.path().join("missing-backup.db");
    let error = crate::api::settings::restore_db(
        json!({ "source": missing.to_string_lossy() }).to_string(),
    )
    .expect_err("missing backup must fail");
    let core_error = AppError::msg("备份文件不存在");
    assert_eq!(error.code, core_error.code());
    assert_eq!(error.code, "ERROR");
    assert_eq!(error.message, core_error.to_string());
    assert_eq!(error.cause, None);

    // 2. Invalid/corrupt backup file: still a core-error passthrough.
    let corrupt = temp.path().join("corrupt-backup.db");
    std::fs::write(&corrupt, b"not a sqlite database at all").unwrap();
    let error = crate::api::settings::restore_db(
        json!({ "source": corrupt.to_string_lossy() }).to_string(),
    )
    .expect_err("corrupt backup must fail");
    assert_eq!(error.code, "ERROR");
    assert!(
        error.message.contains("备份"),
        "unexpected message: {}",
        error.message
    );

    // 3. Malformed arguments are rejected before any restore/restart attempt.
    let invalid = crate::api::settings::restore_db("{}".to_string()).expect_err("missing source");
    assert_eq!(invalid.code, "INVALID_ARG");

    // None of the failures may trigger a restart; the runtime stays alive.
    assert!(
        events.lock().unwrap().is_empty(),
        "failed restore must not invoke the restarter: {:?}",
        *events.lock().unwrap()
    );
    assert!(crate::runtime::require_state().is_ok());
    let still_running: Value =
        serde_json::from_str(&crate::runtime::shutdown().expect("shutdown")).unwrap();
    assert_eq!(still_running["wasRunning"], true);
}

#[test]
fn system_restarter_shuts_runtime_down_before_launching_replacement() {
    let _lock = runtime_test_lock();
    let _cleanup = RuntimeCleanup;
    let temp = tempfile::tempdir().unwrap();
    let host = CoreHost::headless(PathBuf::from("."));
    crate::runtime::bootstrap_isolated_with_host_for_test(host, temp.path().to_path_buf())
        .expect("isolated bootstrap");
    assert!(crate::runtime::require_state().is_ok());

    // Keep the real SystemRestarter ordering (shutdown first) but replace the
    // spawn+exit step so the test runner is not actually restarted.
    let events: Arc<Mutex<Vec<String>>> = Arc::new(Mutex::new(Vec::new()));
    let recorded = Arc::clone(&events);
    let restarter = SystemRestarter::with_launch_for_test(move || {
        let state_released = crate::runtime::require_state().is_err();
        recorded
            .lock()
            .unwrap()
            .push(format!("launch:state_released={state_released}"));
        Ok(())
    });
    restarter
        .restart()
        .expect("SystemRestarter must shut down before launching");

    assert_eq!(
        *events.lock().unwrap(),
        vec!["launch:state_released=true".to_string()]
    );
    let after_restart: Value =
        serde_json::from_str(&crate::runtime::shutdown().expect("idempotent shutdown")).unwrap();
    assert_eq!(after_restart["wasRunning"], false);
}

#[test]
fn restore_db_propagates_restarter_failure_without_swallowing() {
    let _lock = runtime_test_lock();
    let _cleanup = RuntimeCleanup;
    let temp = tempfile::tempdir().unwrap();
    let events: Arc<Mutex<Vec<String>>> = Arc::new(Mutex::new(Vec::new()));
    let restart_error = BridgeError {
        code: "RESTART_FAILED".to_string(),
        message: "重启失败：无法启动新的应用进程".to_string(),
        cause: Some("access denied".to_string()),
    };
    let host = CoreHost::headless(PathBuf::from("."));
    crate::runtime::bootstrap_isolated_with_restarter_for_test(
        host,
        temp.path().to_path_buf(),
        Arc::new(RecordingRestarter::failing(
            Arc::clone(&events),
            restart_error.clone(),
        )),
    )
    .expect("isolated bootstrap");

    let backup = make_valid_backup(&temp);
    let error =
        crate::api::settings::restore_db(json!({ "source": backup.to_string_lossy() }).to_string())
            .expect_err("restarter failure must surface as BridgeError");
    assert_eq!(error, restart_error);
    assert_eq!(error.code, "RESTART_FAILED");
    assert_eq!(error.message, "重启失败：无法启动新的应用进程");
    assert_eq!(error.cause.as_deref(), Some("access denied"));
    assert_eq!(
        *events.lock().unwrap(),
        vec![
            "restart:begin".to_string(),
            "shutdown:wasRunning=true,underBudget=true".to_string(),
            "restart:end".to_string(),
        ]
    );
    // The fake shut the runtime down before failing; the process itself stays
    // alive and the runtime slot is clean.
    assert_eq!(
        crate::runtime::require_state()
            .err()
            .expect("runtime released")
            .code,
        "NOT_INITIALIZED"
    );
}
