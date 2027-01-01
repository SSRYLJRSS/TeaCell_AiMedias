//! Host capabilities injected into pure-Rust usecases.
//!
//! The Tauri shell supplies an event sink backed by `AppHandle::emit`; headless
//! callers and tests use [`CoreHost::headless`]. Dialogs and desktop opening
//! have default native implementations so the core crate stays free of Tauri.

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

/// Platform default resource directory, matching Tauri's `resource_dir`.
pub fn platform_resource_dir() -> PathBuf {
    let exe_dir = std::env::current_exe()
        .ok()
        .and_then(|path| path.parent().map(Path::to_path_buf))
        .unwrap_or_else(|| PathBuf::from("."));
    #[cfg(target_os = "macos")]
    {
        if let Some(contents) = exe_dir.parent() {
            return contents.join("Resources");
        }
    }
    exe_dir
}

#[derive(Clone)]
pub struct CoreHost {
    resource_dir: PathBuf,
    emitter: Arc<dyn EventSink>,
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
        }
    }

    pub fn headless(resource_dir: PathBuf) -> Self {
        Self::new(resource_dir, Arc::new(NoopEventSink))
    }

    pub fn resource_dir(&self) -> &Path {
        &self.resource_dir
    }

    pub fn emit<T: Serialize>(&self, event: &str, payload: T) -> Result<(), String> {
        let value = serde_json::to_value(payload).map_err(|error| error.to_string())?;
        self.emitter.emit(event, value);
        Ok(())
    }

    pub fn pick_folder(&self, title: &str) -> Option<PathBuf> {
        rfd::FileDialog::new().set_title(title).pick_folder()
    }

    pub fn pick_file(&self, title: &str) -> Option<PathBuf> {
        rfd::FileDialog::new().set_title(title).pick_file()
    }

    pub fn pick_files(&self, title: &str) -> Option<Vec<PathBuf>> {
        rfd::FileDialog::new().set_title(title).pick_files()
    }

    pub fn pick_files_with_extensions(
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

    pub fn save_file(&self, title: &str) -> Option<PathBuf> {
        rfd::FileDialog::new().set_title(title).save_file()
    }

    pub fn save_file_as(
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

    pub fn open_url(&self, url: &str) -> Result<(), String> {
        open::that(url).map_err(|error| error.to_string())
    }

    pub fn open_path(&self, path: &str) -> Result<(), String> {
        open::that(path).map_err(|error| error.to_string())
    }

    #[cfg(target_os = "windows")]
    pub fn reveal_in_folder(&self, path: &str) -> Result<(), String> {
        std::process::Command::new("explorer.exe")
            .arg(format!("/select,{}", path))
            .spawn()
            .map(|_| ())
            .map_err(|error| error.to_string())
    }

    #[cfg(target_os = "macos")]
    pub fn reveal_in_folder(&self, path: &str) -> Result<(), String> {
        std::process::Command::new("open")
            .arg("-R")
            .arg(path)
            .status()
            .map_err(|error| error.to_string())
            .and_then(|status| {
                if status.success() {
                    Ok(())
                } else {
                    Err(format!("open -R exited with {status}"))
                }
            })
    }

    #[cfg(target_os = "linux")]
    pub fn reveal_in_folder(&self, path: &str) -> Result<(), String> {
        let path_ref = Path::new(path);
        let uri = format!("file://{}", path_ref.display());
        let shown = std::process::Command::new("dbus-send")
            .args([
                "--session",
                "--dest=org.freedesktop.FileManager1",
                "--type=method_call",
                "/org/freedesktop/FileManager1",
                "org.freedesktop.FileManager1.ShowItems",
                &format!("array:string:{uri}"),
                "string:",
            ])
            .status()
            .map(|status| status.success())
            .unwrap_or(false);
        if shown {
            return Ok(());
        }
        let folder = if path_ref.is_dir() {
            path_ref
        } else {
            path_ref.parent().unwrap_or(path_ref)
        };
        open::that(folder).map_err(|error| error.to_string())
    }

    #[cfg(not(any(target_os = "windows", target_os = "macos", target_os = "linux")))]
    pub fn reveal_in_folder(&self, path: &str) -> Result<(), String> {
        let path = Path::new(path);
        let folder = if path.is_dir() {
            path
        } else {
            path.parent().unwrap_or(path)
        };
        open::that(folder).map_err(|error| error.to_string())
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
}
