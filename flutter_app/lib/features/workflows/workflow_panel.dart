import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import '../plans/plan_card.dart' show planActionErrorText;
import 'workflow_draft_form.dart';
import 'workflow_gateway.dart';
import 'workflow_models.dart';
import 'workflow_panel_controller.dart';
import 'workflow_run_controller.dart';
import 'workflow_run_dialog.dart';

/// Embedded workflow management panel: list/search, read-only detail with
/// version history, create/edit (closed catalog only), rename, archive/restore,
/// "再次使用" prompt hand-back and instance start through [WorkflowRunDialog].
///
/// Nothing here executes or approves a plan: starting an instance always goes
/// through the run dialog which only prepares a new pending plan.
class WorkflowPanel extends ConsumerStatefulWidget {
  const WorkflowPanel({
    super.key,
    this.onReusePrompt,
    this.onPlanPrepared,
  });

  /// Injects the "这次还要填什么" checklist back into the assistant composer.
  /// Provided by the assistant panel layer; errors surface in the panel.
  final Future<void> Function(String prompt)? onReusePrompt;
  final VoidCallback? onPlanPrepared;

  @override
  ConsumerState<WorkflowPanel> createState() => _WorkflowPanelState();
}

class _WorkflowPanelState extends ConsumerState<WorkflowPanel> {
  List<WorkflowView>? _views;
  List<WorkflowStepCatalogEntry> _catalog = <WorkflowStepCatalogEntry>[];
  final TextEditingController _queryController = TextEditingController();
  final TextEditingController _renameController = TextEditingController();
  bool _includeArchived = false;
  WorkflowView? _selected;
  String _mode = 'browse'; // browse | create | edit
  WorkflowDraftInput? _formInitial;
  WorkflowDraft? _draftMeta;
  bool _busy = false;
  String? _error;
  String? _notice;
  bool _renaming = false;
  int? _historicalVersion;
  WorkflowView? _historicalView;
  bool _loadingHistorical = false;
  int _appliedToken = 0;
  int _formGeneration = 0;
  // Set when a generated-draft failure is being shown; the initial list load
  // must not wipe that request error when it completes afterwards.
  bool _requestErrorPending = false;
  ProviderSubscription<WorkflowPanelRequestState>? _requestSub;

