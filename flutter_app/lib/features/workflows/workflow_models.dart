import 'package:flutter/foundation.dart' show immutable;
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';

/// Pure DTO + copy helpers for personal workflows (W3-B).
///
/// Wire shapes mirror `teacell_core::usecases::workflows_cmd` and
/// `crates/teacell-core/src/services/workflow_run.rs` (camelCase). No asset ID,
/// real path, approval ref or credential field exists on any save type here:
/// `WorkflowDraftInput` is serialized with only name/description/steps/parameters
/// because the Rust side is `deny_unknown_fields`.

@immutable
class WorkflowParameterDefinition {
  const WorkflowParameterDefinition({
    required this.key,
    required this.label,
    required this.required,
    required this.description,
  });

  factory WorkflowParameterDefinition.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return WorkflowParameterDefinition(
      key: assistantJsonString(map['key']),
      label: assistantJsonString(map['label']),
      required: assistantJsonBool(map['required']),
      description: assistantJsonString(map['description']),
    );
  }

  final String key;
  final String label;
  final bool required;
  final String description;
}

@immutable
class WorkflowStepCatalogEntry {
  const WorkflowStepCatalogEntry({
    required this.capability,
    required this.label,
    required this.parameters,
    this.warning,
  });

  factory WorkflowStepCatalogEntry.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return WorkflowStepCatalogEntry(
      capability: assistantJsonString(map['capability']),
      label: assistantJsonString(map['label']),
      warning: assistantJsonOptionalString(map['warning']),
      parameters: <WorkflowParameterDefinition>[
        for (final Object? item in assistantJsonList(map['parameters']))
          WorkflowParameterDefinition.fromJson(item),
      ],
    );
  }

  final String capability;
  final String label;
  final String? warning;
  final List<WorkflowParameterDefinition> parameters;
}

@immutable
class WorkflowStepView {
  const WorkflowStepView({
    required this.capability,
    required this.label,
    required this.reviewKind,
    this.dependsOn,
    this.warning,
  });

  factory WorkflowStepView.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return WorkflowStepView(
      capability: assistantJsonString(map['capability']),
      label: assistantJsonString(map['label']),
      dependsOn: assistantJsonOptionalInt(map['dependsOn']),
      reviewKind: assistantJsonString(map['reviewKind'], fallback: 'ordinary'),
      warning: assistantJsonOptionalString(map['warning']),
    );
  }

  final String capability;
  final String label;
  final int? dependsOn;
  final String reviewKind;
  final String? warning;
}

@immutable
class WorkflowRuntimeInput {
  const WorkflowRuntimeInput({
    required this.key,
    required this.label,
    required this.required,
    required this.hint,
  });

  factory WorkflowRuntimeInput.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return WorkflowRuntimeInput(
      key: assistantJsonString(map['key']),
      label: assistantJsonString(map['label']),
      required: assistantJsonBool(map['required']),
      hint: assistantJsonString(map['hint']),
    );
  }

  final String key;
  final String label;
  final bool required;
  final String hint;
}

@immutable
class WorkflowView {
  const WorkflowView({
    required this.workflowRef,
    required this.version,
    required this.name,
    required this.description,
    required this.archived,
    required this.updatedAt,
    required this.parameters,
    required this.steps,
    required this.requires,
    required this.runtimeInputs,
    this.needsAttention,
  });

  factory WorkflowView.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return WorkflowView(
      workflowRef: assistantJsonString(map['workflowRef']),
      version: assistantJsonInt(map['version']),
      name: assistantJsonString(map['name']),
      description: assistantJsonString(map['description']),
      archived: assistantJsonBool(map['archived']),
      updatedAt: assistantJsonInt(map['updatedAt']),
      parameters: <WorkflowParameterDefinition>[
        for (final Object? item in assistantJsonList(map['parameters']))
          WorkflowParameterDefinition.fromJson(item),
      ],
      steps: <WorkflowStepView>[
        for (final Object? item in assistantJsonList(map['steps']))
          WorkflowStepView.fromJson(item),
      ],
      requires: <String>[
        for (final Object? item in assistantJsonList(map['requires']))
          if (item != null) item.toString(),
      ],
      runtimeInputs: <WorkflowRuntimeInput>[
        for (final Object? item in assistantJsonList(map['runtimeInputs']))
          WorkflowRuntimeInput.fromJson(item),
      ],
      needsAttention: assistantJsonOptionalString(map['needsAttention']),
    );
  }

  final String workflowRef;
  final int version;
  final String name;
  final String description;
  final bool archived;
  final int updatedAt;
  final List<WorkflowParameterDefinition> parameters;
  final List<WorkflowStepView> steps;

  /// Chinese capability names requested by this workflow, in order.
  final List<String> requires;
  final List<WorkflowRuntimeInput> runtimeInputs;
  final String? needsAttention;
}

