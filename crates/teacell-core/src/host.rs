//! Host capabilities injected into pure-Rust usecases.
//!
//! The Tauri shell supplies an event sink backed by `AppHandle::emit`; headless
//! callers and tests use [`CoreHost::headless`]. Fatal notifications, dialogs
//! and desktop opening have default native implementations so the core crate
//! stays free of Tauri, and every capability can be replaced with a test fake.

use std::path::{Path, PathBuf};
use std::sync::Arc;

use serde::Serialize;

/// Receives validated UI progress/status events emitted by usecases.
pub trait EventSink: Send + Sync {
    fn emit(&self, event: &str, payload: serde_json::Value);
}

#[derive(Debug, Default)]
pub struct NoopEventSink;

impl EventSink for NoopEventSink {
    fn emit(&self, _event: &str, _payload: serde_json::Value) {}
}

/// Reports fatal startup failures (for example a failed database migration).
pub trait FatalErrorNotifier: Send + Sync {
    /// Deliver a fatal error to the user. Native implementations show a
    /// blocking dialog when a desktop is available; headless environments fall
    /// back to stderr + tracing logs.
    fn notify(&self, title: &str, message: &str);
}

/// Whether a desktop GUI dialog can be shown in the current environment.
pub fn desktop_gui_available() -> bool {
    desktop_gui_available_from(|name| std::env::var_os(name))
}

/// Environment-based desktop detection with an injectable lookup for tests.
pub fn desktop_gui_available_from(env: impl Fn(&str) -> Option<std::ffi::OsString>) -> bool {
    if let Some(flag) = env("TEACELL_HEADLESS") {
        let flag = flag.to_string_lossy();
        if !flag.is_empty() && flag != "0" && !flag.eq_ignore_ascii_case("false") {
            return false;
        }
    }
    #[cfg(target_os = "linux")]
    {
        env("DISPLAY").is_some_and(|value| !value.is_empty())
            || env("WAYLAND_DISPLAY").is_some_and(|value| !value.is_empty())
    }
    #[cfg(any(target_os = "windows", target_os = "macos"))]
    {
        true
    }
    #[cfg(not(any(target_os = "windows", target_os = "macos", target_os = "linux")))]
    {
        env("DISPLAY").is_some_and(|value| !value.is_empty())
    }
}

fn deliver_fatal_message(
    gui_available: bool,
    title: &str,
    message: &str,
    show_dialog: impl FnOnce(&str, &str),
    emit_stderr: impl FnOnce(&str),
    emit_log: impl FnOnce(&str),
) {
    if gui_available {
        show_dialog(title, message);
    } else {
        emit_log(&format!("{title}: {message}"));
    }
    emit_stderr(message);
}

/// Default native fatal notifier: `rfd 0.16` blocking dialog with a headless
/// stderr + log fallback.
#[derive(Debug, Clone, Copy, Default)]
pub struct NativeFatalErrorNotifier {
    force_headless: bool,
}

impl NativeFatalErrorNotifier {
    pub fn new() -> Self {
        Self::default()
    }

    /// Explicit headless notifier that never constructs a GUI dialog.
    pub fn headless() -> Self {
        Self {
            force_headless: true,
        }
    }

    fn gui_available(&self) -> bool {
        !self.force_headless && desktop_gui_available()
    }
}

impl FatalErrorNotifier for NativeFatalErrorNotifier {
    fn notify(&self, title: &str, message: &str) {
        deliver_fatal_message(
            self.gui_available(),
            title,
            message,
            |title, message| {
                let _shown = rfd::MessageDialog::new()
                    .set_level(rfd::MessageLevel::Error)
                    .set_title(title)
                    .set_description(message)
                    .show();
            },
            |message| eprintln!("{message}"),
            |line| tracing::error!("{line}"),
        );
    }
}

