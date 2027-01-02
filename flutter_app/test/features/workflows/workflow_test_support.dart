import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/workflows/workflows.dart';

import '../../helpers/pump_tea_app.dart';

class WorkflowCall {
  const WorkflowCall(this.method, [this.args = const <String, Object?>{}]);

  final String method;
  final Map<String, Object?> args;
}

/// Zero-FFI [WorkflowGateway] test double: records calls/args, supports
/// queued failures and held futures, and models versions/previews/reports.
class FakeWorkflowGateway implements WorkflowGateway {
  final List<WorkflowCall> calls = <WorkflowCall>[];
  final Map<String, List<Object>> _failures = <String, List<Object>>{};
  final Map<String, List<Completer<void>>> _gates =
      <String, List<Completer<void>>>{};

  List<WorkflowStepCatalogEntry> catalog = sampleWorkflowCatalog();
  final List<WorkflowView> workflows = <WorkflowView>[];
  final Map<String, Map<int, WorkflowView>> versions =
      <String, Map<int, WorkflowView>>{};
  final Map<String, WorkflowInstantiation> planWorkflow =
      <String, WorkflowInstantiation>{};
  final Map<String, WorkflowRunReport> reports =
      <String, WorkflowRunReport>{};
  final List<WorkflowRunReport> reportQueue = <WorkflowRunReport>[];
  final List<WorkflowRunStart> startQueue = <WorkflowRunStart>[];
  final Map<String, WorkflowDraft> draftsByOperation =
      <String, WorkflowDraft>{};

  List<WorkflowMoveTarget> moveTargets = const <WorkflowMoveTarget>[
    WorkflowMoveTarget(
      collectionRef: 'collection-root',
      relativePath: '',
      label: '全部素材',
    ),
    WorkflowMoveTarget(
      collectionRef: 'collection-a',
      relativePath: '合集 A',
      label: '合集 A',
    ),
  ];
  List<WorkflowDirectoryGrant> grants = const <WorkflowDirectoryGrant>[];
  WorkflowDirectoryGrant? pickedGrant = const WorkflowDirectoryGrant(
    grantRef: 'grant-export-1',
    directoryRef: 'dir-export-1',
    displayName: '导出目录',
    displayPath: 'D:\\Exports',
    purpose: 'export_destination',
    available: true,
  );
  List<WorkflowAiService> connections = const <WorkflowAiService>[
    WorkflowAiService(
      id: 'svc-1',
      name: '云端视觉',
      enabled: true,
      credentialStatus: 'configured',
    ),
    WorkflowAiService(
      id: 'svc-missing',
      name: '本地模型',
      enabled: true,
      credentialStatus: 'missing',
    ),
  ];
  int _workflowCounter = 0;
  int _previewCounter = 0;
  int _snapshotCounter = 0;

  void failNext(String method, Object error) {
    _failures.putIfAbsent(method, () => <Object>[]).add(error);
  }

  Completer<void> holdNext(String method) {
    final Completer<void> gate = Completer<void>();
    _gates.putIfAbsent(method, () => <Completer<void>>[]).add(gate);
    return gate;
  }

  List<WorkflowCall> callsOf(String method) {
    return calls.where((WorkflowCall call) => call.method == method).toList();
  }

  WorkflowCall? lastCallOf(String method) {
    for (int i = calls.length - 1; i >= 0; i--) {
      if (calls[i].method == method) return calls[i];
    }
    return null;
  }

  Future<void> _enter(String method, [Map<String, Object?>? args]) async {
    calls.add(WorkflowCall(method, args ?? const <String, Object?>{}));
    final List<Completer<void>>? gates = _gates[method];
    if (gates != null && gates.isNotEmpty) {
      final Completer<void> gate = gates.removeAt(0);
      await gate.future;
    }
    final List<Object>? failures = _failures[method];
    if (failures != null && failures.isNotEmpty) {
      throw failures.removeAt(0);
    }
  }

