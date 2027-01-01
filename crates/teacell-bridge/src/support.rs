//! Shared JSON argument/result helpers for the thin API wrappers.

use serde::de::DeserializeOwned;
use serde::Serialize;
use teacell_core::error::AppResult;

use crate::error::BridgeError;

pub(crate) fn parse_args<T: DeserializeOwned>(args_json: &str) -> Result<T, BridgeError> {
    serde_json::from_str::<T>(args_json)
        .map_err(|error| BridgeError::invalid_args(format!("命令参数 JSON 解析失败: {error}")))
}

pub(crate) fn encode_result<T: Serialize>(result: AppResult<T>) -> Result<String, BridgeError> {
    match result {
        Ok(value) => encode_ok(value),
        Err(error) => Err(BridgeError::from_app_error(error)),
    }
}

pub(crate) fn encode_ok<T: Serialize>(value: T) -> Result<String, BridgeError> {
    serde_json::to_string(&value)
        .map_err(|error| BridgeError::internal(format!("命令结果序列化失败: {error}")))
}
