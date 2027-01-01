import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'trash_controller.dart';
import 'trash_models.dart';

/// 永久清空确认弹窗（A4-04）。
///
/// 打开时冻结 [entries]：确认框里记下的 N 项以外的新进项不会被带入
/// （H-09c）。第一次点「确认删除」只切到二次确认状态，第二次点
/// 「永久清空这 N 项」才真正调用后端 `empty_trash`（独立审批，普通删除确认
/// 不能替代，H-09b）。逐项报告按失败 / 文件本就不在 / 结果不明分开展示，
/// 未成功项保留记录与列表（H-09d）。
class TrashPurgeDialog extends ConsumerStatefulWidget {
  const TrashPurgeDialog({
    super.key,
    required this.entries,
    required this.onClose,
  });

  /// 打开确认框时冻结的回收站条目。
  final List<TrashEntry> entries;

  final VoidCallback onClose;

  @override
  ConsumerState<TrashPurgeDialog> createState() => _TrashPurgeDialogState();
}

class _TrashPurgeDialogState extends ConsumerState<TrashPurgeDialog> {
  late List<TrashEntry> _entries;
  bool _confirming = false;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _entries = List<TrashEntry>.unmodifiable(widget.entries);
    Future<void>.microtask(() {
      if (!mounted) return;
      ref.read(trashControllerProvider.notifier).clearPurgeFeedback();
    });
  }

  void _onConfirm() {
    final bool busy =
        _submitting || ref.read(trashControllerProvider).purging;
    if (busy || _entries.isEmpty) return;
    if (!_confirming) {
      setState(() {
        _confirming = true;
      });
      return;
    }
    unawaited(_runPurge());
  }

  Future<void> _runPurge() async {
    if (_submitting || _entries.isEmpty) return;
    setState(() {
      _submitting = true;
    });
    final List<int> ids = _entries
        .map((TrashEntry entry) => entry.assetId)
        .toList(growable: false);
    final EmptyReport? report = await ref
        .read(trashControllerProvider.notifier)
        .purgeIds(ids);
    if (!mounted) return;
    if (report == null) {
      setState(() {
        _submitting = false;
      });
      return;
    }
    final Set<int> removedIds = <int>{
      for (final EmptyItem item in report.items)
        if (item.state == 'succeeded') item.assetId,
    };
    final List<TrashEntry> remaining = _entries
        .where((TrashEntry entry) => !removedIds.contains(entry.assetId))
        .toList(growable: false);
    setState(() {
      _entries = List<TrashEntry>.unmodifiable(remaining);
      _submitting = false;
    });
    if (remaining.isEmpty) {
      widget.onClose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final TrashUiState state = ref.watch(trashControllerProvider);
    final bool busy = _submitting || state.purging;
    final EmptyReport? report = state.purgeReport;
    final TeaAppError? error = state.purgeError;
    final int count = _entries.length;

    return TeaDialog(
      key: const ValueKey<String>('trash-purge-dialog'),
      title: '永久清空 $count 项素材',
      maxWidth: 480,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '将从回收站永久清空以下 $count 项素材，连同原始文件，不可恢复。'
            '文件已不在原位置或无法确认归属的项不会被删除，会单独列出来。',
            style: teaTextStyle(
              context,
              fontSize: 12.5,
              color: tea.text,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 8),
          for (final TrashEntry entry in _entries)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '· ${entry.fileName}',
                key: ValueKey<String>('trash-purge-entry-${entry.assetId}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: teaTextStyle(
                  context,
                  fontSize: 12,
                  color: tea.text,
                ),
              ),
            ),
          if (_confirming) ...<Widget>[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: tea.surface,
                borderRadius: BorderRadius.circular(tea.radiusControl),
              ),
              child: Text(
                '二次确认：即将永久删除 $count 个原始文件，此操作不可恢复！',
                key: const ValueKey<String>('trash-purge-second-confirm'),
                style: teaTextStyle(
                  context,
                  fontSize: 12,
                  color: tea.danger,
                  height: 1.45,
                ),
              ),
            ),
          ],
          if (report != null) ...<Widget>[
            const SizedBox(height: 10),
            Container(
              key: const ValueKey<String>('trash-purge-summary'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: tea.surface,
                borderRadius: BorderRadius.circular(tea.radiusControl),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    emptyReportSummary(report),
                    style: teaTextStyle(
                      context,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: tea.text,
                      height: 1.45,
                    ),
                  ),
                  for (final EmptyItem item in failedEmpties(report))
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '${item.fileName} · ${emptyErrorLabel(item)}',
                        key: ValueKey<String>(
                          'trash-purge-failed-${item.itemId}',
                        ),
                        style: teaTextStyle(
                          context,
                          fontSize: 11.5,
                          color: tea.danger,
                          height: 1.4,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (error != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              '彻底删除失败：${trashErrorText(error)}',
              key: const ValueKey<String>('trash-purge-error'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.danger,
                height: 1.45,
              ),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        TeaButton(
          key: const ValueKey<String>('trash-purge-cancel'),
          label: '取消',
          onPressed: busy ? null : widget.onClose,
        ),
        TeaButton(
          key: const ValueKey<String>('trash-purge-confirm'),
          label: busy
              ? '清空中…'
              : (_confirming ? '永久清空这 $count 项' : '确认删除'),
          variant: TeaButtonVariant.danger,
          loading: busy,
          autofocus: true,
          onPressed: busy || count == 0 ? null : _onConfirm,
        ),
      ],
    );
  }
}
