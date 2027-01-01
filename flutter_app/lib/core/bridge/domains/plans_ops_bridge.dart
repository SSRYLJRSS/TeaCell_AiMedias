import 'package:teacell_ai_media_manager/core/bridge/bridge_invoker.dart';
import 'package:teacell_ai_media_manager/src/rust/api/plans_ops.dart' as rust;

/// `plans_ops` domain adapter: 21 bridged commands.
class PlansOpsBridge {
  Future<Object?> cancelOperation([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.cancelOperation, args);

  Future<Object?> resumeOperation([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.resumeOperation, args);

  Future<Object?> listOperationRecovery([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listOperationRecovery, args);

  Future<Object?> startOperation([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.startOperation, args);

  Future<Object?> listPendingPlans([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listPendingPlans, args);

  Future<Object?> approvePlan([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.approvePlan, args);

  Future<Object?> rejectPlan([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.rejectPlan, args);

  Future<Object?> getOperation([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getOperation, args);

  Future<Object?> prepareWorkflowInstance([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.prepareWorkflowInstance, args);

  Future<Object?> runWorkflowInstance([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.runWorkflowInstance, args);

  Future<Object?> workflowRunInstanceReport([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.workflowRunInstanceReport, args);

  Future<Object?> cancelWorkflowInstance([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.cancelWorkflowInstance, args);

  Future<Object?> workflowStepCatalog([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.workflowStepCatalog, args);

  Future<Object?> draftWorkflowFromOperation([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.draftWorkflowFromOperation, args);

  Future<Object?> createWorkflow([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.createWorkflow, args);

  Future<Object?> updateWorkflow([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.updateWorkflow, args);

  Future<Object?> renameWorkflow([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.renameWorkflow, args);

  Future<Object?> setWorkflowArchived([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.setWorkflowArchived, args);

  Future<Object?> listWorkflows([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listWorkflows, args);

  Future<Object?> getWorkflow([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getWorkflow, args);

  Future<Object?> workflowForPlan([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.workflowForPlan, args);
}
