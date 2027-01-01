//! Thin FRB command wrappers for the `tags` domain.
//!
//! Every function forwards directly to `teacell_core::usecases::*` (no command body is
//! re-implemented here). Arguments and results use canonical serde JSON so the wire
//! contract stays identical to the former Tauri IPC DTOs.

use crate::error::BridgeError;

/// Bridges `teacell_core::usecases::tags_cmd::list_tags`.
pub fn list_tags(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::list_tags(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::list_tag_facets`.
pub fn list_tag_facets(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::list_tag_facets(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::list_all_tag_facets`.
pub fn list_all_tag_facets(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::list_all_tag_facets(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::create_tag_facet`.
pub fn create_tag_facet(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        key: String,
        display_name: String,
        description: Option<String>,
        selection_mode: String,
        max_items: Option<i64>,
        applies_to: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::create_tag_facet(
        __state,
        __args.key,
        __args.display_name,
        __args.description,
        __args.selection_mode,
        __args.max_items,
        __args.applies_to,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::update_tag_facet`.
pub fn update_tag_facet(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        key: String,
        display_name: String,
        description: String,
        input_mode: String,
        selection_mode: String,
        max_items: Option<i64>,
        applies_to: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::update_tag_facet(
        __state,
        __args.key,
        __args.display_name,
        __args.description,
        __args.input_mode,
        __args.selection_mode,
        __args.max_items,
        __args.applies_to,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::save_tag_facet`.
pub fn save_tag_facet(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        input: teacell_core::db::tag_facets::FacetSaveInput,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::save_tag_facet(__state, __args.input);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::delete_tag_facet`.
pub fn delete_tag_facet(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        key: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::delete_tag_facet(__state, __args.key);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::reorder_tag_facets`.
pub fn reorder_tag_facets(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        ordered_keys: Vec<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::tags_cmd::reorder_tag_facets(__state, __args.ordered_keys);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::deactivate_tag_facet`.
pub fn deactivate_tag_facet(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        key: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::deactivate_tag_facet(__state, __args.key);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::restore_tag_facet`.
pub fn restore_tag_facet(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        key: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::restore_tag_facet(__state, __args.key);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::get_tag_facet_impact`.
pub fn get_tag_facet_impact(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        key: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::get_tag_facet_impact(__state, __args.key);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::list_tags_by_facet`.
pub fn list_tags_by_facet(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        facet_key: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::list_tags_by_facet(__state, __args.facet_key);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::list_tag_governance`.
pub fn list_tag_governance(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::list_tag_governance(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::scan_duplicate_tags`.
pub fn scan_duplicate_tags(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::scan_duplicate_tags(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::search_tag_candidates`.
pub fn search_tag_candidates(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        facet_key: Option<String>,
        query: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::search_tag_candidates(
        __state,
        __args.facet_key,
        __args.query,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::create_canonical_tag`.
pub fn create_canonical_tag(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        name: String,
        facet_key: String,
        parent_id: Option<i64>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::create_canonical_tag(
        __state,
        __args.name,
        __args.facet_key,
        __args.parent_id,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::add_tag_alias`.
pub fn add_tag_alias(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        tag_id: i64,
        alias: String,
        locale: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::add_tag_alias(
        __state,
        __args.tag_id,
        __args.alias,
        __args.locale,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::create_tag`.
pub fn create_tag(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        name: String,
        facet_key: Option<String>,
        parent_id: Option<i64>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::create_tag(
        __state,
        __args.name,
        __args.facet_key,
        __args.parent_id,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::update_tag`.
pub fn update_tag(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        id: i64,
        name: Option<String>,
        parent_id: Option<Option<i64>>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::update_tag(
        __state,
        __args.id,
        __args.name,
        __args.parent_id,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::delete_tag`.
pub fn delete_tag(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        id: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::delete_tag(__state, __args.id);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::deactivate_tag`.
pub fn deactivate_tag(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        id: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::deactivate_tag(__state, __args.id);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::tag_merge`.
pub fn tag_merge(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        src_id: i64,
        dst_id: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::tags_cmd::tag_merge(__state, __args.src_id, __args.dst_id);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::merge_tags_preserve_alias`.
pub fn merge_tags_preserve_alias(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        src_id: i64,
        dst_id: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::merge_tags_preserve_alias(
        __state,
        __args.src_id,
        __args.dst_id,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::assign_tags`.
pub fn assign_tags(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_ids: Vec<i64>,
        tag_ids: Vec<i64>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::tags_cmd::assign_tags(__state, __args.asset_ids, __args.tag_ids);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::remove_tags`.
pub fn remove_tags(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_ids: Vec<i64>,
        tag_ids: Vec<i64>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::tags_cmd::remove_tags(__state, __args.asset_ids, __args.tag_ids);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::get_asset_tags`.
pub fn get_asset_tags(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_id: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::get_asset_tags(__state, __args.asset_id);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::tag_recent_ops`.
pub fn tag_recent_ops(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        limit: Option<i64>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::tag_recent_ops(__state, __args.limit);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::tag_undo_batch`.
pub fn tag_undo_batch(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        batch_id: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::tag_undo_batch(__state, __args.batch_id);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::detect_tag_constraints_conflicts`.
pub fn detect_tag_constraints_conflicts(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::detect_tag_constraints_conflicts(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::list_tag_constraint_features`.
pub fn list_tag_constraint_features(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::list_tag_constraint_features(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::apply_tag_constraints`.
pub fn apply_tag_constraints(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::apply_tag_constraints(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::check_terms_facet_consistency`.
pub fn check_terms_facet_consistency(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::check_terms_facet_consistency(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::set_facet_number`.
pub fn set_facet_number(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_ids: Vec<i64>,
        facet_key: String,
        value: f64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::set_facet_number(
        __state,
        __args.asset_ids,
        __args.facet_key,
        __args.value,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::clear_facet_number`.
pub fn clear_facet_number(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_ids: Vec<i64>,
        facet_key: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::clear_facet_number(
        __state,
        __args.asset_ids,
        __args.facet_key,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::get_facet_number`.
pub fn get_facet_number(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_id: i64,
        facet_key: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::get_facet_number(
        __state,
        __args.asset_id,
        __args.facet_key,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::get_facet_numbers`.
pub fn get_facet_numbers(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        asset_ids: Vec<i64>,
        facet_key: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::get_facet_numbers(
        __state,
        __args.asset_ids,
        __args.facet_key,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::convert_facet_kind`.
pub fn convert_facet_kind(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        key: String,
        dry_run: bool,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::tags_cmd::convert_facet_kind(__state, __args.key, __args.dry_run);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::tags_cmd::set_facet_kind`.
pub fn set_facet_kind(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        key: String,
        kind: String,
        num_min: Option<f64>,
        num_max: Option<f64>,
        num_unit: Option<String>,
        num_decimals: Option<i64>,
        num_step: Option<f64>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::tags_cmd::set_facet_kind(
        __state,
        __args.key,
        __args.kind,
        __args.num_min,
        __args.num_max,
        __args.num_unit,
        __args.num_decimals,
        __args.num_step,
    );
    crate::support::encode_result(__result)
}
