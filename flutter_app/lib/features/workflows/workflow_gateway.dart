import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_adapter.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_api.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart'
    show bridgeClientProvider;
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';

import 'workflow_models.dart';

/// Supporting input sources for the workflow instantiation dialog.
@immutable
class WorkflowMoveTarget {
  const WorkflowMoveTarget({
    required this.collectionRef,
    required this.relativePath,
    required this.label,
  });

  factory WorkflowMoveTarget.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return WorkflowMoveTarget(
      collectionRef: assistantJsonString(map['collectionRef']),
      relativePath: assistantJsonString(map['relativePath']),
      label: assistantJsonString(map['label']),
    );
  }

  final String collectionRef;
  final String relativePath;
  final String label;
}

@immutable
class WorkflowDirectoryGrant {
  const WorkflowDirectoryGrant({
    required this.grantRef,
    required this.displayName,
    required this.displayPath,
    required this.purpose,
    required this.available,
    this.directoryRef,
  });

  factory WorkflowDirectoryGrant.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return WorkflowDirectoryGrant(
      grantRef: assistantJsonString(map['grantRef']),
      directoryRef: assistantJsonOptionalString(map['directoryRef']),
      displayName: assistantJsonString(map['displayName']),
      displayPath: assistantJsonString(map['displayPath']),
      purpose: assistantJsonString(map['purpose']),
      available: assistantJsonBool(map['available']),
    );
  }

  final String grantRef;
  final String? directoryRef;
  final String displayName;
  final String displayPath;
  final String purpose;
  final bool available;

  String get label {
    if (displayName.isEmpty) return displayPath;
    if (displayPath.isEmpty) return displayName;
    return '$displayName（$displayPath）';
  }
}

@immutable
class WorkflowAiService {
  const WorkflowAiService({
    required this.id,
    required this.name,
    required this.enabled,
    required this.credentialStatus,
  });

  factory WorkflowAiService.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return WorkflowAiService(
      id: assistantJsonString(map['id']),
      name: assistantJsonString(map['name']),
      enabled: assistantJsonBool(map['enabled'], fallback: true),
      credentialStatus: assistantJsonString(
        map['credentialStatus'],
        fallback: assistantJsonBool(map['hasKey']) ? 'configured' : 'missing',
      ),
    );
  }

  final String id;
  final String name;
  final bool enabled;
  final String credentialStatus;

  bool get credentialConfigured => credentialStatus == 'configured';

  String get label => credentialConfigured ? name : '$name（凭据不可用）';
}

/// Feature-level seam over the existing core bridge domain adapters
/// (`plans_ops`, `selections`, `import`, `settings`).
///
/// Production resolves [BridgeClientAdapter] from Riverpod and never imports
/// generated FRB code; tests override [workflowGatewayProvider] with a zero-FFI
/// fake gateway so every failure branch is deterministic.
abstract interface class WorkflowGateway {
  Future<List<WorkflowStepCatalogEntry>> stepCatalog();

  Future<List<WorkflowView>> listWorkflows({
    bool includeArchived = false,
    String? nameQuery,
  });

  Future<WorkflowView> getWorkflow(String workflowRef, int version);

  Future<WorkflowDraft> draftWorkflowFromOperation(String operationId);

  Future<WorkflowView> createWorkflow(WorkflowDraftInput draft);

  Future<WorkflowView> updateWorkflow(
    String workflowRef,
    int expectedVersion,
    WorkflowDraftInput draft,
  );

  Future<WorkflowView> renameWorkflow(String workflowRef, String name);

  Future<WorkflowView> setWorkflowArchived(String workflowRef, bool archived);

  Future<WorkflowInstantiation?> workflowForPlan(String planId);

  Future<WorkflowInstancePreviewView> prepareWorkflowInstance({
    required String workflowRef,
    required int version,
    required WorkflowInstanceInputs inputs,
  });

  Future<WorkflowRunStart> runWorkflowInstance(String planId);

