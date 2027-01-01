//! Thin FRB command wrappers for the `plans_ops` domain.
//!
//! Every function forwards directly to `teacell_core::usecases::*` (no command body is
//! re-implemented here). Arguments and results use canonical serde JSON so the wire
//! contract stays identical to the former Tauri IPC DTOs.

use crate::error::BridgeError;

/// Bridges `teacell_core::usecases::operations_cmd::cancel_operation`.
pub fn cancel_operation(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        operation_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::operations_cmd::cancel_operation(__state, __args.operation_ref);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::operations_cmd::resume_operation`.
pub fn resume_operation(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        operation_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result =
        teacell_core::runtime::block_on(teacell_core::usecases::operations_cmd::resume_operation(
            __host,
            __state,
            __args.operation_ref,
        ));
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::operations_cmd::list_operation_recovery`.
pub fn list_operation_recovery(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::operations_cmd::list_operation_recovery(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::operations_cmd::start_operation`.
pub fn start_operation(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        operation_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let (__host, __state) = crate::runtime::require_host_and_state()?;
    let __result =
        teacell_core::runtime::block_on(teacell_core::usecases::operations_cmd::start_operation(
            __host,
            __state,
            __args.operation_ref,
        ));
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::plans_cmd::list_pending_plans`.
pub fn list_pending_plans(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::plans_cmd::list_pending_plans(__state);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::plans_cmd::approve_plan`.
pub fn approve_plan(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        plan_ref: teacell_core::contracts::agent::ResourceRef,
        review_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::plans_cmd::approve_plan(
        __state,
        __args.plan_ref,
        __args.review_ref,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::plans_cmd::reject_plan`.
pub fn reject_plan(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        plan_ref: teacell_core::contracts::agent::ResourceRef,
        review_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::plans_cmd::reject_plan(__state, __args.plan_ref, __args.review_ref);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::plans_cmd::get_operation`.
pub fn get_operation(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        operation_ref: teacell_core::contracts::agent::ResourceRef,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::plans_cmd::get_operation(__state, __args.operation_ref);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::workflow_run_cmd::prepare_workflow_instance`.
pub fn prepare_workflow_instance(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        workflow_ref: String,
        version: i64,
        inputs: teacell_core::services::workflow_run::WorkflowInstanceInputs,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::workflow_run_cmd::prepare_workflow_instance(
            __state,
            __args.workflow_ref,
            __args.version,
            __args.inputs,
        ),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::workflow_run_cmd::run_workflow_instance`.
pub fn run_workflow_instance(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        plan_id: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::workflow_run_cmd::run_workflow_instance(__state, __args.plan_id),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::workflow_run_cmd::workflow_run_instance_report`.
pub fn workflow_run_instance_report(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        plan_id: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::workflow_run_cmd::workflow_run_instance_report(
            __state,
            __args.plan_id,
        ),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::workflow_run_cmd::cancel_workflow_instance`.
pub fn cancel_workflow_instance(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        operation_id: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::runtime::block_on(
        teacell_core::usecases::workflow_run_cmd::cancel_workflow_instance(
            __state,
            __args.operation_id,
        ),
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::workflows_cmd::workflow_step_catalog`.
pub fn workflow_step_catalog(args_json: String) -> Result<String, BridgeError> {
    let _ = crate::support::parse_args::<serde_json::Value>(&args_json)?;
    let __result = teacell_core::usecases::workflows_cmd::workflow_step_catalog();
    crate::support::encode_ok(__result)
}

/// Bridges `teacell_core::usecases::workflows_cmd::draft_workflow_from_operation`.
pub fn draft_workflow_from_operation(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        operation_id: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::workflows_cmd::draft_workflow_from_operation(
        __state,
        __args.operation_id,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::workflows_cmd::create_workflow`.
pub fn create_workflow(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        draft: teacell_core::services::workflows::WorkflowDraftInput,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::workflows_cmd::create_workflow(__state, __args.draft);
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::workflows_cmd::update_workflow`.
pub fn update_workflow(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        workflow_ref: String,
        expected_version: i64,
        draft: teacell_core::services::workflows::WorkflowDraftInput,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::workflows_cmd::update_workflow(
        __state,
        __args.workflow_ref,
        __args.expected_version,
        __args.draft,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::workflows_cmd::rename_workflow`.
pub fn rename_workflow(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        workflow_ref: String,
        name: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::workflows_cmd::rename_workflow(
        __state,
        __args.workflow_ref,
        __args.name,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::workflows_cmd::set_workflow_archived`.
pub fn set_workflow_archived(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        workflow_ref: String,
        archived: bool,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::workflows_cmd::set_workflow_archived(
        __state,
        __args.workflow_ref,
        __args.archived,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::workflows_cmd::list_workflows`.
pub fn list_workflows(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        include_archived: Option<bool>,
        name_query: Option<String>,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::workflows_cmd::list_workflows(
        __state,
        __args.include_archived,
        __args.name_query,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::workflows_cmd::get_workflow`.
pub fn get_workflow(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        workflow_ref: String,
        version: i64,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result = teacell_core::usecases::workflows_cmd::get_workflow(
        __state,
        __args.workflow_ref,
        __args.version,
    );
    crate::support::encode_result(__result)
}

/// Bridges `teacell_core::usecases::workflows_cmd::workflow_for_plan`.
pub fn workflow_for_plan(args_json: String) -> Result<String, BridgeError> {
    #[derive(serde::Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct Args {
        plan_id: String,
    }
    let __args: Args = crate::support::parse_args(&args_json)?;
    let __state = crate::runtime::require_state()?;
    let __result =
        teacell_core::usecases::workflows_cmd::workflow_for_plan(__state, __args.plan_id);
    crate::support::encode_result(__result)
}
