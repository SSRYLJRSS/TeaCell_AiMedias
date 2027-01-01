//! Thin FRB command wrappers for the `settings` domain.
//!
//! Every function forwards directly to `teacell_core::usecases::*` (no command body is
//! re-implemented here). Arguments and results use canonical serde JSON so the wire
//! contract stays identical to the former Tauri IPC DTOs.

use crate::error::BridgeError;

/// Bridges `teacell_core::usecases::ai_connections_cmd::list_ai_connections`.
pub fn list_ai_connections(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::ai_connections_cmd::list_ai_connections(__state),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_connections_cmd::save_ai_connection`.
pub fn save_ai_connection(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        id: String,
        name: String,
        deployment: String,
        protocol: String,
        base_url: String,
        model: String,
        api_key: Option<String>,
        max_concurrency: Option<i64>,
        requests_per_minute: Option<i64>,
        requests_per_hour: Option<i64>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::ai_connections_cmd::save_ai_connection(
            __state,
            __args.id,
            __args.name,
            __args.deployment,
            __args.protocol,
            __args.base_url,
            __args.model,
            __args.api_key,
            __args.max_concurrency,
            __args.requests_per_minute,
            __args.requests_per_hour,
        ),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_connections_cmd::delete_ai_connection`.
pub fn delete_ai_connection(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        id: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::ai_connections_cmd::delete_ai_connection(__state, __args.id),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_connections_cmd::set_ai_usage_binding`.
pub fn set_ai_usage_binding(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        usage: String,
        connection_id: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::ai_connections_cmd::set_ai_usage_binding(
        __state,
        __args.usage,
        __args.connection_id,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_connections_cmd::get_super_search_service_resolution`.
pub fn get_super_search_service_resolution(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::ai_connections_cmd::get_super_search_service_resolution(__state),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_connections_cmd::get_ai_usage_bindings`.
pub fn get_ai_usage_bindings(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::ai_connections_cmd::get_ai_usage_bindings(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_connections_cmd::get_legacy_active_profile`.
pub fn get_legacy_active_profile(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::ai_connections_cmd::get_legacy_active_profile(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_connections_cmd::test_ai_connection`.
pub fn test_ai_connection(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        connection_id: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::ai_connections_cmd::test_ai_connection(
            __state,
            __args.connection_id,
        ),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ai_connections_cmd::discover_ai_models`.
pub fn discover_ai_models(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        connection_id: Option<String>,
        deployment: Option<String>,
        protocol: Option<String>,
        base_url: Option<String>,
        api_key: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::ai_connections_cmd::discover_ai_models(
            __state,
            __args.connection_id,
            __args.deployment,
            __args.protocol,
            __args.base_url,
            __args.api_key,
        ),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::mcp_cmd::mcp_bridge_status`.
pub fn mcp_bridge_status(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::mcp_cmd::mcp_bridge_status(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::mcp_cmd::set_mcp_bridge_enabled`.
pub fn set_mcp_bridge_enabled(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        enabled: bool,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::mcp_cmd::set_mcp_bridge_enabled(__state, __args.enabled);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::mcp_cmd::create_mcp_pairing`.
pub fn create_mcp_pairing(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        label: String,
        capabilities: Vec<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::mcp_cmd::create_mcp_pairing(
        __state,
        __args.label,
        __args.capabilities,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::mcp_cmd::update_mcp_pairing`.
pub fn update_mcp_pairing(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        connection_id: String,
        label: String,
        capabilities: Vec<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::mcp_cmd::update_mcp_pairing(
        __state,
        __args.connection_id,
        __args.label,
        __args.capabilities,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::mcp_cmd::revoke_mcp_pairing`.
pub fn revoke_mcp_pairing(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        connection_id: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::mcp_cmd::revoke_mcp_pairing(__state, __args.connection_id);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_ping`.
pub fn ollama_ping(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        base_url: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::ollama_cmd::ollama_ping(__args.base_url),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_probe_hardware`.
pub fn ollama_probe_hardware(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::ollama_cmd::ollama_probe_hardware(),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_pull`.
pub fn ollama_pull(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        base_url: String,
        model: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __host = crate::runtime::require_host();
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::ollama_cmd::ollama_pull(__host, __args.base_url, __args.model),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_open_download_page`.
pub fn ollama_open_download_page(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __host = crate::runtime::require_host();
    let __result = teacell_core::usecases::ollama_cmd::ollama_open_download_page(__host);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_install_status`.
pub fn ollama_install_status(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::ollama_cmd::ollama_install_status(),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_installer_cache_info`.
pub fn ollama_installer_cache_info(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::ollama_cmd::ollama_installer_cache_info(),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_list_sources`.
pub fn ollama_list_sources(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::ollama_cmd::ollama_list_sources(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_probe_sources`.
pub fn ollama_probe_sources(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        ids: Option<Vec<String>>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::ollama_cmd::ollama_probe_sources(__state, __args.ids),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_download_install`.
pub fn ollama_download_install(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        preferred_source_id: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::ollama_cmd::ollama_download_install(
            __host,
            __state,
            __args.preferred_source_id,
        ),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_cancel_install`.
pub fn ollama_cancel_install(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __result = teacell_core::usecases::ollama_cmd::ollama_cancel_install();
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_add_custom_source`.
pub fn ollama_add_custom_source(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        label: String,
        url: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::ollama_cmd::ollama_add_custom_source(
        __state,
        __args.label,
        __args.url,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_remove_custom_source`.
pub fn ollama_remove_custom_source(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        id: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::ollama_cmd::ollama_remove_custom_source(__state, __args.id);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_remove_installer`.
pub fn ollama_remove_installer(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::ollama_cmd::ollama_remove_installer(),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_list_local_models`.
pub fn ollama_list_local_models(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        base_url: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::ollama_cmd::ollama_list_local_models(__args.base_url),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_delete_model`.
pub fn ollama_delete_model(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        base_url: String,
        model: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::ollama_cmd::ollama_delete_model(__args.base_url, __args.model),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_model_dir`.
pub fn ollama_model_dir(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __result = teacell_core::usecases::ollama_cmd::ollama_model_dir();
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_open_model_dir`.
pub fn ollama_open_model_dir(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __host = crate::runtime::require_host();
    let __result = teacell_core::usecases::ollama_cmd::ollama_open_model_dir(__host);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_start_service`.
pub fn ollama_start_service(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::ollama_cmd::ollama_start_service(__state),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_runtime_status`.
pub fn ollama_runtime_status(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::ollama_cmd::ollama_runtime_status(__state),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::ollama_cmd::ollama_stop_service`.
pub fn ollama_stop_service(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::ollama_cmd::ollama_stop_service(__state),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::get_settings`.
pub fn get_settings(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::settings_cmd::get_settings(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::save_settings`.
pub fn save_settings(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        s: teacell_core::db::settings::Settings,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::settings_cmd::save_settings(__state, __args.s);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::get_data_dir`.
pub fn get_data_dir(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::settings_cmd::get_data_dir(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::open_data_dir`.
pub fn open_data_dir(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result = teacell_core::usecases::settings_cmd::open_data_dir(__host, __state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::open_logs_dir`.
pub fn open_logs_dir(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result = teacell_core::usecases::settings_cmd::open_logs_dir(__host, __state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::open_help_page`.
pub fn open_help_page(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __host = crate::runtime::require_host();
    let __result = teacell_core::usecases::settings_cmd::open_help_page(__host);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::get_help_page_url`.
pub fn get_help_page_url(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __result = teacell_core::usecases::settings_cmd::get_help_page_url();
    crate::support::encode_ok(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::open_project_page`.
pub fn open_project_page(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __host = crate::runtime::require_host();
    let __result = teacell_core::usecases::settings_cmd::open_project_page(__host);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::get_project_page_url`.
pub fn get_project_page_url(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __result = teacell_core::usecases::settings_cmd::get_project_page_url();
    crate::support::encode_ok(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::open_license_page`.
pub fn open_license_page(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __host = crate::runtime::require_host();
    let __result = teacell_core::usecases::settings_cmd::open_license_page(__host);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::get_license_page_url`.
pub fn get_license_page_url(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __result = teacell_core::usecases::settings_cmd::get_license_page_url();
    crate::support::encode_ok(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::open_author_page`.
pub fn open_author_page(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __host = crate::runtime::require_host();
    let __result = teacell_core::usecases::settings_cmd::open_author_page(__host);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::get_author_page_url`.
pub fn get_author_page_url(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __result = teacell_core::usecases::settings_cmd::get_author_page_url();
    crate::support::encode_ok(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::open_feedback_page`.
pub fn open_feedback_page(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __host = crate::runtime::require_host();
    let __result = teacell_core::usecases::settings_cmd::open_feedback_page(__host);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::get_feedback_page_url`.
pub fn get_feedback_page_url(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __result = teacell_core::usecases::settings_cmd::get_feedback_page_url();
    crate::support::encode_ok(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::open_agnes_api_key_docs`.
pub fn open_agnes_api_key_docs(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __host = crate::runtime::require_host();
    let __result = teacell_core::usecases::settings_cmd::open_agnes_api_key_docs(__host);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::reset_app_data`.
pub fn reset_app_data(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        selection: teacell_core::db::reset::ResetSelection,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::settings_cmd::reset_app_data(__state, __args.selection),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::backup_db`.
pub fn backup_db(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        target: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::settings_cmd::backup_db(__state, __args.target),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::restore_db`.
///
/// Mirrors the former Tauri command layer: only after the core usecase
/// restores the database successfully does the bridge restart the application
/// through the injectable [`crate::restart::AppRestarter`]. The production
/// default shuts the runtime down, spawns a fresh process with the same
/// executable, arguments, environment and working directory, then exits this
/// process, so the call does not return a visible value in production (the
/// legacy promise never resolved either). Restore failures (missing or invalid
/// backup, running tasks, IO errors, ...) pass through unchanged as
/// [`BridgeError`] and never trigger a restart.
pub fn restore_db(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        source: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__state, __restarter) = crate::runtime::require_state_and_restarter()?;
    let __result =
        teacell_core::runtime::block_on(teacell_core::usecases::settings_cmd::restore_db(
            std::sync::Arc::clone(&__state),
            __args.source,
        ));
    // Release this command's state handle before restarting so the restored
    // database is no longer referenced by the old instance when the
    // replacement process launches.
    drop(__state);
    match __result {
        Ok(()) => {
            __restarter.restart()?;
            crate::support::encode_ok(())
        }
        Err(error) => Err(BridgeError::from_app_error(error)),
    }
}

/// Bridges `teacell_core::usecases::settings_cmd::save_file`.
pub fn save_file(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        title: Option<String>,
        default_path: Option<String>,
        extensions: Option<Vec<String>>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __host = crate::runtime::require_host();
    let __result = teacell_core::usecases::settings_cmd::save_file(
        __host,
        __args.title,
        __args.default_path,
        __args.extensions,
    );
    crate::support::encode_ok(__result)
}

/// Bridges `teacell_core::usecases::settings_cmd::pick_folder_for_migration`.
pub fn pick_folder_for_migration(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        title: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __host = crate::runtime::require_host();
    let __result =
        teacell_core::usecases::settings_cmd::pick_folder_for_migration(__host, __args.title);
    crate::support::encode_ok(__result)
}