@immutable
class WorkflowStepInput {
  const WorkflowStepInput({required this.capability, this.dependsOn});

  factory WorkflowStepInput.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return WorkflowStepInput(
      capability: assistantJsonString(map['capability']),
      dependsOn: assistantJsonOptionalInt(map['dependsOn']),
    );
  }

  final String capability;
  final int? dependsOn;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'capability': capability,
      if (dependsOn != null) 'dependsOn': dependsOn,
    };
  }
}

@immutable
class WorkflowParameterInput {
  const WorkflowParameterInput({
    required this.key,
    required this.required,
    required this.description,
  });

  factory WorkflowParameterInput.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return WorkflowParameterInput(
      key: assistantJsonString(map['key']),
      required: assistantJsonBool(map['required']),
      description: assistantJsonString(map['description']),
    );
  }

  final String key;
  final bool required;
  final String description;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'key': key,
      'required': required,
      'description': description,
    };
  }
}

/// Editable draft payload. [toJson] deliberately emits only the four keys the
/// Rust `deny_unknown_fields` struct allows.
@immutable
class WorkflowDraftInput {
  const WorkflowDraftInput({
    required this.name,
    required this.description,
    required this.steps,
    required this.parameters,
  });

  factory WorkflowDraftInput.fromView(WorkflowView view) {
    return WorkflowDraftInput(
      name: view.name,
      description: view.description,
      steps: <WorkflowStepInput>[
        for (final WorkflowStepView step in view.steps)
          WorkflowStepInput(
            capability: step.capability,
            dependsOn: step.dependsOn,
          ),
      ],
      parameters: <WorkflowParameterInput>[
        for (final WorkflowParameterDefinition parameter in view.parameters)
          WorkflowParameterInput(
            key: parameter.key,
            required: parameter.required,
            description: parameter.description,
          ),
      ],
    );
  }

  final String name;
  final String description;
  final List<WorkflowStepInput> steps;
  final List<WorkflowParameterInput> parameters;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'name': name,
      'description': description,
      'steps': <Map<String, Object?>>[
        for (final WorkflowStepInput step in steps) step.toJson(),
      ],
      'parameters': <Map<String, Object?>>[
        for (final WorkflowParameterInput parameter in parameters)
          parameter.toJson(),
      ],
    };
  }

  WorkflowDraftInput copyWith({
    String? name,
    String? description,
    List<WorkflowStepInput>? steps,
    List<WorkflowParameterInput>? parameters,
  }) {
    return WorkflowDraftInput(
      name: name ?? this.name,
      description: description ?? this.description,
      steps: steps ?? this.steps,
      parameters: parameters ?? this.parameters,
    );
  }
}

@immutable
class WorkflowExcludedStep {
  const WorkflowExcludedStep({required this.capability, required this.reason});

  factory WorkflowExcludedStep.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return WorkflowExcludedStep(
      capability: assistantJsonString(map['capability']),
      reason: assistantJsonString(map['reason']),
    );
  }

  final String capability;
  final String reason;
}

@immutable
class WorkflowDraft {
  const WorkflowDraft({
    required this.name,
    required this.description,
    required this.steps,
    required this.parameters,
    required this.requires,
    required this.runtimeInputs,
    required this.notes,
    required this.excluded,
    this.sourceOperationRef,
  });

