import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/contracts/ai_tagging_contract.dart';
import 'package:teacell_ai_media_manager/core/contracts/platform_capabilities.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus.dart';
import 'package:teacell_ai_media_manager/core/state/platform_capabilities_provider.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'ai_tagging_models.dart';
import 'ai_tagging_notifier.dart';

/// Standalone AI tagging page (W3-C).
///
/// Invariants enforced by this page and [AiTaggingNotifier]:
/// - preparing a plan never starts work; approval is confirmed explicitly and
///   never auto-starts tagging; starting is a separate action;
/// - first-N run progress (0/N) and cumulative batch progress are rendered as
///   two distinct indicators, and late events from other batches/runs are
///   ignored by the notifier;
/// - review actions only update local state after the backend accepts them;
///   rejecting keeps the AI payload and restoring returns to pending;
/// - prompts for missing service/facets/batches are driven by settings and
///   [PlatformCapabilities] (`managedOllama`), never by OS probes;
/// - every error banner branches on [TeaAppError.code] and offers the matching
///   recovery action.
class AiTaggingPage extends ConsumerStatefulWidget {
  const AiTaggingPage({super.key, this.onOpenSettings, this.onOpenLibrary});

  final VoidCallback? onOpenSettings;
  final VoidCallback? onOpenLibrary;

  @override
  ConsumerState<AiTaggingPage> createState() => _AiTaggingPageState();
}

class _AiTaggingPageState extends ConsumerState<AiTaggingPage> {
  int _scopeLimit = 5;
  int _filterIndex = 0;
  final Set<int> _expandedItems = <int>{};

