//! Tauri command adapters; business logic lives in `teacell-core`.
#![allow(unused_imports, clippy::too_many_arguments)]
use std::sync::Arc;
use teacell_core::db::tag_facets::{FacetImpact, FacetSaveInput, TagFacet};
use teacell_core::db::tag_ops::TagOp;
use teacell_core::db::tags::TagFacetGovernance;
use teacell_core::db::tags::{Tag, TagNode};
use teacell_core::db::{asset_tags, tag_ops, tags};
use teacell_core::error::{AppError, AppResult};
use teacell_core::state::AppState;

#[tauri::command]
pub fn list_tags(state: tauri::State<'_, Arc<AppState>>) -> AppResult<Vec<TagNode>> {
    teacell_core::usecases::tags_cmd::list_tags(state.inner().clone())
}

#[tauri::command]
pub fn list_tag_facets(state: tauri::State<'_, Arc<AppState>>) -> AppResult<Vec<TagFacet>> {
    teacell_core::usecases::tags_cmd::list_tag_facets(state.inner().clone())
}

#[tauri::command]
pub fn list_all_tag_facets(state: tauri::State<'_, Arc<AppState>>) -> AppResult<Vec<TagFacet>> {
    teacell_core::usecases::tags_cmd::list_all_tag_facets(state.inner().clone())
}

#[tauri::command]
pub fn create_tag_facet(
    state: tauri::State<'_, Arc<AppState>>,
    key: String,
    display_name: String,
    description: Option<String>,
    selection_mode: String,
    max_items: Option<i64>,
    applies_to: Option<String>,
) -> AppResult<TagFacet> {
    teacell_core::usecases::tags_cmd::create_tag_facet(
        state.inner().clone(),
        key,
        display_name,
        description,
        selection_mode,
        max_items,
        applies_to,
    )
}

#[tauri::command]
pub fn update_tag_facet(
    state: tauri::State<'_, Arc<AppState>>,
    key: String,
    display_name: String,
    description: String,
    input_mode: String,
    selection_mode: String,
    max_items: Option<i64>,
    applies_to: String,
) -> AppResult<()> {
    teacell_core::usecases::tags_cmd::update_tag_facet(
        state.inner().clone(),
        key,
        display_name,
        description,
        input_mode,
        selection_mode,
        max_items,
        applies_to,
    )
}

#[tauri::command]
pub fn save_tag_facet(
    state: tauri::State<'_, Arc<AppState>>,
    input: FacetSaveInput,
) -> AppResult<TagFacet> {
    teacell_core::usecases::tags_cmd::save_tag_facet(state.inner().clone(), input)
}

#[tauri::command]
pub fn delete_tag_facet(
    state: tauri::State<'_, Arc<AppState>>,
    key: String,
) -> AppResult<teacell_core::db::tag_facets::FacetDeleteReport> {
    teacell_core::usecases::tags_cmd::delete_tag_facet(state.inner().clone(), key)
}

#[tauri::command]
pub fn reorder_tag_facets(
    state: tauri::State<'_, Arc<AppState>>,
    ordered_keys: Vec<String>,
) -> AppResult<()> {
    teacell_core::usecases::tags_cmd::reorder_tag_facets(state.inner().clone(), ordered_keys)
}

#[tauri::command]
pub fn deactivate_tag_facet(state: tauri::State<'_, Arc<AppState>>, key: String) -> AppResult<()> {
    teacell_core::usecases::tags_cmd::deactivate_tag_facet(state.inner().clone(), key)
}

#[tauri::command]
pub fn restore_tag_facet(state: tauri::State<'_, Arc<AppState>>, key: String) -> AppResult<()> {
    teacell_core::usecases::tags_cmd::restore_tag_facet(state.inner().clone(), key)
}

#[tauri::command]
pub fn get_tag_facet_impact(
    state: tauri::State<'_, Arc<AppState>>,
    key: String,
) -> AppResult<FacetImpact> {
    teacell_core::usecases::tags_cmd::get_tag_facet_impact(state.inner().clone(), key)
}

#[tauri::command]
pub fn list_tags_by_facet(
    state: tauri::State<'_, Arc<AppState>>,
    facet_key: String,
) -> AppResult<Vec<TagNode>> {
    teacell_core::usecases::tags_cmd::list_tags_by_facet(state.inner().clone(), facet_key)
}