  factory WorkflowDraft.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return WorkflowDraft(
      sourceOperationRef: assistantJsonOptionalString(
        map['sourceOperationRef'],
      ),
      name: assistantJsonString(map['name']),
      description: assistantJsonString(map['description']),
      steps: <WorkflowStepInput>[
        for (final Object? item in assistantJsonList(map['steps']))
          WorkflowStepInput.fromJson(item),
      ],
      parameters: <WorkflowParameterDefinition>[
        for (final Object? item in assistantJsonList(map['parameters']))
          WorkflowParameterDefinition.fromJson(item),
      ],
      requires: <String>[
        for (final Object? item in assistantJsonList(map['requires']))
          if (item != null) item.toString(),
      ],
      runtimeInputs: <WorkflowRuntimeInput>[
        for (final Object? item in assistantJsonList(map['runtimeInputs']))
          WorkflowRuntimeInput.fromJson(item),
      ],
      notes: <String>[
        for (final Object? item in assistantJsonList(map['notes']))
          if (item != null) item.toString(),
      ],
      excluded: <WorkflowExcludedStep>[
        for (final Object? item in assistantJsonList(map['excluded']))
          WorkflowExcludedStep.fromJson(item),
      ],
    );
  }

  final String? sourceOperationRef;
  final String name;
  final String description;
  final List<WorkflowStepInput> steps;
  final List<WorkflowParameterDefinition> parameters;
  final List<String> requires;
  final List<WorkflowRuntimeInput> runtimeInputs;
  final List<String> notes;
  final List<WorkflowExcludedStep> excluded;

  WorkflowDraftInput toInput() {
    return WorkflowDraftInput(
      name: name,
      description: description,
      steps: steps,
      parameters: <WorkflowParameterInput>[
        for (final WorkflowParameterDefinition parameter in parameters)
          WorkflowParameterInput(
            key: parameter.key,
            required: parameter.required,
            description: parameter.description,
          ),
      ],
    );
  }
}

@immutable
class WorkflowInstantiation {
  const WorkflowInstantiation({
    required this.workflowRef,
    required this.version,
    required this.name,
  });

  factory WorkflowInstantiation.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return WorkflowInstantiation(
      workflowRef: assistantJsonString(map['workflowRef']),
      version: assistantJsonInt(map['version']),
      name: assistantJsonString(map['name']),
    );
  }

  final String workflowRef;
  final int version;
  final String name;
}

/// Runtime inputs collected by the instantiation dialog for one plan. Only
/// non-null keys are sent: the Rust snapshot struct is `deny_unknown_fields`.
@immutable
class WorkflowInstanceInputs {
  const WorkflowInstanceInputs({
    this.sourceRef,
    this.selectionRef,
    this.collectionRef,
    this.destinationRef,
    this.serviceRef,
    this.taggingInstructions,
    this.renamePattern,
  });

  final String? sourceRef;
  final String? selectionRef;
  final String? collectionRef;
  final String? destinationRef;
  final String? serviceRef;
  final String? taggingInstructions;
  final String? renamePattern;

  Map<String, Object?> toJson() {
    return <String, Object?>{
      if (sourceRef != null) 'sourceRef': sourceRef,
      if (selectionRef != null) 'selectionRef': selectionRef,
      if (collectionRef != null) 'collectionRef': collectionRef,
      if (destinationRef != null) 'destinationRef': destinationRef,
      if (serviceRef != null) 'serviceRef': serviceRef,
      if (taggingInstructions != null)
        'taggingInstructions': taggingInstructions,
      if (renamePattern != null) 'renamePattern': renamePattern,
    };
  }
}

@immutable
class WorkflowInstanceStepPreview {
  const WorkflowInstanceStepPreview({
    required this.ordinal,
    required this.capability,
    required this.label,
    required this.requiresSeparateAction,
    required this.itemCount,
    this.dependsOn,
    this.note,
  });

