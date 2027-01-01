//! Tauri host adapter: wires AppHandle event delivery and asset scope into `teacell-core`.

use std::path::Path;
use std::sync::Arc;

use tauri::{AppHandle, Emitter, Manager};
use teacell_core::host::{platform_resource_dir, CoreHost, EventSink};

struct TauriEventSink {
    app: AppHandle,
}

impl EventSink for TauriEventSink {
    fn emit(&self, event: &str, payload: serde_json::Value) {
        let _ = self.app.emit(event, payload);
    }
}

pub fn build_host(app: &AppHandle) -> CoreHost {
    let resource_dir = app
        .path()
        .resource_dir()
        .unwrap_or_else(|_| platform_resource_dir());
    CoreHost::new(resource_dir, Arc::new(TauriEventSink { app: app.clone() }))
}

pub fn core_host(app: &AppHandle) -> CoreHost {
    app.state::<CoreHost>().inner().clone()
}

pub fn allow_asset(app: &AppHandle, path: &str) {
    let _ = app.asset_protocol_scope().allow_file(Path::new(path));
}