  void seedWorkflow(WorkflowView view) {
    versions.putIfAbsent(view.workflowRef, () => <int, WorkflowView>{})[view
        .version] = view;
    final int existing = workflows.indexWhere(
      (WorkflowView item) => item.workflowRef == view.workflowRef,
    );
    if (existing >= 0) {
      workflows[existing] = view;
    } else {
      workflows.add(view);
    }
  }

  WorkflowStepCatalogEntry? _catalogEntry(String capability) {
    for (final WorkflowStepCatalogEntry entry in catalog) {
      if (entry.capability == capability) return entry;
    }
    return null;
  }

  WorkflowView _viewFromDraft(
    WorkflowDraftInput draft, {
    required String workflowRef,
    required int version,
    bool archived = false,
  }) {
    final List<WorkflowStepView> steps = <WorkflowStepView>[
      for (final WorkflowStepInput step in draft.steps)
        WorkflowStepView(
          capability: step.capability,
          label: _catalogEntry(step.capability)?.label ?? step.capability,
          dependsOn: step.dependsOn,
          reviewKind: step.capability == 'trash.empty.submit'
              ? 'permanent_trash'
              : 'ordinary',
          warning: _catalogEntry(step.capability)?.warning,
        ),
    ];
    final List<String> requires = <String>[];
    for (final WorkflowStepView step in steps) {
      if (!requires.contains(step.label)) requires.add(step.label);
    }
    return WorkflowView(
      workflowRef: workflowRef,
      version: version,
      name: draft.name,
      description: draft.description,
      archived: archived,
      updatedAt: 100 + version,
      parameters: <WorkflowParameterDefinition>[
        for (final WorkflowParameterInput parameter in draft.parameters)
          WorkflowParameterDefinition(
            key: parameter.key,
            label: _parameterLabel(parameter.key),
            required: parameter.required,
            description: parameter.description,
          ),
      ],
      steps: steps,
      requires: requires,
      runtimeInputs: <WorkflowRuntimeInput>[
        for (final WorkflowParameterInput parameter in draft.parameters)
          WorkflowRuntimeInput(
            key: parameter.key,
            label: _parameterLabel(parameter.key),
            required: parameter.required,
            hint: parameter.description.isEmpty
                ? '本次需要提供${_parameterLabel(parameter.key)}'
                : parameter.description,
          ),
      ],
    );
  }

  String _parameterLabel(String key) {
    for (final WorkflowStepCatalogEntry entry in catalog) {
      for (final WorkflowParameterDefinition parameter in entry.parameters) {
        if (parameter.key == key) return parameter.label;
      }
    }
    return key;
  }

  @override
  Future<List<WorkflowStepCatalogEntry>> stepCatalog() async {
    await _enter('stepCatalog');
    return List<WorkflowStepCatalogEntry>.of(catalog);
  }

  @override
  Future<List<WorkflowView>> listWorkflows({
    bool includeArchived = false,
    String? nameQuery,
  }) async {
    await _enter('listWorkflows', <String, Object?>{
      'includeArchived': includeArchived,
      'nameQuery': nameQuery,
    });
    Iterable<WorkflowView> rows = workflows;
    if (!includeArchived) {
      rows = rows.where((WorkflowView view) => !view.archived);
    }
    final String needle = (nameQuery ?? '').trim().toLowerCase();
    if (needle.isNotEmpty) {
      rows = rows.where(
        (WorkflowView view) => view.name.toLowerCase().contains(needle),
      );
    }
    return rows.toList();
  }

  @override
  Future<WorkflowView> getWorkflow(String workflowRef, int version) async {
    await _enter('getWorkflow', <String, Object?>{
      'workflowRef': workflowRef,
      'version': version,
    });
    final WorkflowView? view = versions[workflowRef]?[version];
    if (view == null) {
      throw BridgeFailure(
        code: TeaErrorCodes.notFound,
        message: '找不到版本 $version',
      );
    }
    return view;
  }

