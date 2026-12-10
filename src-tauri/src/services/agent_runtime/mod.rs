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

#[cfg(windows)]
mod windows;

mod host;
mod model;
mod paths;
mod pin;
mod runtime;
mod spawn;
mod validation;

pub(crate) use host::*;
pub use model::*;
pub(crate) use paths::*;
pub(crate) use pin::*;
pub use runtime::*;
pub(crate) use spawn::*;
pub(crate) use validation::*;

#[cfg(test)]
mod tests;

#[cfg(all(test, target_os = "windows", target_arch = "x86_64"))]
mod windows_integration_tests;
