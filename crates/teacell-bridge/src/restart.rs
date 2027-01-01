//! Application restart hook used after a successful database restore.
//!
//! The former Tauri command layer called `app.restart()` after
//! `teacell_core::usecases::settings_cmd::restore_db` succeeded, so the new
//! process boots against the restored database instead of continuing with
//! stale in-memory state. The bridge keeps that contract behind the
//! injectable [`AppRestarter`] boundary: production uses
//! [`SystemRestarter`], while tests inject a fake and never spawn or exit the
//! test runner.

use std::ffi::OsString;
use std::io::Write;
use std::process::{Command, Stdio};
use std::sync::Arc;

use crate::error::BridgeError;

type LaunchFn = dyn Fn() -> Result<(), BridgeError> + Send + Sync;

/// Injectable restart strategy for the `restore_db` command.
///
/// Implementations must stop the bridge runtime before spawning the
/// replacement process so the old instance no longer holds database, logging
/// or child-process handles.
pub trait AppRestarter: Send + Sync {
    /// Restart the application.
    ///
    /// In production the default implementation does not return on success: it
    /// spawns a fresh process and exits the current one. An `Err` means the
    /// replacement process could not be started and the current process is
    /// still running.
    fn restart(&self) -> Result<(), BridgeError>;
}

/// Production restarter: shut the bridge runtime down first, then spawn a
/// fresh copy of the current executable with the original arguments,
/// environment and working directory, and finally exit this process.
///
/// Ordering matters: [`crate::runtime::shutdown`] stops owned child processes
/// (Agent Host, MCP bridge, managed Ollama), closes event sinks and drops the
/// logging guard, so the replacement process starts from a clean slate and the
/// restored database is no longer held by the old instance.
pub struct SystemRestarter {
    launch: Arc<LaunchFn>,
}

impl SystemRestarter {
    pub fn new() -> Self {
        Self {
            launch: Arc::new(launch_replacement_process),
        }
    }

    /// Test seam that keeps the real shutdown-first ordering of
    /// [`AppRestarter::restart`] while replacing the spawn/exit step.
    #[cfg(test)]
    pub(crate) fn with_launch_for_test(
        launch: impl Fn() -> Result<(), BridgeError> + Send + Sync + 'static,
    ) -> Self {
        Self {
            launch: Arc::new(launch),
        }
    }
}

impl Default for SystemRestarter {
    fn default() -> Self {
        Self::new()
    }
}

impl AppRestarter for SystemRestarter {
    fn restart(&self) -> Result<(), BridgeError> {
        crate::runtime::shutdown()?;
        (self.launch)()
    }
}

/// Restarter installed by the normal `bootstrap()` /
/// `bootstrap_with_data_dir()` lifecycle.
pub fn default_restarter() -> Arc<dyn AppRestarter> {
    Arc::new(SystemRestarter::new())
}

/// Spawn the replacement process and terminate this one.
///
/// Arguments (`argv[1..]`), environment and working directory are inherited
/// unchanged, matching the former Tauri `app.restart()` behaviour. On Windows
/// the child is created in a new process group (`CREATE_NEW_PROCESS_GROUP`) so
/// it is detached from the console/process group of the exiting instance; on
/// Unix (Linux and macOS) it gets its own process group via `process_group(0)`.
fn launch_replacement_process() -> Result<(), BridgeError> {
    let exe = std::env::current_exe()
        .map_err(|error| restart_spawn_error("重启失败：无法定位当前可执行文件", &error))?;
    let args: Vec<OsString> = std::env::args_os().skip(1).collect();
    let cwd = std::env::current_dir()
        .map_err(|error| restart_spawn_error("重启失败：无法读取当前工作目录", &error))?;

    let mut command = Command::new(exe);
    command
        .args(args)
        .current_dir(cwd)
        .stdin(Stdio::inherit())
        .stdout(Stdio::inherit())
        .stderr(Stdio::inherit());
    // Environment is inherited from this process unchanged (Command default).

    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NEW_PROCESS_GROUP: u32 = 0x0000_0200;
        command.creation_flags(CREATE_NEW_PROCESS_GROUP);
    }
    #[cfg(unix)]
    {
        use std::os::unix::process::CommandExt;
        command.process_group(0);
    }

    let child = command
        .spawn()
        .map_err(|error| restart_spawn_error("重启失败：无法启动新的应用进程", &error))?;
    // Dropping the handle does not terminate the child; it keeps running
    // independently after this process exits.
    drop(child);
    let _ = std::io::stdout().flush();
    let _ = std::io::stderr().flush();
    std::process::exit(0);
}

fn restart_spawn_error(message: &str, error: &std::io::Error) -> BridgeError {
    BridgeError {
        code: "RESTART_FAILED".to_string(),
        message: message.to_string(),
        cause: Some(error.to_string()),
    }
}