  @override
  Future<WorkflowDraft> draftWorkflowFromOperation(String operationId) async {
    await _enter('draftWorkflowFromOperation', <String, Object?>{
      'operationId': operationId,
    });
    return draftsByOperation[operationId] ??
        WorkflowDraft(
          sourceOperationRef: operationId,
          name: '来自任务的流程',
          description: '把这次任务的业务步骤保存为模板',
          steps: const <WorkflowStepInput>[
            WorkflowStepInput(capability: 'tagging.submit'),
          ],
          parameters: const <WorkflowParameterDefinition>[
            WorkflowParameterDefinition(
              key: 'serviceRef',
              label: 'AI 服务',
              required: true,
              description: '这次使用哪个 AI 服务',
            ),
          ],
          requires: const <String>['执行打标'],
          runtimeInputs: const <WorkflowRuntimeInput>[
            WorkflowRuntimeInput(
              key: 'serviceRef',
              label: 'AI 服务',
              required: true,
              hint: '这次使用哪个 AI 服务',
            ),
          ],
          notes: const <String>['只保存打标步骤定义，不保存素材与模型输出。'],
          excluded: const <WorkflowExcludedStep>[],
        );
  }

  @override
  Future<WorkflowView> createWorkflow(WorkflowDraftInput draft) async {
    await _enter('createWorkflow', <String, Object?>{'draft': draft.toJson()});
    _workflowCounter += 1;
    final String ref = 'wf-new-$_workflowCounter';
    final WorkflowView view = _viewFromDraft(
      draft,
      workflowRef: ref,
      version: 1,
    );
    seedWorkflow(view);
    return view;
  }

  @override
  Future<WorkflowView> updateWorkflow(
    String workflowRef,
    int expectedVersion,
    WorkflowDraftInput draft,
  ) async {
    await _enter('updateWorkflow', <String, Object?>{
      'workflowRef': workflowRef,
      'expectedVersion': expectedVersion,
      'draft': draft.toJson(),
    });
    final WorkflowView? current = versions[workflowRef]?[expectedVersion];
    if (current == null || current.version != expectedVersion) {
      throw const BridgeFailure(
        code: TeaErrorCodes.conflict,
        message: '流程已被其他窗口修改，请刷新后重试',
      );
    }
    final WorkflowView next = _viewFromDraft(
      draft,
      workflowRef: workflowRef,
      version: expectedVersion + 1,
      archived: current.archived,
    );
    versions.putIfAbsent(workflowRef, () => <int, WorkflowView>{})[next
        .version] = next;
    seedWorkflow(next);
    return next;
  }

  @override
  Future<WorkflowView> renameWorkflow(String workflowRef, String name) async {
    await _enter('renameWorkflow', <String, Object?>{
      'workflowRef': workflowRef,
      'name': name,
    });
    final WorkflowView current = _currentView(workflowRef);
    final WorkflowView next = WorkflowView(
      workflowRef: current.workflowRef,
      version: current.version,
      name: name,
      description: current.description,
      archived: current.archived,
      updatedAt: current.updatedAt,
      parameters: current.parameters,
      steps: current.steps,
      requires: current.requires,
      runtimeInputs: current.runtimeInputs,
      needsAttention: current.needsAttention,
    );
    versions[workflowRef]![current.version] = next;
    seedWorkflow(next);
    return next;
  }

  @override
  Future<WorkflowView> setWorkflowArchived(
    String workflowRef,
    bool archived,
  ) async {
    await _enter('setWorkflowArchived', <String, Object?>{
      'workflowRef': workflowRef,
      'archived': archived,
    });
    final WorkflowView current = _currentView(workflowRef);
    final WorkflowView next = WorkflowView(
      workflowRef: current.workflowRef,
      version: current.version,
      name: current.name,
      description: current.description,
      archived: archived,
      updatedAt: current.updatedAt,
      parameters: current.parameters,
      steps: current.steps,
      requires: current.requires,
      runtimeInputs: current.runtimeInputs,
      needsAttention: current.needsAttention,
    );
    versions[workflowRef]![current.version] = next;
    seedWorkflow(next);
    return next;
  }

