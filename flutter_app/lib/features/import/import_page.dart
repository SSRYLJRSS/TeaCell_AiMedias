import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart'
    show BridgeEvent;
import 'package:teacell_ai_media_manager/core/contracts/import_workbench_contract.dart'
    show ImportPrepareOutcome;
import 'package:teacell_ai_media_manager/core/state/event_bus.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'import_models.dart';
import 'import_workbench_notifier.dart';
import 'widgets/import_action_bar.dart';
import 'widgets/import_outcome_card.dart';
import 'widgets/pending_list.dart';
import 'widgets/rename_builder.dart';

/// Standalone manual import workbench (W2-C).
///
/// Invariants enforced by this page:
/// - dropping or picking files only prepares fixed plans, never confirms;
/// - [submitAllPending] runs only after the explicit two-stage confirmation;
/// - cancel/resume/handoff always target exact plan/operation references;
/// - the page never imports `frb_generated.dart` or branches on an OS name.
class ImportPage extends ConsumerStatefulWidget {
  const ImportPage({
    super.key,
    this.onOpenAssistant,
    this.onOpenLibrary,
    this.onOpenSettings,
  });

  /// Optional shell hook invoked after a plan/operation was handed off.
  final ValueChanged<String>? onOpenAssistant;
  final VoidCallback? onOpenLibrary;
  final VoidCallback? onOpenSettings;

