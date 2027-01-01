//! Thin FRB command wrappers for the `assets` domain.
//!
//! Every function forwards directly to `teacell_core::usecases::*` (no command body is
//! re-implemented here). Arguments and results use canonical serde JSON so the wire
//! contract stays identical to the former Tauri IPC DTOs.

use crate::error::BridgeError;

/// Bridges `teacell_core::usecases::assets_cmd::list_assets`.
pub fn list_assets(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        filter: teacell_core::db::assets::AssetFilter,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::assets_cmd::list_assets(__state, __args.filter);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::assets_cmd::dedup_scan`.
pub fn dedup_scan(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::assets_cmd::dedup_scan(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::assets_cmd::dedup_scan_similar`.
pub fn dedup_scan_similar(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        threshold: u32,
        exclude_kinship: bool,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result =
        teacell_core::runtime::block_on(teacell_core::usecases::assets_cmd::dedup_scan_similar(
            __host,
            __state,
            __args.threshold,
            __args.exclude_kinship,
        ));
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::assets_cmd::dedup_cancel_scan`.
pub fn dedup_cancel_scan(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __result = teacell_core::usecases::assets_cmd::dedup_cancel_scan();
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::assets_cmd::list_asset_ids`.
pub fn list_asset_ids(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        filter: teacell_core::db::assets::AssetFilter,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::assets_cmd::list_asset_ids(__state, __args.filter);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::assets_cmd::list_metadata_facets`.
pub fn list_metadata_facets(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::assets_cmd::list_metadata_facets(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::assets_cmd::get_numeric_domains`.
pub fn get_numeric_domains(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::assets_cmd::get_numeric_domains(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::assets_cmd::get_asset`.
pub fn get_asset(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        id: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::assets_cmd::get_asset(__state, __args.id);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::assets_cmd::delete_assets`.
pub fn delete_assets(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        ids: Vec<i64>,
        strategy: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::assets_cmd::delete_assets(__state, __args.ids, __args.strategy),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::assets_cmd::set_favorite`.
pub fn set_favorite(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        ids: Vec<i64>,
        favorite: bool,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::assets_cmd::set_favorite(__state, __args.ids, __args.favorite);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::assets_cmd::set_rating`.
pub fn set_rating(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        ids: Vec<i64>,
        rating: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::assets_cmd::set_rating(__state, __args.ids, __args.rating);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::assets_cmd::set_user_rotation`.
pub fn set_user_rotation(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        ids: Vec<i64>,
        rotation: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::assets_cmd::set_user_rotation(__state, __args.ids, __args.rotation);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::assets_cmd::get_asset_urls`.
pub fn get_asset_urls(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        ids: Vec<i64>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::assets_cmd::get_asset_urls(__state, __args.ids);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::assets_cmd::reveal_in_folder`.
pub fn reveal_in_folder(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        path: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result =
        teacell_core::usecases::assets_cmd::reveal_in_folder(__host, __state, __args.path);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::assets_cmd::list_content_descriptions`.
pub fn list_content_descriptions(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        limit: Option<i64>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::assets_cmd::list_content_descriptions(__state, __args.limit);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::media_cmd::rescan_asset_metadata`.
pub fn rescan_asset_metadata(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        ids: Option<Vec<i64>>,
        scope: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result =
        teacell_core::runtime::block_on(teacell_core::usecases::media_cmd::rescan_asset_metadata(
            __host,
            __state,
            __args.ids,
            __args.scope,
        ));
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::media_cmd::rescan_asset_palette`.
pub fn rescan_asset_palette(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        ids: Option<Vec<i64>>,
        scope: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result =
        teacell_core::runtime::block_on(teacell_core::usecases::media_cmd::rescan_asset_palette(
            __host,
            __state,
            __args.ids,
            __args.scope,
        ));
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::media_cmd::rescan_palette_colors`.
pub fn rescan_palette_colors(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::media_cmd::rescan_palette_colors(__host, __state),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::media_cmd::rescan_asset_geo_taken`.
pub fn rescan_asset_geo_taken(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        ids: Option<Vec<i64>>,
        scope: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result =
        teacell_core::runtime::block_on(teacell_core::usecases::media_cmd::rescan_asset_geo_taken(
            __host,
            __state,
            __args.ids,
            __args.scope,
        ));
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::media_cmd::rescan_image_dimensions`.
pub fn rescan_image_dimensions(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        ids: Option<Vec<i64>>,
        scope: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::media_cmd::rescan_image_dimensions(
            __host,
            __state,
            __args.ids,
            __args.scope,
        ),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::media_cmd::get_palette_status`.
pub fn get_palette_status(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::media_cmd::get_palette_status(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::media_cmd::rescan_asset_phash`.
pub fn rescan_asset_phash(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        ids: Option<Vec<i64>>,
        scope: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result =
        teacell_core::runtime::block_on(teacell_core::usecases::media_cmd::rescan_asset_phash(
            __host,
            __state,
            __args.ids,
            __args.scope,
        ));
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::media_cmd::get_asset_palette_patches`.
pub fn get_asset_palette_patches(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        ids: Vec<i64>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::media_cmd::get_asset_palette_patches(__state, __args.ids);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::media_cmd::cancel_media_refill`.
pub fn cancel_media_refill(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::media_cmd::cancel_media_refill(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::thumbnail_cmd::get_thumbnail`.
pub fn get_thumbnail(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_id: i64,
        kind: String,
        size: Option<u32>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::runtime::block_on(teacell_core::usecases::thumbnail_cmd::get_thumbnail(
            __state,
            __args.asset_id,
            __args.kind,
            __args.size,
        ));
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::thumbnail_cmd::get_preview`.
pub fn get_preview(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        path: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::thumbnail_cmd::get_preview(__state, __args.path),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::thumbnail_cmd::clear_thumbnail_cache`.
pub fn clear_thumbnail_cache(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        kind: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::thumbnail_cmd::clear_thumbnail_cache(__state, __args.kind);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::video_cmd::ensure_video_proxy`.
pub fn ensure_video_proxy(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_id: i64,
        variant: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::runtime::block_on(teacell_core::usecases::video_cmd::ensure_video_proxy(
            __state,
            __args.asset_id,
            __args.variant,
        ));
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::video_cmd::get_video_proxy_status`.
pub fn get_video_proxy_status(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_id: i64,
        variant: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::video_cmd::get_video_proxy_status(
        __state,
        __args.asset_id,
        __args.variant,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::video_cmd::cancel_video_proxy`.
pub fn cancel_video_proxy(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_id: i64,
        variant: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::video_cmd::cancel_video_proxy(
        __state,
        __args.asset_id,
        __args.variant,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::video_cmd::clear_video_proxy`.
pub fn clear_video_proxy(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_id: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::video_cmd::clear_video_proxy(__state, __args.asset_id);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::video_cmd::video_proxy_cache_stats`.
pub fn video_proxy_cache_stats(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::video_cmd::video_proxy_cache_stats(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::video_cmd::clear_all_video_proxies`.
pub fn clear_all_video_proxies(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::video_cmd::clear_all_video_proxies(__state);
    crate::support::encode_result(__result)
}
