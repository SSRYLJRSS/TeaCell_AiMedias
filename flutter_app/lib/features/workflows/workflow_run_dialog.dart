import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart'
    show SelectionSnapshot;
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_controller.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_selection.dart';

import '../plans/operation_card.dart' show operationReplayNotice;
import '../plans/plan_card.dart' show workflowActionErrorText;
import 'workflow_gateway.dart';
import 'workflow_models.dart';
import 'workflow_run_controller.dart';

/// Controlled runtime input keys (mirrors Rust `WorkflowParameterKey`).
const Set<String> workflowInputKeys = <String>{
  'sourceRef',
  'selectionRef',
  'collectionRef',
  'destinationRef',
  'serviceRef',
  'taggingInstructions',
  'renamePattern',
};

bool workflowIsInputKey(String key) => workflowInputKeys.contains(key);

/// "当时条件下的选择" wording shared with the handoff dialog.
String workflowDescribeQuery(String search) {
  final String trimmed = search.trim();
  return trimmed.isNotEmpty ? '搜索「$trimmed」的结果' : '素材库中的选择';
}

/// Collects only the keys this run actually asked for and filled with a
/// non-empty value; empty strings are treated as "not filled" (QA I-22/I-24).
WorkflowInstanceInputs workflowBuildInputs(
  WorkflowView view,
  Map<String, String> values,
  String? selectionRef,
) {
  String? sourceRef;
  String? collectionRef;
  String? destinationRef;
  String? serviceRef;
  String? taggingInstructions;
  String? renamePattern;
  for (final WorkflowRuntimeInput input in view.runtimeInputs) {
    if (!workflowIsInputKey(input.key)) continue;
    if (input.key == 'selectionRef') continue;
    final String raw = (values[input.key] ?? '').trim();
    if (raw.isEmpty) continue;
    switch (input.key) {
      case 'sourceRef':
        sourceRef = raw;
      case 'collectionRef':
        collectionRef = raw;
      case 'destinationRef':
        destinationRef = raw;
      case 'serviceRef':
        serviceRef = raw;
      case 'taggingInstructions':
        taggingInstructions = raw;
      case 'renamePattern':
        renamePattern = raw;
    }
  }
  final bool needsSelection = view.runtimeInputs.any(
    (WorkflowRuntimeInput input) => input.key == 'selectionRef',
  );
  return WorkflowInstanceInputs(
    sourceRef: sourceRef,
    selectionRef: needsSelection && selectionRef != null && selectionRef.isNotEmpty
        ? selectionRef
        : null,
    collectionRef: collectionRef,
    destinationRef: destinationRef,
    serviceRef: serviceRef,
    taggingInstructions: taggingInstructions,
    renamePattern: renamePattern,
  );
}

/// Front-end pre-check mirroring Rust's validation so the user gets an
/// actionable reason instead of waiting for a backend error.
String? workflowConfirmBlockedReason({
  required WorkflowView view,
  required Map<String, String> values,
  required int selectionCount,
}) {
  final Set<String> keys = <String>{
    for (final WorkflowRuntimeInput input in view.runtimeInputs) input.key,
  };
  if (keys.contains('sourceRef')) return '请先在入库页选择来源目录';
  if (keys.contains('selectionRef') && selectionCount == 0) {
    return '先去素材库选择素材';
  }
  final bool needsTagging = view.steps.any(
    (WorkflowStepView step) => step.capability == 'tagging.submit',
  );
  final String serviceRef = (values['serviceRef'] ?? '').trim();
  if (needsTagging && serviceRef.isEmpty) {
    return '需要先在设置里配置 AI 服务';
  }
  for (final WorkflowRuntimeInput input in view.runtimeInputs) {
    if (!input.required) continue;
    if (input.key == 'sourceRef' || input.key == 'selectionRef') continue;
    if (!workflowIsInputKey(input.key)) continue;
    final String value = (values[input.key] ?? '').trim();
    if (value.isEmpty) return '请先填写「${input.label}」';
  }
  return null;
}