  AiTaggingNotifier get _notifier => ref.read(aiTaggingProvider.notifier);

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() async {
      if (!mounted) return;
      await _notifier.initialize();
    });
  }

  Future<void> _prepare() async {
    await _notifier.prepare(limit: _scopeLimit, mode: AiTaggingMode.auto);
  }

  Future<void> _confirmApproval(AiTaggingPlan plan) async {
    final AiTaggingNotifier notifier = _notifier;
    final bool? confirmed = await showTeaDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => TeaDialog(
        title: '确认审批打标计划',
        description:
            '审批只代表批准这份计划，不会自动启动打标；你还需要随后单独点击「开始打标」。'
            '\n本轮范围：${plan.total > 0 ? '前 ${plan.total} 张' : '待定数量'}。'
            '${plan.summary.trim().isEmpty ? '' : '\n${plan.summary}'}',
        icon: Icons.fact_check_outlined,
        actions: <Widget>[
          TeaButton(
            key: const Key('ai-tagging-approval-cancel'),
            label: '取消',
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          TeaButton(
            key: const Key('ai-tagging-approval-confirm'),
            label: '确认审批',
            variant: TeaButtonVariant.primary,
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await notifier.approve(plan.planRef);
    }
  }

  Future<void> _openEditDialog(AiSuggestion suggestion) async {
    final AiTaggingNotifier notifier = _notifier;
    final ({String description, String tagsText})? submitted =
        await showTeaDialog<({String description, String tagsText})>(
          context: context,
          builder: (BuildContext dialogContext) =>
              _EditSuggestionDialog(suggestion: suggestion),
        );
    if (submitted != null) {
      await notifier.editAndConfirmSuggestion(
        suggestionId: suggestion.id,
        tags: aiTagsFromEditableText(submitted.tagsText),
        description: submitted.description,
      );
    }
  }

  Future<void> _start(AiTaggingPlan plan) async {
    await _notifier.start(plan.planRef);
  }

  @override
  Widget build(BuildContext context) {
    final AiTaggingState state = ref.watch(aiTaggingProvider);
    final AsyncValue<PlatformCapabilities> capsAsync = ref.watch(
      platformCapabilitiesProvider,
    );
    final PlatformCapabilities? capabilities = capsAsync.when(
      data: (PlatformCapabilities value) => value,
      loading: () => null,
      error: (Object _, StackTrace __) => null,
    );
    final tea = context.tea;

    final Widget sidebar = _buildSidebar(context, state, capabilities);
    final Widget main = _buildMain(context, state);

    return Scaffold(
      backgroundColor: tea.bg,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _buildHeader(context, state),
            if (state.errorMessage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: _buildErrorBanner(context, state),
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  if (constraints.maxWidth >= 920) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        SizedBox(
                          width: 340,
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 0, 12, 20),
                            child: sidebar,
                          ),
                        ),
                        Container(width: 1, color: tea.border),
                        Expanded(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                            child: main,
                          ),
                        ),
                      ],
                    );
                  }
                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        sidebar,
                        const SizedBox(height: 16),
                        Container(height: 1, color: tea.border),
                        const SizedBox(height: 16),
                        main,
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, AiTaggingState state) {
    final tea = context.tea;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Semantics(
                  header: true,
                  child: Text(
                    'AI 打标',
                    style: teaTextStyle(
                      context,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: tea.text,
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '先准备并审批计划，再单独启动打标；AI 结果需经你审核确认后才会写入素材。',
                  style: teaTextStyle(
                    context,
                    fontSize: 12,
                    color: tea.textSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (state.refreshing)
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 1.8),
            ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(BuildContext context, AiTaggingState state) {
    final tea = context.tea;
    final AiTaggingRecoveryInfo recovery = describeAiTaggingRecovery(
      state.errorCode,
    );
    final String title = state.errorCode == TeaErrorCodes.grantRevoked
        ? '素材库授权需要处理'
        : switch (recovery.action) {
            AiTaggingRecovery.retryPrepare => '需要重新准备打标计划',
            AiTaggingRecovery.openServiceSettings => 'AI 服务需要检查',
            AiTaggingRecovery.refresh => '操作未完成',
          };
    return Container(
      key: const Key('ai-tagging-error-banner'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: tea.danger.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(tea.radiusControl),
        border: Border.all(
          color: tea.danger.withValues(alpha: 0.35),
          width: 1,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Icon(Icons.error_outline, size: 16, color: tea.danger),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  title,
                  style: teaTextStyle(
                    context,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tea.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  state.errorMessage!,
                  style: teaTextStyle(
                    context,
                    fontSize: 12,
                    color: tea.textSecondary,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          TeaButton(
            key: const Key('ai-tagging-error-action'),
            label: recovery.label,
            size: TeaButtonSize.small,
            onPressed: () => unawaited(
              _notifier.recover(onOpenSettings: widget.onOpenSettings),
            ),
          ),
          const SizedBox(width: 6),
          TeaButton(
            key: const Key('ai-tagging-error-dismiss'),
            label: '关闭',
            variant: TeaButtonVariant.ghost,
            size: TeaButtonSize.small,
            onPressed: _notifier.clearError,
          ),
        ],
      ),
    );
  }

  Widget _buildSidebar(
    BuildContext context,
    AiTaggingState state,
    PlatformCapabilities? capabilities,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildServiceSection(context, state, capabilities),
        const SizedBox(height: 14),
        _buildBatchSection(context, state),
        if (state.selectedBatch != null) ...<Widget>[
          const SizedBox(height: 14),
          _buildPlanSection(context, state),
        ],
        if (state.phase != AiTaggingPhase.idle || state.total > 0) ...<Widget>[
          const SizedBox(height: 14),
          _buildProgressSection(context, state),
        ],
      ],
    );
  }

  Widget _sectionTitle(BuildContext context, String title) {
    final tea = context.tea;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: teaTextStyle(
          context,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: tea.text,
        ),
      ),
    );
  }

  Widget _promptCard(
    BuildContext context, {
    required Key key,
    required String message,
    String? actionLabel,
    Key? actionKey,
    VoidCallback? onAction,
  }) {
    final tea = context.tea;
    return Container(
      key: key,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tea.surface,
        borderRadius: BorderRadius.circular(tea.radiusCard),
        border: Border.all(color: tea.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            message,
            style: teaTextStyle(
              context,
              fontSize: 12,
              color: tea.textSecondary,
              height: 1.5,
            ),
          ),
          if (actionLabel != null) ...<Widget>[
            const SizedBox(height: 10),
            TeaButton(
              key: actionKey,
              label: actionLabel,
              size: TeaButtonSize.small,
              onPressed: onAction,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildServiceSection(
    BuildContext context,
    AiTaggingState state,
    PlatformCapabilities? capabilities,
  ) {
    final tea = context.tea;
    final AiConnection? bound = state.taggingConnection;
    final List<AiConnection> ready = state.readyConnections;
    final bool serviceUsable =
        bound != null && bound.isReadyForTagging && state.hasActiveAiFacets;
    final String serviceTitle = serviceUsable
        ? '${bound.name} · ${bound.deploymentLabel} · 已就绪'
        : '打标服务绑定与分类状态待完善';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: _sectionTitle(context, '打标服务')),
            TeaButton(
              key: const Key('ai-tagging-open-settings'),
              label: '服务设置',
              variant: TeaButtonVariant.ghost,
              size: TeaButtonSize.small,
              onPressed: widget.onOpenSettings == null
                  ? null
                  : widget.onOpenSettings,
            ),
          ],
        ),
        if (state.connections.isEmpty)
          _promptCard(
            context,
            key: const Key('ai-tagging-no-service'),
            message:
                '尚未配置 AI 服务。请先在服务设置中添加并启用可用的打标服务，绑定后即可准备打标计划。',
            actionLabel: '前往服务设置',
            actionKey: const Key('ai-tagging-open-settings-primary'),
            onAction: widget.onOpenSettings == null
                ? null
                : widget.onOpenSettings,
          )
        else ...<Widget>[
          if (bound == null || !bound.isReadyForTagging)
            _promptCard(
              context,
              key: const Key('ai-tagging-no-service'),
              message: bound == null
                  ? '尚未为打标用途绑定 AI 服务。请选择一个已就绪的服务，或前往服务设置完成配置。'
                  : '已绑定的打标服务「${bound.name}」当前不可用'
                        '${bound.credentialMessage == null ? '（请检查凭据或启用状态）' : '：${bound.credentialMessage}'}。'
                        '请修复或改选其他服务。',
              actionLabel: '前往服务设置',
              actionKey: const Key('ai-tagging-open-settings-primary'),
              onAction: widget.onOpenSettings == null
                  ? null
                  : widget.onOpenSettings,
            ),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: tea.surfaceRaised,
              borderRadius: BorderRadius.circular(tea.radiusCard),
              border: Border.all(color: tea.border, width: 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  serviceTitle,
                  style: teaTextStyle(
                    context,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tea.text,
                  ),
                ),
                if (bound != null && bound.model.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    '模型：${bound.model}',
                    style: teaTextStyle(
                      context,
                      fontSize: 11.5,
                      color: tea.textSecondary,
                    ),
                  ),
                ],
                if (ready.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final AiConnection connection in ready)
                        TeaButton(
                          key: Key('ai-tagging-connection-${connection.id}'),
                          label: connection.id == state.bindings.tagging
                              ? '${connection.name}（当前）'
                              : connection.name,
                          variant:
                              connection.id == state.bindings.tagging &&
                                  serviceUsable
                              ? TeaButtonVariant.primary
                              : TeaButtonVariant.secondary,
                          size: TeaButtonSize.small,
                          onPressed: state.isRunning
                              ? null
                              : () => unawaited(
                                  _notifier.switchTaggingConnection(
                                    connection.id,
                                  ),
                                ),
                        ),
                    ],
                  ),
                ],
                if (!state.hasActiveAiFacets &&
                    state.initialized &&
                    state.facets.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    '尚未启用任何 AI 分类，请在右侧打开至少一个分类开关。',
                    style: teaTextStyle(
                      context,
                      fontSize: 11.5,
                      color: tea.status,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (capabilities != null) ...<Widget>[
          const SizedBox(height: 8),
          Container(
            key: const Key('ai-tagging-platform-note'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: tea.surface,
              borderRadius: BorderRadius.circular(tea.radiusControl),
            ),
            child: Text(
              capabilities.managedOllama
                  ? '当前平台支持托管本机 Ollama，可在服务设置中选择本机模型。'
                  : '当前平台未托管本机 Ollama，请使用在线 AI 服务或自备的本机服务。',
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                color: tea.textSecondary,
                height: 1.4,
              ),
            ),
          ),
        ],
      ],
    );
  }

  String _batchStatusLabel(String status) {
    switch (status) {
      case 'pending':
        return '待处理';
      case 'processing':
        return '处理中';
      case 'done':
        return '已完成';
      case 'cancelled':
        return '已取消';
      case 'interrupted':
        return '已中断';
      case 'undone':
        return '已撤销';
      default:
        return status.isEmpty ? '未知' : status;
    }
  }

  Widget _buildBatchSection(BuildContext context, AiTaggingState state) {
    final tea = context.tea;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(child: _sectionTitle(context, '打标批次')),
            TeaButton(
              key: const Key('ai-tagging-refresh'),
              label: '刷新',
              variant: TeaButtonVariant.ghost,
              size: TeaButtonSize.small,
              onPressed: state.refreshing ? null : () => unawaited(_notifier.refresh()),
            ),
          ],
        ),
        if (state.loading && state.batches.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              '正在加载批次与分类…',
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
              ),
            ),
          )
        else if (state.batches.isEmpty)
          _promptCard(
            context,
            key: const Key('ai-tagging-empty-batches'),
            message: '还没有打标批次。请先在素材库中选择素材并创建打标批次，再回到这里准备计划。',
            actionLabel: '前往素材库',
            actionKey: const Key('ai-tagging-open-library'),
            onAction: widget.onOpenLibrary,
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (final AiTaggingBatch batch in state.batches) ...<Widget>[
                TeaCard(
                  key: Key('ai-tagging-batch-${batch.id}'),
                  selected: batch.id == state.selectedBatchId,
                  padding: const EdgeInsets.all(10),
                  semanticLabel:
                      '批次 ${batch.id} ${_batchStatusLabel(batch.status)}，'
                      '已处理 ${batch.processed}/${batch.total}，'
                      '已确认 ${batch.confirmed}/${batch.total}',
                  onTap: state.isRunning
                      ? null
                      : () => unawaited(_notifier.openBatch(batch.id)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              '#${batch.id} · ${_batchStatusLabel(batch.status)}',
                              style: teaTextStyle(
                                context,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: tea.text,
                              ),
                            ),
                          ),
                          Text(
                            '${batch.confirmed}/${batch.total}',
                            style: teaTextStyle(
                              context,
                              fontSize: 11.5,
                              color: tea.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '已处理 ${batch.processed}/${batch.total} · 待审核建议以批次详情为准',
                        style: teaTextStyle(
                          context,
                          fontSize: 11,
                          color: tea.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
              ],
              const SizedBox(height: 6),
              Text(
                '本轮处理范围（前 N 张）',
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (final (int value, String label) in <(int, String)>[
                    (5, '前 5 张'),
                    (10, '前 10 张'),
                    (20, '前 20 张'),
                    (0, '全部'),
                  ])
                    TeaButton(
                      key: Key('ai-tagging-scope-$value'),
                      label: label,
                      size: TeaButtonSize.small,
                      variant: _scopeLimit == value
                          ? TeaButtonVariant.primary
                          : TeaButtonVariant.secondary,
                      onPressed: state.isRunning
                          ? null
                          : () => setState(() => _scopeLimit = value),
                    ),
                ],
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildPlanSection(BuildContext context, AiTaggingState state) {
    final tea = context.tea;
    final PreparedTaggingPlan? prepared = state.preparedPlan;
    final AiTaggingPlan? plan = prepared?.plan;
    final bool canPrepare =
        state.serviceReady &&
        state.selectedBatch != null &&
        !state.isRunning &&
        !state.preparing &&
        !state.approving;
    final bool canApprove =
        plan != null &&
        plan.requiresApproval &&
        !prepared!.approved &&
        !state.isRunning &&
        !state.approving &&
        !state.preparing;
    final bool canStart =
        plan != null &&
        prepared != null &&
        prepared.operationReady &&
        !state.isRunning &&
        !state.starting;
    return Container(
      key: const Key('ai-tagging-plan-card'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tea.surfaceRaised,
        borderRadius: BorderRadius.circular(tea.radiusCard),
        border: Border.all(color: tea.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '打标计划',
            style: teaTextStyle(
              context,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: tea.text,
            ),
          ),
          const SizedBox(height: 6),
          if (state.preparing)
            Text(
              '正在生成打标计划预览（不会启动打标）…',
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.45,
              ),
            )
          else if (prepared == null)
            Text(
              state.serviceReady
                  ? '点击「准备打标计划」生成预览；该步骤只准备计划，不会启动打标。'
                  : '请先绑定可用的 AI 服务并启用至少一个分类，然后准备计划。',
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.45,
              ),
            )
          else ...<Widget>[
            Text(
              '本轮计划处理 ${plan!.total > 0 ? '前 ${plan.total} 张' : '数量待启动后解析'}',
              style: teaTextStyle(
                context,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: tea.text,
              ),
            ),
            if (plan.summary.trim().isNotEmpty) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                plan.summary,
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.textSecondary,
                  height: 1.45,
                ),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              prepared.approved || !plan.requiresApproval
                  ? '计划已批准，可单独点击「开始打标」。'
                  : '计划尚未审批。审批不会自动启动打标，需审批后再单独开始。',
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                color: prepared.approved || !plan.requiresApproval
                    ? tea.success
                    : tea.status,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              TeaButton(
                key: const Key('ai-tagging-prepare'),
                label: prepared == null ? '准备打标计划' : '重新准备计划',
                variant: TeaButtonVariant.secondary,
                size: TeaButtonSize.small,
                loading: state.preparing,
                onPressed: canPrepare ? () => unawaited(_prepare()) : null,
              ),
              if (plan != null && plan.requiresApproval && !prepared!.approved)
                TeaButton(
                  key: const Key('ai-tagging-approve-plan'),
                  label: '审批计划',
                  variant: TeaButtonVariant.primary,
                  size: TeaButtonSize.small,
                  loading: state.approving,
                  onPressed: canApprove
                      ? () => unawaited(_confirmApproval(plan))
                      : null,
                ),
              if (plan != null)
                TeaButton(
                  key: const Key('ai-tagging-start-plan'),
                  label: '开始打标',
                  variant: TeaButtonVariant.primary,
                  size: TeaButtonSize.small,
                  loading: state.starting,
                  tooltip: prepared!.operationReady ? null : '计划需先审批',
                  onPressed: canStart ? () => unawaited(_start(plan)) : null,
                ),
              if (prepared != null && !state.isRunning)
                TeaButton(
                  key: const Key('ai-tagging-discard-plan'),
                  label: '放弃计划',
                  variant: TeaButtonVariant.ghost,
                  size: TeaButtonSize.small,
                  onPressed: _notifier.discardPlan,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildProgressSection(BuildContext context, AiTaggingState state) {
    final tea = context.tea;
    final String title = switch (state.phase) {
      AiTaggingPhase.starting => '正在启动打标…',
      AiTaggingPhase.running => '正在打标…',
      AiTaggingPhase.cancelling => '正在取消本轮打标…',
      AiTaggingPhase.done => '本轮打标完成',
      AiTaggingPhase.error => '本轮打标未完成',
      AiTaggingPhase.idle => '打标就绪',
    };
    final bool showReconnect =
        state.isRunning &&
        state.progressConnection != EventBusConnectionStatus.connected;
    final bool canCancel =
        state.isRunning &&
        !state.cancelling &&
        state.phase != AiTaggingPhase.cancelling;
    return Container(
      key: const Key('ai-tagging-run-progress'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tea.surfaceRaised,
        borderRadius: BorderRadius.circular(tea.radiusCard),
        border: Border.all(color: tea.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            title,
            style: teaTextStyle(
              context,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: state.phase == AiTaggingPhase.error
                  ? tea.danger
                  : tea.text,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '本轮进度 ${state.processed}/${state.total > 0 ? state.total : '—'}',
                  key: const Key('ai-tagging-run-progress-text'),
                  style: teaTextStyle(
                    context,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tea.text,
                  ),
                ),
              ),
              Text(
                '${(state.runFraction * 100).round()}%',
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Semantics(
            label: '本轮进度',
            value:
                '${state.processed}/${state.total > 0 ? state.total : 0}',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(tea.radiusControl),
              child: LinearProgressIndicator(
                value: state.runFraction,
                minHeight: 5,
                backgroundColor: tea.surfaceHover,
                valueColor: AlwaysStoppedAnimation<Color>(tea.accent),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            key: const Key('ai-tagging-cumulative-progress'),
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: tea.surface,
              borderRadius: BorderRadius.circular(tea.radiusControl),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '批次累计 ${state.displayedCumulativeProcessed}/${state.cumulativeTotal > 0 ? state.cumulativeTotal : '—'}',
                        style: teaTextStyle(
                          context,
                          fontSize: 11.5,
                          color: tea.textSecondary,
                        ),
                      ),
                    ),
                    Text(
                      '${(state.cumulativeFraction * 100).round()}%',
                      style: teaTextStyle(
                        context,
                        fontSize: 11,
                        color: tea.textTertiary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Semantics(
                  label: '批次累计进度',
                  value:
                      '${state.displayedCumulativeProcessed}/${state.cumulativeTotal}',
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(tea.radiusControl),
                    child: LinearProgressIndicator(
                      value: state.cumulativeFraction,
                      minHeight: 4,
                      backgroundColor: tea.surfaceHover,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        tea.success,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (state.currentAssetId != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              '当前素材 #${state.currentAssetId}',
              key: const Key('ai-tagging-current-asset'),
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                color: tea.textSecondary,
              ),
            ),
          ],
          if (showReconnect) ...<Widget>[
            const SizedBox(height: 8),
            Container(
              key: const Key('ai-tagging-reconnect-note'),
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
              decoration: BoxDecoration(
                color: tea.statusSoft,
                borderRadius: BorderRadius.circular(tea.radiusControl),
              ),
              child: Text(
                '实时进度连接已中断，正在自动重连（第 ${state.reconnectAttempts} 次）…'
                '${state.reconnectAttempts == 0 ? '　若长时间未恢复可取消本轮后刷新批次。' : ''}',
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.status,
                  height: 1.4,
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              TeaButton(
                key: const Key('ai-tagging-cancel'),
                label: '取消打标',
                variant: TeaButtonVariant.danger,
                size: TeaButtonSize.small,
                loading: state.cancelling,
                onPressed: canCancel ? () => unawaited(_notifier.cancel()) : null,
              ),
              const SizedBox(width: 8),
              if (state.phase == AiTaggingPhase.done)
                Text(
                  '请到右侧审核确认或拒绝建议。',
                  style: teaTextStyle(
                    context,
                    fontSize: 11.5,
                    color: tea.textSecondary,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMain(BuildContext context, AiTaggingState state) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildFacetsSection(context, state),
        const SizedBox(height: 16),
        _buildReviewSection(context, state),
      ],
    );
  }

  Widget _buildFacetsSection(BuildContext context, AiTaggingState state) {
    final tea = context.tea;
    final List<TagFacet> facets = state.aiFacets;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _sectionTitle(context, '打标分类与提示词范围'),
        Text(
          '关闭分类开关后，该类目不会参与 AI 打标，已写入的标签不会被删除。'
          'AI 仅按已启用分类的固定标签结构生成候选，同类目名称始终代表同一语义。',
          key: const Key('ai-tagging-structure-note'),
          style: teaTextStyle(
            context,
            fontSize: 11.5,
            color: tea.textSecondary,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 8),
        if (!state.initialized || state.loading)
          Text(
            '正在加载分类…',
            style: teaTextStyle(
              context,
              fontSize: 12,
              color: tea.textSecondary,
            ),
          )
        else if (facets.isEmpty)
          _promptCard(
            context,
            key: const Key('ai-tagging-no-facets'),
            message:
                '没有可用于 AI 打标的分类。请先在标签设置中创建或启用支持 AI 的分类，再准备打标计划。',
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: tea.surfaceRaised,
              borderRadius: BorderRadius.circular(tea.radiusCard),
              border: Border.all(color: tea.border, width: 1),
            ),
            child: Column(
              children: <Widget>[
                for (int index = 0; index < facets.length; index++) ...<Widget>[
                  if (index > 0) Container(height: 1, color: tea.hairline),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                facets[index].displayName,
                                style: teaTextStyle(
                                  context,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w500,
                                  color: facets[index].isActive
                                      ? tea.text
                                      : tea.textTertiary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${facets[index].kindLabel} · '
                                '${facets[index].selectionLabel} · '
                                '${facets[index].appliesToLabel}'
                                '${facets[index].description.trim().isEmpty ? '' : ' · ${facets[index].description.trim()}'}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: teaTextStyle(
                                  context,
                                  fontSize: 11,
                                  color: tea.textTertiary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        TeaSwitch(
                          key: Key(
                            'ai-tagging-facet-switch-${facets[index].key}',
                          ),
                          value: facets[index].isActive,
                          semanticLabel: '启用分类 ${facets[index].displayName}',
                          enabled:
                              !state.isRunning &&
                              !state.busyFacets.contains(facets[index].key),
                          onChanged: state.isRunning
                              ? null
                              : (bool value) => unawaited(
                                  _notifier.toggleFacet(
                                    facets[index].key,
                                    value,
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  String _suggestionStatusLabel(String status) {
    switch (status) {
      case 'pending':
        return '待确认';
      case 'confirmed':
        return '已确认';
      case 'modified':
        return '已修改确认';
      case 'rejected':
        return '已拒绝';
      default:
        return status.isEmpty ? '未知' : status;
    }
  }

  List<AiSuggestion> _filteredSuggestions(AiTaggingState state) {
    switch (_filterIndex) {
      case 0:
        return state.suggestions
            .where((AiSuggestion item) => item.isPending)
            .toList(growable: false);
      case 1:
        return state.suggestions
            .where((AiSuggestion item) => item.isConfirmed)
            .toList(growable: false);
      case 2:
        return state.suggestions
            .where((AiSuggestion item) => item.isRejected)
            .toList(growable: false);
      default:
        return state.suggestions;
    }
  }

  Widget _buildReviewSection(BuildContext context, AiTaggingState state) {
    final tea = context.tea;
    final List<AiSuggestion> filtered = _filteredSuggestions(state);
    final bool canConfirmAll =
        state.selectedBatchId != null &&
        state.awaitingConfirmationCount > 0 &&
        !state.confirmAllBusy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Expanded(child: _sectionTitle(context, 'AI 建议审核')),
            const SizedBox(width: 8),
            TeaButton(
              key: const Key('ai-tagging-confirm-all'),
              label: '全部确认（${state.awaitingConfirmationCount}）',
              variant: TeaButtonVariant.primary,
              size: TeaButtonSize.small,
              loading: state.confirmAllBusy,
              tooltip: state.awaitingConfirmationCount == 0
                  ? '没有可批量确认的待确认建议'
                  : '将本批次所有带 AI 输出的待确认建议直接确认写入素材',
              onPressed: canConfirmAll
                  ? () => unawaited(_notifier.confirmAll())
                  : null,
            ),
          ],
        ),
        Row(
          key: const Key('ai-tagging-review-stats'),
          children: <Widget>[
            Expanded(
              child: Text(
                '共 ${state.suggestions.length} 条 · 待确认 ${state.pendingCount} · '
                '已确认 ${state.confirmedCount} · 已拒绝 ${state.rejectedCount} · '
                '可批量确认 ${state.awaitingConfirmationCount}',
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.textSecondary,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TeaTabs(
          key: const Key('ai-tagging-review-tabs'),
          selectedIndex: _filterIndex,
          onChanged: (int index) => setState(() => _filterIndex = index),
          tabs: <TeaTabItem>[
            TeaTabItem(label: '待确认', badge: '${state.pendingCount}'),
            TeaTabItem(label: '已确认', badge: '${state.confirmedCount}'),
            TeaTabItem(label: '已拒绝', badge: '${state.rejectedCount}'),
            TeaTabItem(label: '全部', badge: '${state.suggestions.length}'),
          ],
        ),
        const SizedBox(height: 10),
        if (state.loading && state.suggestions.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              '正在加载审核建议…',
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
              ),
            ),
          )
        else if (filtered.isEmpty)
          _promptCard(
            context,
            key: const Key('ai-tagging-empty-suggestions'),
            message: state.selectedBatchId == null
                ? '请选择或创建打标批次后查看审核建议。'
                : state.suggestions.isEmpty
                ? '当前批次暂无 AI 建议。启动打标完成后，待审核的建议会显示在这里。'
                : '当前筛选条件下没有建议，可切换上方标签查看其他状态。',
          )
        else
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (final AiSuggestion suggestion in filtered) ...<Widget>[
                _buildSuggestionCard(context, state, suggestion),
                const SizedBox(height: 8),
              ],
            ],
          ),
      ],
    );
  }

  Widget _buildSuggestionCard(
    BuildContext context,
    AiTaggingState state,
    AiSuggestion suggestion,
  ) {
    final tea = context.tea;
    final bool busy = state.busySuggestions.contains(suggestion.id);
    final bool expanded = _expandedItems.contains(suggestion.id);
    final List<AiSuggestionItem>? items =
        state.suggestionItems[suggestion.id];
    final Color statusColor = switch (suggestion.status) {
      'pending' => tea.status,
      'rejected' => tea.danger,
      'confirmed' || 'modified' => tea.success,
      _ => tea.textSecondary,
    };
    final Color statusBackground = switch (suggestion.status) {
      'pending' => tea.statusSoft,
      'rejected' => tea.danger.withValues(alpha: 0.12),
      'confirmed' || 'modified' => tea.success.withValues(alpha: 0.12),
      _ => tea.surface,
    };
    final bool showConfirmed =
        suggestion.isConfirmed && suggestion.confirmedTags.isNotEmpty;
    return Container(
      key: Key('ai-tagging-suggestion-${suggestion.id}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tea.surfaceRaised,
        borderRadius: BorderRadius.circular(tea.radiusCard),
        border: Border.all(color: tea.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Icon(
                suggestion.isVideo
                    ? Icons.movie_outlined
                    : Icons.image_outlined,
                size: 15,
                color: tea.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  suggestion.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: teaTextStyle(
                    context,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tea.text,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 7,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: statusBackground,
                  borderRadius: BorderRadius.circular(tea.radiusControl),
                ),
                child: Text(
                  _suggestionStatusLabel(suggestion.status),
                  style: teaTextStyle(
                    context,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'AI 候选标签：${aiTagsSummary(suggestion.suggestedTags)}',
            style: teaTextStyle(
              context,
              fontSize: 12,
              color: tea.text,
              height: 1.45,
            ),
          ),
          if (suggestion.suggestedDescription.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              'AI 描述：${suggestion.suggestedDescription.trim()}',
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.45,
              ),
            ),
          ],
          if (showConfirmed) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              '已确认标签：${aiTagsSummary(suggestion.confirmedTags)}'
              '${(suggestion.confirmedDescription ?? '').trim().isEmpty ? '' : ' · 已确认描述：${suggestion.confirmedDescription!.trim()}'}',
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                color: tea.success,
                height: 1.45,
              ),
            ),
          ],
          if (suggestion.lastError != null &&
              suggestion.lastError!.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              '处理失败原因：${suggestion.lastError!.trim()}',
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                color: tea.danger,
                height: 1.4,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              if (suggestion.isPending) ...<Widget>[
                TeaButton(
                  key: Key('ai-tagging-confirm-${suggestion.id}'),
                  label: '确认',
                  variant: TeaButtonVariant.primary,
                  size: TeaButtonSize.small,
                  loading: busy,
                  onPressed: busy
                      ? null
                      : () => unawaited(
                          _notifier.confirmSuggestion(suggestion.id),
                        ),
                ),
                TeaButton(
                  key: Key('ai-tagging-edit-${suggestion.id}'),
                  label: '编辑',
                  size: TeaButtonSize.small,
                  onPressed: busy
                      ? null
                      : () => unawaited(_openEditDialog(suggestion)),
                ),
                TeaButton(
                  key: Key('ai-tagging-reject-${suggestion.id}'),
                  label: '拒绝',
                  variant: TeaButtonVariant.danger,
                  size: TeaButtonSize.small,
                  onPressed: busy
                      ? null
                      : () => unawaited(
                          _notifier.rejectSuggestion(suggestion.id),
                        ),
                ),
              ],
              if (suggestion.isRejected)
                TeaButton(
                  key: Key('ai-tagging-restore-${suggestion.id}'),
                  label: '恢复待确认',
                  size: TeaButtonSize.small,
                  loading: busy,
                  onPressed: busy
                      ? null
                      : () => unawaited(
                          _notifier.restoreSuggestion(suggestion.id),
                        ),
                ),
              if (suggestion.isConfirmed &&
                  suggestion.confirmedTags.isEmpty &&
                  (suggestion.confirmedDescription ?? '').trim().isEmpty)
                Text(
                  '仅确认了 AI 输出，未写入标签/描述。',
                  style: teaTextStyle(
                    context,
                    fontSize: 11,
                    color: tea.textTertiary,
                  ),
                ),
              TeaButton(
                key: Key('ai-tagging-items-toggle-${suggestion.id}'),
                label: expanded ? '收起候选明细' : '候选明细',
                variant: TeaButtonVariant.ghost,
                size: TeaButtonSize.small,
                onPressed: () {
                  setState(() {
                    if (expanded) {
                      _expandedItems.remove(suggestion.id);
                    } else {
                      _expandedItems.add(suggestion.id);
                    }
                  });
                  if (!expanded && items == null) {
                    unawaited(_notifier.loadSuggestionItems(suggestion.id));
                  }
                },
              ),
            ],
          ),
          if (expanded) ...<Widget>[
            const SizedBox(height: 8),
            Container(height: 1, color: tea.hairline),
            const SizedBox(height: 8),
            if (state.loadingItems.contains(suggestion.id))
              Text(
                '正在加载候选明细…',
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.textSecondary,
                ),
              )
            else if (items == null || items.isEmpty)
              Text(
                '暂无候选明细。',
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.textSecondary,
                ),
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final AiSuggestionItem item in items) ...<Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            '${item.facetKey}：${item.displayName}'
                            '${item.confidence == null ? '' : '（置信度 ${(item.confidence! * 100).round()}%）'}'
                            ' · ${_itemDecisionLabel(item.decision)}',
                            style: teaTextStyle(
                              context,
                              fontSize: 11.5,
                              color: tea.textSecondary,
                            ),
                          ),
                        ),
                        if (item.decision == 'pending' &&
                            !item.isNumberItem) ...<Widget>[
                          TeaButton(
                            key: Key('ai-tagging-item-accept-${item.id}'),
                            label: '接受',
                            size: TeaButtonSize.small,
                            onPressed: () => unawaited(
                              _notifier.decideSuggestionItem(
                                suggestionId: suggestion.id,
                                itemId: item.id,
                                decision: 'accepted',
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          TeaButton(
                            key: Key('ai-tagging-item-reject-${item.id}'),
                            label: '拒绝',
                            variant: TeaButtonVariant.ghost,
                            size: TeaButtonSize.small,
                            onPressed: () => unawaited(
                              _notifier.decideSuggestionItem(
                                suggestionId: suggestion.id,
                                itemId: item.id,
                                decision: 'rejected',
                                reason: '用户拒绝',
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                  ],
                ],
              ),
          ],
        ],
      ),
    );
  }

  String _itemDecisionLabel(String decision) {
    switch (decision) {
      case 'accepted':
        return '已接受';
      case 'modified':
        return '已修正';
      case 'rejected':
        return '已拒绝';
      default:
        return '待处理';
    }
  }
}

/// Owns the edit controllers so they are disposed only when the dialog route
/// is removed from the overlay, not while its exit transition still rebuilds.
class _EditSuggestionDialog extends StatefulWidget {
  const _EditSuggestionDialog({required this.suggestion});

  final AiSuggestion suggestion;

  @override
  State<_EditSuggestionDialog> createState() => _EditSuggestionDialogState();
}

class _EditSuggestionDialogState extends State<_EditSuggestionDialog> {
  late final TextEditingController _descriptionController;
  late final TextEditingController _tagsController;

  @override
  void initState() {
    super.initState();
    _descriptionController = TextEditingController(
      text: widget.suggestion.suggestedDescription,
    );
    _tagsController = TextEditingController(
      text: aiTagsToEditableText(widget.suggestion.suggestedTags),
    );
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    _tagsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TeaDialog(
      title: '编辑并确认建议',
      description: '修改标签或描述后将直接确认并写入素材。标签格式：分类: 标签1, 标签2',
      icon: Icons.edit_outlined,
      maxWidth: 520,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TeaInput(
            key: const Key('ai-tagging-edit-description'),
            controller: _descriptionController,
            label: '描述',
            hintText: '可选，一句话描述',
            minLines: 1,
            maxLines: 2,
          ),
          const SizedBox(height: 10),
          TeaInput(
            key: const Key('ai-tagging-edit-tags'),
            controller: _tagsController,
            label: '标签',
            hintText: '分类: 标签1, 标签2',
            minLines: 3,
            maxLines: 5,
          ),
        ],
      ),
      actions: <Widget>[
        TeaButton(
          key: const Key('ai-tagging-edit-cancel'),
          label: '取消',
          onPressed: () => Navigator.of(context).pop(),
        ),
        TeaButton(
          key: const Key('ai-tagging-edit-save'),
          label: '保存并确认',
          variant: TeaButtonVariant.primary,
          onPressed: () => Navigator.of(context).pop((
            description: _descriptionController.text,
            tagsText: _tagsController.text,
          )),
        ),
      ],
    );
  }
}
