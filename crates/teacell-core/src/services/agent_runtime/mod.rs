//! Owns the bundled Pi process and its bounded newline-JSON control protocol.
//! The first production target is Windows x64. A3-02's Rust gateway bridge is
//! installed, while its production transport remains disabled pending external
//! routing and cost-policy validation.

pub(crate) mod capabilities;
pub mod gateway;
pub mod gateway_http;
pub mod permission;
mod protocol;

/// 助手（Pi）适配器在授权表里使用的主体；对话归属校验需要与 `capabilities` 保持一致。
pub(crate) use capabilities::PI_HOST_PRINCIPAL;

/// A5-01：MCP 宿主侧复用内置 Host 的同一张能力分派表。
///
/// 只导出这一个入口，不导出 `capabilities` 模块本身：MCP 与 Pi 的差别只有
/// `CallerContext`，能力实现必须逐字同一份，否则两个外部入口会悄悄分叉。
pub(crate) use capabilities::dispatch as dispatch_capability;

#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
mod windows;

// Windows x64 专属子树：Host 进程生命周期、会话文件 no-follow 固定、stdout
// 协议读取与帧校验都建立在 Windows Job Object、句柄语义和进程所有权之上。
// 非 Windows 上整棵子树不编译（否则其协议/能力入口会成为 dead_code），由
// `runtime.rs` 中同签名的显式 `UNSUPPORTED` 降级实现保持公开接口可调用。
// 平台支持范围见 docs/PLATFORM.md §9。
#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
mod host;
mod model;
#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
mod paths;
#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
mod pin;
mod runtime;
#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
mod spawn;
#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
mod validation;

#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
pub(crate) use host::*;
pub use model::*;
#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
pub(crate) use paths::*;
#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
pub(crate) use pin::*;
pub use runtime::*;
#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
pub(crate) use spawn::*;
#[cfg(all(target_os = "windows", target_arch = "x86_64"))]
pub(crate) use validation::*;

#[cfg(all(test, target_os = "windows", target_arch = "x86_64"))]
mod tests;

#[cfg(all(test, target_os = "windows", target_arch = "x86_64"))]
mod windows_integration_tests;