String workflowStepPreviewLine(WorkflowInstanceStepPreview step) {
  final String counts = step.itemCount > 0 ? '（${step.itemCount} 项）' : '';
  return '第 ${step.ordinal} 步「${step.label}」$counts';
}

/// Instantiation dialog: each open starts blank, input edits discard the old
/// preview, preparation only makes a new pending plan and never approves or
/// executes, and closing never cancels an already-started run.
class WorkflowRunDialog extends ConsumerStatefulWidget {
  const WorkflowRunDialog({
    super.key,
    required this.view,
    required this.onClose,
    this.resumePlanId,
    this.onPlanPrepared,
  });

  final WorkflowView view;
  final VoidCallback onClose;

  /// Reopen an already-started plan (close run view / reconnect path). When
  /// set, inputs are not shown and the stored run session is read back.
  final String? resumePlanId;
  final VoidCallback? onPlanPrepared;

  @override
  ConsumerState<WorkflowRunDialog> createState() => _WorkflowRunDialogState();
}

class _WorkflowRunDialogState extends ConsumerState<WorkflowRunDialog> {
  final Map<String, String> _values = <String, String>{};
  WorkflowDirectoryGrant? _grant;
  List<WorkflowMoveTarget> _targets = <WorkflowMoveTarget>[];
  List<WorkflowAiService> _connections = <WorkflowAiService>[];
  bool _loadingLists = false;
  WorkflowInstancePreviewView? _preview;
  String? _error;
  bool _preparing = false;
  bool _starting = false;
  String? _sessionPlanId;

  bool get _resumed => widget.resumePlanId != null;

  Set<String> get _keys => <String>{
    for (final WorkflowRuntimeInput input in widget.view.runtimeInputs)
      input.key,
  };

  bool get _needsSelection => _keys.contains('selectionRef');

  bool get _needsSource => _keys.contains('sourceRef');

  bool get _needsCollection => _keys.contains('collectionRef');

  bool get _needsService => _keys.contains('serviceRef');