/// Native file dialogs backed by `rfd 0.16` (Win32/Cocoa/GTK3).
pub trait FileDialogProvider: Send + Sync {
    fn pick_folder(&self, title: &str) -> Option<PathBuf>;
    fn pick_file(&self, title: &str) -> Option<PathBuf>;
    fn pick_files(&self, title: &str) -> Option<Vec<PathBuf>>;
    fn pick_files_with_extensions(
        &self,
        title: &str,
        extensions: &[String],
    ) -> Option<Vec<PathBuf>>;
    fn save_file(&self, title: &str) -> Option<PathBuf>;
    fn save_file_as(
        &self,
        title: &str,
        default_name: &str,
        extensions: &[String],
    ) -> Option<PathBuf>;
}

#[derive(Debug, Default, Clone, Copy)]
pub struct NativeFileDialogProvider;

impl FileDialogProvider for NativeFileDialogProvider {
    fn pick_folder(&self, title: &str) -> Option<PathBuf> {
        rfd::FileDialog::new().set_title(title).pick_folder()
    }

    fn pick_file(&self, title: &str) -> Option<PathBuf> {
        rfd::FileDialog::new().set_title(title).pick_file()
    }

    fn pick_files(&self, title: &str) -> Option<Vec<PathBuf>> {
        rfd::FileDialog::new().set_title(title).pick_files()
    }

    fn pick_files_with_extensions(
        &self,
        title: &str,
        extensions: &[String],
    ) -> Option<Vec<PathBuf>> {
        let mut dialog = rfd::FileDialog::new().set_title(title);
        if !extensions.is_empty() {
            let filters: Vec<&str> = extensions.iter().map(String::as_str).collect();
            dialog = dialog.add_filter("Supported files", &filters);
        }
        dialog.pick_files()
    }

    fn save_file(&self, title: &str) -> Option<PathBuf> {
        rfd::FileDialog::new().set_title(title).save_file()
    }

    fn save_file_as(
        &self,
        title: &str,
        default_name: &str,
        extensions: &[String],
    ) -> Option<PathBuf> {
        let mut dialog = rfd::FileDialog::new().set_title(title);
        if !default_name.trim().is_empty() {
            dialog = dialog.set_file_name(default_name);
        }
        if !extensions.is_empty() {
            let filters: Vec<&str> = extensions.iter().map(String::as_str).collect();
            dialog = dialog.add_filter("Supported files", &filters);
        }
        dialog.save_file()
    }
}