#[tauri::command]
pub fn list_tag_governance(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<Vec<TagFacetGovernance>> {
    teacell_core::usecases::tags_cmd::list_tag_governance(state.inner().clone())
}

#[tauri::command]
pub fn scan_duplicate_tags(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<Vec<teacell_core::db::tags::DuplicateGroup>> {
    teacell_core::usecases::tags_cmd::scan_duplicate_tags(state.inner().clone())
}

#[tauri::command]
pub fn search_tag_candidates(
    state: tauri::State<'_, Arc<AppState>>,
    facet_key: Option<String>,
    query: String,
) -> AppResult<Vec<Tag>> {
    teacell_core::usecases::tags_cmd::search_tag_candidates(state.inner().clone(), facet_key, query)
}

#[tauri::command]
pub fn create_canonical_tag(
    state: tauri::State<'_, Arc<AppState>>,
    name: String,
    facet_key: String,
    parent_id: Option<i64>,
) -> AppResult<Tag> {
    teacell_core::usecases::tags_cmd::create_canonical_tag(
        state.inner().clone(),
        name,
        facet_key,
        parent_id,
    )
}

#[tauri::command]
pub fn add_tag_alias(
    state: tauri::State<'_, Arc<AppState>>,
    tag_id: i64,
    alias: String,
    locale: Option<String>,
) -> AppResult<()> {
    teacell_core::usecases::tags_cmd::add_tag_alias(state.inner().clone(), tag_id, alias, locale)
}

#[tauri::command]
pub fn create_tag(
    state: tauri::State<'_, Arc<AppState>>,
    name: String,
    facet_key: Option<String>,
    parent_id: Option<i64>,
) -> AppResult<Tag> {
    teacell_core::usecases::tags_cmd::create_tag(state.inner().clone(), name, facet_key, parent_id)
}

#[tauri::command]
pub fn update_tag(
    state: tauri::State<'_, Arc<AppState>>,
    id: i64,
    name: Option<String>,
    parent_id: Option<Option<i64>>,
) -> AppResult<()> {
    teacell_core::usecases::tags_cmd::update_tag(state.inner().clone(), id, name, parent_id)
}

#[tauri::command]
pub fn delete_tag(state: tauri::State<'_, Arc<AppState>>, id: i64) -> AppResult<()> {
    teacell_core::usecases::tags_cmd::delete_tag(state.inner().clone(), id)
}

#[tauri::command]
pub fn deactivate_tag(state: tauri::State<'_, Arc<AppState>>, id: i64) -> AppResult<()> {
    teacell_core::usecases::tags_cmd::deactivate_tag(state.inner().clone(), id)
}

#[tauri::command]
pub fn tag_merge(
    state: tauri::State<'_, Arc<AppState>>,
    src_id: i64,
    dst_id: i64,
) -> AppResult<()> {
    teacell_core::usecases::tags_cmd::tag_merge(state.inner().clone(), src_id, dst_id)
}

#[tauri::command]
pub fn merge_tags_preserve_alias(
    state: tauri::State<'_, Arc<AppState>>,
    src_id: i64,
    dst_id: i64,
) -> AppResult<()> {
    teacell_core::usecases::tags_cmd::merge_tags_preserve_alias(
        state.inner().clone(),
        src_id,
        dst_id,
    )
}

#[tauri::command]
pub fn assign_tags(
    state: tauri::State<'_, Arc<AppState>>,
    asset_ids: Vec<i64>,
    tag_ids: Vec<i64>,
) -> AppResult<()> {
    teacell_core::usecases::tags_cmd::assign_tags(state.inner().clone(), asset_ids, tag_ids)
}

#[tauri::command]
pub fn remove_tags(
    state: tauri::State<'_, Arc<AppState>>,
    asset_ids: Vec<i64>,
    tag_ids: Vec<i64>,
) -> AppResult<()> {
    teacell_core::usecases::tags_cmd::remove_tags(state.inner().clone(), asset_ids, tag_ids)
}

#[tauri::command]
pub fn get_asset_tags(
    state: tauri::State<'_, Arc<AppState>>,
    asset_id: i64,
) -> AppResult<Vec<Tag>> {
    teacell_core::usecases::tags_cmd::get_asset_tags(state.inner().clone(), asset_id)
}

#[tauri::command]
pub fn tag_recent_ops(
    state: tauri::State<'_, Arc<AppState>>,
    limit: Option<i64>,
) -> AppResult<Vec<TagOp>> {
    teacell_core::usecases::tags_cmd::tag_recent_ops(state.inner().clone(), limit)
}

#[tauri::command]
pub fn tag_undo_batch(state: tauri::State<'_, Arc<AppState>>, batch_id: i64) -> AppResult<u64> {
    teacell_core::usecases::tags_cmd::tag_undo_batch(state.inner().clone(), batch_id)
}

#[tauri::command]
pub fn detect_tag_constraints_conflicts(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<teacell_core::db::tags::TagConflictReport> {
    teacell_core::usecases::tags_cmd::detect_tag_constraints_conflicts(state.inner().clone())
}

#[tauri::command]
pub fn list_tag_constraint_features(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<Vec<teacell_core::db::schema_features::SchemaFeatureStatus>> {
    teacell_core::usecases::tags_cmd::list_tag_constraint_features(state.inner().clone())
}

#[tauri::command]
pub fn apply_tag_constraints(state: tauri::State<'_, Arc<AppState>>) -> AppResult<()> {
    teacell_core::usecases::tags_cmd::apply_tag_constraints(state.inner().clone())
}

#[tauri::command]
pub fn check_terms_facet_consistency(
    state: tauri::State<'_, Arc<AppState>>,
) -> AppResult<Vec<teacell_core::db::tags::FacetMismatch>> {
    teacell_core::usecases::tags_cmd::check_terms_facet_consistency(state.inner().clone())
}

#[tauri::command]
pub fn set_facet_number(
    state: tauri::State<'_, Arc<AppState>>,
    asset_ids: Vec<i64>,
    facet_key: String,
    value: f64,
) -> AppResult<()> {
    teacell_core::usecases::tags_cmd::set_facet_number(
        state.inner().clone(),
        asset_ids,
        facet_key,
        value,
    )
}

#[tauri::command]
pub fn clear_facet_number(
    state: tauri::State<'_, Arc<AppState>>,
    asset_ids: Vec<i64>,
    facet_key: String,
) -> AppResult<()> {
    teacell_core::usecases::tags_cmd::clear_facet_number(
        state.inner().clone(),
        asset_ids,
        facet_key,
    )
}

#[tauri::command]
pub fn get_facet_number(
    state: tauri::State<'_, Arc<AppState>>,
    asset_id: i64,
    facet_key: String,
) -> AppResult<Option<teacell_core::db::facet_numbers::FacetNumber>> {
    teacell_core::usecases::tags_cmd::get_facet_number(state.inner().clone(), asset_id, facet_key)
}

#[tauri::command]
pub fn get_facet_numbers(
    state: tauri::State<'_, Arc<AppState>>,
    asset_ids: Vec<i64>,
    facet_key: String,
) -> AppResult<Vec<teacell_core::db::facet_numbers::FacetNumber>> {
    teacell_core::usecases::tags_cmd::get_facet_numbers(state.inner().clone(), asset_ids, facet_key)
}

#[tauri::command]
pub fn convert_facet_kind(
    state: tauri::State<'_, Arc<AppState>>,
    key: String,
    dry_run: bool,
) -> AppResult<teacell_core::db::facet_numbers::ConversionReport> {
    teacell_core::usecases::tags_cmd::convert_facet_kind(state.inner().clone(), key, dry_run)
}

#[tauri::command]
pub fn set_facet_kind(
    state: tauri::State<'_, Arc<AppState>>,
    key: String,
    kind: String,
    num_min: Option<f64>,
    num_max: Option<f64>,
    num_unit: Option<String>,
    num_decimals: Option<i64>,
    num_step: Option<f64>,
) -> AppResult<teacell_core::db::tag_facets::TagFacet> {
    teacell_core::usecases::tags_cmd::set_facet_kind(
        state.inner().clone(),
        key,
        kind,
        num_min,
        num_max,
        num_unit,
        num_decimals,
        num_step,
    )
}
