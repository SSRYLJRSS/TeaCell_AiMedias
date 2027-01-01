//! TeaCell pure-Rust core: database, services, contracts and usecases.
//! This crate has zero Tauri dependencies; the desktop shell supplies a
//! [`host::CoreHost`] adapter for events, dialogs and desktop opening.

pub mod bootstrap;
pub mod contracts;
pub mod db;
pub mod error;
pub mod host;
pub mod observability;
pub mod runtime;
pub mod services;
pub mod state;
pub mod usecases;
pub mod utils;
