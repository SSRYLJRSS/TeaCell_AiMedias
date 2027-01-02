import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/ai_tagging/ai_tagging_models.dart'
    show AiSuggestion;
import 'package:teacell_ai_media_manager/features/ai_tagging/ai_tagging_notifier.dart';
import 'package:teacell_ai_media_manager/features/import/import_workbench_notifier.dart';

import '../../plans/plan_card.dart' show planActionErrorText;

String importWorkbenchPhaseLabel(ImportWorkbenchPhase phase) {
  switch (phase) {
    case ImportWorkbenchPhase.idle:
      return '未开始';
    case ImportWorkbenchPhase.preparing:
      return '正在准备预检';
    case ImportWorkbenchPhase.ready:
      return '计划待确认';
    case ImportWorkbenchPhase.submitting:
      return '正在提交';
    case ImportWorkbenchPhase.submitted:
      return '已提交';
    case ImportWorkbenchPhase.error:
      return '出错';
  }
}

String aiTaggingPhaseLabel(AiTaggingPhase phase) {
  switch (phase) {
    case AiTaggingPhase.idle:
      return '空闲';
    case AiTaggingPhase.starting:
      return '正在开始';
    case AiTaggingPhase.running:
      return '正在打标';
    case AiTaggingPhase.cancelling:
      return '正在取消';
    case AiTaggingPhase.done:
      return '已完成';
    case AiTaggingPhase.error:
      return '出错';
  }
}

/// Right-panel workbench summary: purely reads the shared W2-C import
/// workbench and W3-C AI tagging providers/contracts and invokes their own
/// actions; it never defines a second state or auto-initializes anything.
class AssistantWorkbenchTab extends ConsumerStatefulWidget {
  const AssistantWorkbenchTab({
    super.key,
    required this.conversationRef,
  });

  final String? conversationRef;

  @override
  ConsumerState<AssistantWorkbenchTab> createState() =>
      _AssistantWorkbenchTabState();
}

class _AssistantWorkbenchTabState extends ConsumerState<AssistantWorkbenchTab> {
  bool _busy = false;
  String? _error;

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = planActionErrorText(error);
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final ImportWorkbenchSnapshot importSnapshot = ref.watch(
      importWorkbenchSnapshotProvider,
    );
    final AiTaggingSnapshot taggingSnapshot = ref.watch(
      aiTaggingSnapshotProvider,
    );
    final AiTaggingState taggingState = ref.watch(aiTaggingProvider);
    final List<AiSuggestion> pendingSuggestions = <AiSuggestion>[
      for (final AiSuggestion suggestion in taggingState.suggestions)
        if (suggestion.status == 'pending') suggestion,
    ];
    final TextStyle secondary = teaTextStyle(
      context,
      fontSize: 11,
      color: tea.textSecondary,
      height: 1.45,
    );
    final TextStyle titleStyle = teaTextStyle(
      context,
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: tea.text,
      height: 1.35,
    );

    final String scopeLabel;
    if (importSnapshot.conversationRef == null) {
      scopeLabel = '独立工作台';
    } else if (importSnapshot.conversationRef == widget.conversationRef) {
      scopeLabel = '本对话';
    } else {
      scopeLabel = '其他对话：${importSnapshot.conversationRef}';
    }

