//! Structured bridge error: preserves the core `AppError { code, message, cause? }`
//! envelope losslessly across the FRB boundary.

use std::error::Error as StdError;

use teacell_core::error::AppError;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BridgeError {
    pub code: String,
    pub message: String,
    pub cause: Option<String>,
}

impl BridgeError {
    pub fn new(code: impl Into<String>, message: impl Into<String>) -> Self {
        Self {
            code: code.into(),
            message: message.into(),
            cause: None,
        }
    }

    pub fn from_app_error(error: AppError) -> Self {
        Self {
            code: error.code().to_string(),
            message: error.to_string(),
            cause: error.source().map(ToString::to_string),
        }
    }

    pub fn invalid_args(message: impl Into<String>) -> Self {
        Self::new("INVALID_ARG", message)
    }

    pub fn not_initialized() -> Self {
        Self::new(
            "NOT_INITIALIZED",
            "桥接运行时尚未 bootstrap，请先调用 bootstrap()",
        )
    }

    pub fn internal(message: impl Into<String>) -> Self {
        Self::new("INTERNAL", message)
    }
}

impl std::fmt::Display for BridgeError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "[{}] {}", self.code, self.message)?;
        if let Some(cause) = &self.cause {
            write!(f, " (cause: {cause})")?;
        }
        Ok(())
    }
}

impl StdError for BridgeError {}

impl From<AppError> for BridgeError {
    fn from(error: AppError) -> Self {
        Self::from_app_error(error)
    }
}