  @override
  void initState() {
    super.initState();
    _sessionPlanId = widget.resumePlanId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_resumed) {
        unawaited(
          ref
              .read(workflowRunControllerProvider.notifier)
              .ensureRun(
                widget.resumePlanId!,
                workflowRef: widget.view.workflowRef,
                version: widget.view.version,
                workflowName: widget.view.name,
              ),
        );
      } else {
        unawaited(_loadLists());
      }
    });
  }

  Future<void> _loadLists() async {
    if (!mounted) return;
    // Only load dropdown options the workflow actually consumes.
    if (!_needsCollection && !_needsService) return;
    setState(() {
      _loadingLists = true;
    });
    final WorkflowGateway gateway = ref.read(workflowGatewayProvider);
    final List<Future<void>> jobs = <Future<void>>[];
    if (_needsCollection) {
      jobs.add(() async {
        try {
          final List<WorkflowMoveTarget> list = await gateway.listMoveTargets();
          if (!mounted) return;
          setState(() {
            _targets = list;
            final root = _findRootTarget(list);
            if (root != null && (_values['collectionRef'] ?? '').isEmpty) {
              _values['collectionRef'] = root.collectionRef;
            }
          });
        } catch (error) {
          if (!mounted) return;
          setState(() {
            _targets = <WorkflowMoveTarget>[];
            _error = '读取分库失败：${workflowActionErrorText(error)}';
          });
        }
      }());
    }
    if (_needsService) {
      jobs.add(() async {
        try {
          final List<WorkflowAiService> list = await gateway.listAiConnections();
          if (!mounted) return;
          setState(() {
            _connections = list;
          });
        } catch (error) {
          if (!mounted) return;
          setState(() {
            _connections = <WorkflowAiService>[];
            _error = '读取 AI 服务失败：${workflowActionErrorText(error)}';
          });
        }
      }());
    }
    await Future.wait(jobs);
    if (mounted) {
      setState(() {
        _loadingLists = false;
      });
    }
  }

  WorkflowMoveTarget? _findRootTarget(List<WorkflowMoveTarget> list) {
    for (final WorkflowMoveTarget target in list) {
      if (target.relativePath.isEmpty) return target;
    }
    return null;
  }

  void _setValue(String key, String value) {
    if (_sessionPlanId != null) return;
    setState(() {
      _values[key] = value;
      // Any input edit invalidates the old preview so the user cannot confirm
      // a plan prepared with stale inputs.
      _preview = null;
      _error = null;
    });
  }

  Future<void> _chooseDestination() async {
    setState(() {
      _error = null;
    });
    try {
      final WorkflowDirectoryGrant? picked = await ref
          .read(workflowGatewayProvider)
          .pickDirectoryGrant(purpose: 'export_destination', remembered: false);
      if (!mounted || picked == null) return;
      final String refValue = (picked.directoryRef?.isNotEmpty ?? false)
          ? picked.directoryRef!
          : picked.grantRef;
      setState(() {
        _grant = picked;
        _values['destinationRef'] = refValue;
        _preview = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '选择导出目标失败：${workflowActionErrorText(error)}';
      });
    }
  }

  Future<void> _prepare() async {
    if (_preparing || _starting) return;
    final int effectiveCount = _effectiveSelectionCount(
      ref.read(librarySelectionProvider),
    );
    setState(() {
      _preparing = true;
      _error = null;
      _preview = null;
    });
    try {
      String? selectionRef;
      if (_needsSelection) {
        // Snapshot the current selection at prepare time only; later grid
        // changes never rewrite this plan.
        final selection = ref.read(librarySelectionProvider);
        final String search = ref
            .read(libraryControllerProvider)
            .filter
            .search;
        selectionRef = await ref
            .read(workflowGatewayProvider)
            .snapshotSelection(
              query: workflowDescribeQuery(search),
              assetIds: selection.selected.toList(growable: false),
              total: effectiveCount,
            );
      }
      final WorkflowInstancePreviewView prepared = await ref
          .read(workflowGatewayProvider)
          .prepareWorkflowInstance(
            workflowRef: widget.view.workflowRef,
            version: widget.view.version,
            inputs: workflowBuildInputs(widget.view, _values, selectionRef),
          );
      if (!mounted) return;
      setState(() {
        _preview = prepared;
      });
      widget.onPlanPrepared?.call();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '准备计划失败：${workflowActionErrorText(error)}';
      });
    } finally {
      if (mounted) {
        setState(() {
          _preparing = false;
        });
      }
    }
  }

  int _effectiveSelectionCount(SelectionSnapshot selection) {
    return selection.truncated
        ? selection.selectionTotal
        : selection.selected.length;
  }

  Future<void> _startPlan({
    required String planId,
    String? workflowRef,
    int? version,
    String? workflowName,
  }) async {
    if (_starting || _preparing) return;
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      await ref
          .read(workflowRunControllerProvider.notifier)
          .startRun(
            planId: planId,
            workflowRef: workflowRef,
            version: version,
            workflowName: workflowName,
          );
      if (!mounted) return;
      setState(() {
        _sessionPlanId = planId;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '执行失败：${workflowActionErrorText(error)}';
      });
    } finally {
      if (mounted) {
        setState(() {
          _starting = false;
        });
      }
    }
  }

  Future<void> _cancelRun(String planId) async {
    await ref.read(workflowRunControllerProvider.notifier).cancelRun(planId);
  }

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final selection = ref.watch(librarySelectionProvider);
    final int chosenCount = selection.selected.length;
    final bool truncated = selection.truncated;
    final int effectiveCount = truncated
        ? selection.selectionTotal
        : chosenCount;
    final WorkflowRunState runState = ref.watch(workflowRunControllerProvider);
    final WorkflowRunSession? session = _sessionPlanId == null
        ? null
        : runState.sessionOf(_sessionPlanId!);

    final String? blockedReason = widget.view.archived
        ? '这个常用流程已停用，不能产生新计划；历史版本仍可查看。'
        : workflowConfirmBlockedReason(
            view: widget.view,
            values: _values,
            selectionCount: effectiveCount,
          );
    final String destinationLabel = _grant == null
        ? ''
        : (_grant!.displayPath.isNotEmpty
              ? _grant!.displayPath
              : _grant!.label);
    final bool busy = _preparing || _starting;

    final String title;
    final String description;
    if (_resumed) {
      final String name = session?.workflowName ?? widget.view.name;
      final int version = session?.version ?? widget.view.version;
      title = '运行记录 · $name（${workflowVersionLabelOf(version)}）';
      description =
          '关闭窗口不会取消任务；这次是重新查看同一份计划，没有新建任务。';
    } else {
      title =
          '用本次输入开始 · ${widget.view.name}（${workflowVersionLabel(widget.view)}）';
      description =
          '这些输入只属于这一次：每次准备都会生成新的待审计划，不复用上一次的批准；常用流程只保存步骤与参数定义。';
    }

    final List<Widget> body = <Widget>[];
    if (session != null) {
      body.add(_buildRunSection(context, session));
    } else if (_resumed) {
      body.add(
        Text(
          '正在读取运行记录…',
          key: const Key('workflow-run-reading'),
          style: teaTextStyle(
            context,
            fontSize: 12,
            color: tea.textSecondary,
            height: 1.45,
          ),
        ),
      );
    } else {
      if (widget.view.archived) {
        body.add(
          Container(
            key: const Key('workflow-run-archived'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: tea.statusSoft,
              borderRadius: BorderRadius.circular(tea.radiusControl),
              border: Border.all(color: tea.status),
            ),
            child: Text(
              '这个常用流程已停用：不能产生新计划，历史版本仍可查看。',
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.textSecondary,
                height: 1.4,
              ),
            ),
          ),
        );
      }
      for (final WorkflowRuntimeInput input in widget.view.runtimeInputs) {
        body.add(_buildInput(context, input, chosenCount, truncated, effectiveCount,
            destinationLabel, busy));
      }
      if (_preview != null) {
        body.add(_buildPreview(context, _preview!));
      }
      body.add(
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            TeaButton(
              key: const Key('workflow-run-prepare'),
              label: _preparing ? '正在准备计划…' : '准备计划',
              variant: TeaButtonVariant.secondary,
              size: TeaButtonSize.small,
              onPressed: busy || blockedReason != null ? null : _prepare,
            ),
            if (_preview != null)
              TeaButton(
                key: const Key('workflow-run-confirm'),
                label: _starting ? '正在确认…' : '确认并开始',
                variant: TeaButtonVariant.primary,
                size: TeaButtonSize.small,
                onPressed: busy || blockedReason != null
                    ? null
                    : () => _startPlan(
                        planId: _preview!.planId,
                        workflowRef: _preview!.workflowRef,
                        version: _preview!.version,
                        workflowName: _preview!.workflowName,
                      ),
              ),
          ],
        ),
      );
      if (blockedReason != null) {
        body.add(
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              blockedReason,
              key: const Key('workflow-run-blocked'),
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.textTertiary,
                height: 1.4,
              ),
            ),
          ),
        );
      }
      if (_needsSource) {
        body.add(
          Text(
            '来源目录不构成授权，流程也不会替您挑；请在入库页选好目录后再从那里开始。',
            style: teaTextStyle(
              context,
              fontSize: 11,
              color: tea.textTertiary,
              height: 1.4,
            ),
          ),
        );
      }
    }
    if (_error != null) {
      body.add(
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Semantics(
            liveRegion: true,
            child: Text(
              _error!,
              key: const Key('workflow-run-error'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.danger,
                height: 1.4,
              ),
            ),
          ),
        ),
      );
    }

    return TeaDialog(
      title: title,
      description: description,
      maxWidth: 560,
      actions: <Widget>[
        TeaButton(
          key: const Key('workflow-run-close'),
          label: '关闭',
          variant: TeaButtonVariant.secondary,
          size: TeaButtonSize.small,
          onPressed: widget.onClose,
        ),
      ],
      child: Column(
        key: const Key('workflow-run-dialog'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: body,
      ),
    );
  }

  Widget _buildInput(
    BuildContext context,
    WorkflowRuntimeInput input,
    int chosenCount,
    bool truncated,
    int effectiveCount,
    String destinationLabel,
    bool busy,
  ) {
    final tea = context.tea;
    final TextStyle labelStyle = teaTextStyle(
      context,
      fontSize: 12,
      color: tea.textSecondary,
      height: 1.35,
    );
    final TextStyle hintStyle = teaTextStyle(
      context,
      fontSize: 11,
      color: tea.textTertiary,
      height: 1.4,
    );
    switch (input.key) {
      case 'selectionRef':
        final String countText = chosenCount == 0
            ? '先去素材库选择素材'
            : '已在素材库选中 $chosenCount 项'
                  '${truncated ? '（当前条件共 ${effectiveCount > chosenCount ? effectiveCount : chosenCount} 项，只加载了 $chosenCount 项）' : ''}';
        return Padding(
          key: const Key('workflow-run-selection'),
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(input.label, style: labelStyle),
              const SizedBox(height: 2),
              Text(
                countText,
                key: const Key('workflow-run-selection-count'),
                style: teaTextStyle(
                  context,
                  fontSize: 13,
                  color: tea.text,
                  height: 1.4,
                ),
              ),
              Text(
                '${input.hint}·准备计划时会固定成快照，之后改选不会改写这份计划。',
                style: hintStyle,
              ),
            ],
          ),
        );
      case 'sourceRef':
        return Padding(
          key: const Key('workflow-run-source'),
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(input.label, style: labelStyle),
              const SizedBox(height: 2),
              Text(
                '请先在入库页选择来源目录',
                key: const Key('workflow-run-source-readonly'),
                style: teaTextStyle(
                  context,
                  fontSize: 13,
                  color: tea.status,
                  height: 1.4,
                ),
              ),
              Text(
                '${input.hint}·来源目录不构成授权，流程也不会替您挑；请在入库页选好目录后再从那里开始。',
                style: hintStyle,
              ),
            ],
          ),
        );
      case 'destinationRef':
        return Padding(
          key: const Key('workflow-run-destination'),
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(input.label, style: labelStyle),
              const SizedBox(height: 4),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: tea.surface,
                        borderRadius: BorderRadius.circular(tea.radiusControl),
                        border: Border.all(color: tea.border),
                      ),
                      child: Text(
                        destinationLabel.isNotEmpty
                            ? destinationLabel
                            : '还没有选择目标目录',
                        key: const Key('workflow-run-destination-label'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: teaTextStyle(
                          context,
                          fontSize: 12,
                          color: destinationLabel.isNotEmpty
                              ? tea.text
                              : tea.textTertiary,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TeaButton(
                    key: const Key('workflow-run-pick-destination'),
                    label: '选择导出目标目录',
                    variant: TeaButtonVariant.secondary,
                    size: TeaButtonSize.small,
                    onPressed: busy ? null : _chooseDestination,
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text('${input.hint}·目录授权每次单独给，模板不保存上次的目录。', style: hintStyle),
            ],
          ),
        );
      case 'collectionRef':
        return Padding(
          key: const Key('workflow-run-collection'),
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(input.label, style: labelStyle),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: tea.surface,
                  borderRadius: BorderRadius.circular(tea.radiusControl),
                  border: Border.all(color: tea.border),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    key: const Key('workflow-run-collection-dropdown'),
                    value: (_values['collectionRef'] ?? '').isNotEmpty
                        ? _values['collectionRef']
                        : null,
                    isExpanded: true,
                    dropdownColor: tea.surfaceRaised,
                    style: teaTextStyle(
                      context,
                      fontSize: 12,
                      color: tea.text,
                      height: 1.35,
                    ),
                    hint: Text(
                      _loadingLists ? '正在读取分库…' : '请选择分库…',
                      style: hintStyle,
                    ),
                    items: <DropdownMenuItem<String>>[
                      for (final WorkflowMoveTarget target in _targets)
                        DropdownMenuItem<String>(
                          value: target.collectionRef,
                          child: Text(target.label),
                        ),
                    ],
                    onChanged: busy || _loadingLists
                        ? null
                        : (String? value) {
                            if (value != null) {
                              _setValue('collectionRef', value);
                            }
                          },
                  ),
                ),
              ),
              Text(input.hint, style: hintStyle),
            ],
          ),
        );
      case 'serviceRef':
        final String hint = _loadingLists
            ? '正在读取 AI 服务…'
            : _connections.isEmpty
            ? '需要先在设置里配置 AI 服务'
            : '请选择 AI 服务…';
        return Padding(
          key: const Key('workflow-run-service'),
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(input.label, style: labelStyle),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: tea.surface,
                  borderRadius: BorderRadius.circular(tea.radiusControl),
                  border: Border.all(color: tea.border),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    key: const Key('workflow-run-service-dropdown'),
                    value: (_values['serviceRef'] ?? '').isNotEmpty
                        ? _values['serviceRef']
                        : null,
                    isExpanded: true,
                    dropdownColor: tea.surfaceRaised,
                    style: teaTextStyle(
                      context,
                      fontSize: 12,
                      color: tea.text,
                      height: 1.35,
                    ),
                    hint: Text(hint, style: hintStyle),
                    items: <DropdownMenuItem<String>>[
                      for (final WorkflowAiService connection in _connections)
                        DropdownMenuItem<String>(
                          value: connection.id,
                          child: Text(connection.label),
                        ),
                    ],
                    onChanged: busy || _loadingLists
                        ? null
                        : (String? value) {
                            if (value != null) {
                              _setValue('serviceRef', value);
                            }
                          },
                  ),
                ),
              ),
              Text(
                '${input.hint}·每次按当前绑定重新核实，缺失时先补齐再开始。',
                style: hintStyle,
              ),
            ],
          ),
        );
      case 'taggingInstructions':
        return Padding(
          key: const Key('workflow-run-tagging-instructions'),
          padding: const EdgeInsets.only(bottom: 10),
          child: TeaInput(
            label: input.label,
            hintText: input.hint,
            helperText: input.hint,
            maxLines: 3,
            enabled: !busy,
            onChanged: (String value) => _setValue('taggingInstructions', value),
          ),
        );
      case 'renamePattern':
        return Padding(
          key: const Key('workflow-run-rename-pattern'),
          padding: const EdgeInsets.only(bottom: 10),
          child: TeaInput(
            label: input.label,
            hintText: input.hint,
            helperText: input.hint,
            enabled: !busy,
            onChanged: (String value) => _setValue('renamePattern', value),
          ),
        );
      default:
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            '「${input.label}」目前无法在界面上填写（${input.hint}），请联系维护者。',
            style: teaTextStyle(
              context,
              fontSize: 12,
              color: tea.status,
              height: 1.4,
            ),
          ),
        );
    }
  }

  Widget _buildPreview(
    BuildContext context,
    WorkflowInstancePreviewView preview,
  ) {
    final tea = context.tea;
    final String? separateNotice = workflowRequiresSeparateNotice(preview);
    return Container(
      key: const Key('workflow-run-preview'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: tea.surface,
        borderRadius: BorderRadius.circular(tea.radiusControl),
        border: Border.all(color: tea.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '待审计划预览 · ${preview.workflowName}（${workflowVersionLabelOf(preview.version)}）',
            style: teaTextStyle(
              context,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: tea.text,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '计划编号：${preview.planId}',
            key: const Key('workflow-run-preview-plan-id'),
            style: teaTextStyle(
              context,
              fontSize: 11,
              color: tea.textTertiary,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            preview.summary,
            key: const Key('workflow-run-preview-summary'),
            style: teaTextStyle(
              context,
              fontSize: 12,
              color: tea.textSecondary,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 6),
          for (final WorkflowInstanceStepPreview step in preview.steps)
            Padding(
              key: Key('workflow-run-preview-step-${step.ordinal}'),
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                '${workflowStepPreviewLine(step)}'
                '${step.requiresSeparateAction ? '（需单独确认）' : ''}'
                '${step.note != null && step.note!.isNotEmpty ? '：${step.note}' : ''}',
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.textSecondary,
                  height: 1.4,
                ),
              ),
            ),
          if (separateNotice != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              separateNotice,
              key: const Key('workflow-run-separate-notice'),
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.status,
                height: 1.4,
              ),
            ),
          ],
          for (final String warning in preview.warnings)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                warning,
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.status,
                  height: 1.4,
                ),
              ),
            ),
          const SizedBox(height: 4),
          Text(
            '每次点击「准备计划」都会生成一份新的待审计划，不复用上一次的批准；'
            '确认前不会写入任何文件。',
            style: teaTextStyle(
              context,
              fontSize: 11,
              color: tea.textTertiary,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRunSection(BuildContext context, WorkflowRunSession session) {
    final tea = context.tea;
    final WorkflowRunReport? report = session.report;
    final bool finishedWithReport = report != null && report.isFinished;
    final bool showReplayNotice = session.replayed || _resumed;
    // Only states whose same-plan replay is a legitimate completed view keep
    // the re-confirm action (the backend idempotently returns the same
    // operation with `replayed: true`). Terminal outcome_unknown / cancelled /
    // failed runs must not pretend a fresh start or retry is available here;
    // those are reconciled/resumed from the task card.
    final bool showReconfirm =
        report != null &&
        (report.operationState == 'succeeded' ||
            report.operationState == 'partially_succeeded');
    final List<Widget> children = <Widget>[
      Text(
        '本次计划编号：${session.planId}',
        key: const Key('workflow-run-session-plan-id'),
        style: teaTextStyle(
          context,
          fontSize: 11,
          color: tea.textTertiary,
          height: 1.35,
        ),
      ),
      if (session.operationId != null && session.operationId!.isNotEmpty)
        Text(
          '任务编号：${session.operationId}',
          key: const Key('workflow-run-operation-id'),
          style: teaTextStyle(
            context,
            fontSize: 11,
            color: tea.textTertiary,
            height: 1.35,
          ),
        ),
      if (showReplayNotice) ...<Widget>[
        const SizedBox(height: 6),
        Text(
          operationReplayNotice,
          key: const Key('workflow-run-replay-notice'),
          style: teaTextStyle(
            context,
            fontSize: 11,
            color: tea.status,
            height: 1.4,
          ),
        ),
      ],
    ];

    if (!finishedWithReport) {
      children.add(
        Container(
          key: const Key('workflow-run-progress'),
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: tea.surface,
            borderRadius: BorderRadius.circular(tea.radiusControl),
            border: Border.all(color: tea.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '${workflowRunPhaseLabel(session.effectiveState)} · '
                '${workflowRunOperationLabel(session.effectiveState)}',
                key: const Key('workflow-run-phase'),
                style: teaTextStyle(
                  context,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: tea.text,
                  height: 1.4,
                ),
              ),
              if (report != null) ...<Widget>[
                const SizedBox(height: 4),
                ..._runningProgressLines(context, report),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TeaButton(
                  key: const Key('workflow-run-cancel'),
                  // Kept clickable for the whole active phase, matching the
                  // old Tauri UI and QA I-26. The backend rejects states that
                  // are no longer cancellable with a mapped error and no side
                  // effects; the receipt's canCancel hint is not authoritative
                  // for hiding the control while the report is still running.
                  label: session.cancelRequested
                      ? '已请求取消'
                      : session.cancelling
                      ? '正在取消…'
                      : '取消任务',
                  variant: TeaButtonVariant.secondary,
                  size: TeaButtonSize.small,
                  onPressed: session.cancelRequested || session.cancelling
                      ? null
                      : () => _cancelRun(session.planId),
                ),
              ),
            ],
          ),
        ),
      );
    } else {
      children.add(
        Container(
          key: const Key('workflow-run-summary'),
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: tea.surface,
            borderRadius: BorderRadius.circular(tea.radiusControl),
            border: Border.all(color: tea.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '运行结果：${workflowRunOperationLabel(report.operationState)}',
                key: const Key('workflow-run-result-state'),
                style: teaTextStyle(
                  context,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: tea.text,
                  height: 1.4,
                ),
              ),
              if (report.summary.isNotEmpty) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  report.summary,
                  key: const Key('workflow-run-summary-text'),
                  style: teaTextStyle(
                    context,
                    fontSize: 12,
                    color: tea.textSecondary,
                    height: 1.45,
                  ),
                ),
              ],
              const SizedBox(height: 6),
              for (int index = 0; index < report.steps.length; index++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    workflowRunStepLine(report.steps[index], index),
                    key: Key(
                      'workflow-run-step-'
                      '${report.steps[index].ordinal > 0 ? report.steps[index].ordinal : index + 1}',
                    ),
                    style: teaTextStyle(
                      context,
                      fontSize: 11,
                      color: tea.textSecondary,
                      height: 1.4,
                    ),
                  ),
                ),
              if (report.operationState == 'partially_succeeded') ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  '部分步骤未完成，未完成的步骤保持原样，不会自动重试。',
                  key: const Key('workflow-run-partial-note'),
                  style: teaTextStyle(
                    context,
                    fontSize: 11,
                    color: tea.status,
                    height: 1.4,
                  ),
                ),
              ],
              if (report.operationState == 'outcome_unknown') ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  '部分步骤结果未知，请到任务记录里核对后再决定是否重试。',
                  key: const Key('workflow-run-outcome-unknown-note'),
                  style: teaTextStyle(
                    context,
                    fontSize: 11,
                    color: tea.danger,
                    height: 1.4,
                  ),
                ),
              ],
              if (report.operationState == 'cancelled') ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  '任务已取消：已完成的项保留，未开始的项不再执行。',
                  key: const Key('workflow-run-cancelled-note'),
                  style: teaTextStyle(
                    context,
                    fontSize: 11,
                    color: tea.status,
                    height: 1.4,
                  ),
                ),
              ],
              if (!widget.view.archived && showReconfirm) ...<Widget>[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TeaButton(
                    key: const Key('workflow-run-reconfirm'),
                    label: _starting ? '正在确认…' : '再次确认并开始',
                    variant: TeaButtonVariant.ghost,
                    size: TeaButtonSize.small,
                    onPressed: _starting
                        ? null
                        : () => _startPlan(
                            planId: session.planId,
                            workflowRef: session.workflowRef,
                            version: session.version,
                            workflowName: session.workflowName,
                          ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (session.liveError != null) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            '读取进度失败（仍会继续重试）：${session.liveError}',
            key: const Key('workflow-run-live-error'),
            style: teaTextStyle(
              context,
              fontSize: 11,
              color: tea.status,
              height: 1.4,
            ),
          ),
        ),
      );
    }
    if (session.cancelError != null) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            '取消失败：${session.cancelError}',
            key: const Key('workflow-run-cancel-error'),
            style: teaTextStyle(
              context,
              fontSize: 11,
              color: tea.danger,
              height: 1.4,
            ),
          ),
        ),
      );
    }
    return Padding(
      key: Key('workflow-run-session-${session.planId}'),
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  List<Widget> _runningProgressLines(
    BuildContext context,
    WorkflowRunReport report,
  ) {
    final tea = context.tea;
    int done = 0;
    int total = 0;
    for (final WorkflowRunStepResult step in report.steps) {
      done += step.done;
      total += step.total;
    }
    final List<Widget> lines = <Widget>[
      Text(
        '已完成 $done${total > 0 ? ' / $total' : ''}',
        key: const Key('workflow-run-progress-count'),
        style: teaTextStyle(
          context,
          fontSize: 12,
          color: tea.textSecondary,
          height: 1.4,
        ),
      ),
    ];
    for (int index = 0; index < report.steps.length; index++) {
      final WorkflowRunStepResult step = report.steps[index];
      final int n = step.ordinal > 0 ? step.ordinal : index + 1;
      lines.add(
        Text(
          '第 $n 步「${step.label}」：已完成 ${step.done}'
          '${step.total > 0 ? ' / ${step.total}' : ''}',
          key: Key('workflow-run-progress-step-$n'),
          style: teaTextStyle(
            context,
            fontSize: 11,
            color: tea.textTertiary,
            height: 1.4,
          ),
        ),
      );
    }
    return lines;
  }
}