  factory WorkflowInstanceStepPreview.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return WorkflowInstanceStepPreview(
      ordinal: assistantJsonInt(map['ordinal']),
      capability: assistantJsonString(map['capability']),
      label: assistantJsonString(map['label']),
      requiresSeparateAction: assistantJsonBool(map['requiresSeparateAction']),
      dependsOn: assistantJsonOptionalInt(map['dependsOn']),
      itemCount: assistantJsonInt(map['itemCount']),
      note: assistantJsonOptionalString(map['note']),
    );
  }

  final int ordinal;
  final String capability;
  final String label;
  final bool requiresSeparateAction;
  final int? dependsOn;
  final int itemCount;
  final String? note;
}

@immutable
class WorkflowInstancePreviewView {
  const WorkflowInstancePreviewView({
    required this.planId,
    required this.reviewRef,
    required this.workflowRef,
    required this.version,
    required this.workflowName,
    required this.summary,
    required this.expiresAtUnixSeconds,
    required this.steps,
    required this.warnings,
  });

  factory WorkflowInstancePreviewView.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return WorkflowInstancePreviewView(
      planId: assistantJsonString(map['planId']),
      reviewRef: assistantJsonString(map['reviewRef']),
      workflowRef: assistantJsonString(map['workflowRef']),
      version: assistantJsonInt(map['version']),
      workflowName: assistantJsonString(map['workflowName']),
      summary: assistantJsonString(map['summary']),
      expiresAtUnixSeconds: assistantJsonInt(map['expiresAtUnixSeconds']),
      steps: <WorkflowInstanceStepPreview>[
        for (final Object? item in assistantJsonList(map['steps']))
          WorkflowInstanceStepPreview.fromJson(item),
      ],
      warnings: <String>[
        for (final Object? item in assistantJsonList(map['warnings']))
          if (item != null) item.toString(),
      ],
    );
  }

  final String planId;
  final String reviewRef;
  final String workflowRef;
  final int version;
  final String workflowName;
  final String summary;
  final int expiresAtUnixSeconds;
  final List<WorkflowInstanceStepPreview> steps;
  final List<String> warnings;
}

@immutable
class WorkflowRunStart {
  const WorkflowRunStart({
    required this.planId,
    required this.operationId,
    required this.operationState,
    required this.replayed,
    required this.canCancel,
  });

  factory WorkflowRunStart.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return WorkflowRunStart(
      planId: assistantJsonString(map['planId']),
      operationId: assistantJsonString(map['operationId']),
      operationState: assistantJsonString(
        map['operationState'],
        fallback: 'queued',
      ),
      replayed: assistantJsonBool(map['replayed']),
      canCancel: assistantJsonBool(map['canCancel']),
    );
  }

  final String planId;
  final String operationId;
  final String operationState;
  final bool replayed;
  final bool canCancel;
}

@immutable
class WorkflowRunStepResult {
  const WorkflowRunStepResult({
    required this.ordinal,
    required this.capability,
    required this.label,
    required this.state,
    required this.done,
    required this.failed,
    required this.total,
    this.message,
  });

  factory WorkflowRunStepResult.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return WorkflowRunStepResult(
      ordinal: assistantJsonInt(map['ordinal']),
      capability: assistantJsonString(map['capability']),
      label: assistantJsonString(map['label']),
      state: assistantJsonString(map['state']),
      message: assistantJsonOptionalString(map['message']),
      done: assistantJsonInt(map['done']),
      failed: assistantJsonInt(map['failed']),
      total: assistantJsonInt(map['total']),
    );
  }

  final int ordinal;
  final String capability;
  final String label;
  final String state;
  final String? message;
  final int done;
  final int failed;
  final int total;
}

@immutable
class WorkflowRunReport {
  const WorkflowRunReport({
    required this.planId,
    required this.operationId,
    required this.operationState,
    required this.steps,
    required this.summary,
  });

  factory WorkflowRunReport.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return WorkflowRunReport(
      planId: assistantJsonString(map['planId']),
      operationId: assistantJsonString(map['operationId']),
      operationState: assistantJsonString(
        map['operationState'],
        fallback: 'queued',
      ),
      steps: <WorkflowRunStepResult>[
        for (final Object? item in assistantJsonList(map['steps']))
          WorkflowRunStepResult.fromJson(item),
      ],
      summary: assistantJsonString(map['summary']),
    );
  }

  final String planId;
  final String operationId;
  final String operationState;
  final List<WorkflowRunStepResult> steps;
  final String summary;

  bool get isFinished => workflowRunIsFinished(operationState);
  bool get isRunning => !isFinished;
}

