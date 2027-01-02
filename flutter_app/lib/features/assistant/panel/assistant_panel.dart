import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart'
    show AgentAnomaly, ApprovalResult, OperationSnapshot;
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_providers.dart';
import 'package:teacell_ai_media_manager/features/plans/plans.dart';
import 'package:teacell_ai_media_manager/features/workflows/workflows.dart';

import 'assistant_workbench_tab.dart';
import 'pending_plans_controller.dart';
import 'workflow_prompt_injection.dart';

enum AssistantPanelTab { plans, tasks, selections, workflows, workbench, anomalies }

/// W3-A slot builder entry point. W3-B2 wires this into `AssistantPage` via
/// `rightPanelBuilder`.
Widget buildAssistantRightPanel(
  BuildContext context,
  AssistantRightPanelSlotContext slot, {
  Future<void> Function(String selectionRef)? onOpenSelectionResult,
}) {
  return AssistantPanel(
    slot: slot,
    onOpenSelectionResult: onOpenSelectionResult,
  );
}

/// Right-side assistant workbench: 待审 / 任务 / 选择 / 流程 / 工作台 / 异常.
///
/// All domain state comes from W3-A's slot + shared W2-C/W3-C providers; this
/// panel only owns transient UI (active tab, read-back/hydrate indicator, draft
/// request hand-off) and never duplicates plan/task/tagging/import state.
class AssistantPanel extends ConsumerStatefulWidget {
  const AssistantPanel({
    super.key,
    required this.slot,
    this.onOpenSelectionResult,
  });

  final AssistantRightPanelSlotContext slot;

  /// Delegate from the shell for "查看本次结果"; when null the selection card
  /// only shows its read-only note (no local navigation).
  final Future<void> Function(String selectionRef)? onOpenSelectionResult;

  @override
  ConsumerState<AssistantPanel> createState() => _AssistantPanelState();
}

class _AssistantPanelState extends ConsumerState<AssistantPanel> {
  int _tabIndex = 0;
  bool _hydrating = false;
  String? _taskError;

