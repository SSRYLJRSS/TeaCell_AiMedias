import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'trash_controller.dart';
import 'trash_models.dart';
import 'trash_purge_dialog.dart';

/// 回收站视图（R-22 / A4-03 / A4-04）。
///
/// - 列出回收站条目（移入时间与预计清理时间）；
/// - 支持多选、逐项恢复、彻底删除（独立二次确认）；
/// - 恢复 / 清空只移除逐项 `succeeded` 的条目，失败与结果不明项留在列表
///   并保持选中；后端整体拒绝时原样透错且不改列表与选择；
/// - 普通删除（[DeleteAssetsDialog]）与恢复都**不会**触发 `emptyTrash`。
class TrashView extends ConsumerStatefulWidget {
  const TrashView({super.key});

  @override
  ConsumerState<TrashView> createState() => _TrashViewState();
}

class _TrashViewState extends ConsumerState<TrashView> {
  @override
  void initState() {
    super.initState();
    Future<void>.microtask(() {
      if (!mounted) return;
      unawaited(ref.read(trashControllerProvider.notifier).load());
    });
  }

  Future<void> _openPurge(List<TrashEntry> frozen) async {
    if (frozen.isEmpty) return;
    final List<TrashEntry> frozenCopy =
        List<TrashEntry>.unmodifiable(frozen);
    await showTeaDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) {
        return TrashPurgeDialog(
          entries: frozenCopy,
          onClose: () => Navigator.of(dialogContext).pop(),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final TrashUiState state = ref.watch(trashControllerProvider);
    final TrashNotifier notifier =
        ref.read(trashControllerProvider.notifier);
    final RestoreReport? restoreReport = state.restoreReport;
    final bool hasRestoreSummary = restoreReport != null &&
        (restoreReport.failed > 0 ||
            restoreReport.unknown > 0 ||
            restoreReport.skipped > 0);
    final int selectedCount = state.selectedIds.length;

    return Container(
      key: const ValueKey<String>('trash-view'),
      color: tea.bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: tea.surface,
              border: Border(bottom: BorderSide(color: tea.border, width: 1)),
            ),
            child: Row(
              children: <Widget>[
                if (selectedCount == 0) ...<Widget>[
                  Expanded(
                    child: Text(
                      '回收站 · 保留 ${state.retentionDays} 天后自动清理（可在设置中调整）',
                      key: const ValueKey<String>('trash-retention-label'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: teaTextStyle(
                        context,
                        fontSize: 12,
                        color: tea.textSecondary,
                      ),
                    ),
                  ),
                  if (state.entries.isNotEmpty) ...<Widget>[
                    const SizedBox(width: 8),
                    TeaButton(
                      key: const ValueKey<String>('trash-empty-all'),
                      label: '清空回收站',
                      variant: TeaButtonVariant.danger,
                      size: TeaButtonSize.small,
                      onPressed: state.busy
                          ? null
                          : () => unawaited(_openPurge(state.entries)),
                    ),
                  ],
                ] else ...<Widget>[
                  Text(
                    '已选中 $selectedCount 项',
                    key: const ValueKey<String>('trash-selected-count'),
                    style: teaTextStyle(
                      context,
                      fontSize: 12,
                      color: tea.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  TeaButton(
                    key: const ValueKey<String>('trash-restore'),
                    label: state.restoring ? '恢复中…' : '恢复',
                    size: TeaButtonSize.small,
                    loading: state.restoring,
                    onPressed: state.busy
                        ? null
                        : () => unawaited(notifier.restoreSelected()),
                  ),
                  const SizedBox(width: 6),
                  TeaButton(
                    key: const ValueKey<String>('trash-purge-selected'),
                    label: '彻底删除',
                    variant: TeaButtonVariant.danger,
                    size: TeaButtonSize.small,
                    onPressed: state.busy
                        ? null
                        : () {
                            final List<TrashEntry> frozen = state.entries
                                .where(
                                  (TrashEntry entry) => state.selectedIds
                                      .contains(entry.assetId),
                                )
                                .toList(growable: false);
                            unawaited(_openPurge(frozen));
                          },
                  ),
                  const SizedBox(width: 6),
                  TeaButton(
                    key: const ValueKey<String>('trash-cancel-selection'),
                    label: '取消',
                    variant: TeaButtonVariant.ghost,
                    size: TeaButtonSize.small,
                    onPressed: state.busy ? null : notifier.clearSelection,
                  ),
                ],
              ],
            ),
          ),
          if (state.loadError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: TeaBanner(
                key: const ValueKey<String>('trash-load-error'),
                tone: TeaBannerTone.danger,
                message:
                    '回收站加载失败：${trashErrorText(state.loadError!)}',
                actionLabel: '重试',
                onAction: () => unawaited(notifier.load()),
              ),
            ),
          if (state.restoreError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: TeaBanner(
                key: const ValueKey<String>('trash-restore-error'),
                tone: TeaBannerTone.danger,
                message:
                    '恢复失败：${trashErrorText(state.restoreError!)}',
              ),
            ),
          if (hasRestoreSummary)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Container(
                key: const ValueKey<String>('trash-restore-summary'),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: tea.surface,
                  borderRadius: BorderRadius.circular(tea.radiusControl),
                  border: Border.all(color: tea.border, width: 1),
                ),
                child: Text(
                  restoreReportSummary(restoreReport),
                  style: teaTextStyle(
                    context,
                    fontSize: 12,
                    color: tea.textSecondary,
                    height: 1.45,
                  ),
                ),
              ),
            ),
          Expanded(
            child: _buildBody(context, tea, state, notifier),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    TeaThemeExtension tea,
    TrashUiState state,
    TrashNotifier notifier,
  ) {
    if (state.entries.isEmpty) {
      final String message;
      if (state.loading) {
        message = '加载中…';
      } else if (state.loadError != null) {
        message = '回收站暂时读不出来，请重试。';
      } else {
        message = '回收站是空的。';
      }
      return Center(
        child: Text(
          message,
          style: teaTextStyle(
            context,
            fontSize: 13,
            color: tea.textSecondary,
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: state.entries.length,
      itemBuilder: (BuildContext context, int index) {
        final TrashEntry entry = state.entries[index];
        final bool selected = state.selectedIds.contains(entry.assetId);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: TeaListItem(
            key: ValueKey<String>('trash-entry-${entry.assetId}'),
            title: entry.fileName,
            subtitle:
                '移入 ${formatTrashTimestamp(entry.deletedAt)} · '
                '预计清理 ${formatTrashTimestamp(entry.expiresAt)}',
            leading: Icon(
              selected
                  ? Icons.check_box
                  : Icons.check_box_outline_blank,
              size: 16,
              color: selected ? tea.accent : tea.textTertiary,
            ),
            selected: selected,
            onTap: state.busy
                ? null
                : () => notifier.toggleSelected(entry.assetId),
            semanticLabel: '${entry.fileName}${selected ? '，已选中' : ''}',
          ),
        );
      },
    );
  }
}