/// External URL/file opening and file-manager reveal.
pub trait SystemOpener: Send + Sync {
    fn open_url(&self, url: &str) -> Result<(), String>;
    fn open_path(&self, path: &str) -> Result<(), String>;
    fn reveal_in_folder(&self, path: &str) -> Result<(), String>;
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum HostPlatform {
    Windows,
    MacOs,
    Linux,
    Other,
}

pub fn current_platform() -> HostPlatform {
    #[cfg(target_os = "windows")]
    {
        HostPlatform::Windows
    }
    #[cfg(target_os = "macos")]
    {
        HostPlatform::MacOs
    }
    #[cfg(target_os = "linux")]
    {
        HostPlatform::Linux
    }
    #[cfg(not(any(target_os = "windows", target_os = "macos", target_os = "linux")))]
    {
        HostPlatform::Other
    }
}

/// Platform default resource directory, matching Tauri's `resource_dir`.
pub fn platform_resource_dir() -> PathBuf {
    let exe_dir = std::env::current_exe()
        .ok()
        .and_then(|path| path.parent().map(Path::to_path_buf))
        .unwrap_or_else(|| PathBuf::from("."));
    resource_dir_from_exe_dir(exe_dir, current_platform())
}

/// Apply the platform layout to an executable directory. macOS bundles keep
/// resources in `.app/Contents/Resources`; Windows/Linux use the exe parent.
pub fn resource_dir_from_exe_dir(exe_dir: PathBuf, platform: HostPlatform) -> PathBuf {
    if platform == HostPlatform::MacOs {
        if let Some(contents) = exe_dir.parent() {
            return contents.join("Resources");
        }
    }
    exe_dir
}

/// Percent-encode a path into a `file://` URI for Linux desktop integration.
pub fn file_uri_for_path(path: &str) -> String {
    const HEX: &[u8; 16] = b"0123456789ABCDEF";
    let mut encoded = String::with_capacity(path.len() + 8);
    for byte in path.bytes() {
        match byte {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'.' | b'_' | b'~' | b'/' => {
                encoded.push(char::from(byte));
            }
            _ => {
                encoded.push('%');
                encoded.push(char::from(HEX[usize::from(byte >> 4)]));
                encoded.push(char::from(HEX[usize::from(byte & 0x0f)]));
            }
        }
    }
    if encoded.starts_with('/') {
        format!("file://{encoded}")
    } else {
        format!("file:///{encoded}")
    }
}

/// Parent directory used by the Linux `xdg-open` fallback (directory paths
/// reveal themselves).
pub fn linux_parent_dir(path: &str) -> String {
    if Path::new(path).is_dir() {
        return path.to_string();
    }
    let trimmed = path.trim_end_matches('/');
    if trimmed.is_empty() {
        return "/".to_string();
    }
    match trimmed.rsplit_once('/') {
        Some((parent, _)) if !parent.is_empty() => parent.to_string(),
        Some((_, _)) => "/".to_string(),
        None => ".".to_string(),
    }
}

pub fn linux_dbus_args(path: &str) -> Vec<String> {
    let uri = file_uri_for_path(path);
    vec![
        "--session".to_string(),
        "--dest=org.freedesktop.FileManager1".to_string(),
        "--type=method_call".to_string(),
        "/org/freedesktop/FileManager1".to_string(),
        "org.freedesktop.FileManager1.ShowItems".to_string(),
        format!("array:string:{uri}"),
        "string:".to_string(),
    ]
}

/// Data-only reveal plan so platform command lines can be tested without
/// launching Explorer, Finder or a DBus dialog.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum RevealPlan {
    WindowsExplorer {
        program: String,
        args: Vec<String>,
    },
    MacOsOpen {
        program: String,
        args: Vec<String>,
    },
    LinuxDbusThenXdgOpen {
        dbus_program: String,
        dbus_args: Vec<String>,
        fallback_program: String,
        fallback_args: Vec<String>,
    },
    OpenParent(String),
}

pub fn reveal_plan(platform: HostPlatform, path: &str) -> RevealPlan {
    match platform {
        HostPlatform::Windows => RevealPlan::WindowsExplorer {
            program: "explorer.exe".to_string(),
            args: vec![format!("/select,{path}")],
        },
        HostPlatform::MacOs => RevealPlan::MacOsOpen {
            program: "open".to_string(),
            args: vec!["-R".to_string(), path.to_string()],
        },
        HostPlatform::Linux => RevealPlan::LinuxDbusThenXdgOpen {
            dbus_program: "dbus-send".to_string(),
            dbus_args: linux_dbus_args(path),
            fallback_program: "xdg-open".to_string(),
            fallback_args: vec![linux_parent_dir(path)],
        },
        HostPlatform::Other => RevealPlan::OpenParent(linux_parent_dir(path)),
    }
}

fn build_reveal_command(program: &str, args: &[String]) -> std::process::Command {
    let mut command = crate::utils::process::background_command(program);
    command.args(args);
    command
}