/// Thrown by the panel-level prompt injector when the prompt could not be put
/// back into the assistant composer (for example, no active conversation).
class WorkflowPromptInjectionException implements Exception {
  const WorkflowPromptInjectionException(this.message);

  final String message;

  @override
  String toString() => message;
}

// ---------------------------------------------------------------------------
// Display / prompt helpers
// ---------------------------------------------------------------------------

/// QA I-19: saving/tagging steps must warn that formal tags still go through
/// the trusted review UI one by one.
const String workflowTaggingReviewWarning =
    '正式标签仍然要经可信审核界面逐条确认';

String workflowVersionLabel(WorkflowView view) => '第 ${view.version} 版';

String workflowVersionLabelOf(int version) => '第 $version 版';

String workflowSummaryLine(WorkflowView view) {
  final String steps = view.requires.isNotEmpty
      ? view.requires.join(' → ')
      : '没有步骤';
  final int inputs = view.runtimeInputs
      .where((WorkflowRuntimeInput input) => input.required)
      .length;
  return inputs > 0
      ? '$steps · 复用时还要选 $inputs 项输入'
      : '$steps · 复用时无需再选输入';
}

String? excludedNotice(WorkflowDraft draft) {
  if (draft.excluded.isEmpty) return null;
  final String names = draft.excluded
      .map((WorkflowExcludedStep entry) => entry.capability)
      .join('、');
  return '以下步骤无法保存为常用流程：$names。${draft.excluded.first.reason}';
}

bool workflowCapabilitiesNeedTaggingWarning(Iterable<String> capabilities) {
  return capabilities.any((String capability) => capability == 'tagging.submit');
}

String? workflowTaggingWarningForCapabilities(Iterable<String> capabilities) {
  return workflowCapabilitiesNeedTaggingWarning(capabilities)
      ? workflowTaggingReviewWarning
      : null;
}

/// Prompt pushed back to the assistant composer when the user clicks
/// "再次使用". It only describes what to prepare; it never carries old assets,
/// directory grants, approvals or a request to execute immediately (QA I-21).
String workflowReusePrompt(WorkflowView view) {
  final String steps = view.requires.isNotEmpty
      ? view.requires.join(' → ')
      : '（没有步骤）';
  final String inputs = view.runtimeInputs.isNotEmpty
      ? view.runtimeInputs
            .map(
              (WorkflowRuntimeInput input) =>
                  '- ${input.label}${input.required ? '（必填）' : ''}：${input.hint}',
            )
            .join('\n')
      : '- 无额外输入';
  return <String>[
    '请按常用流程「${view.name}」（${workflowVersionLabel(view)}）准备一次新的计划。',
    '步骤：$steps',
    '这次还要我提供的输入：',
    inputs,
    '请只准备计划给我确认，不要直接执行；素材、目录和授权都要按本次重新选择。',
  ].join('\n');
}

/// Place where a step whose approval stays in the user's own UI is confirmed.
const Map<String, String> _separateActionPlaces = <String, String>{
  'imports.submit': '入库页',
  'tagging.submit': '打标界面',
  'exports.submit': '导出界面',
  'assets.move.submit': '移动界面',
  'assets.trash.submit': '回收站界面',
  'assets.restore.submit': '回收站界面',
  'trash.empty.submit': '回收站界面',
};

String workflowSeparateActionPlace(String capability) {
  return _separateActionPlaces[capability] ?? '对应界面';
}

const Map<String, String> _runStepStateLabels = <String, String>{
  'succeeded': '已成功',
  'failed': '未成功',
  'skipped': '已跳过',
  'cancelled': '已取消',
  'outcome_unknown': '结果未知',
};

/// Chinese state label; unknown wire values are echoed verbatim so the UI
/// never pretends a step succeeded.
String workflowStepStateLabel(String state) {
  return _runStepStateLabels[state] ?? state;
}

