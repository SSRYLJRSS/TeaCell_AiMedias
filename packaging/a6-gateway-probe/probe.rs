//! A6-03 Rust 网关增量 working set 探针（仅测量，不进入产品路径）。
//!
//! 由 `scripts/a6-packaging-budget-measure.mjs` 用 `rustc` 直接链接 release 版
//! `teacell-core` rlib 构建。探针构造生产网关使用的 `SwitchableGatewayTransport`
//! （reqwest 客户端 + TLS 根证书与连接池），测量脚本在构造前/后采样 OS
//! WorkingSet64，两者差值即为主 Rust 进程内网关传输的增量 working set。

use std::io::{self, BufRead, Write};
use std::time::Duration;

use teacell_core::services::agent_runtime::gateway_http::SwitchableGatewayTransport;

fn main() {
    let stdin = io::stdin();
    let mut lines = stdin.lock().lines();
    println!("READY {}", std::process::id());
    let _ = io::stdout().flush();
    if lines.next().and_then(|line| line.ok()).as_deref() != Some("init") {
        return;
    }
    let transport = SwitchableGatewayTransport::new("", Duration::from_secs(180));
    let transport = match transport {
        Ok(value) => value,
        Err(error) => {
            eprintln!("INIT_FAILED {error}");
            std::process::exit(3);
        }
    };
    println!("INITIALIZED");
    let _ = io::stdout().flush();
    let _ = lines.next();
    drop(transport);
    println!("EXITED");
    let _ = io::stdout().flush();
}