  AssistantPanelTab get _tab => AssistantPanelTab.values[_tabIndex];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(panelPendingPlansProvider.notifier).refresh());
    });
  }

  @override
  void didUpdateWidget(covariant AssistantPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slot.conversationRef != widget.slot.conversationRef) {
      // Conversation-scoped transient UI is reset; the keyed subtree below
      // also resets card/workflow/form state for the new conversation.
      _hydrating = false;
      _taskError = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(ref.read(panelPendingPlansProvider.notifier).refresh());
      });
    }
  }

  Future<ApprovalResult> _approvePlan(String planId, String reviewRef) async {
    try {
      return await widget.slot.contract.approvePlanCard(planId, reviewRef);
    } finally {
      if (mounted) {
        unawaited(ref.read(panelPendingPlansProvider.notifier).refresh());
      }
    }
  }

  Future<ApprovalResult> _rejectPlan(String planId, String reviewRef) async {
    try {
      return await widget.slot.contract.rejectPlanCard(planId, reviewRef);
    } finally {
      if (mounted) {
        unawaited(ref.read(panelPendingPlansProvider.notifier).refresh());
      }
    }
  }

  Future<void> _hydrate() async {
    final String? conversationRef = widget.slot.conversationRef;
    if (conversationRef == null || _hydrating) return;
    setState(() {
      _hydrating = true;
      _taskError = null;
    });
    try {
      await widget.slot.contract.hydrate(conversationRef);
    } catch (error) {
      if (!mounted || widget.slot.conversationRef != conversationRef) return;
      setState(() {
        _taskError = planActionErrorText(error);
      });
    } finally {
      if (mounted && widget.slot.conversationRef == conversationRef) {
        setState(() {
          _hydrating = false;
        });
      }
    }
  }

  Future<void> _saveAsWorkflow(String operationId) async {
    final WorkflowPanelController workflowController = ref.read(
      workflowPanelControllerProvider.notifier,
    );
    try {
      final WorkflowDraft draft = await ref
          .read(workflowGatewayProvider)
          .draftWorkflowFromOperation(operationId);
      workflowController.showDraft(draft);
    } catch (error) {
      workflowController.showError(
        '生成草稿失败：${planActionErrorText(error)}',
      );
    }
    if (mounted) {
      setState(() {
        _tabIndex = AssistantPanelTab.workflows.index;
      });
    }
  }

  Future<void> _reusePrompt(String prompt) {
    return ref.read(workflowPromptInjectionProvider).inject(prompt);
  }

  void _onPlanPrepared() {
    if (!mounted) return;
    unawaited(ref.read(panelPendingPlansProvider.notifier).refresh());
  }

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final AssistantRightPanelSlotContext slot = widget.slot;
    final PanelPendingPlansState pendingState = ref.watch(
      panelPendingPlansProvider,
    );
    final List<PanelPendingPlanEntry> pendingEntries = mergePanelPendingPlans(
      slot: slot,
      globalPending: pendingState.plans,
    );
    final int operationCount = slot.linkedOperations.length;
    final int anomalyCount = slot.anomalies.length;

    final List<TeaTabItem> tabs = <TeaTabItem>[
      TeaTabItem(
        key: const Key('panel-tab-plans'),
        label: '待审',
        badge: pendingEntries.isEmpty ? null : '${pendingEntries.length}',
        semanticLabel: pendingEntries.isEmpty
            ? '待审计划'
            : '待审计划 ${pendingEntries.length} 项',
      ),
      TeaTabItem(
        key: const Key('panel-tab-tasks'),
        label: '任务',
        badge: operationCount == 0 ? null : '$operationCount',
        semanticLabel: operationCount == 0 ? '任务' : '任务 $operationCount 项',
      ),
      const TeaTabItem(
        key: Key('panel-tab-selections'),
        label: '选择',
      ),
      const TeaTabItem(
        key: Key('panel-tab-workflows'),
        label: '流程',
      ),
      const TeaTabItem(
        key: Key('panel-tab-workbench'),
        label: '工作台',
      ),
      TeaTabItem(
        key: const Key('panel-tab-anomalies'),
        label: '异常',
        badge: anomalyCount == 0 ? null : '$anomalyCount',
        semanticLabel: anomalyCount == 0 ? '异常' : '异常 $anomalyCount 项',
      ),
    ];
    return Column(
      key: const Key('assistant-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          key: const Key('assistant-panel-header'),
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: tea.surface,
            border: Border(bottom: BorderSide(color: tea.border)),
          ),
          alignment: Alignment.centerLeft,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: TeaTabs(
              tabs: tabs,
              selectedIndex: _tabIndex,
              onChanged: (int index) {
                setState(() {
                  _tabIndex = index;
                });
              },
            ),
          ),
        ),
        Expanded(
          child: KeyedSubtree(
            key: ValueKey<String>(
              'panel-conversation-${slot.conversationRef ?? 'none'}',
            ),
            child: KeyedSubtree(
              key: ValueKey<String>('panel-tab-${_tab.name}'),
              child: Container(
                key: Key('panel-tab-content-${_tab.name}'),
                child: _buildTabContent(
                  context,
                  pendingState,
                  pendingEntries,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTabContent(
    BuildContext context,
    PanelPendingPlansState pendingState,
    List<PanelPendingPlanEntry> pendingEntries,
  ) {
    switch (_tab) {
      case AssistantPanelTab.plans:
        return _buildPlansTab(context, pendingState, pendingEntries);
      case AssistantPanelTab.tasks:
        return _buildTasksTab(context);
      case AssistantPanelTab.selections:
        return _buildSelectionsTab(context);
      case AssistantPanelTab.workflows:
        return WorkflowPanel(
          onReusePrompt: _reusePrompt,
          onPlanPrepared: _onPlanPrepared,
        );
      case AssistantPanelTab.workbench:
        return AssistantWorkbenchTab(
          conversationRef: widget.slot.conversationRef,
        );
      case AssistantPanelTab.anomalies:
        return _buildAnomaliesTab(context);
    }
  }

  Widget _buildPlansTab(
    BuildContext context,
    PanelPendingPlansState pendingState,
    List<PanelPendingPlanEntry> entries,
  ) {
    final tea = context.tea;
    final TextStyle headingStyle = teaTextStyle(
      context,
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: tea.text,
      height: 1.35,
    );
    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '待审计划 · ${entries.length}',
                key: const Key('panel-pending-heading'),
                style: headingStyle,
              ),
            ),
            TeaButton(
              key: const Key('panel-pending-refresh'),
              label: pendingState.loading ? '刷新中…' : '刷新待审',
              variant: TeaButtonVariant.secondary,
              size: TeaButtonSize.small,
              onPressed: pendingState.loading
                  ? null
                  : () => unawaited(
                      ref.read(panelPendingPlansProvider.notifier).refresh(),
                    ),
            ),
          ],
        ),
        if (pendingState.error != null)
          Container(
            key: const Key('panel-pending-error'),
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: tea.surface,
              borderRadius: BorderRadius.circular(tea.radiusControl),
              border: Border.all(color: tea.danger),
            ),
            child: Semantics(
              liveRegion: true,
              child: Text(
                '读取待审失败：${pendingState.error}',
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.danger,
                  height: 1.4,
                ),
              ),
            ),
          ),
        if (pendingState.loading && entries.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              '正在读取待审计划…',
              key: const Key('panel-pending-loading'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.4,
              ),
            ),
          ),
        if (entries.isEmpty &&
            !pendingState.loading &&
            pendingState.error == null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              '没有待审计划。',
              key: const Key('panel-pending-empty'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.4,
              ),
            ),
          ),
        for (final PanelPendingPlanEntry entry in entries)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: PlanCard(
              plan: entry.plan,
              ownershipLabel: entry.ownershipLabel,
              onApprove: _approvePlan,
              onReject: _rejectPlan,
            ),
          ),
      ],
    );
  }

  Widget _buildTasksTab(BuildContext context) {
    final tea = context.tea;
    final AssistantRightPanelSlotContext slot = widget.slot;
    final List<OperationSnapshot> operations = slot.linkedOperations;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '本对话任务 · ${operations.length}',
                key: const Key('panel-tasks-heading'),
                style: teaTextStyle(
                  context,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: tea.text,
                  height: 1.35,
                ),
              ),
            ),
            TeaButton(
              key: const Key('panel-tasks-hydrate'),
              label: _hydrating ? '正在回读…' : '回读该对话任务',
              variant: TeaButtonVariant.secondary,
              size: TeaButtonSize.small,
              onPressed: !_hydrating && slot.hasConversation ? _hydrate : null,
            ),
          ],
        ),
        if (_taskError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                '回读任务失败：$_taskError',
                key: const Key('panel-tasks-error'),
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.danger,
                  height: 1.4,
                ),
              ),
            ),
          ),
        if (operations.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              '这个对话还没有任务记录。',
              key: const Key('panel-tasks-empty'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.4,
              ),
            ),
          ),
        for (final OperationSnapshot operation in operations)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OperationCard(
              operation: operation,
              ownershipLabel: '本对话',
              onStart: (String operationRef) =>
                  widget.slot.contract.startOperationCard(operationRef),
              onCancel: (String operationRef) =>
                  widget.slot.contract.cancelOperationCard(operationRef),
              onResume: (String operationRef) =>
                  widget.slot.contract.resumeOperationCard(operationRef),
              onSaveAsWorkflow: _saveAsWorkflow,
            ),
          ),
      ],
    );
  }

  Widget _buildSelectionsTab(BuildContext context) {
    final tea = context.tea;
    final List<String> selectionRefs = widget.slot.linkedSelectionRefs;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        Text(
          '本对话交接的选择 · ${selectionRefs.length}',
          key: const Key('panel-selections-heading'),
          style: teaTextStyle(
            context,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: tea.text,
            height: 1.35,
          ),
        ),
        if (selectionRefs.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              '这个对话还没有交接的素材集合。',
              key: const Key('panel-selections-empty'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.4,
              ),
            ),
          ),
        for (final String selectionRef in selectionRefs)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SelectionCard(
              selectionRef: selectionRef,
              ownershipLabel: '本对话',
              onOpenResult: widget.onOpenSelectionResult,
            ),
          ),
      ],
    );
  }

  Widget _buildAnomaliesTab(BuildContext context) {
    final tea = context.tea;
    final List<AgentAnomaly> anomalies = widget.slot.anomalies;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: <Widget>[
        Text(
          '异常 · ${anomalies.length}',
          key: const Key('panel-anomalies-heading'),
          style: teaTextStyle(
            context,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: tea.text,
            height: 1.35,
          ),
        ),
        if (anomalies.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              '没有需要处理的异常。',
              key: const Key('panel-anomalies-empty'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.4,
              ),
            ),
          ),
        for (final AgentAnomaly anomaly in anomalies)
          Container(
            key: Key('panel-anomaly-${anomaly.id}'),
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: tea.surfaceRaised,
              borderRadius: BorderRadius.circular(tea.radiusControl),
              border: Border.all(color: tea.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  anomaly.message,
                  key: Key('panel-anomaly-message-${anomaly.id}'),
                  style: teaTextStyle(
                    context,
                    fontSize: 12,
                    color: tea.text,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '代码：${anomaly.code}',
                  style: teaTextStyle(
                    context,
                    fontSize: 10.5,
                    color: tea.textTertiary,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: TeaButton(
                    key: Key('panel-anomaly-dismiss-${anomaly.id}'),
                    label: '知道了',
                    variant: TeaButtonVariant.secondary,
                    size: TeaButtonSize.small,
                    onPressed: () =>
                        widget.slot.contract.dismissAnomaly(anomaly.id),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