  WorkflowView _currentView(String workflowRef) {
    for (final WorkflowView view in workflows) {
      if (view.workflowRef == workflowRef) return view;
    }
    final Map<int, WorkflowView>? map = versions[workflowRef];
    if (map != null && map.isNotEmpty) {
      final int maxVersion = map.keys.reduce((int a, int b) => a > b ? a : b);
      return map[maxVersion]!;
    }
    throw BridgeFailure(
      code: TeaErrorCodes.notFound,
      message: '找不到流程 $workflowRef',
    );
  }

  @override
  Future<WorkflowInstantiation?> workflowForPlan(String planId) async {
    await _enter('workflowForPlan', <String, Object?>{'planId': planId});
    return planWorkflow[planId];
  }

  @override
  Future<WorkflowInstancePreviewView> prepareWorkflowInstance({
    required String workflowRef,
    required int version,
    required WorkflowInstanceInputs inputs,
  }) async {
    await _enter('prepareWorkflowInstance', <String, Object?>{
      'workflowRef': workflowRef,
      'version': version,
      'inputs': inputs.toJson(),
    });
    final WorkflowView view = versions[workflowRef]?[version] ?? _currentView(workflowRef);
    _previewCounter += 1;
    final String planId = 'plan-wf-$_previewCounter';
    planWorkflow[planId] = WorkflowInstantiation(
      workflowRef: view.workflowRef,
      version: view.version,
      name: view.name,
    );
    return WorkflowInstancePreviewView(
      planId: planId,
      reviewRef: 'review-$planId',
      workflowRef: view.workflowRef,
      version: view.version,
      workflowName: view.name,
      summary: '按常用流程「${view.name}」准备本次计划（${inputs.toJson().length} 项输入）',
      expiresAtUnixSeconds: 9999999999,
      steps: <WorkflowInstanceStepPreview>[
        for (int i = 0; i < view.steps.length; i++)
          WorkflowInstanceStepPreview(
            ordinal: i + 1,
            capability: view.steps[i].capability,
            label: view.steps[i].label,
            requiresSeparateAction:
                view.steps[i].capability == 'imports.submit' ||
                view.steps[i].capability == 'tagging.submit' ||
                view.steps[i].capability == 'trash.empty.submit',
            dependsOn: view.steps[i].dependsOn,
            itemCount: 2,
            note: view.steps[i].capability == 'trash.empty.submit'
                ? '第 ${i + 1} 步「${view.steps[i].label}」：流程计划的批准不包含这一步，请稍后在回收站界面单独确认后自行完成。'
                : null,
          ),
      ],
      warnings: <String>[
        if (view.steps.any(
          (WorkflowStepView step) => step.capability == 'tagging.submit',
        ))
          workflowTaggingReviewWarning,
      ],
    );
  }

  @override
  Future<WorkflowRunStart> runWorkflowInstance(String planId) async {
    await _enter('runWorkflowInstance', <String, Object?>{'planId': planId});
    if (startQueue.isNotEmpty) {
      final WorkflowRunStart start = startQueue.removeAt(0);
      return WorkflowRunStart(
        planId: start.planId,
        operationId: start.operationId,
        operationState: start.operationState,
        replayed: start.replayed,
        canCancel: start.canCancel,
      );
    }
    return WorkflowRunStart(
      planId: planId,
      operationId: 'op-$planId',
      operationState: 'running',
      replayed: false,
      canCancel: true,
    );
  }

  @override
  Future<WorkflowRunReport> workflowRunInstanceReport(String planId) async {
    await _enter('workflowRunInstanceReport', <String, Object?>{
      'planId': planId,
    });
    if (reportQueue.isNotEmpty) {
      final WorkflowRunReport next = reportQueue.removeAt(0);
      if (next.isFinished) reports[planId] = next;
      return next;
    }
    return reports[planId] ??
        WorkflowRunReport(
          planId: planId,
          operationId: 'op-$planId',
          operationState: 'running',
          steps: const <WorkflowRunStepResult>[],
          summary: '正在执行流程。',
        );
  }