  @override
  void initState() {
    super.initState();
    _requestSub = ref.listenManual<WorkflowPanelRequestState>(
      workflowPanelControllerProvider,
      (WorkflowPanelRequestState? previous, WorkflowPanelRequestState next) {
        _applyRequest(next);
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_loadInitial());
      _applyRequest(ref.read(workflowPanelControllerProvider));
    });
  }

  @override
  void dispose() {
    _requestSub?.close();
    _queryController.dispose();
    _renameController.dispose();
    super.dispose();
  }

  void _applyRequest(WorkflowPanelRequestState request) {
    if (!request.hasPending || request.token <= _appliedToken) return;
    _appliedToken = request.token;
    if (!mounted) return;
    if (request.error != null) {
      final String message = request.error!;
      setState(() {
        _mode = 'browse';
        _error = message;
        _requestErrorPending = true;
        _notice = null;
      });
      ref.read(workflowPanelControllerProvider.notifier).markApplied(
        request.token,
      );
      return;
    }
    final WorkflowDraft draft = request.draft!;
    setState(() {
      _mode = 'create';
      _selected = null;
      _draftMeta = draft;
      _formInitial = draft.toInput();
      _formGeneration += 1;
      _error = null;
      _requestErrorPending = false;
      _notice = '已根据这次任务的业务步骤生成草稿，确认后再保存。';
      _historicalView = null;
      _historicalVersion = null;
      _renaming = false;
    });
    ref.read(workflowPanelControllerProvider.notifier).markApplied(
      request.token,
    );
  }

  Future<void> _loadInitial() async {
    final WorkflowGateway gateway = ref.read(workflowGatewayProvider);
    try {
      final List<Object?> results = await Future.wait(<Future<Object?>>[
        gateway.listWorkflows(),
        gateway.stepCatalog(),
      ]);
      if (!mounted) return;
    setState(() {
      _views = results[0]! as List<WorkflowView>;
      _catalog = results[1]! as List<WorkflowStepCatalogEntry>;
      if (!_requestErrorPending) {
        _error = null;
      }
    });
  } catch (error) {
    if (!mounted) return;
    setState(() {
      _views = const <WorkflowView>[];
      if (!_requestErrorPending) {
        _error = '读取常用流程失败：${planActionErrorText(error)}';
      }
    });
  }
}

  WorkflowView? _findByRef(List<WorkflowView> views, String? workflowRef) {
    if (workflowRef == null) return null;
    for (final WorkflowView view in views) {
      if (view.workflowRef == workflowRef) return view;
    }
    return null;
  }

  Future<void> _refreshList() async {
    final String trimmed = _queryController.text.trim();
    try {
      final List<WorkflowView> list = await ref
          .read(workflowGatewayProvider)
          .listWorkflows(
            includeArchived: _includeArchived,
            nameQuery: trimmed.isEmpty ? null : trimmed,
          );
      if (!mounted) return;
      setState(() {
        _views = list;
        final WorkflowView? nextSelected = _findByRef(
          list,
          _selected?.workflowRef,
        );
        if (nextSelected == null) {
          _selected = null;
          _mode = 'browse';
          _historicalView = null;
          _historicalVersion = null;
          _renaming = false;
        } else if (_selected != null &&
            nextSelected.version != _selected!.version) {
          _selected = nextSelected;
          _historicalView = null;
          _historicalVersion = null;
        } else {
          _selected = nextSelected;
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '刷新列表失败：${planActionErrorText(error)}';
        _notice = null;
      });
    }
  }

  void _select(WorkflowView view) {
    setState(() {
      _selected = view;
      _mode = 'browse';
      _formInitial = null;
      _draftMeta = null;
      _error = null;
      _notice = null;
      _renaming = false;
      _historicalView = null;
      _historicalVersion = null;
    });
  }

  void _startCreate() {
    setState(() {
      _mode = 'create';
      _selected = null;
      _formInitial = const WorkflowDraftInput(
        name: '',
        description: '',
        steps: <WorkflowStepInput>[],
        parameters: <WorkflowParameterInput>[],
      );
      _draftMeta = null;
      _formGeneration += 1;
      _error = null;
      _notice =
          '常用流程只保存「允许的步骤 + 参数定义」，不保存这次的素材、目录授权或密钥。';
      _renaming = false;
      _historicalView = null;
      _historicalVersion = null;
    });
  }

  void _startEdit() {
    final WorkflowView? selected = _selected;
    if (selected == null || selected.archived) return;
    setState(() {
      _mode = 'edit';
      _formInitial = WorkflowDraftInput.fromView(selected);
      _formGeneration += 1;
      _draftMeta = null;
      _error = null;
      _notice = null;
      _renaming = false;
      _historicalView = null;
      _historicalVersion = null;
    });
  }

  void _cancelForm() {
    setState(() {
      _mode = 'browse';
      _formInitial = null;
      _draftMeta = null;
      _error = null;
      _notice = null;
    });
  }

  Future<void> _save(WorkflowDraftInput input) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final WorkflowGateway gateway = ref.read(workflowGatewayProvider);
      final bool editing = _mode == 'edit' && _selected != null;
      final WorkflowView saved = editing
          ? await gateway.updateWorkflow(
              _selected!.workflowRef,
              _selected!.version,
              input,
            )
          : await gateway.createWorkflow(input);
      if (!mounted) return;
      setState(() {
        _selected = saved;
        _mode = 'browse';
        _formInitial = null;
        _draftMeta = null;
        _historicalView = null;
        _historicalVersion = null;
        _notice = editing
            ? '已保存为${workflowVersionLabel(saved)}；旧版本快照与其在途任务不受影响，历史版本仍可查看。'
            : '已保存「${saved.name}」（${workflowVersionLabel(saved)}）。';
      });
      await _refreshList();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '保存失败：${planActionErrorText(error)}';
      });
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  void _beginRename() {
    final WorkflowView? selected = _selected;
    if (selected == null) return;
    setState(() {
      _renaming = true;
      _renameController.text = selected.name;
      _error = null;
      _notice = null;
    });
  }

  Future<void> _saveRename() async {
    final WorkflowView? selected = _selected;
    if (selected == null || _busy) return;
    final String name = _renameController.text.trim();
    if (name.isEmpty) {
      setState(() {
        _error = '改名失败：名称不能为空。';
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final WorkflowView updated = await ref
          .read(workflowGatewayProvider)
          .renameWorkflow(selected.workflowRef, name);
      if (!mounted) return;
      setState(() {
        _selected = updated;
        _renaming = false;
        _notice = '已改名。改名只调整列表显示，不会产生新版本，也不改动在途任务用的快照。';
      });
      await _refreshList();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '改名失败：${planActionErrorText(error)}';
      });
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _confirmArchive(WorkflowView view) async {
    final bool? confirmed = await showTeaDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => TeaDialog(
        title: '停用常用流程',
        maxWidth: 420,
        description: '停用后不能再保存新版本或发起新实例；历史版本仍可查看，已在途的任务仍按原版本号运行。',
        actions: <Widget>[
          TeaButton(
            key: const Key('workflow-archive-cancel'),
            label: '取消',
            variant: TeaButtonVariant.secondary,
            size: TeaButtonSize.small,
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          TeaButton(
            key: const Key('workflow-archive-confirm'),
            label: '停用',
            variant: TeaButtonVariant.danger,
            size: TeaButtonSize.small,
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      unawaited(_setArchived(view, true));
    }
  }

  Future<void> _setArchived(WorkflowView view, bool archived) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      final WorkflowView updated = await ref
          .read(workflowGatewayProvider)
          .setWorkflowArchived(view.workflowRef, archived);
      if (!mounted) return;
      setState(() {
        _selected = updated;
        _historicalView = null;
        _historicalVersion = null;
        _renaming = false;
        _notice = archived
            ? '已停用：不能再保存新版本或发起新实例；历史版本仍可查看，已在途任务仍按原版本号运行。'
            : '已恢复可用。';
      });
      await _refreshList();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = archived
            ? '停用失败：${planActionErrorText(error)}'
            : '恢复失败：${planActionErrorText(error)}';
      });
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _reuse(WorkflowView view) async {
    final String prompt = workflowReusePrompt(view);
    final Future<void> Function(String prompt)? callback = widget.onReusePrompt;
    if (callback == null) {
      setState(() {
        _error = '先在左侧选择一个对话，再把这个流程的输入清单放回输入框。';
        _notice = null;
      });
      return;
    }
    setState(() {
      _error = null;
      _notice = null;
    });
    try {
      await callback(prompt);
      if (!mounted) return;
      setState(() {
        _notice = '已把「这次还要填什么」放回输入框；执行前仍会重新准备计划并经你确认。';
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      final String message = error is WorkflowPromptInjectionException
          ? error.message
          : planActionErrorText(error);
      setState(() {
        _error = message;
        _notice = null;
      });
    }
  }

  Future<void> _openRunDialog(WorkflowView view, {String? resumePlanId}) async {
    if (view.archived && resumePlanId == null) return;
    await showTeaDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (BuildContext dialogContext) {
        return WorkflowRunDialog(
          view: view,
          resumePlanId: resumePlanId,
          onPlanPrepared: widget.onPlanPrepared,
          onClose: () => Navigator.of(dialogContext).pop(),
        );
      },
    );
  }

  Future<void> _loadHistorical(WorkflowView view, int version) async {
    if (_loadingHistorical) return;
    if (version == view.version) {
      setState(() {
        _historicalView = null;
        _historicalVersion = null;
      });
      return;
    }
    setState(() {
      _loadingHistorical = true;
      _error = null;
    });
    try {
      final WorkflowView loaded = await ref
          .read(workflowGatewayProvider)
          .getWorkflow(view.workflowRef, version);
      if (!mounted) return;
      setState(() {
        _historicalView = loaded;
        _historicalVersion = version;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '读取历史版本失败：${planActionErrorText(error)}';
      });
    } finally {
      if (mounted) {
        setState(() {
          _loadingHistorical = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final WorkflowRunState runState = ref.watch(workflowRunControllerProvider);
    return SingleChildScrollView(
      key: const Key('workflow-panel'),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  key: const Key('workflow-panel-error'),
                  style: teaTextStyle(
                    context,
                    fontSize: 12,
                    color: tea.danger,
                    height: 1.4,
                  ),
                ),
              ),
            ),
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _notice!,
                key: const Key('workflow-panel-notice'),
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.textSecondary,
                  height: 1.4,
                ),
              ),
            ),
          if (_mode == 'browse') ...<Widget>[
            _buildBrowseHeader(context),
            const SizedBox(height: 8),
            if (_views == null)
              Text(
                '正在读取常用流程…',
                key: const Key('workflow-loading'),
                style: teaTextStyle(
                  context,
                  fontSize: 12,
                  color: tea.textSecondary,
                  height: 1.4,
                ),
              )
            else if (_views!.isEmpty)
              Text(
                '还没有常用流程；可以用「新建」从受控目录定义，或在任务卡里把已完成的任务保存为常用流程。',
                key: const Key('workflow-empty'),
                style: teaTextStyle(
                  context,
                  fontSize: 12,
                  color: tea.textSecondary,
                  height: 1.45,
                ),
              )
            else
              for (final WorkflowView view in _views!) ...<Widget>[
                const SizedBox(height: 6),
                _buildListItem(context, view),
              ],
            if (_selected != null) ...<Widget>[
              const SizedBox(height: 10),
              _buildDetail(context, _selected!, runState),
            ],
          ] else
            _buildForm(context),
        ],
      ),
    );
  }

  Widget _buildBrowseHeader(BuildContext context) {
    final tea = context.tea;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: TeaInput(
                key: const Key('workflow-search'),
                controller: _queryController,
                label: '查找流程',
                onSubmitted: (_) => unawaited(_refreshList()),
              ),
            ),
            const SizedBox(width: 6),
            TeaButton(
              key: const Key('workflow-search-submit'),
              label: '查找',
              variant: TeaButtonVariant.secondary,
              size: TeaButtonSize.small,
              onPressed: _busy ? null : () => unawaited(_refreshList()),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: <Widget>[
            Expanded(
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    '包含已停用的流程',
                    style: teaTextStyle(
                      context,
                      fontSize: 11,
                      color: tea.textSecondary,
                      height: 1.35,
                    ),
                  ),
                  TeaSwitch(
                    key: const Key('workflow-include-archived'),
                    value: _includeArchived,
                    semanticLabel: '包含已停用的流程',
                    onChanged: (bool value) {
                      setState(() {
                        _includeArchived = value;
                      });
                      unawaited(_refreshList());
                    },
                  ),
                ],
              ),
            ),
            TeaButton(
              key: const Key('workflow-new'),
              label: '新建',
              variant: TeaButtonVariant.primary,
              size: TeaButtonSize.small,
              onPressed: _busy ? null : _startCreate,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildListItem(BuildContext context, WorkflowView view) {
    final tea = context.tea;
    final bool selected = _selected?.workflowRef == view.workflowRef;
    final String? lastPlan = ref.read(workflowRunControllerProvider).lastPlanOf(
      view.workflowRef,
    );
    return TeaCard(
      key: Key('workflow-item-${view.workflowRef}'),
      selected: selected,
      onTap: () => _select(view),
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  view.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: teaTextStyle(
                    context,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tea.text,
                    height: 1.35,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                workflowVersionLabel(view),
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.textTertiary,
                  height: 1.35,
                ),
              ),
              if (view.archived) ...<Widget>[
                const SizedBox(width: 6),
                Text(
                  '已停用',
                  key: Key('workflow-archived-badge-${view.workflowRef}'),
                  style: teaTextStyle(
                    context,
                    fontSize: 11,
                    color: tea.status,
                    height: 1.35,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 2),
          Text(
            workflowSummaryLine(view),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: teaTextStyle(
              context,
              fontSize: 11,
              color: tea.textSecondary,
              height: 1.4,
            ),
          ),
          if (view.needsAttention != null &&
              view.needsAttention!.isNotEmpty) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              view.needsAttention!,
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.status,
                height: 1.4,
              ),
            ),
          ],
          if (lastPlan != null) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              '上次运行：$lastPlan',
              style: teaTextStyle(
                context,
                fontSize: 10.5,
                color: tea.textTertiary,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDetail(
    BuildContext context,
    WorkflowView view,
    WorkflowRunState runState,
  ) {
    final tea = context.tea;
    final String? lastPlan = runState.lastPlanOf(view.workflowRef);
    final WorkflowView? historical = _historicalView;
    final String? taggingWarning = workflowTaggingWarningForCapabilities(
      view.steps.map((WorkflowStepView step) => step.capability),
    );
    return Container(
      key: Key('workflow-detail-${view.workflowRef}'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: tea.surfaceRaised,
        borderRadius: BorderRadius.circular(tea.radiusCard),
        border: Border.all(color: tea.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '${view.name} · ${workflowVersionLabel(view)}',
            key: const Key('workflow-detail-title'),
            style: teaTextStyle(
              context,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: tea.text,
              height: 1.35,
            ),
          ),
          if (view.archived) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              '已停用：不能产生新计划，也不能再保存新版本；历史版本仍可查看，已在途的任务仍按原版本号运行。',
              key: const Key('workflow-archived-note'),
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.status,
                height: 1.4,
              ),
            ),
          ],
          if (view.description.isNotEmpty) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              view.description,
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.textSecondary,
                height: 1.45,
              ),
            ),
          ],
          if (view.needsAttention != null &&
              view.needsAttention!.isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              view.needsAttention!,
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.status,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            '步骤',
            style: teaTextStyle(
              context,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: tea.textSecondary,
              height: 1.35,
            ),
          ),
          for (int i = 0; i < view.steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                _stepLine(view.steps[i], i),
                key: Key('workflow-detail-step-${i + 1}'),
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.textSecondary,
                  height: 1.4,
                ),
              ),
            ),
          const SizedBox(height: 4),
          Text(
            '复用顺序：${view.requires.isEmpty ? '（没有步骤）' : view.requires.join(' → ')}',
            style: teaTextStyle(
              context,
              fontSize: 11,
              color: tea.textTertiary,
              height: 1.4,
            ),
          ),
          if (taggingWarning != null) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              taggingWarning,
              key: const Key('workflow-detail-tagging-warning'),
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.status,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            '本次还要填什么',
            style: teaTextStyle(
              context,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: tea.textSecondary,
              height: 1.35,
            ),
          ),
          if (view.runtimeInputs.isEmpty)
            Text(
              '没有额外输入；素材范围与目录仍会按每次重新解析。',
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.textTertiary,
                height: 1.4,
              ),
            )
          else
            for (final WorkflowRuntimeInput input in view.runtimeInputs)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '- ${input.label}${input.required ? '（必填）' : '（可选）'}：${input.hint}',
                  style: teaTextStyle(
                    context,
                    fontSize: 11,
                    color: tea.textSecondary,
                    height: 1.4,
                  ),
                ),
              ),
          const SizedBox(height: 6),
          Text(
            '参数定义',
            style: teaTextStyle(
              context,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: tea.textSecondary,
              height: 1.35,
            ),
          ),
          if (view.parameters.isEmpty)
            Text(
              '没有参数定义。',
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.textTertiary,
                height: 1.4,
              ),
            )
          else
            for (final WorkflowParameterDefinition parameter
                in view.parameters)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '- ${parameter.label}（${parameter.required ? '必填' : '可选'}）：${parameter.description}',
                  key: Key('workflow-detail-param-${parameter.key}'),
                  style: teaTextStyle(
                    context,
                    fontSize: 11,
                    color: tea.textSecondary,
                    height: 1.4,
                  ),
                ),
              ),
          const SizedBox(height: 6),
          Text(
            '历史版本',
            style: teaTextStyle(
              context,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: tea.textSecondary,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 3),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: <Widget>[
              for (int version = 1; version <= view.version; version++)
                TeaButton(
                  key: Key('workflow-version-$version'),
                  label: version == view.version
                      ? '第 $version 版（当前）'
                      : '第 $version 版',
                  variant:
                      (_historicalVersion ?? view.version) == version
                      ? TeaButtonVariant.primary
                      : TeaButtonVariant.ghost,
                  size: TeaButtonSize.small,
                  onPressed: _loadingHistorical
                      ? null
                      : () => _loadHistorical(view, version),
                ),
            ],
          ),
          if (_loadingHistorical)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '正在读取历史版本…',
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.textTertiary,
                  height: 1.4,
                ),
              ),
            ),
          if (historical != null && _historicalVersion != null) ...<Widget>[
            const SizedBox(height: 6),
            Container(
              key: const Key('workflow-history-view'),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: tea.surface,
                borderRadius: BorderRadius.circular(tea.radiusControl),
                border: Border.all(color: tea.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    '正在查看第 $_historicalVersion 版（历史版本，只读）；当前第 ${view.version} 版。历史版本仍可查看，旧版本快照不受后续修改影响。',
                    key: const Key('workflow-history-notice'),
                    style: teaTextStyle(
                      context,
                      fontSize: 11,
                      color: tea.textSecondary,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${historical.name} · ${workflowVersionLabel(historical)}',
                    key: const Key('workflow-history-title'),
                    style: teaTextStyle(
                      context,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: tea.text,
                      height: 1.35,
                    ),
                  ),
                  if (historical.description.isNotEmpty)
                    Text(
                      historical.description,
                      style: teaTextStyle(
                        context,
                        fontSize: 11,
                        color: tea.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  for (int i = 0; i < historical.steps.length; i++)
                    Text(
                      _stepLine(historical.steps[i], i),
                      key: Key('workflow-history-step-${i + 1}'),
                      style: teaTextStyle(
                        context,
                        fontSize: 11,
                        color: tea.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TeaButton(
                      key: const Key('workflow-history-back'),
                      label: '返回当前版本',
                      variant: TeaButtonVariant.ghost,
                      size: TeaButtonSize.small,
                      onPressed: () {
                        setState(() {
                          _historicalView = null;
                          _historicalVersion = null;
                        });
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          if (_renaming) ...<Widget>[
            TeaInput(
              key: const Key('workflow-rename-input'),
              controller: _renameController,
              label: '新名称',
              enabled: !_busy,
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: <Widget>[
                TeaButton(
                  key: const Key('workflow-rename-save'),
                  label: _busy ? '正在保存…' : '保存名称',
                  variant: TeaButtonVariant.primary,
                  size: TeaButtonSize.small,
                  onPressed: _busy ? null : _saveRename,
                ),
                TeaButton(
                  key: const Key('workflow-rename-cancel'),
                  label: '取消',
                  variant: TeaButtonVariant.secondary,
                  size: TeaButtonSize.small,
                  onPressed: _busy
                      ? null
                      : () {
                          setState(() {
                            _renaming = false;
                          });
                        },
                ),
              ],
            ),
            const SizedBox(height: 6),
          ],
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              TeaButton(
                key: const Key('workflow-action-reuse'),
                label: '再次使用',
                variant: TeaButtonVariant.secondary,
                size: TeaButtonSize.small,
                onPressed: _busy || view.archived || historical != null
                    ? null
                    : () => _reuse(view),
              ),
              TeaButton(
                key: const Key('workflow-action-run'),
                label: '用本次输入开始',
                variant: TeaButtonVariant.primary,
                size: TeaButtonSize.small,
                onPressed: _busy || view.archived || historical != null
                    ? null
                    : () => _openRunDialog(view),
              ),
              TeaButton(
                key: const Key('workflow-action-edit'),
                label: '编辑',
                variant: TeaButtonVariant.secondary,
                size: TeaButtonSize.small,
                onPressed: _busy || view.archived || historical != null
                    ? null
                    : _startEdit,
              ),
              TeaButton(
                key: const Key('workflow-action-rename'),
                label: '改名',
                variant: TeaButtonVariant.ghost,
                size: TeaButtonSize.small,
                onPressed: _busy || historical != null ? null : _beginRename,
              ),
              if (lastPlan != null)
                TeaButton(
                  key: const Key('workflow-last-run'),
                  label: '查看上次运行',
                  variant: TeaButtonVariant.ghost,
                  size: TeaButtonSize.small,
                  onPressed: _busy || historical != null
                      ? null
                      : () => _openRunDialog(view, resumePlanId: lastPlan),
                ),
              TeaButton(
                key: const Key('workflow-action-archive'),
                label: view.archived ? '恢复可用' : '停用',
                variant: TeaButtonVariant.ghost,
                size: TeaButtonSize.small,
                onPressed: _busy
                    ? null
                    : () => view.archived
                    ? _setArchived(view, false)
                    : _confirmArchive(view),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _stepLine(WorkflowStepView step, int index) {
    final String dependency = step.dependsOn == null
        ? ''
        : '（依赖第 ${step.dependsOn! + 1} 步）';
    final String review = step.reviewKind == 'permanent_trash'
        ? '（永久删除，需逐条审核）'
        : step.reviewKind == 'ordinary'
        ? '（需确认）'
        : '';
    final String warning =
        step.warning != null && step.warning!.isNotEmpty
        ? '：${step.warning}'
        : '';
    return '第 ${index + 1} 步「${step.label}」$dependency$review$warning';
  }

  Widget _buildForm(BuildContext context) {
    final tea = context.tea;
    final WorkflowDraftInput initial =
        _formInitial ??
        const WorkflowDraftInput(
          name: '',
          description: '',
          steps: <WorkflowStepInput>[],
          parameters: <WorkflowParameterInput>[],
        );
    final WorkflowDraft? meta = _draftMeta;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                _mode == 'edit' ? '编辑常用流程' : '新建常用流程',
                key: const Key('workflow-form-title'),
                style: teaTextStyle(
                  context,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: tea.text,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        WorkflowDraftForm(
          key: ValueKey<String>('form-$_mode-$_formGeneration'),
          catalog: _catalog,
          initial: initial,
          submitLabel: _mode == 'edit' ? '保存修改' : '保存常用流程',
          busy: _busy,
          excluded: meta?.excluded ?? const <WorkflowExcludedStep>[],
          notes: meta?.notes ?? const <String>[],
          onSubmit: _save,
          onCancel: _cancelForm,
        ),
      ],
    );
  }
}
