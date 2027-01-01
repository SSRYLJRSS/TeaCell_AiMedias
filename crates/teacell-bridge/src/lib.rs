//! TeaCell Flutter bridge (flutter_rust_bridge 2.13.0).
//!
//! Every command in `crate::api` is a thin adapter over
//! `teacell_core::usecases::*`. Command arguments and results use canonical
//! JSON (the same serde wire shapes the former Tauri IPC contract exposed),
//! while failures use the structured [`error::BridgeError`] so machine-readable
//! codes such as `MAINTENANCE_ACTIVE`, `PLAN_CHANGED` and `GRANT_REVOKED` are
//! never flattened into strings.

#![allow(linker_messages)]

pub mod api;
pub mod error;
pub mod events;
pub mod restart;
pub mod runtime;
mod support;

mod frb_generated;

#[cfg(test)]
mod tests;