  @override
  ConsumerState<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends ConsumerState<ImportPage> {
  bool _dragOver = false;
  bool _rememberDirectory = false;
  bool _showWarnings = false;
  String? _localError;

  StreamSubscription<BridgeEvent>? _progressSubscription;
  bool _refreshingOperations = false;
  bool _refreshQueued = false;

  late final Future<String> Function(String, String, String)
  _renamePreviewCallback =
      (String template, String collection, String origStem) => ref
          .read(importWorkbenchProvider.notifier)
          .previewRename(
            template: template,
            collection: collection,
            origStem: origStem,
          );

  ImportWorkbenchNotifier get _notifier =>
      ref.read(importWorkbenchProvider.notifier);

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() async {
      if (!mounted) return;
      await _notifier.initialize();
      if (!mounted) return;
      unawaited(_notifier.refreshRememberedDirectoryGrants());
      _subscribeImportProgress();
    });
  }

  void _subscribeImportProgress() {
    if (!mounted || _progressSubscription != null) return;
    final EventBus bus = ref.read(eventBusProvider);
    unawaited(bus.start());
    _progressSubscription = bus
        .channel(EventChannels.importProgress)
        .listen((BridgeEvent event) => unawaited(_onImportProgressEvent()));
  }

  Future<void> _onImportProgressEvent() async {
    if (!mounted) return;
    final ImportWorkbenchState current = ref.read(importWorkbenchProvider);
    if (current.activeOperations.isEmpty) return;
    if (_refreshingOperations) {
      _refreshQueued = true;
      return;
    }
    _refreshingOperations = true;
    try {
      await _notifier.refreshOperations();
    } finally {
      _refreshingOperations = false;
    }
    if (_refreshQueued) {
      _refreshQueued = false;
      if (mounted) unawaited(_onImportProgressEvent());
    }
  }

  @override
  void dispose() {
    unawaited(_progressSubscription?.cancel());
    _progressSubscription = null;
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    if (!mounted) return;
    setState(() => _localError = null);
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      final String? stateError = ref.read(importWorkbenchProvider).errorMessage;
      if (stateError == null || stateError.isEmpty) {
        setState(() => _localError = error.toString());
      }
    }
  }

  Future<void> _handleDrop(DropDetails details) async {
    if (!mounted) return;
    setState(() {
      _dragOver = false;
      _localError = null;
    });
    final List<String> paths = extractDropPaths(details.items);
    if (paths.isEmpty) {
      setState(() => _localError = '拖入的内容没有可访问的本地文件路径，请改用「选择文件」或「选择文件夹」。');
      return;
    }
    final ImportPrepareOutcome outcome = await _notifier.prepareFiles(paths);
    if (!mounted) return;
    if (outcome.errorMessage != null &&
        outcome.errorMessage!.isNotEmpty &&
        outcome.planRef == null &&
        ref.read(importWorkbenchProvider).errorMessage == null) {
      setState(() => _localError = outcome.errorMessage);
    }
  }

  Future<void> _onCollectionChanged(String value) async {
    final String pattern = ref
        .read(importWorkbenchProvider)
        .draft
        .renamePattern;
    await _run(
      () => _notifier.updateOptions(collection: value, renamePattern: pattern),
    );
  }

  Future<void> _onRenameChanged(String value) async {
    final String collection = ref
        .read(importWorkbenchProvider)
        .draft
        .collection;
    await _run(
      () =>
          _notifier.updateOptions(collection: collection, renamePattern: value),
    );
  }

  Future<void> _onStartPressed() async {
    final ImportWorkbenchState current = ref.read(importWorkbenchProvider);
    if (current.unsupportedCount > 0) {
      await _showUnsupportedDialog();
      return;
    }
    if (!current.canStartImport) return;
    await _showConfirmDialog();
  }

  Future<void> _showConfirmDialog() async {
    final ImportWorkbenchState current = ref.read(importWorkbenchProvider);
    if (current.items.isEmpty || current.unsupportedCount > 0) return;
    final int count = current.items.length;
    final int images = current.imageCount;
    final int videos = current.videoCount;
    final int totalSize = current.totalSize;
    final String collection = current.draft.collection.trim();
    final String pattern = current.draft.renamePattern.trim();
    final String root = current.libraryRoot.trim();
    final String target = collection.isEmpty
        ? (root.isEmpty ? '素材总库' : root)
        : (root.isEmpty ? collection : '$root / $collection');
    final int warnings = current.draft.warnings.length;
    final int plans = current.draft.pendingPlans.length;

    final bool? confirmed = await showTeaDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) {
        final tea = dialogContext.tea;
        return TeaDialog(
          key: const ValueKey<String>('import-confirm-dialog'),
          title: '确认入库',
          description: '请核对以下清单与目标位置；确认后才会开始写入素材库。',
          icon: Icons.fact_check_outlined,
          maxWidth: 460,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: tea.surface,
              borderRadius: BorderRadius.circular(tea.radiusControl),
              border: Border.all(color: tea.border, width: 1),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _SummaryRow(
                  label: '将入库',
                  value: '$count 项（图片 $images 张 · 视频 $videos 个）',
                ),
                _SummaryRow(label: '总大小', value: formatImportSize(totalSize)),
                _SummaryRow(label: '目标位置', value: target),
                _SummaryRow(
                  label: '改名规则',
                  value: pattern.isEmpty ? '不改名（保留原文件名）' : pattern,
                ),
                if (warnings > 0)
                  _SummaryRow(label: '扫描提示', value: '$warnings 项（已跳过，不会入库）'),
                if (plans > 1)
                  _SummaryRow(label: '待确认计划', value: '$plans 份，将依次提交'),
              ],
            ),
          ),
          actions: <Widget>[
            TeaButton(
              key: const ValueKey<String>('import-confirm-cancel'),
              label: '返回修改',
              onPressed: () => Navigator.of(dialogContext).pop(false),
            ),
            TeaButton(
              key: const ValueKey<String>('import-confirm-submit'),
              label: '确认入库（$count）',
              variant: TeaButtonVariant.primary,
              onPressed: () => Navigator.of(dialogContext).pop(true),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    await _run(() async {
      await _notifier.submitAllPending();
    });
  }

  Future<void> _showUnsupportedDialog() async {
    final ImportWorkbenchState current = ref.read(importWorkbenchProvider);
    final List<ImportPlanItem> unique = <ImportPlanItem>[];
    final Set<String> seen = <String>{};
    for (final ImportPlanItem item in current.unsupportedItems.map(
      (PendingImportItem entry) => entry.item,
    )) {
      if (seen.add(item.itemRef)) unique.add(item);
    }
    if (unique.isEmpty) return;
    final bool? remove = await showTeaDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) {
        final tea = dialogContext.tea;
        return TeaDialog(
          key: const ValueKey<String>('import-unsupported-dialog'),
          title: '有文件无法生成缩略图',
          icon: Icons.warning_amber_outlined,
          maxWidth: 480,
          description:
              '以下 ${current.unsupportedCount} 个文件无法解析入库缩略图，当前版本禁止导入。确认后会从固定计划中剔除。',
          child: Container(
            constraints: const BoxConstraints(maxHeight: 170),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: tea.surface,
              borderRadius: BorderRadius.circular(tea.radiusControl),
              border: Border.all(color: tea.border, width: 1),
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final ImportPlanItem item in unique)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        item.displayName,
                        key: ValueKey<String>(
                          'import-unsupported-name-${item.itemRef}',
                        ),
                        style: teaTextStyle(
                          dialogContext,
                          fontSize: 12,
                          color: tea.textSecondary,
                          height: 1.4,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: <Widget>[
            TeaButton(
              key: const ValueKey<String>('import-unsupported-dismiss'),
              label: '暂不处理',
              onPressed: () => Navigator.of(dialogContext).pop(false),
            ),
            TeaButton(
              key: const ValueKey<String>('import-unsupported-remove'),
              label: '剔除并保留可导入项',
              variant: TeaButtonVariant.primary,
              onPressed: () => Navigator.of(dialogContext).pop(true),
            ),
          ],
        );
      },
    );
    if (remove != true || !mounted) return;
    await _run(() async {
      await _notifier.removeAllUnsupported();
    });
  }

  Future<void> _showHandoffDialog() async {
    final ImportWorkbenchState current = ref.read(importWorkbenchProvider);
    final List<PendingPlanEntry> entries = List<PendingPlanEntry>.of(
      current.draft.pendingPlans,
    );
    if (entries.length <= 1) return;
    final String? chosen = await showTeaDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        final tea = dialogContext.tea;
        return TeaDialog(
          key: const ValueKey<String>('import-handoff-dialog'),
          title: '交给助手',
          icon: Icons.assignment_ind_outlined,
          maxWidth: 520,
          description: '选择一个待确认计划或已受理操作交接给助手会话；交接只建立关联，不会重新预检或入库。',
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final PendingPlanEntry entry in entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(10, 7, 8, 7),
                        decoration: BoxDecoration(
                          color: tea.surface,
                          borderRadius: BorderRadius.circular(
                            tea.radiusControl,
                          ),
                          border: Border.all(color: tea.border, width: 1),
                        ),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                _pendingEntryLabel(current, entry),
                                style: teaTextStyle(
                                  dialogContext,
                                  fontSize: 11.5,
                                  color: tea.textSecondary,
                                  height: 1.4,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (entry.idempotencyKey != null &&
                                current.plans[entry.planRef] == null)
                              TeaButton(
                                key: ValueKey<String>(
                                  'import-handoff-retry-${entry.planRef}',
                                ),
                                label: '重试并核对受理',
                                size: TeaButtonSize.small,
                                onPressed: current.submitting
                                    ? null
                                    : () =>
                                          Navigator.of(dialogContext)
                                              .pop('retry:${entry.planRef}'),
                              )
                            else if (current.plans[entry.planRef] != null)
                              TeaButton(
                                key: ValueKey<String>(
                                  'import-handoff-${entry.planRef}',
                                ),
                                label: '交给助手',
                                variant: TeaButtonVariant.primary,
                                size: TeaButtonSize.small,
                                onPressed: current.loading
                                    ? null
                                    : () =>
                                          Navigator.of(dialogContext)
                                              .pop('handoff:${entry.planRef}'),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: <Widget>[
            TeaButton(
              key: const ValueKey<String>('import-handoff-close'),
              label: '关闭',
              onPressed: () => Navigator.of(dialogContext).pop(),
            ),
          ],
        );
      },
    );
    if (chosen == null || !mounted) return;
    if (chosen.startsWith('handoff:')) {
      await _doHandoffPlan(chosen.substring('handoff:'.length));
    } else if (chosen.startsWith('retry:')) {
      final String ref = chosen.substring('retry:'.length);
      await _run(() async {
        await _notifier.submitPlan(ref);
      });
    }
  }

  String _pendingEntryLabel(
    ImportWorkbenchState current,
    PendingPlanEntry entry,
  ) {
    final String? error = current.planErrors[entry.planRef];
    if (error != null && error.isNotEmpty) return error;
    final ImportPlan? plan = current.plans[entry.planRef];
    if (plan != null) return _planSummary(plan);
    if (entry.idempotencyKey != null) {
      return '待确认计划 · 受理结果待核对';
    }
    return '待确认计划 · 读取中';
  }

  String _planSummary(ImportPlan plan) {
    final List<String> parts = <String>['待确认计划 · ${plan.itemCount} 项'];
    final String collection = (plan.targetCollection ?? '').trim();
    if (collection.isNotEmpty) parts.add('分库「$collection」');
    final String pattern = (plan.renamePattern ?? '').trim();
    if (pattern.isNotEmpty) parts.add('命名 $pattern');
    return parts.join(' · ');
  }

  Future<void> _doHandoffPlan(String planRef) async {
    setState(() => _localError = null);
    final ImportHandoff? handoff = await _notifier.handoffPlan(planRef);
    if (!mounted || handoff == null) return;
    widget.onOpenAssistant?.call(handoff.conversationRef);
  }

  Future<void> _doHandoffOperation(String operationRef) async {
    setState(() => _localError = null);
    final ImportHandoff? handoff = await _notifier.handoffOperation(
      operationRef,
    );
    if (!mounted || handoff == null) return;
    widget.onOpenAssistant?.call(handoff.conversationRef);
  }

  @override
  Widget build(BuildContext context) {
    final ImportWorkbenchState state = ref.watch(importWorkbenchProvider);
    final tea = context.tea;
    return Scaffold(
      backgroundColor: tea.bg,
      body: DropTarget(
        onEnter: (_) {
          if (!_dragOver) setState(() => _dragOver = true);
        },
        onLeave: () {
          if (_dragOver) setState(() => _dragOver = false);
        },
        onDrop: (DropDetails details) => unawaited(_handleDrop(details)),
        child: FocusTraversalGroup(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _buildSidePanel(context, state, tea),
              VerticalDivider(width: 1, thickness: 1, color: tea.border),
              Expanded(child: _buildContentColumn(context, state, tea)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSidePanel(
    BuildContext context,
    ImportWorkbenchState state,
    TeaThemeExtension tea,
  ) {
    final bool busy = state.operationInProgress || state.submitting;
    final bool canEdit =
        !busy && !state.loading && state.libraryRoot.trim().isNotEmpty;
    final String sampleName = state.items.isEmpty
        ? ''
        : state.items.first.item.displayName;
    final String sampleStem = sampleName.isEmpty ? '' : importStem(sampleName);
    final String sampleExt = sampleName.isEmpty
        ? ''
        : importExtension(sampleName);
    final String collectionLabel =
        '分库名称${state.libraryRoot.trim().isNotEmpty ? '（总库下新建文件夹）' : '（需先在设置里配置总库）'}';

    return SizedBox(
      width: 236,
      child: ColoredBox(
        color: tea.surface,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '待入库清单',
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                  color: tea.textSecondary,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '图片 ${state.imageCount} 张',
                key: const ValueKey<String>('import-image-count'),
                style: teaTextStyle(
                  context,
                  fontSize: 13,
                  color: tea.text,
                  height: 1.45,
                ),
              ),
              Text(
                '视频 ${state.videoCount} 个',
                key: const ValueKey<String>('import-video-count'),
                style: teaTextStyle(
                  context,
                  fontSize: 13,
                  color: tea.text,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '共 ${state.items.length} 项 · ${formatImportSize(state.totalSize)}',
                key: const ValueKey<String>('import-total-stats'),
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.textSecondary,
                  height: 1.4,
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1, thickness: 1, color: tea.hairline),
              ),
              Text(
                collectionLabel,
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.textSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 6),
              TeaInput(
                key: const ValueKey<String>('import-collection-input'),
                initialValue: state.draft.collection,
                hintText: '如：旅行',
                enabled: canEdit,
                semanticLabel: '分库名称',
                onChanged: (String value) =>
                    unawaited(_onCollectionChanged(value)),
              ),
              const SizedBox(height: 12),
              RenameBuilder(
                value: state.draft.renamePattern,
                onChange: (String value) => unawaited(_onRenameChanged(value)),
                disabled: !canEdit,
                collection: state.draft.collection.trim(),
                sampleStem: sampleStem,
                sampleExt: sampleExt,
                preview: _renamePreviewCallback,
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '记住这个目录（下次不用重新选择）',
                          style: teaTextStyle(
                            context,
                            fontSize: 11.5,
                            color: tea.textSecondary,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '只读，可随时在设置里撤销。',
                          style: teaTextStyle(
                            context,
                            fontSize: 10.5,
                            color: tea.textTertiary,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  TeaSwitch(
                    key: const ValueKey<String>('import-remember-switch'),
                    value: _rememberDirectory,
                    enabled: !busy && !state.loading,
                    semanticLabel: '记住这个目录（下次不用重新选择）',
                    onChanged: (bool value) =>
                        setState(() => _rememberDirectory = value),
                  ),
                ],
              ),
              if (state.rememberedGrants.isNotEmpty) ...<Widget>[
                const SizedBox(height: 12),
                Text(
                  '已记住的目录',
                  style: teaTextStyle(
                    context,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: tea.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 6),
                for (final DirectoryGrant grant in state.rememberedGrants)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Tooltip(
                      message: grant.available
                          ? '${grant.displayPath}（只读；可在设置里撤销）'
                          : '目录已被移动、删除或更换了总库，需要重新选择',
                      child: TeaButton(
                        key: ValueKey<String>(
                          'import-remembered-${grant.grantRef}',
                        ),
                        label: grant.available
                            ? grant.displayName
                            : '${grant.displayName}（已不可用）',
                        variant: TeaButtonVariant.ghost,
                        size: TeaButtonSize.small,
                        expand: true,
                        onPressed: grant.available && !busy
                            ? () => unawaited(
                                _run(
                                  () => _notifier.prepareRememberedDirectory(
                                    grant.grantRef,
                                  ),
                                ),
                              )
                            : null,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContentColumn(
    BuildContext context,
    ImportWorkbenchState state,
    TeaThemeExtension tea,
  ) {
    final List<Widget> banners = _buildTopBanners(context, state, tea);
    final List<String> visibleOps = state.visibleOperationRefs;
    final String? latestRef = visibleOps.isEmpty ? null : visibleOps.first;
    final OperationSnapshot? latestOperation = latestRef == null
        ? null
        : state.operations[latestRef];
    final List<String> olderRefs = visibleOps.length > 1
        ? visibleOps.sublist(1)
        : const <String>[];

    final List<Widget> mainChildren = <Widget>[
      if (banners.isNotEmpty) ...<Widget>[
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: banners,
        ),
        const SizedBox(height: 12),
      ],
      if (state.draft.warnings.isNotEmpty) ...<Widget>[
        _buildWarnings(context, state, tea),
        const SizedBox(height: 12),
      ],
      if (state.loading && !state.initialized) ...<Widget>[
        const SizedBox(height: 60),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: tea.accent,
                  backgroundColor: tea.surfaceHover,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '正在恢复入库工作台…',
                key: const ValueKey<String>('import-loading-label'),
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
      ] else ...<Widget>[
        if (latestRef != null && latestOperation != null) ...<Widget>[
          ImportOutcomeCard(
            key: const ValueKey<String>('import-outcome'),
            operation: latestOperation,
            result: state.operationResults[latestRef],
            resultError: state.operationResultErrors[latestRef],
            resultLoading: state.operationResultLoading.contains(latestRef),
            collection: state.draft.collection,
            libraryRoot: state.libraryRoot,
            onRetryResult: () => unawaited(
              _notifier.loadOperationResult(
                latestRef,
                revision: latestOperation.revision,
              ),
            ),
            onResume: () => unawaited(_notifier.resumeOperation(latestRef)),
            onCancel: () => unawaited(_notifier.cancelOperation(latestRef)),
            onHandoff: () => unawaited(_doHandoffOperation(latestRef)),
            onOpenLibrary: widget.onOpenLibrary,
          ),
          const SizedBox(height: 12),
        ],
        if (state.items.isNotEmpty)
          _buildPendingSection(context, state, tea)
        else
          _buildDropZone(context, state, tea),
        if (olderRefs.isNotEmpty) ...<Widget>[
          const SizedBox(height: 14),
          Text(
            '历史入库操作',
            style: teaTextStyle(
              context,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: tea.textSecondary,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 6),
          for (final String ref in olderRefs)
            if (state.operations[ref] != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: ImportOutcomeCard(
                  key: ValueKey<String>('import-history-$ref'),
                  operation: state.operations[ref]!,
                  result: state.operationResults[ref],
                  resultError: state.operationResultErrors[ref],
                  resultLoading: state.operationResultLoading.contains(ref),
                  collection: state.draft.collection,
                  libraryRoot: state.libraryRoot,
                  compact: true,
                  keyPrefix: 'import-history',
                  onRetryResult: () => unawaited(
                    _notifier.loadOperationResult(
                      ref,
                      revision: state.operations[ref]!.revision,
                    ),
                  ),
                  onResume: () => unawaited(_notifier.resumeOperation(ref)),
                  onCancel: () => unawaited(_notifier.cancelOperation(ref)),
                  onHandoff: () => unawaited(_doHandoffOperation(ref)),
                ),
              ),
        ],
      ],
    ];

    final OperationSnapshot? activeOperation = state.activeOperations.isEmpty
        ? null
        : state.activeOperations.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: mainChildren,
            ),
          ),
        ),
        _buildHandoffStrip(context, state, tea),
        ImportActionBar(
          count: state.items.length,
          preparing: state.preparing,
          submitting: state.submitting,
          activeOperation: activeOperation,
          submissionUncertain: state.submissionUncertain,
          canClear:
              !state.busy &&
              state.draft.pendingPlans.isNotEmpty &&
              !state.loading &&
              !state.preparing,
          canStart: state.canStartImport,
          onStart: () => unawaited(_onStartPressed()),
          onClear: () => unawaited(
            _run(() async {
              await _notifier.clearPendingPlans();
            }),
          ),
          onCancelPrepare: () => unawaited(_run(_notifier.cancelPreparation)),
          onCancelOperation: activeOperation == null
              ? () {}
              : () => unawaited(
                  _run(
                    () =>
                        _notifier.cancelOperation(activeOperation.operationId),
                  ),
                ),
          onRetryUncertain: () => unawaited(
            _run(() async {
              await _notifier.retryUncertainSubmission();
            }),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildTopBanners(
    BuildContext context,
    ImportWorkbenchState state,
    TeaThemeExtension tea,
  ) {
    final List<Widget> banners = <Widget>[];
    void add(Widget banner) {
      if (banners.isNotEmpty) banners.add(const SizedBox(height: 8));
      banners.add(banner);
    }

    if (!state.settingsLoaded) {
      add(
        const TeaBanner(
          key: ValueKey<String>('import-settings-loading'),
          message: '正在读取设置，请稍候。',
        ),
      );
    } else if (state.settingsError != null && state.settingsError!.isNotEmpty) {
      add(
        TeaBanner(
          key: const ValueKey<String>('import-settings-error'),
          tone: TeaBannerTone.danger,
          message: '设置读取失败：${state.settingsError}',
          actionLabel: '重试',
          onAction: () => unawaited(_notifier.refreshSettings()),
        ),
      );
    } else if (state.libraryRoot.trim().isEmpty) {
      add(
        TeaBanner(
          key: const ValueKey<String>('import-library-root-missing'),
          tone: TeaBannerTone.status,
          message: '请先设置素材总库位置，再选择或导入文件。',
          actionLabel: widget.onOpenSettings == null ? null : '前往设置',
          onAction: widget.onOpenSettings,
        ),
      );
    }

    if (_dragOver) {
      add(
        const TeaBanner(
          key: ValueKey<String>('import-drop-hover-hint'),
          message: '松开鼠标，将文件加入待入库清单（只预检，不入库）。',
        ),
      );
    }

    if (state.submissionUncertain) {
      add(
        TeaBanner(
          key: const ValueKey<String>('import-uncertain-banner'),
          tone: TeaBannerTone.status,
          title: '受理结果未确认',
          message: '上一次提交的受理结果尚未确认，已保留提交标识；重试会核对同一受理，不会重复入库。',
          actionLabel: state.submitting ? null : '重试并核对受理',
          onAction: state.submitting
              ? null
              : () => unawaited(
                  _run(() async {
                    await _notifier.retryUncertainSubmission();
                  }),
                ),
        ),
      );
    }

    final String? error = state.errorMessage ?? _localError;
    if (error != null && error.trim().isNotEmpty) {
      add(
        TeaBanner(
          key: const ValueKey<String>('import-error-banner'),
          tone: TeaBannerTone.danger,
          message: error,
          onDismiss: () {
            _notifier.clearError();
            if (_localError != null) setState(() => _localError = null);
          },
        ),
      );
    }

    if (state.planErrors.isNotEmpty) {
      final String first = state.planErrors.values.first;
      add(
        TeaBanner(
          key: const ValueKey<String>('import-plan-error-banner'),
          tone: TeaBannerTone.danger,
          title: '部分待入库计划无法恢复',
          message: state.planErrors.length == 1
              ? first
              : '$first（另有 ${state.planErrors.length - 1} 份计划读取失败）',
        ),
      );
    }

    final ImportHandoff? handoff = state.lastHandoff;
    if (handoff != null) {
      add(
        TeaBanner(
          key: const ValueKey<String>('import-handoff-banner'),
          tone: TeaBannerTone.success,
          title: '已交给助手',
          message:
              '${handoff.kind == 'plan' ? '待确认计划' : '入库操作'} ${handoff.reference} 已关联到工作台会话 ${handoff.conversationRef}。',
          actionLabel: widget.onOpenAssistant == null ? null : '前往助手',
          onAction: widget.onOpenAssistant == null
              ? null
              : () => widget.onOpenAssistant!(handoff.conversationRef),
        ),
      );
    }
    return banners;
  }

  Widget _buildWarnings(
    BuildContext context,
    ImportWorkbenchState state,
    TeaThemeExtension tea,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(Icons.warning_amber_outlined, size: 15, color: tea.status),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '扫描时跳过或遇到 ${state.draft.warnings.length} 项，请确认后再入库。',
                key: const ValueKey<String>('import-warnings-summary'),
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.status,
                  height: 1.4,
                ),
              ),
            ),
            TeaButton(
              key: const ValueKey<String>('import-warnings-toggle'),
              label: _showWarnings ? '收起扫描提示' : '查看扫描提示',
              variant: TeaButtonVariant.ghost,
              size: TeaButtonSize.small,
              onPressed: () => setState(() => _showWarnings = !_showWarnings),
            ),
          ],
        ),
        if (_showWarnings) ...<Widget>[
          const SizedBox(height: 6),
          Container(
            constraints: const BoxConstraints(maxHeight: 128),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: tea.surfaceRaised,
              borderRadius: BorderRadius.circular(tea.radiusControl),
              border: Border.all(color: tea.border, width: 1),
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final String warning in state.draft.warnings)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 1.5),
                      child: Text(
                        warning,
                        style: teaTextStyle(
                          context,
                          fontSize: 11,
                          color: tea.textSecondary,
                          height: 1.4,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPendingSection(
    BuildContext context,
    ImportWorkbenchState state,
    TeaThemeExtension tea,
  ) {
    final bool busy = state.operationInProgress || state.submitting;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (state.unsupportedCount > 0) ...<Widget>[
          TeaBanner(
            key: const ValueKey<String>('import-unsupported-banner'),
            tone: TeaBannerTone.danger,
            title: '有文件无法生成缩略图',
            message: '${state.unsupportedCount} 个文件无法解析入库缩略图，当前禁止入库；请剔除后再继续。',
            actionLabel: busy ? null : '处理',
            onAction: busy ? null : () => unawaited(_showUnsupportedDialog()),
          ),
          const SizedBox(height: 10),
        ],
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '待入库清单（${state.items.length}）',
                style: teaTextStyle(
                  context,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: tea.text,
                  height: 1.3,
                ),
              ),
            ),
            if (!busy) ...<Widget>[
              TeaButton(
                key: const ValueKey<String>('import-add-files'),
                label: '添加文件',
                variant: TeaButtonVariant.ghost,
                size: TeaButtonSize.small,
                icon: Icons.add,
                onPressed: () => unawaited(_run(_notifier.pickAndPrepareFiles)),
              ),
              const SizedBox(width: 4),
              TeaButton(
                key: const ValueKey<String>('import-add-folder'),
                label: '添加文件夹',
                variant: TeaButtonVariant.ghost,
                size: TeaButtonSize.small,
                icon: Icons.create_new_folder_outlined,
                onPressed: () => unawaited(
                  _run(
                    () => _notifier.pickAndPrepareDirectory(
                      remembered: _rememberDirectory,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        ImportPendingList(
          items: state.items,
          busy: busy,
          onRemove: (PendingImportItem pending) => unawaited(
            _run(() async {
              await _notifier.removeItem(pending.planRef, pending.item.itemRef);
            }),
          ),
        ),
      ],
    );
  }

  Widget _buildDropZone(
    BuildContext context,
    ImportWorkbenchState state,
    TeaThemeExtension tea,
  ) {
    final bool busy = state.operationInProgress || state.submitting;
    final bool hasOperation = state.visibleOperationRefs.isNotEmpty;
    return CustomPaint(
      key: const ValueKey<String>('import-drop-zone'),
      painter: _DashedBorderPainter(
        color: _dragOver ? tea.accent : tea.borderStrong,
        radius: tea.radiusCard,
        strokeWidth: _dragOver ? 2 : 1.4,
      ),
      child: Container(
        constraints: const BoxConstraints(minHeight: 240),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        decoration: BoxDecoration(
          color: _dragOver ? tea.surfaceRaised : tea.surface,
          borderRadius: BorderRadius.circular(tea.radiusCard),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(
              Icons.cloud_upload_outlined,
              size: 34,
              color: _dragOver ? tea.accent : tea.textTertiary,
            ),
            const SizedBox(height: 10),
            Text(
              _dragOver
                  ? '松开鼠标，先预检这批文件'
                  : (hasOperation ? '继续拖入图片 / 视频' : '把图片 / 视频拖到这里'),
              key: const ValueKey<String>('import-drop-zone-title'),
              textAlign: TextAlign.center,
              style: teaTextStyle(
                context,
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: tea.text,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _dragOver
                  ? '拖入只做预检，生成清单后还需要你确认才会入库。'
                  : '支持文件夹递归，先入清单再确认；重复文件按内容识别，不会覆盖原素材。',
              textAlign: TextAlign.center,
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: <Widget>[
                TeaButton(
                  key: const ValueKey<String>('import-pick-files'),
                  label: '选择文件…',
                  variant: TeaButtonVariant.primary,
                  onPressed: busy
                      ? null
                      : () => unawaited(_run(_notifier.pickAndPrepareFiles)),
                ),
                TeaButton(
                  key: const ValueKey<String>('import-pick-folder'),
                  label: '选择文件夹…',
                  onPressed: busy
                      ? null
                      : () => unawaited(
                          _run(
                            () => _notifier.pickAndPrepareDirectory(
                              remembered: _rememberDirectory,
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHandoffStrip(
    BuildContext context,
    ImportWorkbenchState state,
    TeaThemeExtension tea,
  ) {
    final List<PendingPlanEntry> entries = state.draft.pendingPlans;
    if (entries.isEmpty) return const SizedBox.shrink();
    final bool single = entries.length == 1;
    final PendingPlanEntry first = entries.first;
    final ImportPlan? firstPlan = single ? state.plans[first.planRef] : null;
    final bool canHandoffSingle = single && firstPlan != null;
    final bool canHandoffMultiple = !single;
    final String summary = single
        ? _pendingEntryLabel(state, first)
        : '${entries.length} 份待确认计划';

    return Container(
      key: const ValueKey<String>('import-pending-handoff-strip'),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      decoration: BoxDecoration(
        color: tea.surface,
        border: Border(top: BorderSide(color: tea.hairline, width: 1)),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.assignment_outlined, size: 14, color: tea.textTertiary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              summary,
              key: const ValueKey<String>('import-pending-summary'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                color: state.planErrors[first.planRef] != null && single
                    ? tea.danger
                    : tea.textSecondary,
                height: 1.4,
              ),
            ),
          ),
          if (canHandoffSingle || canHandoffMultiple) ...<Widget>[
            const SizedBox(width: 8),
            TeaButton(
              key: const ValueKey<String>('import-handoff-plan'),
              label: single ? '交给助手' : '交给助手（${entries.length} 份待确认计划）',
              size: TeaButtonSize.small,
              onPressed: state.loading || state.submitting
                  ? null
                  : () {
                      if (canHandoffSingle) {
                        unawaited(_doHandoffPlan(first.planRef));
                      } else {
                        unawaited(_showHandoffDialog());
                      }
                    },
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 76,
            child: Text(
              label,
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.4,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: teaTextStyle(
                context,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: tea.text,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({
    required this.color,
    required this.radius,
    this.strokeWidth = 1.4,
  });

  static const double _dashLength = 6;
  static const double _gapLength = 4;

  final Color color;
  final double radius;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    final Path path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset(strokeWidth / 2, strokeWidth / 2) &
              Size(
                math.max(0, size.width - strokeWidth),
                math.max(0, size.height - strokeWidth),
              ),
          Radius.circular(radius),
        ),
      );
    for (final ui.PathMetric metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final double end = math.min(distance + _dashLength, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += _dashLength + _gapLength;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.radius != radius ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}