  Future<WorkflowRunReport> workflowRunInstanceReport(String planId);

  Future<void> cancelWorkflowInstance(String operationId);

  // Runtime input sources (read-only lookups; no writes).
  Future<List<WorkflowMoveTarget>> listMoveTargets();

  Future<List<WorkflowDirectoryGrant>> listDirectoryGrants();

  Future<WorkflowDirectoryGrant?> pickDirectoryGrant({
    String purpose = 'export_destination',
    bool remembered = true,
  });

  Future<List<WorkflowAiService>> listAiConnections();

  Future<String> snapshotSelection({
    required String query,
    required List<int> assetIds,
    required int total,
  });
}

final Provider<WorkflowGateway> workflowGatewayProvider =
    Provider<WorkflowGateway>((Ref ref) {
      final BridgeClientApi api = ref.watch(bridgeClientProvider);
      if (api is BridgeClientAdapter) {
        return BridgeWorkflowGateway(api.client);
      }
      return const UnavailableWorkflowGateway();
    });

class BridgeWorkflowGateway implements WorkflowGateway {
  BridgeWorkflowGateway(this.client);

  final BridgeClient client;

  Map<String, Object?> _requireMap(Object? raw, String method) {
    final Map<String, Object?>? map = assistantJsonMap(raw);
    if (map == null) {
      throw BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: '$method 返回了非对象结果',
      );
    }
    return map;
  }

  List<Map<String, Object?>> _requireMapList(Object? raw, String method) {
    if (raw is! List) {
      throw BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: '$method 返回了非数组结果',
      );
    }
    final List<Map<String, Object?>> out = <Map<String, Object?>>[];
    for (final Object? entry in raw) {
      out.add(_requireMap(entry, method));
    }
    return out;
  }

  void _requireVoidResponse(Object? raw, String method) {
    // Rust `AppResult<()>` encodes as JSON `null`.
    if (raw != null) {
      throw BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: '$method 返回了非空结果',
      );
    }
  }

  @override
  Future<List<WorkflowStepCatalogEntry>> stepCatalog() async {
    final Object? raw = await client.plansOpsBridge.workflowStepCatalog();
    return _requireMapList(
      raw,
      'plansOps.workflowStepCatalog',
    ).map(WorkflowStepCatalogEntry.fromJson).toList(growable: false);
  }

  @override
  Future<List<WorkflowView>> listWorkflows({
    bool includeArchived = false,
    String? nameQuery,
  }) async {
    final String? query = nameQuery?.trim();
    final Object? raw = await client.plansOpsBridge.listWorkflows(
      <String, Object?>{
        'includeArchived': includeArchived,
        'nameQuery': (query == null || query.isEmpty) ? null : query,
      },
    );
    return _requireMapList(
      raw,
      'plansOps.listWorkflows',
    ).map(WorkflowView.fromJson).toList(growable: false);
  }

  @override
  Future<WorkflowView> getWorkflow(String workflowRef, int version) async {
    final Map<String, Object?> raw = _requireMap(
      await client.plansOpsBridge.getWorkflow(<String, Object?>{
        'workflowRef': workflowRef,
        'version': version,
      }),
      'plansOps.getWorkflow',
    );
    return WorkflowView.fromJson(raw);
  }

  @override
  Future<WorkflowDraft> draftWorkflowFromOperation(String operationId) async {
    final Map<String, Object?> raw = _requireMap(
      await client.plansOpsBridge.draftWorkflowFromOperation(<String, Object?>{
        'operationId': operationId,
      }),
      'plansOps.draftWorkflowFromOperation',
    );
    return WorkflowDraft.fromJson(raw);
  }

  @override
  Future<WorkflowView> createWorkflow(WorkflowDraftInput draft) async {
    final Map<String, Object?> raw = _requireMap(
      await client.plansOpsBridge.createWorkflow(<String, Object?>{
        'draft': draft.toJson(),
      }),
      'plansOps.createWorkflow',
    );
    return WorkflowView.fromJson(raw);
  }

  @override
  Future<WorkflowView> updateWorkflow(
    String workflowRef,
    int expectedVersion,
    WorkflowDraftInput draft,
  ) async {
    final Map<String, Object?> raw = _requireMap(
      await client.plansOpsBridge.updateWorkflow(<String, Object?>{
        'workflowRef': workflowRef,
        'expectedVersion': expectedVersion,
        'draft': draft.toJson(),
      }),
      'plansOps.updateWorkflow',
    );
    return WorkflowView.fromJson(raw);
  }

  @override
  Future<WorkflowView> renameWorkflow(String workflowRef, String name) async {
    final Map<String, Object?> raw = _requireMap(
      await client.plansOpsBridge.renameWorkflow(<String, Object?>{
        'workflowRef': workflowRef,
        'name': name,
      }),
      'plansOps.renameWorkflow',
    );
    return WorkflowView.fromJson(raw);
  }

  @override
  Future<WorkflowView> setWorkflowArchived(
    String workflowRef,
    bool archived,
  ) async {
    final Map<String, Object?> raw = _requireMap(
      await client.plansOpsBridge.setWorkflowArchived(<String, Object?>{
        'workflowRef': workflowRef,
        'archived': archived,
      }),
      'plansOps.setWorkflowArchived',
    );
    return WorkflowView.fromJson(raw);
  }

  @override
  Future<WorkflowInstantiation?> workflowForPlan(String planId) async {
    final Object? raw = await client.plansOpsBridge.workflowForPlan(
      <String, Object?>{'planId': planId},
    );
    if (raw == null) return null;
    return WorkflowInstantiation.fromJson(raw);
  }

  @override
  Future<WorkflowInstancePreviewView> prepareWorkflowInstance({
    required String workflowRef,
    required int version,
    required WorkflowInstanceInputs inputs,
  }) async {
    final Map<String, Object?> raw = _requireMap(
      await client.plansOpsBridge.prepareWorkflowInstance(<String, Object?>{
        'workflowRef': workflowRef,
        'version': version,
        'inputs': inputs.toJson(),
      }),
      'plansOps.prepareWorkflowInstance',
    );
    return WorkflowInstancePreviewView.fromJson(raw);
  }

  @override
  Future<WorkflowRunStart> runWorkflowInstance(String planId) async {
    final Map<String, Object?> raw = _requireMap(
      await client.plansOpsBridge.runWorkflowInstance(<String, Object?>{
        'planId': planId,
      }),
      'plansOps.runWorkflowInstance',
    );
    return WorkflowRunStart.fromJson(raw);
  }

  @override
  Future<WorkflowRunReport> workflowRunInstanceReport(String planId) async {
    final Map<String, Object?> raw = _requireMap(
      await client.plansOpsBridge.workflowRunInstanceReport(<String, Object?>{
        'planId': planId,
      }),
      'plansOps.workflowRunInstanceReport',
    );
    return WorkflowRunReport.fromJson(raw);
  }

  @override
  Future<void> cancelWorkflowInstance(String operationId) async {
    final Object? raw = await client.plansOpsBridge.cancelWorkflowInstance(
      <String, Object?>{'operationId': operationId},
    );
    _requireVoidResponse(raw, 'plansOps.cancelWorkflowInstance');
  }

  @override
  Future<List<WorkflowMoveTarget>> listMoveTargets() async {
    final Object? raw = await client.selectionsBridge.listMoveTargets();
    return _requireMapList(
      raw,
      'selections.listMoveTargets',
    ).map(WorkflowMoveTarget.fromJson).toList(growable: false);
  }

  @override
  Future<List<WorkflowDirectoryGrant>> listDirectoryGrants() async {
    final Object? raw = await client.importBridge.listDirectoryGrants();
    return _requireMapList(
      raw,
      'import.listDirectoryGrants',
    ).map(WorkflowDirectoryGrant.fromJson).toList(growable: false);
  }

  @override
  Future<WorkflowDirectoryGrant?> pickDirectoryGrant({
    String purpose = 'export_destination',
    bool remembered = true,
  }) async {
    final Object? raw = await client.importBridge.pickDirectoryGrant(
      <String, Object?>{'purpose': purpose, 'remembered': remembered},
    );
    if (raw == null) return null;
    return WorkflowDirectoryGrant.fromJson(raw);
  }

  @override
  Future<List<WorkflowAiService>> listAiConnections() async {
    final Object? raw = await client.settingsBridge.listAiConnections();
    return _requireMapList(
      raw,
      'settings.listAiConnections',
    ).map(WorkflowAiService.fromJson).toList(growable: false);
  }

  @override
  Future<String> snapshotSelection({
    required String query,
    required List<int> assetIds,
    required int total,
  }) async {
    final Map<String, Object?> raw = _requireMap(
      await client.selectionsBridge.snapshotSelection(<String, Object?>{
        'query': query,
        'assetIds': assetIds,
        'total': total,
      }),
      'selections.snapshotSelection',
    );
    final String selectionRef = assistantJsonString(raw['selectionRef']);
    if (selectionRef.isEmpty) {
      throw const BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: 'selections.snapshotSelection 缺少 selectionRef',
      );
    }
    return selectionRef;
  }
}

