import 'dart:async';
import 'dart:io' show File;

import 'package:flutter/services.dart'
    show KeyDownEvent, KeyEvent, LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart'
    show BridgeEvent;
import 'package:teacell_ai_media_manager/core/contracts/platform_capabilities.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import '../../app/widgets/tea_back_button.dart';
import '../viewer/viewer.dart' show viewerLauncherProvider;
import 'super_search_condition_dialog.dart';
import 'super_search_controller.dart';
import 'super_search_diagnostics.dart';
import 'super_search_models.dart';
import 'super_search_plan.dart';

/// 超级搜索页（W2-D）：三区条件、AI 自然语言解析、零结果诊断与结果网格。
///
/// 与普通素材库完全隔离：只读写 `superSearchControllerProvider` 与
/// `uiPrefs` 的 `superSearchPlan` / `superSearchRecentFields`，从不触碰
/// `libraryControllerProvider` / `librarySelectionProvider`。
/// 空条件等价全库浏览（C-16）；优先区只调顺序不淘汰（C-15）。
class SuperSearchPage extends ConsumerStatefulWidget {
  const SuperSearchPage({
    super.key,
    required this.capabilities,
    required this.onBack,
    this.onOpenSettings,
  });

  final PlatformCapabilities capabilities;
  final VoidCallback onBack;

  /// AI 未配置（NOT_FOUND）提示里的「前往设置」落点；为空时不渲染该按钮。
  final VoidCallback? onOpenSettings;

  @override
  ConsumerState<SuperSearchPage> createState() => _SuperSearchPageState();
}

class _SuperSearchPageState extends ConsumerState<SuperSearchPage> {
  final TextEditingController _aiController = TextEditingController();
  final FocusNode _aiFocusNode = FocusNode(debugLabel: 'super-search-ai');
  StreamSubscription<BridgeEvent>? _progressSubscription;
  bool _appendMode = false;
  String? _inputError;

  @override
  void initState() {
    super.initState();
    // 控制器属于外层 ProviderScope，不随页面卸载而销毁；先同步取到再在
    // 微任务里初始化，避免页面快速切走时微任务访问已停用的 widget ref。
    final SuperSearchController controller = ref.read(
      superSearchControllerProvider.notifier,
    );
    Future<void>.microtask(() => unawaited(controller.initialize()));
    final EventBus bus = ref.read(eventBusProvider);
    unawaited(bus.start());
    _progressSubscription = bus
        .channel(EventChannels.superSearchProgress)
        .listen((BridgeEvent event) {
          if (!mounted) return;
          ref
              .read(superSearchControllerProvider.notifier)
              .handleProgressEvent(event.payload);
        });
  }

  @override
  void dispose() {
    unawaited(_progressSubscription?.cancel());
    _progressSubscription = null;
    _aiController.dispose();
    _aiFocusNode.dispose();
    super.dispose();
  }

  void _submitAi() {
    if (ref.read(superSearchControllerProvider).aiLoading) return;
    final String text = _aiController.text.trim();
    if (text.isEmpty) {
      setState(() {
        _inputError = '请输入想找的素材描述。';
      });
      return;
    }
    if (text.runes.length > superSearchMaxAiInputLength) {
      setState(() {
        _inputError =
            '查询内容过长（${text.runes.length} 字），请不超过 $superSearchMaxAiInputLength 字。';
      });
      return;
    }
    setState(() {
      _inputError = null;
    });
    unawaited(
      ref
          .read(superSearchControllerProvider.notifier)
          .runAiParse(text, append: _appendMode),
    );
  }

  Future<void> _openAddDialog(SuperSearchZone zone) async {
    final SuperSearchAddedCondition? added =
        await showTeaDialog<SuperSearchAddedCondition>(
          context: context,
          builder: (BuildContext dialogContext) =>
              SuperSearchConditionDialog(zone: zone),
        );
    if (added == null || !mounted) return;
    final SuperSearchController controller = ref.read(
      superSearchControllerProvider.notifier,
    );
    switch (zone) {
      case SuperSearchZone.filter:
        controller.addMust(added.leaf, recentField: added.fieldKey);
      case SuperSearchZone.should:
        controller.addShould(added.leaf, recentField: added.fieldKey);
      case SuperSearchZone.mustNot:
        // 排除区始终以正条件进入 mustNot AST（由 AST 顶层的 OR/AND 表达两态），
        // 不在 UI 侧做双重否定。
        controller.addExclude(added.leaf, recentField: added.fieldKey);
    }
  }