    return SingleChildScrollView(
      key: const Key('workbench-tab'),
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
                  key: const Key('workbench-action-error'),
                  style: teaTextStyle(
                    context,
                    fontSize: 12,
                    color: tea.danger,
                    height: 1.4,
                  ),
                ),
              ),
            ),
          Container(
            key: const Key('workbench-import-section'),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: tea.surfaceRaised,
              borderRadius: BorderRadius.circular(tea.radiusCard),
              border: Border.all(color: tea.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('入库工作台（共享独立工作台状态）', style: titleStyle),
                const SizedBox(height: 4),
                Text(
                  '阶段：${importWorkbenchPhaseLabel(importSnapshot.phase)}',
                  key: const Key('workbench-import-phase'),
                  style: secondary,
                ),
                Text(
                  '作用域：$scopeLabel',
                  key: const Key('workbench-import-scope'),
                  style: secondary,
                ),
                Text(
                  '待确认计划：${importSnapshot.pendingPlanRefs.length} 份',
                  key: const Key('workbench-import-pending'),
                  style: secondary,
                ),
                for (final String planRef
                    in importSnapshot.pendingPlanRefs.take(3))
                  Text('- $planRef', style: secondary),
                if (importSnapshot.activeOperationRef != null)
                  Text(
                    '进行中的任务：${importSnapshot.activeOperationRef}',
                    key: const Key('workbench-import-operation'),
                    style: secondary,
                  ),
                if (importSnapshot.errorMessage != null)
                  Text(
                    importSnapshot.errorMessage!,
                    key: const Key('workbench-import-error'),
                    style: teaTextStyle(
                      context,
                      fontSize: 11,
                      color: tea.danger,
                      height: 1.4,
                    ),
                  ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    TeaButton(
                      key: const Key('workbench-import-initialize'),
                      label: '初始化入库工作台',
                      variant: TeaButtonVariant.secondary,
                      size: TeaButtonSize.small,
                      onPressed: _busy
                          ? null
                          : () => _run(
                              () => ref
                                  .read(importWorkbenchContractProvider)
                                  .initialize(),
                            ),
                    ),
                    TeaButton(
                      key: const Key('workbench-import-switch'),
                      label: '切换到本对话',
                      variant: TeaButtonVariant.ghost,
                      size: TeaButtonSize.small,
                      onPressed: _busy || widget.conversationRef == null
                          ? null
                          : () => _run(
                              () => ref
                                  .read(importWorkbenchContractProvider)
                                  .switchConversation(widget.conversationRef),
                            ),
                    ),
                    TeaButton(
                      key: const Key('workbench-import-independent'),
                      label: '切换回独立工作台',
                      variant: TeaButtonVariant.ghost,
                      size: TeaButtonSize.small,
                      onPressed: _busy
                          ? null
                          : () => _run(
                              () => ref
                                  .read(importWorkbenchContractProvider)
                                  .switchConversation(null),
                            ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '入库确认、取消与恢复仍在入库页单独完成；本面板不代批、不自动入库。',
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
          const SizedBox(height: 10),
          Container(
            key: const Key('workbench-tagging-section'),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: tea.surfaceRaised,
              borderRadius: BorderRadius.circular(tea.radiusCard),
              border: Border.all(color: tea.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text('AI 打标（共享标签审核状态）', style: titleStyle),
                const SizedBox(height: 4),
                Text(
                  '阶段：${aiTaggingPhaseLabel(taggingSnapshot.phase)}',
                  key: const Key('workbench-tagging-phase'),
                  style: secondary,
                ),
                Text(
                  '已处理 ${taggingSnapshot.processed} / ${taggingSnapshot.total}',
                  key: const Key('workbench-tagging-progress'),
                  style: secondary,
                ),
                if (taggingSnapshot.errorMessage != null)
                  Text(
                    taggingSnapshot.errorMessage!,
                    key: const Key('workbench-tagging-error'),
                    style: teaTextStyle(
                      context,
                      fontSize: 11,
                      color: tea.danger,
                      height: 1.4,
                    ),
                  ),
                const SizedBox(height: 4),
                Text(
                  '待确认建议：${pendingSuggestions.length} 条',
                  key: const Key('workbench-tagging-pending'),
                  style: secondary,
                ),
                if (pendingSuggestions.isEmpty)
                  Text(
                    '没有待确认的标签建议。',
                    key: const Key('workbench-tagging-empty'),
                    style: teaTextStyle(
                      context,
                      fontSize: 11,
                      color: tea.textTertiary,
                      height: 1.4,
                    ),
                  )
                else
                  for (final AiSuggestion suggestion
                      in pendingSuggestions.take(5))
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Text(
                            _suggestionLine(suggestion),
                            key: Key(
                              'workbench-tagging-suggestion-${suggestion.id}',
                            ),
                            style: secondary,
                          ),
                          const SizedBox(height: 2),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: <Widget>[
                              TeaButton(
                                key: Key(
                                  'workbench-tagging-confirm-${suggestion.id}',
                                ),
                                label: '确认',
                                variant: TeaButtonVariant.primary,
                                size: TeaButtonSize.small,
                                onPressed:
                                    _busy ||
                                        taggingState.busySuggestions.contains(
                                          suggestion.id,
                                        )
                                    ? null
                                    : () => _run(
                                        () => ref
                                            .read(aiTaggingContractProvider)
                                            .confirmSuggestion(suggestion.id),
                                      ),
                              ),
                              TeaButton(
                                key: Key(
                                  'workbench-tagging-reject-${suggestion.id}',
                                ),
                                label: '拒绝',
                                variant: TeaButtonVariant.secondary,
                                size: TeaButtonSize.small,
                                onPressed:
                                    _busy ||
                                        taggingState.busySuggestions.contains(
                                          suggestion.id,
                                        )
                                    ? null
                                    : () => _run(
                                        () => ref
                                            .read(aiTaggingContractProvider)
                                            .rejectSuggestion(suggestion.id),
                                      ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: <Widget>[
                    TeaButton(
                      key: const Key('workbench-tagging-initialize'),
                      label: '初始化标签审核',
                      variant: TeaButtonVariant.secondary,
                      size: TeaButtonSize.small,
                      onPressed: _busy
                          ? null
                          : () => _run(
                              () => ref
                                  .read(aiTaggingContractProvider)
                                  .initialize(),
                            ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '打标计划的审批、启动与取消在 AI 打标页单独完成；本面板只复用同一份审核状态，不代批。',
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
        ],
      ),
    );
  }

  String _suggestionLine(AiSuggestion suggestion) {
    final List<String> tags = <String>[
      for (final List<String> values in suggestion.suggestedTags.values)
        ...values,
    ];
    final String tagText = tags.isEmpty ? '（没有建议标签）' : tags.join('、');
    return '素材 #${suggestion.assetId} · 建议：$tagText';
  }
}