/// Zero-FFI fallback when the injected bridge is not the production adapter.
class UnavailableWorkflowGateway implements WorkflowGateway {
  const UnavailableWorkflowGateway();

  Future<T> _unsupported<T>() {
    return Future<T>.error(
      const BridgeFailure(
        code: TeaErrorCodes.unsupported,
        message: '当前运行环境未提供常用流程桥接（未注入 BridgeClientAdapter）。',
      ),
    );
  }

  @override
  Future<List<WorkflowStepCatalogEntry>> stepCatalog() => _unsupported();

  @override
  Future<List<WorkflowView>> listWorkflows({
    bool includeArchived = false,
    String? nameQuery,
  }) => _unsupported();

  @override
  Future<WorkflowView> getWorkflow(String workflowRef, int version) =>
      _unsupported();

  @override
  Future<WorkflowDraft> draftWorkflowFromOperation(String operationId) =>
      _unsupported();

  @override
  Future<WorkflowView> createWorkflow(WorkflowDraftInput draft) =>
      _unsupported();

  @override
  Future<WorkflowView> updateWorkflow(
    String workflowRef,
    int expectedVersion,
    WorkflowDraftInput draft,
  ) => _unsupported();

  @override
  Future<WorkflowView> renameWorkflow(String workflowRef, String name) =>
      _unsupported();