  @override
  Future<void> cancelWorkflowInstance(String operationId) async {
    await _enter('cancelWorkflowInstance', <String, Object?>{
      'operationId': operationId,
    });
  }

  @override
  Future<List<WorkflowMoveTarget>> listMoveTargets() async {
    await _enter('listMoveTargets');
    return List<WorkflowMoveTarget>.of(moveTargets);
  }

  @override
  Future<List<WorkflowDirectoryGrant>> listDirectoryGrants() async {
    await _enter('listDirectoryGrants');
    return List<WorkflowDirectoryGrant>.of(grants);
  }

  @override
  Future<WorkflowDirectoryGrant?> pickDirectoryGrant({
    String purpose = 'export_destination',
    bool remembered = true,
  }) async {
    await _enter('pickDirectoryGrant', <String, Object?>{
      'purpose': purpose,
      'remembered': remembered,
    });
    return pickedGrant;
  }

  @override
  Future<List<WorkflowAiService>> listAiConnections() async {
    await _enter('listAiConnections');
    return List<WorkflowAiService>.of(connections);
  }

  @override
  Future<String> snapshotSelection({
    required String query,
    required List<int> assetIds,
    required int total,
  }) async {
    await _enter('snapshotSelection', <String, Object?>{
      'query': query,
      'assetIds': List<int>.of(assetIds),
      'total': total,
    });
    _snapshotCounter += 1;
    return 'sel-snapshot-$_snapshotCounter';
  }
}

// ---------------------------------------------------------------------------
// Fixture builders
// ---------------------------------------------------------------------------

List<WorkflowStepCatalogEntry> sampleWorkflowCatalog() {
  return const <WorkflowStepCatalogEntry>[
    WorkflowStepCatalogEntry(
      capability: 'exports.submit',
      label: '复制导出',
      parameters: <WorkflowParameterDefinition>[
        WorkflowParameterDefinition(
          key: 'destinationRef',
          label: '导出目标',
          required: true,
          description: '选择本次要导出到的已授权目录',
        ),
        WorkflowParameterDefinition(
          key: 'renamePattern',
          label: '改名规则',
          required: false,
          description: '可选：本次导出的文件名规则',
        ),
      ],
    ),
    WorkflowStepCatalogEntry(
      capability: 'imports.submit',
      label: '执行导入',
      parameters: <WorkflowParameterDefinition>[
        WorkflowParameterDefinition(
          key: 'sourceRef',
          label: '来源目录',
          required: true,
          description: '先在入库页选择来源目录',
        ),
        WorkflowParameterDefinition(
          key: 'collectionRef',
          label: '目标分库',
          required: false,
          description: '入库到的目标分库',
        ),
        WorkflowParameterDefinition(
          key: 'renamePattern',
          label: '改名规则',
          required: false,
          description: '可选：入库时的改名规则',
        ),
      ],
    ),
    WorkflowStepCatalogEntry(
      capability: 'tagging.submit',
      label: '执行打标',
      warning: workflowTaggingReviewWarning,
      parameters: <WorkflowParameterDefinition>[
        WorkflowParameterDefinition(
          key: 'selectionRef',
          label: '素材范围',
          required: true,
          description: '从素材库当前选择固定快照',
        ),
        WorkflowParameterDefinition(
          key: 'serviceRef',
          label: 'AI 服务',
          required: true,
          description: '本次使用的 AI 服务',
        ),
        WorkflowParameterDefinition(
          key: 'taggingInstructions',
          label: '打标说明',
          required: false,
          description: '可选：这次打标的补充说明',
        ),
      ],
    ),
    WorkflowStepCatalogEntry(
      capability: 'trash.empty.submit',
      label: '清空回收站',
      warning: '永久清空回收站只能由用户在回收站界面单独确认。',
      parameters: <WorkflowParameterDefinition>[],
    ),
    WorkflowStepCatalogEntry(
      capability: 'assets.move.submit',
      label: '执行移动',
      parameters: <WorkflowParameterDefinition>[
        WorkflowParameterDefinition(
          key: 'selectionRef',
          label: '素材范围',
          required: true,
          description: '从素材库当前选择固定快照',
        ),
        WorkflowParameterDefinition(
          key: 'collectionRef',
          label: '目标分库',
          required: true,
          description: '移动到的目标分库',
        ),
      ],
    ),
  ];
}