String workflowRunPhaseLabel(String state) {
  if (state == 'queued') return '已受理，正在排队等待执行';
  if (state == 'running') return '正在执行，请稍候';
  if (state == 'cancelling') return '正在取消，请稍候';
  return '已受理';
}

bool workflowRunIsFinished(String state) {
  return state == 'succeeded' ||
      state == 'partially_succeeded' ||
      state == 'failed' ||
      state == 'cancelled' ||
      state == 'outcome_unknown';
}

String workflowRunOperationLabel(String state) {
  switch (state) {
    case 'queued':
      return '排队中';
    case 'running':
      return '正在运行';
    case 'cancelling':
      return '正在取消';
    case 'succeeded':
      return '已完成';
    case 'partially_succeeded':
      return '部分完成';
    case 'failed':
      return '失败';
    case 'cancelled':
      return '已取消';
    case 'interrupted':
      return '已中断';
    case 'outcome_unknown':
      return '结果未知';
    default:
      return state;
  }
}

int _stepNumber(int ordinal, int index) {
  return ordinal > 0 ? ordinal : index + 1;
}

/// Step result line: `第 N 步「label」：状态：message`.
String workflowRunStepLine(WorkflowRunStepResult step, int index) {
  final int n = _stepNumber(step.ordinal, index);
  final String head = '第 $n 步「${step.label}」：${workflowStepStateLabel(step.state)}';
  final String? message = workflowRunStepMessage(step);
  return message == null || message.isEmpty ? head : '$head：$message';
}

/// For the permanent-trash step the result must always say it was skipped and
/// that it requires a separate confirmation in the recycle-bin UI (QA I-23).
String? workflowRunStepMessage(WorkflowRunStepResult step) {
  final String? raw = step.message?.trim();
  if (step.capability == 'trash.empty.submit') {
    if (raw == null || raw.isEmpty) {
      return '需要您在回收站界面单独确认，本流程不会执行这一步。';
    }
    if (!raw.contains('回收站界面')) {
      return '$raw（需要您在回收站界面单独确认）';
    }
  }
  return raw;
}

/// Preview warning that names which step and which UI keeps the separate
/// confirmation, instead of claiming the whole workflow is approved at once.
String? workflowRequiresSeparateNotice(WorkflowInstancePreviewView view) {
  final List<String> sentences = <String>[];
  for (int index = 0; index < view.steps.length; index++) {
    final WorkflowInstanceStepPreview step = view.steps[index];
    if (!step.requiresSeparateAction) continue;
    final int n = _stepNumber(step.ordinal, index);
    final String place = workflowSeparateActionPlace(step.capability);
    if (step.capability == 'trash.empty.submit') {
      sentences.add(
        '第 $n 步「${step.label}」需要您在$place单独确认，流程不会执行这一步。',
      );
    } else {
      sentences.add(
        '第 $n 步「${step.label}」需要您在$place单独确认，流程不会替您批准。',
      );
    }
  }
  return sentences.isEmpty ? null : sentences.join(' ');
}

/// Editable parameter rows derived from the catalog's closed step set.
List<WorkflowParameterDefinition> parametersForSteps(
  List<WorkflowStepCatalogEntry> catalog,
  Iterable<String> capabilities,
) {
  final Map<String, WorkflowParameterDefinition> seen =
      <String, WorkflowParameterDefinition>{};
  for (final String capability in capabilities) {
    WorkflowStepCatalogEntry? entry;
    for (final WorkflowStepCatalogEntry item in catalog) {
      if (item.capability == capability) {
        entry = item;
        break;
      }
    }
    if (entry == null) continue;
    for (final WorkflowParameterDefinition parameter in entry.parameters) {
      final WorkflowParameterDefinition? existing = seen[parameter.key];
      seen[parameter.key] = WorkflowParameterDefinition(
        key: parameter.key,
        label: existing?.label.isNotEmpty == true
            ? existing!.label
            : parameter.label,
        required: (existing?.required ?? false) || parameter.required,
        description: existing?.description.isNotEmpty == true
            ? existing!.description
            : parameter.description,
      );
    }
  }
  return seen.values.toList(growable: false);
}