  @override
  Future<WorkflowView> setWorkflowArchived(String workflowRef, bool archived) =>
      _unsupported();

  @override
  Future<WorkflowInstantiation?> workflowForPlan(String planId) =>
      _unsupported();

  @override
  Future<WorkflowInstancePreviewView> prepareWorkflowInstance({
    required String workflowRef,
    required int version,
    required WorkflowInstanceInputs inputs,
  }) => _unsupported();

  @override
  Future<WorkflowRunStart> runWorkflowInstance(String planId) =>
      _unsupported();

  @override
  Future<WorkflowRunReport> workflowRunInstanceReport(String planId) =>
      _unsupported();

  @override
  Future<void> cancelWorkflowInstance(String operationId) => _unsupported();

  @override
  Future<List<WorkflowMoveTarget>> listMoveTargets() => _unsupported();

  @override
  Future<List<WorkflowDirectoryGrant>> listDirectoryGrants() => _unsupported();

  @override
  Future<WorkflowDirectoryGrant?> pickDirectoryGrant({
    String purpose = 'export_destination',
    bool remembered = true,
  }) => _unsupported();

  @override
  Future<List<WorkflowAiService>> listAiConnections() => _unsupported();

  @override
  Future<String> snapshotSelection({
    required String query,
    required List<int> assetIds,
    required int total,
  }) => _unsupported();
}