  void _openViewer(SuperSearchState state, int index) {
    if (index < 0 || index >= state.items.length) return;
    final SuperSearchAsset asset = state.items[index];
    final List<int> ordered = state.items
        .map((SuperSearchAsset item) => item.id)
        .toList(growable: false);
    unawaited(
      ref
          .read(viewerLauncherProvider)
          .open(
            assetId: asset.id,
            orderedAssetIds: ordered,
            startIndex: index,
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final SuperSearchState state = ref.watch(superSearchControllerProvider);
    final SuperSearchController controller = ref.read(
      superSearchControllerProvider.notifier,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildHeader(context, tea),
        Expanded(
          child: SingleChildScrollView(
            key: const ValueKey<String>('super-search-scroll'),
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1500),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _buildAiSection(context, tea, state, controller),
                    if (state.preferenceWarning != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: TeaBanner(
                          key: const ValueKey<String>(
                            'super-search-preference-warning',
                          ),
                          message: state.preferenceWarning!,
                          tone: TeaBannerTone.status,
                          onDismiss: controller.dismissPreferenceWarning,
                        ),
                      ),
                    if (state.executionWarnings.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: TeaBanner(
                          key: const ValueKey<String>(
                            'super-search-execution-warnings',
                          ),
                          title: '搜索执行提示',
                          message: state.executionWarnings
                              .map(
                                (SearchWarningModel w) => w.displayText,
                              )
                              .join('\n'),
                          tone: TeaBannerTone.status,
                        ),
                      ),
                    const SizedBox(height: 12),
                    _buildSummaryRow(context, tea, state, controller),
                    const SizedBox(height: 10),
                    _buildZone(
                      context,
                      tea,
                      state,
                      controller,
                      SuperSearchZone.filter,
                      '所有必须条件都要满足（AND）；任一不满足的素材会被淘汰。',
                    ),
                    const SizedBox(height: 10),
                    _buildZone(
                      context,
                      tea,
                      state,
                      controller,
                      SuperSearchZone.should,
                      '只影响排序，不淘汰结果；权重按位置自动分配（前高后低），最多 12 条。',
                    ),
                    const SizedBox(height: 10),
                    _buildZone(
                      context,
                      tea,
                      state,
                      controller,
                      SuperSearchZone.mustNot,
                      '排除命中条件的素材；可切换「命中任一即排除」或「全部命中才排除」。',
                    ),
                    const SizedBox(height: 14),
                    _buildResultsHeader(context, tea, state),
                    const SizedBox(height: 8),
                    _buildResultsBody(context, tea, state, controller),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeader(BuildContext context, TeaThemeExtension tea) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
      child: Row(
        children: <Widget>[
          TeaBackButton(
            key: const ValueKey<String>('super-search-back'),
            onPressed: widget.onBack,
          ),
          const SizedBox(width: 6),
          Text(
            '超级搜索',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: tea.text,
              height: 1.2,
            ),
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: tea.surface,
              border: Border.all(color: tea.border),
              borderRadius: BorderRadius.circular(tea.radiusControl),
            ),
            child: Text(
              widget.capabilities.superSearchShortcutLabel,
              style: TextStyle(
                fontSize: 11.5,
                color: tea.textTertiary,
                height: 1.2,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAiSection(
    BuildContext context,
    TeaThemeExtension tea,
    SuperSearchState state,
    SuperSearchController controller,
  ) {
    final bool loading = state.aiLoading;
    final bool canSubmit = !loading && _aiController.text.trim().isNotEmpty;
    final SuperSearchAiFailure? failure = state.aiError == null
        ? null
        : classifySuperSearchAiFailure(state.aiError!);
    final bool showProgress = loading || state.aiPhase == 'cancelling';
    final String? inputError = _inputError;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      decoration: BoxDecoration(
        color: tea.surfaceRaised,
        border: Border.all(color: tea.border),
        borderRadius: BorderRadius.circular(tea.radiusCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              SizedBox(
                width: 520,
                child: SearchInput(
                  key: const ValueKey<String>('super-search-ai-input'),
                  controller: _aiController,
                  focusNode: _aiFocusNode,
                  enabled: !loading,
                  hintText: '描述你想找的素材，例如：上个月拍的夜景人像，不要模糊的',
                  semanticLabel: '超级搜索自然语言输入',
                  onChanged: (_) {
                    if (_inputError != null) {
                      setState(() {
                        _inputError = null;
                      });
                    } else {
                      setState(() {});
                    }
                  },
                  onSubmitted: (_) => _submitAi(),
                ),
              ),
              TeaButton(
                key: const ValueKey<String>('super-search-ai-submit'),
                label: loading ? '解析中…' : 'AI 解析',
                variant: TeaButtonVariant.primary,
                size: TeaButtonSize.small,
                loading: loading,
                onPressed: canSubmit ? _submitAi : null,
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  TeaSwitch(
                    key: const ValueKey<String>('super-search-ai-append'),
                    value: _appendMode,
                    enabled: !loading,
                    semanticLabel: '追加到当前条件',
                    onChanged: loading
                        ? null
                        : (bool value) {
                            setState(() {
                              _appendMode = value;
                            });
                          },
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '追加到当前条件',
                    style: teaTextStyle(
                      context,
                      fontSize: 12,
                      color: tea.textSecondary,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (state.recentFields.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              '最近使用字段：${state.recentFields.map(superSearchFieldLabel).join(' · ')}',
              key: const ValueKey<String>('super-search-recent-fields'),
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                color: tea.textTertiary,
                height: 1.3,
              ),
            ),
          ],
          if (inputError != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              inputError,
              key: const ValueKey<String>('super-search-ai-input-error'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.danger,
                height: 1.4,
              ),
            ),
          ],
          if (showProgress) ...<Widget>[
            const SizedBox(height: 8),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: <Widget>[
                Text(
                  'AI ${superSearchPhaseLabel(state.aiPhase)} · 已用时 ${state.aiElapsedMs} 毫秒',
                  key: const ValueKey<String>('super-search-ai-progress'),
                  style: teaTextStyle(
                    context,
                    fontSize: 12,
                    color: tea.textSecondary,
                    height: 1.3,
                  ),
                ),
                TeaButton(
                  key: const ValueKey<String>('super-search-ai-cancel'),
                  label: '取消解析',
                  size: TeaButtonSize.small,
                  onPressed: loading ? () => unawaited(controller.cancelAi()) : null,
                ),
              ],
            ),
          ],
          if (failure != null && failure.isCancelled) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              '已取消，本次解析结果未应用。',
              key: const ValueKey<String>('super-search-ai-status'),
              style: teaTextStyle(
                context,
                fontSize: 12.5,
                color: tea.textSecondary,
                height: 1.4,
              ),
            ),
          ] else if (failure != null) ...<Widget>[
            const SizedBox(height: 10),
            Container(
              key: const ValueKey<String>('super-search-ai-error'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: tea.danger.withValues(alpha: 0.08),
                border: Border.all(color: tea.danger.withValues(alpha: 0.35)),
                borderRadius: BorderRadius.circular(tea.radiusControl),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Icon(Icons.error_outline, size: 16, color: tea.danger),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          failure.title,
                          style: teaTextStyle(
                            context,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: tea.danger,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    failure.detail,
                    key: const ValueKey<String>('super-search-ai-error-detail'),
                    style: teaTextStyle(
                      context,
                      fontSize: 12,
                      color: tea.textSecondary,
                      height: 1.5,
                    ),
                  ),
                  if (failure.canOfferRawSearch ||
                      (failure.kind == SuperSearchAiFailureKind.notConfigured &&
                          widget.onOpenSettings != null)) ...<Widget>[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: <Widget>[
                        if (failure.canOfferRawSearch)
                          TeaButton(
                            key: const ValueKey<String>(
                              'super-search-ai-raw-search',
                            ),
                            label: '按原文搜索',
                            size: TeaButtonSize.small,
                            onPressed: state.aiRawText.trim().isEmpty
                                ? null
                                : () {
                                    controller.applyRawKeywordSearch(
                                      state.aiRawText,
                                    );
                                    _aiController.text = state.aiRawText;
                                    setState(() {});
                                  },
                          ),
                        if (failure.kind ==
                                SuperSearchAiFailureKind.notConfigured &&
                            widget.onOpenSettings != null)
                          TeaButton(
                            key: const ValueKey<String>(
                              'super-search-ai-open-settings',
                            ),
                            label: '前往设置',
                            variant: TeaButtonVariant.primary,
                            size: TeaButtonSize.small,
                            onPressed: widget.onOpenSettings,
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ] else if (!loading && state.aiCancelled) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              '已取消，本次解析结果未应用。',
              key: const ValueKey<String>('super-search-ai-status'),
              style: teaTextStyle(
                context,
                fontSize: 12.5,
                color: tea.textSecondary,
                height: 1.4,
              ),
            ),
          ] else if (!loading && state.aiParseStatus != null) ...<Widget>[
            const SizedBox(height: 10),
            _buildAiStatus(context, tea, state),
          ],
          if (state.aiWarnings.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            for (int i = 0; i < state.aiWarnings.length; i++)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
                child: TeaBanner(
                  key: ValueKey<String>('super-search-ai-warning-$i'),
                  message: state.aiWarnings[i],
                  tone: TeaBannerTone.status,
                ),
              ),
          ],
          if (state.resolvedTags.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              '已识别标签：${state.resolvedTags.map((ResolvedTagModel t) => t.text).join('、')}',
              key: const ValueKey<String>('super-search-resolved-tags'),
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                color: tea.textSecondary,
                height: 1.3,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAiStatus(
    BuildContext context,
    TeaThemeExtension tea,
    SuperSearchState state,
  ) {
    final String status = state.aiParseStatus ?? 'full';
    final String explanation = state.aiExplanation.trim();
    if (status == 'keyword') {
      return Container(
        key: const ValueKey<String>('super-search-ai-status'),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: tea.statusSoft,
          border: Border.all(color: tea.status.withValues(alpha: 0.35)),
          borderRadius: BorderRadius.circular(tea.radiusControl),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '未能理解搜索条件，已按关键词搜索',
              style: teaTextStyle(
                context,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: tea.text,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              '已按关键词搜索：${state.aiRawText}${explanation.isEmpty ? '' : '（$explanation）'}',
              key: const ValueKey<String>('super-search-ai-keyword-text'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.45,
              ),
            ),
          ],
        ),
      );
    }
    final bool partial = status == 'partial';
    final String head = partial
        ? '部分条件未能准确理解，已按能识别的部分搜索'
        : (state.aiAppended ? '已把 AI 解析的条件追加到当前条件' : 'AI 已转换为下方条件');
    return Container(
      key: const ValueKey<String>('super-search-ai-status'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: partial ? tea.statusSoft : tea.surface,
        border: Border.all(
          color: partial
              ? tea.status.withValues(alpha: 0.35)
              : tea.border,
        ),
        borderRadius: BorderRadius.circular(tea.radiusControl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            head,
            key: const ValueKey<String>('super-search-ai-summary-title'),
            style: teaTextStyle(
              context,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: tea.text,
              height: 1.4,
            ),
          ),
          if (explanation.isNotEmpty) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              explanation,
              key: const ValueKey<String>('super-search-ai-explanation'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.45,
              ),
            ),
          ],
          if (partial && state.aiWarnings.isEmpty) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              '未能识别的部分已忽略；可查看下方条件并按需补充。',
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                color: tea.textTertiary,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSummaryRow(
    BuildContext context,
    TeaThemeExtension tea,
    SuperSearchState state,
    SuperSearchController controller,
  ) {
    final SuperSearchZoneCounts counts = state.counts;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      runSpacing: 6,
      children: <Widget>[
        Text(
          counts.summary,
          key: const ValueKey<String>('super-search-zone-summary'),
          style: teaTextStyle(
            context,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: tea.text,
            height: 1.3,
          ),
        ),
        _buildSortControl(context, tea, state, controller),
        TeaButton(
          key: const ValueKey<String>('super-search-clear-all'),
          label: '清除全部',
          size: TeaButtonSize.small,
          onPressed: controller.clearAll,
        ),
      ],
    );
  }

  Widget _buildSortControl(
    BuildContext context,
    TeaThemeExtension tea,
    SuperSearchState state,
    SuperSearchController controller,
  ) {
    final String sortBy = state.plan.sortBy;
    final String sortDir = state.plan.sortDir;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          '排序',
          style: teaTextStyle(
            context,
            fontSize: 12,
            color: tea.textSecondary,
            height: 1.3,
          ),
        ),
        const SizedBox(width: 6),
        PopupMenuButton<String>(
          key: const ValueKey<String>('super-search-sort-key'),
          tooltip: '选择排序字段',
          color: tea.surfaceRaised,
          onSelected: (String key) => controller.setSort(key, sortDir),
          itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
            for (final String key in superSearchSortKeys)
              PopupMenuItem<String>(
                value: key,
                child: Text(
                  superSearchSortLabel(key),
                  style: teaTextStyle(
                    context,
                    fontSize: 12.5,
                    color: tea.text,
                    height: 1.3,
                  ),
                ),
              ),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: tea.surface,
              border: Border.all(color: tea.border),
              borderRadius: BorderRadius.circular(tea.radiusControl),
            ),
            child: Text(
              '${superSearchSortLabel(sortBy)} ${sortDir == 'asc' ? '↑' : '↓'}',
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.text,
                height: 1.3,
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        TeaButton(
          key: const ValueKey<String>('super-search-sort-dir'),
          label: sortDir == 'desc' ? '降序' : '升序',
          size: TeaButtonSize.small,
          onPressed: () => controller.setSort(
            sortBy,
            sortDir == 'desc' ? 'asc' : 'desc',
          ),
        ),
      ],
    );
  }

  Widget _buildZone(
    BuildContext context,
    TeaThemeExtension tea,
    SuperSearchState state,
    SuperSearchController controller,
    SuperSearchZone zone,
    String hint,
  ) {
    final Map<int, String> tagNames = state.effectiveTagNames;
    final List<SuperSearchDiagnosisItem> zeroItems = state.zeroDiagnosisItems;
    final bool excludeAll =
        state.plan.excludeMode == SuperSearchExcludeMode.all;
    final List<Widget> rows = <Widget>[];
    if (zone == SuperSearchZone.should) {
      for (int i = 0; i < state.plan.should.length; i++) {
        final SuperSearchShouldClause clause = state.plan.should[i];
        rows.add(
          _ShouldRow(
            key: ValueKey<String>('super-search-condition-should-$i'),
            index: i,
            total: state.plan.should.length,
            label: clause.displayLabel(tagNames),
            weight: clause.weight,
            onUp: i > 0 ? () => controller.moveShould(i, -1) : null,
            onDown: i < state.plan.should.length - 1
                ? () => controller.moveShould(i, 1)
                : null,
            onRemove: () => controller.removeShould(i),
          ),
        );
      }
    } else {
      final List<SuperSearchExprLeaf> leaves = zone == SuperSearchZone.filter
          ? state.plan.mustLeaves
          : state.plan.excludeLeaves;
      for (int i = 0; i < leaves.length; i++) {
        final SuperSearchExprLeaf item = leaves[i];
        final String pathKey = _pathKey(item.path);
        final String label = item.negated
            ? '非 ${item.leaf.label(tagNames)}'
            : item.leaf.label(tagNames);
        final String display = zone == SuperSearchZone.mustNot
            ? '排除 $label'
            : label;
        SuperSearchDiagnosisItem? diag;
        for (final SuperSearchDiagnosisItem candidate in zeroItems) {
          if (candidate.zone == zone && _samePath(candidate.path, item.path)) {
            diag = candidate;
            break;
          }
        }
        rows.add(
          _ConditionRow(
            key: ValueKey<String>('super-search-condition-${zone.wire}-$i'),
            label: display,
            zone: zone,
            pathKey: pathKey,
            diagnostic: diag,
            onRemove: () => controller.removeAt(zone, item.path),
          ),
        );
      }
    }
    final String count = switch (zone) {
      SuperSearchZone.filter => '${state.counts.must} 条',
      SuperSearchZone.should => '${state.counts.should} 条',
      SuperSearchZone.mustNot => '${state.counts.exclude} 条',
    };
    return Container(
      key: ValueKey<String>('super-search-zone-${zone.wire}'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: tea.surface,
        border: Border.all(color: tea.border),
        borderRadius: BorderRadius.circular(tea.radiusCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              Text(
                '${zone.label}区',
                style: teaTextStyle(
                  context,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: tea.text,
                  height: 1.3,
                ),
              ),
              Text(
                count,
                key: ValueKey<String>('super-search-zone-count-${zone.wire}'),
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.textTertiary,
                  height: 1.3,
                ),
              ),
              TeaButton(
                key: ValueKey<String>('super-search-add-${zone.wire}'),
                label: '添加条件',
                size: TeaButtonSize.small,
                icon: Icons.add,
                onPressed: () => unawaited(_openAddDialog(zone)),
              ),
              if (zone == SuperSearchZone.mustNot)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    TeaSwitch(
                      key: const ValueKey<String>(
                        'super-search-exclude-all-toggle',
                      ),
                      value: excludeAll,
                      semanticLabel: '全部命中才排除',
                      onChanged: (bool value) => controller.setExcludeMode(
                        value
                            ? SuperSearchExcludeMode.all
                            : SuperSearchExcludeMode.any,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      state.plan.excludeMode.label,
                      key: const ValueKey<String>(
                        'super-search-exclude-mode-label',
                      ),
                      style: teaTextStyle(
                        context,
                        fontSize: 12,
                        color: tea.textSecondary,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            hint,
            style: teaTextStyle(
              context,
              fontSize: 11.5,
              color: tea.textTertiary,
              height: 1.4,
            ),
          ),
          if (rows.isEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              '还没有${zone.label}条件',
              key: ValueKey<String>('super-search-empty-zone-${zone.wire}'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textTertiary,
                height: 1.4,
              ),
            ),
          ] else ...<Widget>[
            const SizedBox(height: 6),
            for (int i = 0; i < rows.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(height: 6),
              rows[i],
            ],
          ],
          if (zone == SuperSearchZone.should &&
              state.counts.should >= SuperSearchPlanVersions.maxShouldClauses)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '优先条件已达上限 ${SuperSearchPlanVersions.maxShouldClauses} 条。',
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.status,
                  height: 1.4,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildResultsHeader(
    BuildContext context,
    TeaThemeExtension tea,
    SuperSearchState state,
  ) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      runSpacing: 4,
      children: <Widget>[
        Text(
          '结果 ${state.total} 项',
          key: const ValueKey<String>('super-search-result-count'),
          style: teaTextStyle(
            context,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: tea.text,
            height: 1.3,
          ),
        ),
        if (state.softOnly && !state.loading && state.total > 0)
          Text(
            '显示全部 ${state.total} 项，仅调整顺序',
            key: const ValueKey<String>('super-search-soft-only-note'),
            style: teaTextStyle(
              context,
              fontSize: 12,
              color: tea.textSecondary,
              height: 1.3,
            ),
          ),
        if (state.loading && state.items.isNotEmpty)
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: tea.accent,
            ),
          ),
      ],
    );
  }

  Widget _buildResultsBody(
    BuildContext context,
    TeaThemeExtension tea,
    SuperSearchState state,
    SuperSearchController controller,
  ) {
    final List<Widget> children = <Widget>[];
    if (state.listError != null) {
      children.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TeaBanner(
            key: const ValueKey<String>('super-search-list-error'),
            message: superSearchListErrorHint(state.listError!),
            tone: TeaBannerTone.danger,
            actionLabel: '重试',
            onAction: () => unawaited(controller.refresh()),
          ),
        ),
      );
    }
    if (state.loading && state.items.isEmpty) {
      children.add(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                key: const ValueKey<String>('super-search-loading'),
                strokeWidth: 2,
                color: tea.accent,
              ),
            ),
          ),
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    }
    if (!state.loading && state.listError == null && state.total == 0) {
      children.add(_buildZeroResult(context, tea, state, controller));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    }
    if (state.items.isNotEmpty) {
      children.add(
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            const double spacing = 10;
            final double width = constraints.maxWidth;
            final int columns = (width / 190).floor().clamp(2, 6);
            final double itemWidth =
                (width - spacing * (columns - 1)) / columns;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: <Widget>[
                for (int i = 0; i < state.items.length; i++)
                  SizedBox(
                    width: itemWidth,
                    child: _SuperSearchResultCard(
                      key: ValueKey<String>(
                        'super-search-card-${state.items[i].id}',
                      ),
                      asset: state.items[i],
                      onOpen: () => _openViewer(state, i),
                    ),
                  ),
              ],
            );
          },
        ),
      );
      if (state.hasMore) {
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Center(
              child: TeaButton(
                key: const ValueKey<String>('super-search-load-more'),
                label: state.loadingMore ? '加载中…' : '加载更多',
                size: TeaButtonSize.small,
                loading: state.loadingMore,
                onPressed: state.loadingMore
                    ? null
                    : () => unawaited(controller.loadMore()),
              ),
            ),
          ),
        );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _buildZeroResult(
    BuildContext context,
    TeaThemeExtension tea,
    SuperSearchState state,
    SuperSearchController controller,
  ) {
    if (state.planEmpty) {
      return Container(
        key: const ValueKey<String>('super-search-empty-library'),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: tea.surface,
          border: Border.all(color: tea.border),
          borderRadius: BorderRadius.circular(tea.radiusCard),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '素材库里还没有可浏览的素材',
              style: teaTextStyle(
                context,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: tea.text,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '空条件等价全库浏览；当前全库为 0 项。可先到「入库」导入素材，或添加条件后重试。',
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.5,
              ),
            ),
          ],
        ),
      );
    }
    final PlanDiagnosticsModel? diag = state.diagnostics;
    final List<SuperSearchDiagnosisItem> items = state.zeroDiagnosisItems;
    final List<ShouldDiagnosticModel> emptyShould =
        diag == null ? const <ShouldDiagnosticModel>[] : superSearchEmptyShouldHits(diag);
    return Container(
      key: const ValueKey<String>('super-search-zero-diagnosis'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tea.surfaceRaised,
        border: Border.all(color: tea.status.withValues(alpha: 0.4)),
        borderRadius: BorderRadius.circular(tea.radiusCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.search_off, size: 18, color: tea.status),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '没有符合条件的素材',
                  style: teaTextStyle(
                    context,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: tea.text,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (diag == null)
            Text(
              '暂未获取到诊断信息；可逐条移除条件或点「清除全部」后分步重试。',
              key: const ValueKey<String>('super-search-diagnosis-unavailable'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.5,
              ),
            )
          else if (items.isEmpty)
            Text(
              '未能定位单个肇事条件；可逐条移除或放宽条件后再试。',
              key: const ValueKey<String>('super-search-diagnosis-empty'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.5,
              ),
            )
          else ...<Widget>[
            Text(
              '诊断：以下条件导致结果为空，可移除或放宽：',
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 6),
            for (final SuperSearchDiagnosisItem item in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  key: ValueKey<String>(
                    'super-search-diagnosis-item-${item.zone.wire}-${_pathKey(item.path)}',
                  ),
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  decoration: BoxDecoration(
                    color: tea.surface,
                    border: Border.all(color: tea.border),
                    borderRadius: BorderRadius.circular(tea.radiusControl),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text(
                        '${item.zone.label}区 · ${item.label}',
                        key: ValueKey<String>(
                          'super-search-diagnosis-label-${item.zone.wire}-${_pathKey(item.path)}',
                        ),
                        style: teaTextStyle(
                          context,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: tea.text,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${item.message}。建议：${item.suggestion}',
                        key: ValueKey<String>(
                          'super-search-diagnosis-advice-${item.zone.wire}-${_pathKey(item.path)}',
                        ),
                        style: teaTextStyle(
                          context,
                          fontSize: 12,
                          color: tea.textSecondary,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TeaButton(
                          key: ValueKey<String>(
                            'super-search-diagnosis-remove-${item.zone.wire}-${_pathKey(item.path)}',
                          ),
                          label: '移除该条件',
                          size: TeaButtonSize.small,
                          onPressed: () =>
                              controller.removeAt(item.zone, item.path),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
          if (emptyShould.isNotEmpty) ...<Widget>[
            const SizedBox(height: 2),
            for (final ShouldDiagnosticModel item in emptyShould)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '优先项「${item.label}」未命中任何结果（优先区不影响结果总数）。',
                  key: ValueKey<String>(
                    'super-search-should-diag-${item.index}',
                  ),
                  style: teaTextStyle(
                    context,
                    fontSize: 11.5,
                    color: tea.textTertiary,
                    height: 1.45,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

String _pathKey(List<int> path) => path.isEmpty ? 'root' : path.join('.');

bool _samePath(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

class _ConditionRow extends StatelessWidget {
  const _ConditionRow({
    super.key,
    required this.label,
    required this.zone,
    required this.pathKey,
    required this.onRemove,
    this.diagnostic,
  });

  final String label;
  final SuperSearchZone zone;
  final String pathKey;
  final VoidCallback onRemove;
  final SuperSearchDiagnosisItem? diagnostic;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final SuperSearchDiagnosisItem? diag = diagnostic;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
      decoration: BoxDecoration(
        color: tea.surfaceRaised,
        border: Border.all(
          color: diag == null ? tea.border : tea.status.withValues(alpha: 0.5),
        ),
        borderRadius: BorderRadius.circular(tea.radiusControl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  label,
                  style: teaTextStyle(
                    context,
                    fontSize: 12.5,
                    color: tea.text,
                    height: 1.4,
                  ),
                ),
              ),
              TeaButton(
                key: ValueKey<String>(
                  'super-search-remove-${zone.wire}-$pathKey',
                ),
                label: '移除',
                size: TeaButtonSize.small,
                variant: TeaButtonVariant.ghost,
                onPressed: onRemove,
              ),
            ],
          ),
          if (diag != null)
            Padding(
              padding: const EdgeInsets.only(top: 2, right: 6),
              child: Text(
                '⚠ ${diag.message}，建议：${diag.suggestion}',
                key: ValueKey<String>(
                  'super-search-diag-note-${zone.wire}-$pathKey',
                ),
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.status,
                  height: 1.45,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ShouldRow extends StatelessWidget {
  const _ShouldRow({
    super.key,
    required this.index,
    required this.total,
    required this.label,
    required this.weight,
    required this.onUp,
    required this.onDown,
    required this.onRemove,
  });

  final int index;
  final int total;
  final String label;
  final double weight;
  final VoidCallback? onUp;
  final VoidCallback? onDown;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
      decoration: BoxDecoration(
        color: tea.surfaceRaised,
        border: Border.all(color: tea.border),
        borderRadius: BorderRadius.circular(tea.radiusControl),
      ),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 24,
            child: Text(
              '${index + 1}',
              key: ValueKey<String>('super-search-should-index-$index'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: tea.textSecondary,
                height: 1.3,
              ),
            ),
          ),
          Expanded(
            child: Text(
              label,
              style: teaTextStyle(
                context,
                fontSize: 12.5,
                color: tea.text,
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '权重 ${weight.toStringAsFixed(1)}',
            style: teaTextStyle(
              context,
              fontSize: 11,
              color: tea.textTertiary,
              height: 1.3,
            ),
          ),
          const SizedBox(width: 4),
          TeaButton(
            key: ValueKey<String>('super-search-should-up-$index'),
            label: '上移',
            size: TeaButtonSize.small,
            variant: TeaButtonVariant.ghost,
            onPressed: onUp,
          ),
          TeaButton(
            key: ValueKey<String>('super-search-should-down-$index'),
            label: '下移',
            size: TeaButtonSize.small,
            variant: TeaButtonVariant.ghost,
            onPressed: onDown,
          ),
          TeaButton(
            key: ValueKey<String>('super-search-remove-should-$index'),
            label: '移除',
            size: TeaButtonSize.small,
            variant: TeaButtonVariant.ghost,
            onPressed: onRemove,
          ),
        ],
      ),
    );
  }
}

class _SuperSearchResultCard extends StatelessWidget {
  const _SuperSearchResultCard({
    super.key,
    required this.asset,
    required this.onOpen,
  });

  final SuperSearchAsset asset;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final String filePath = asset.filePath;
    final Widget placeholder = Container(
      color: tea.surfaceHover,
      alignment: Alignment.center,
      child: Icon(
        asset.isVideo ? Icons.movie_outlined : Icons.image_outlined,
        size: 24,
        color: tea.textTertiary,
      ),
    );
    Widget thumbnail;
    if (filePath.isNotEmpty && File(filePath).existsSync()) {
      thumbnail = Image.file(
        File(filePath),
        fit: BoxFit.cover,
        errorBuilder:
            (BuildContext context, Object error, StackTrace? stackTrace) =>
                placeholder,
      );
    } else {
      thumbnail = placeholder;
    }
    return Semantics(
      button: true,
      label: '${asset.fileName}，双击或按 Enter 打开查看器',
      child: Focus(
        onKeyEvent: (FocusNode node, KeyEvent event) {
          if (event is KeyDownEvent &&
              (event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.numpadEnter ||
                  event.logicalKey == LogicalKeyboardKey.space)) {
            onOpen();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: Material(
          color: tea.surfaceRaised,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tea.radiusCard),
            side: BorderSide(color: tea.border),
          ),
          child: InkWell(
            onDoubleTap: onOpen,
            onTap: () {},
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                AspectRatio(aspectRatio: 4 / 3, child: thumbnail),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        asset.fileName.isEmpty ? '#${asset.id}' : asset.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: teaTextStyle(
                          context,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: tea.text,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              asset.metaLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: teaTextStyle(
                                context,
                                fontSize: 10.5,
                                color: tea.textTertiary,
                                height: 1.3,
                              ),
                            ),
                          ),
                          if (asset.rating > 0) ...<Widget>[
                            Icon(Icons.star, size: 12, color: tea.rating),
                            Text(
                              '${asset.rating}',
                              style: teaTextStyle(
                                context,
                                fontSize: 10.5,
                                color: tea.textSecondary,
                                height: 1.3,
                              ),
                            ),
                          ],
                          if (asset.favorite) ...<Widget>[
                            const SizedBox(width: 4),
                            Icon(Icons.favorite, size: 12, color: tea.danger),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