WorkflowView workflowViewOf({
  String workflowRef = 'wf-1',
  int version = 1,
  String name = '打标导出',
  String description = '先对选中的素材打标，再复制导出。',
  bool archived = false,
  List<WorkflowStepView>? steps,
  List<WorkflowParameterDefinition>? parameters,
  List<WorkflowRuntimeInput>? runtimeInputs,
  List<String>? requires,
  String? needsAttention,
}) {
  return WorkflowView(
    workflowRef: workflowRef,
    version: version,
    name: name,
    description: description,
    archived: archived,
    updatedAt: 100 + version,
    parameters:
        parameters ??
        const <WorkflowParameterDefinition>[
          WorkflowParameterDefinition(
            key: 'serviceRef',
            label: 'AI 服务',
            required: true,
            description: '本次使用的 AI 服务',
          ),
        ],
    steps:
        steps ??
        const <WorkflowStepView>[
          WorkflowStepView(
            capability: 'tagging.submit',
            label: '执行打标',
            reviewKind: 'ordinary',
            warning: workflowTaggingReviewWarning,
          ),
          WorkflowStepView(
            capability: 'exports.submit',
            label: '复制导出',
            reviewKind: 'ordinary',
          ),
        ],
    requires: requires ?? const <String>['执行打标', '复制导出'],
    runtimeInputs:
        runtimeInputs ??
        const <WorkflowRuntimeInput>[
          WorkflowRuntimeInput(
            key: 'selectionRef',
            label: '素材范围',
            required: true,
            hint: '从素材库当前选择固定快照',
          ),
          WorkflowRuntimeInput(
            key: 'serviceRef',
            label: 'AI 服务',
            required: true,
            hint: '本次使用的 AI 服务',
          ),
        ],
    needsAttention: needsAttention,
  );
}

WorkflowRunStepResult workflowStepResultOf(
  int ordinal,
  String capability,
  String label, {
  String state = 'succeeded',
  String? message,
  int done = 2,
  int failed = 0,
  int total = 2,
}) {
  return WorkflowRunStepResult(
    ordinal: ordinal,
    capability: capability,
    label: label,
    state: state,
    done: done,
    failed: failed,
    total: total,
    message: message,
  );
}

WorkflowRunReport workflowReportOf(
  String planId, {
  String operationId = 'op-1',
  String operationState = 'succeeded',
  List<WorkflowRunStepResult> steps = const <WorkflowRunStepResult>[],
  String summary = '全部步骤已成功。',
}) {
  return WorkflowRunReport(
    planId: planId,
    operationId: operationId,
    operationState: operationState,
    steps: steps,
    summary: summary,
  );
}

/// Pump [WorkflowPanel] inside a themed MaterialApp with a fake gateway and a
/// fast poll interval.
Future<TeaAppHarness> pumpWorkflowPanel(
  WidgetTester tester,
  FakeWorkflowGateway gateway, {
  Future<void> Function(String prompt)? onReusePrompt,
  VoidCallback? onPlanPrepared,
  Size size = TeaTestViewport.laptop,
  List<Override> extraOverrides = const <Override>[],
}) async {
  return pumpTeaPage(
    tester,
    page: Scaffold(
      body: WorkflowPanel(
        onReusePrompt: onReusePrompt,
        onPlanPrepared: onPlanPrepared,
      ),
    ),
    size: size,
    overrides: <Override>[
      workflowGatewayProvider.overrideWithValue(gateway),
      workflowRunPollIntervalProvider.overrideWithValue(
        const Duration(milliseconds: 10),
      ),
      ...extraOverrides,
    ],
  );
}