fn execute_reveal_plan(plan: RevealPlan) -> Result<(), String> {
    match plan {
        RevealPlan::WindowsExplorer { program, args } => build_reveal_command(&program, &args)
            .spawn()
            .map(|_| ())
            .map_err(|error| error.to_string()),
        RevealPlan::MacOsOpen { program, args } => {
            let status = build_reveal_command(&program, &args)
                .status()
                .map_err(|error| error.to_string())?;
            if status.success() {
                Ok(())
            } else {
                Err(format!("open -R exited with {status}"))
            }
        }
        RevealPlan::LinuxDbusThenXdgOpen {
            dbus_program,
            dbus_args,
            fallback_program,
            fallback_args,
        } => {
            let shown = build_reveal_command(&dbus_program, &dbus_args)
                .status()
                .map(|status| status.success())
                .unwrap_or(false);
            if shown {
                return Ok(());
            }
            build_reveal_command(&fallback_program, &fallback_args)
                .spawn()
                .map(|_| ())
                .map_err(|error| error.to_string())
        }
        RevealPlan::OpenParent(folder) => open::that(folder).map_err(|error| error.to_string()),
    }
}

#[derive(Debug, Default, Clone, Copy)]
pub struct NativeSystemOpener;

impl SystemOpener for NativeSystemOpener {
    fn open_url(&self, url: &str) -> Result<(), String> {
        open::that(url).map_err(|error| error.to_string())
    }

    fn open_path(&self, path: &str) -> Result<(), String> {
        open::that(path).map_err(|error| error.to_string())
    }

    fn reveal_in_folder(&self, path: &str) -> Result<(), String> {
        execute_reveal_plan(reveal_plan(current_platform(), path))
    }
}

#[derive(Clone)]
pub struct CoreHost {
    resource_dir: PathBuf,
    emitter: Arc<dyn EventSink>,
    fatal_notifier: Arc<dyn FatalErrorNotifier>,
    dialogs: Arc<dyn FileDialogProvider>,
    opener: Arc<dyn SystemOpener>,
}

impl std::fmt::Debug for CoreHost {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("CoreHost")
            .field("resource_dir", &self.resource_dir)
            .finish()
    }
}

impl CoreHost {
    pub fn new(resource_dir: PathBuf, emitter: Arc<dyn EventSink>) -> Self {
        Self {
            resource_dir,
            emitter,
            fatal_notifier: Arc::new(NativeFatalErrorNotifier::new()),
            dialogs: Arc::new(NativeFileDialogProvider),
            opener: Arc::new(NativeSystemOpener),
        }
    }

    pub fn headless(resource_dir: PathBuf) -> Self {
        Self {
            resource_dir,
            emitter: Arc::new(NoopEventSink),
            fatal_notifier: Arc::new(NativeFatalErrorNotifier::headless()),
            dialogs: Arc::new(NativeFileDialogProvider),
            opener: Arc::new(NativeSystemOpener),
        }
    }

    pub fn with_fatal_notifier(mut self, fatal_notifier: Arc<dyn FatalErrorNotifier>) -> Self {
        self.fatal_notifier = fatal_notifier;
        self
    }

    pub fn with_dialogs(mut self, dialogs: Arc<dyn FileDialogProvider>) -> Self {
        self.dialogs = dialogs;
        self
    }

    pub fn with_opener(mut self, opener: Arc<dyn SystemOpener>) -> Self {
        self.opener = opener;
        self
    }

    pub fn resource_dir(&self) -> &Path {
        &self.resource_dir
    }

    pub fn fatal_notifier(&self) -> &dyn FatalErrorNotifier {
        self.fatal_notifier.as_ref()
    }

    pub fn dialogs(&self) -> &dyn FileDialogProvider {
        self.dialogs.as_ref()
    }

    pub fn opener(&self) -> &dyn SystemOpener {
        self.opener.as_ref()
    }

    pub fn emit<T: Serialize>(&self, event: &str, payload: T) -> Result<(), String> {
        let value = serde_json::to_value(payload).map_err(|error| error.to_string())?;
        self.emitter.emit(event, value);
        Ok(())
    }

    pub fn pick_folder(&self, title: &str) -> Option<PathBuf> {
        self.dialogs.pick_folder(title)
    }

    pub fn pick_file(&self, title: &str) -> Option<PathBuf> {
        self.dialogs.pick_file(title)
    }

    pub fn pick_files(&self, title: &str) -> Option<Vec<PathBuf>> {
        self.dialogs.pick_files(title)
    }

    pub fn pick_files_with_extensions(
        &self,
        title: &str,
        extensions: &[String],
    ) -> Option<Vec<PathBuf>> {
        self.dialogs.pick_files_with_extensions(title, extensions)
    }

    pub fn save_file(&self, title: &str) -> Option<PathBuf> {
        self.dialogs.save_file(title)
    }

    pub fn save_file_as(
        &self,
        title: &str,
        default_name: &str,
        extensions: &[String],
    ) -> Option<PathBuf> {
        self.dialogs.save_file_as(title, default_name, extensions)
    }

    pub fn open_url(&self, url: &str) -> Result<(), String> {
        self.opener.open_url(url)
    }

    pub fn open_path(&self, path: &str) -> Result<(), String> {
        self.opener.open_path(path)
    }

    pub fn reveal_in_folder(&self, path: &str) -> Result<(), String> {
        self.opener.reveal_in_folder(path)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Mutex;

    #[derive(Default)]
    struct RecordingSink {
        events: Mutex<Vec<(String, serde_json::Value)>>,
    }

    impl EventSink for RecordingSink {
        fn emit(&self, event: &str, payload: serde_json::Value) {
            self.events
                .lock()
                .unwrap()
                .push((event.to_string(), payload));
        }
    }

    #[derive(Debug, Clone, PartialEq, Eq)]
    enum OpenerCall {
        OpenUrl(String),
        OpenPath(String),
        Reveal(String),
    }

    #[derive(Default)]
    struct RecordingOpener {
        calls: Mutex<Vec<OpenerCall>>,
        error: Option<String>,
    }

    impl RecordingOpener {
        fn failing(message: &str) -> Self {
            Self {
                calls: Mutex::new(Vec::new()),
                error: Some(message.to_string()),
            }
        }

        fn calls(&self) -> Vec<OpenerCall> {
            self.calls.lock().unwrap().clone()
        }

        fn record(&self, call: OpenerCall) -> Result<(), String> {
            self.calls.lock().unwrap().push(call);
            match &self.error {
                Some(error) => Err(error.clone()),
                None => Ok(()),
            }
        }
    }

    impl SystemOpener for RecordingOpener {
        fn open_url(&self, url: &str) -> Result<(), String> {
            self.record(OpenerCall::OpenUrl(url.to_string()))
        }

        fn open_path(&self, path: &str) -> Result<(), String> {
            self.record(OpenerCall::OpenPath(path.to_string()))
        }

        fn reveal_in_folder(&self, path: &str) -> Result<(), String> {
            self.record(OpenerCall::Reveal(path.to_string()))
        }
    }

    struct RecordingDialogs {
        calls: Mutex<Vec<String>>,
    }

    impl RecordingDialogs {
        fn new() -> Self {
            Self {
                calls: Mutex::new(Vec::new()),
            }
        }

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
            Some(vec![PathBuf::from("/picked/a.png")])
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
    fn emit_serializes_payload_to_event_sink() {
        let sink = Arc::new(RecordingSink::default());
        let host = CoreHost::new(PathBuf::from("."), sink.clone());
        host.emit("demo://event", serde_json::json!({ "n": 3 }))
            .unwrap();
        let events = sink.events.lock().unwrap();
        assert_eq!(events.len(), 1);
        assert_eq!(events[0].0, "demo://event");
        assert_eq!(events[0].1["n"], 3);
    }

    #[test]
    fn headless_host_emits_without_panicking() {
        let host = CoreHost::headless(PathBuf::from("."));
        assert!(host.emit("demo://event", 1).is_ok());
    }

    #[test]
    fn core_host_dialogs_route_through_injected_provider() {
        let dialogs = Arc::new(RecordingDialogs::new());
        let host = CoreHost::headless(PathBuf::from(".")).with_dialogs(dialogs.clone());
        assert_eq!(
            host.pick_folder("选择目录"),
            Some(PathBuf::from("/picked/folder"))
        );
        assert_eq!(
            host.pick_file("选择文件"),
            Some(PathBuf::from("/picked/file"))
        );
        assert_eq!(
            host.pick_files("多选"),
            Some(vec![PathBuf::from("/picked/a"), PathBuf::from("/picked/b")])
        );
        assert_eq!(
            host.pick_files_with_extensions("导入", &["png".to_string(), "jpg".to_string()]),
            Some(vec![PathBuf::from("/picked/a.png")])
        );
        assert_eq!(host.save_file("保存"), Some(PathBuf::from("/picked/saved")));
        assert_eq!(
            host.save_file_as("导出", "out.csv", &["csv".to_string()]),
            Some(PathBuf::from("/picked/saved.csv"))
        );
        assert_eq!(
            dialogs.calls(),
            vec![
                "pick_folder:选择目录".to_string(),
                "pick_file:选择文件".to_string(),
                "pick_files:多选".to_string(),
                "pick_files_with_extensions:导入:png,jpg".to_string(),
                "save_file:保存".to_string(),
                "save_file_as:导出:out.csv:csv".to_string(),
            ]
        );
    }

    #[test]
    fn core_host_dialog_usecases_use_injected_provider() {
        let dialogs = Arc::new(RecordingDialogs::new());
        let host = CoreHost::headless(PathBuf::from(".")).with_dialogs(dialogs.clone());
        let folder = crate::usecases::settings_cmd::pick_folder_for_migration(
            host.clone(),
            Some("迁移".to_string()),
        );
        assert_eq!(folder.as_deref(), Some("/picked/folder"));
        let saved = crate::usecases::settings_cmd::save_file(
            host.clone(),
            Some("导出".to_string()),
            Some("out.csv".to_string()),
            Some(vec!["csv".to_string()]),
        );
        assert_eq!(saved.as_deref(), Some("/picked/saved.csv"));
        let picked = crate::usecases::import_cmd::pick_files(
            host,
            Some("导入".to_string()),
            Some(vec!["png".to_string()]),
        );
        assert_eq!(picked, Some(vec!["/picked/a.png".to_string()]));
        assert_eq!(
            dialogs.calls(),
            vec![
                "pick_folder:迁移".to_string(),
                "save_file_as:导出:out.csv:csv".to_string(),
                "pick_files_with_extensions:导入:png".to_string(),
            ]
        );
    }

    #[test]
    fn core_host_opener_routes_through_injected_provider_and_maps_errors() {
        let opener = Arc::new(RecordingOpener::default());
        let host = CoreHost::headless(PathBuf::from(".")).with_opener(opener.clone());
        crate::usecases::settings_cmd::open_help_page(host.clone()).unwrap();
        host.open_path("/data").unwrap();
        host.reveal_in_folder("/data/a b.png").unwrap();
        assert_eq!(
            opener.calls(),
            vec![
                OpenerCall::OpenUrl(crate::usecases::settings_cmd::get_help_page_url()),
                OpenerCall::OpenPath("/data".to_string()),
                OpenerCall::Reveal("/data/a b.png".to_string()),
            ]
        );

        let failing = Arc::new(RecordingOpener::failing("boom"));
        let failing_host = CoreHost::headless(PathBuf::from(".")).with_opener(failing);
        let error = crate::usecases::settings_cmd::open_help_page(failing_host).unwrap_err();
        assert_eq!(error.to_string(), "打开使用帮助失败: boom");
    }

    #[test]
    fn core_host_fatal_notifier_uses_injected_provider() {
        let notifier = Arc::new(RecordingFatalNotifier::default());
        let host = CoreHost::headless(PathBuf::from(".")).with_fatal_notifier(notifier.clone());
        host.fatal_notifier().notify("标题", "消息");
        let calls = notifier.calls.lock().unwrap();
        assert_eq!(calls.len(), 1);
        assert_eq!(calls[0].0, "标题");
        assert_eq!(calls[0].1, "消息");
    }

    #[test]
    fn reveal_plan_windows_uses_explorer_select() {
        let path = r"C:\素材\a b#1.png";
        assert_eq!(
            reveal_plan(HostPlatform::Windows, path),
            RevealPlan::WindowsExplorer {
                program: "explorer.exe".to_string(),
                args: vec![format!("/select,{path}")],
            }
        );
    }

    #[test]
    fn reveal_plan_macos_uses_open_reverse() {
        let path = "/Applications/茶馆/图 1.png";
        assert_eq!(
            reveal_plan(HostPlatform::MacOs, path),
            RevealPlan::MacOsOpen {
                program: "open".to_string(),
                args: vec!["-R".to_string(), path.to_string()],
            }
        );
    }

    #[test]
    fn reveal_plan_linux_uses_percent_encoded_dbus_uri_and_xdg_fallback() {
        let path = "/home/茶馆/图 #1.png";
        let expected_uri = "file:///home/%E8%8C%B6%E9%A6%86/%E5%9B%BE%20%231.png";
        assert_eq!(file_uri_for_path(path), expected_uri);
        assert_eq!(
            reveal_plan(HostPlatform::Linux, path),
            RevealPlan::LinuxDbusThenXdgOpen {
                dbus_program: "dbus-send".to_string(),
                dbus_args: vec![
                    "--session".to_string(),
                    "--dest=org.freedesktop.FileManager1".to_string(),
                    "--type=method_call".to_string(),
                    "/org/freedesktop/FileManager1".to_string(),
                    "org.freedesktop.FileManager1.ShowItems".to_string(),
                    format!("array:string:{expected_uri}"),
                    "string:".to_string(),
                ],
                fallback_program: "xdg-open".to_string(),
                fallback_args: vec!["/home/茶馆".to_string()],
            }
        );
    }

    #[test]
    fn linux_parent_dir_handles_nested_root_and_relative_paths() {
        assert_eq!(linux_parent_dir("/home/茶馆/图 #1.png"), "/home/茶馆");
        assert_eq!(linux_parent_dir("/a.png"), "/");
        assert_eq!(linux_parent_dir("a.png"), ".");
    }

    #[test]
    fn linux_parent_dir_keeps_directory_paths() {
        let dir = tempfile::tempdir().unwrap();
        let dir_text = dir.path().to_string_lossy().into_owned();
        assert_eq!(linux_parent_dir(&dir_text), dir_text);
    }

    #[test]
    fn resource_dir_from_exe_dir_matches_platform_layouts() {
        let macos_exe_dir = Path::new("bundle")
            .join("Tea.app")
            .join("Contents")
            .join("MacOS");
        assert_eq!(
            resource_dir_from_exe_dir(macos_exe_dir.clone(), HostPlatform::MacOs),
            Path::new("bundle")
                .join("Tea.app")
                .join("Contents")
                .join("Resources")
        );
        for platform in [
            HostPlatform::Windows,
            HostPlatform::Linux,
            HostPlatform::Other,
        ] {
            assert_eq!(
                resource_dir_from_exe_dir(macos_exe_dir.clone(), platform),
                macos_exe_dir
            );
        }
    }

    #[test]
    fn headless_fatal_notification_skips_dialog_and_writes_stderr_and_log() {
        let mut dialog_calls = 0usize;
        let mut stderr = String::new();
        let mut log = String::new();
        deliver_fatal_message(
            false,
            "数据库升级失败",
            "boom",
            |_, _| dialog_calls += 1,
            |message| stderr.push_str(message),
            |line| log.push_str(line),
        );
        assert_eq!(dialog_calls, 0);
        assert!(stderr.contains("boom"));
        assert!(log.contains("数据库升级失败"));
        assert!(log.contains("boom"));
    }

    #[test]
    fn gui_fatal_notification_shows_dialog_and_stderr() {
        let mut dialog_title = String::new();
        let mut stderr = String::new();
        let mut log = String::new();
        deliver_fatal_message(
            true,
            "标题",
            "消息",
            |title, _| dialog_title.push_str(title),
            |message| stderr.push_str(message),
            |line| log.push_str(line),
        );
        assert_eq!(dialog_title, "标题");
        assert!(stderr.contains("消息"));
        assert!(log.is_empty());
    }

    #[test]
    fn desktop_gui_detection_honors_explicit_headless_override() {
        assert!(!desktop_gui_available_from(|name| {
            (name == "TEACELL_HEADLESS").then(|| std::ffi::OsString::from("1"))
        }));
        assert!(!desktop_gui_available_from(|name| {
            (name == "TEACELL_HEADLESS").then(|| std::ffi::OsString::from("true"))
        }));
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn desktop_gui_detection_requires_display_on_linux() {
        assert!(!desktop_gui_available_from(|_| None));
        assert!(desktop_gui_available_from(|name| {
            (name == "DISPLAY").then(|| std::ffi::OsString::from(":0"))
        }));
        assert!(desktop_gui_available_from(|name| {
            (name == "WAYLAND_DISPLAY").then(|| std::ffi::OsString::from("wayland-0"))
        }));
    }

    #[cfg(any(target_os = "windows", target_os = "macos"))]
    #[test]
    fn desktop_gui_detection_defaults_to_available_without_headless_override() {
        assert!(desktop_gui_available_from(|_| None));
    }

    #[cfg(target_os = "windows")]
    #[test]
    fn current_platform_and_resource_dir_use_windows_exe_parent() {
        assert_eq!(current_platform(), HostPlatform::Windows);
        let exe = std::env::current_exe().unwrap();
        assert_eq!(platform_resource_dir(), exe.parent().unwrap());
        let plan = reveal_plan(current_platform(), r"C:\素材\a b#1.png");
        assert!(matches!(plan, RevealPlan::WindowsExplorer { .. }));
    }

    #[cfg(target_os = "macos")]
    #[test]
    fn current_platform_and_resource_dir_use_macos_contents_resources() {
        assert_eq!(current_platform(), HostPlatform::MacOs);
        let exe = std::env::current_exe().unwrap();
        let expected = exe.parent().unwrap().parent().unwrap().join("Resources");
        assert_eq!(platform_resource_dir(), expected);
        let plan = reveal_plan(current_platform(), "/Applications/茶馆/图 1.png");
        assert!(matches!(plan, RevealPlan::MacOsOpen { .. }));
    }

    #[cfg(target_os = "linux")]
    #[test]
    fn current_platform_and_resource_dir_use_linux_exe_parent() {
        assert_eq!(current_platform(), HostPlatform::Linux);
        let exe = std::env::current_exe().unwrap();
        assert_eq!(platform_resource_dir(), exe.parent().unwrap());
        let plan = reveal_plan(current_platform(), "/home/茶馆/图 #1.png");
        assert!(matches!(plan, RevealPlan::LinuxDbusThenXdgOpen { .. }));
    }

    #[test]
    fn windows_reveal_plan_builds_through_background_command_path() {
        let path = r"C:\素材\a b#1.png";
        let RevealPlan::WindowsExplorer { program, args } =
            reveal_plan(HostPlatform::Windows, path)
        else {
            panic!("expected WindowsExplorer plan");
        };
        let expected_arg = format!("/select,{path}");
        assert_eq!(program, "explorer.exe");
        assert_eq!(args, vec![expected_arg.clone()]);
        let _ = crate::utils::process::take_recorded_background_commands();
        let command = build_reveal_command(&program, &args);
        assert_eq!(
            crate::utils::process::take_recorded_background_commands(),
            vec!["explorer.exe".to_string()]
        );
        assert_eq!(command.get_program(), std::ffi::OsStr::new("explorer.exe"));
        assert_eq!(
            command.get_args().collect::<Vec<_>>(),
            vec![std::ffi::OsStr::new(&expected_arg)]
        );
    }
}
