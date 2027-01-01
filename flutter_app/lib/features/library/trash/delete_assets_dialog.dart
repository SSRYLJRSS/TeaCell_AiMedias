import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'trash_controller.dart';
import 'trash_models.dart';

/// 素材库删除确认弹窗（PRD 5.4-4 / B03 / H-05）。
///
/// 双策略：移入回收站（软删入回收站，保留原文件）或删除文件（连同原文件
/// 硬删，需二次确认）。删除文件时按后端返回的 [DeleteResult.failedFiles]
/// 只把成功项交给 [onDeleted] 从列表移除；失败项保留在库中并在弹窗内提示，
/// 不关闭弹窗，消除「列表里没了但文件还在」的假删除。
///
/// 真正的永久清空走独立的 [TrashPurgeDialog] / `emptyTrash`，普通删除确认
/// 不能替代永久清空审批（H-09b）。
class DeleteAssetsDialog extends ConsumerStatefulWidget {
  const DeleteAssetsDialog({
    super.key,
    required this.assetIds,
    required this.onDeleted,
    required this.onClose,
    this.initialStrategy = DeleteStrategy.removeFromLibrary,
  });

  /// 本次要删除的素材 id（打开时冻结）。
  final List<int> assetIds;

  /// 仅传真正从库中移除成功的 id；失败文件对应的 id 不会出现在这里。
  final ValueChanged<List<int>> onDeleted;

  final VoidCallback onClose;
  final DeleteStrategy initialStrategy;

  @override
  ConsumerState<DeleteAssetsDialog> createState() =>
      _DeleteAssetsDialogState();
}

class _DeleteAssetsDialogState extends ConsumerState<DeleteAssetsDialog> {
  late DeleteStrategy _strategy;
  late List<int> _remainingIds;
  bool _confirmingFile = false;
  bool _submitting = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _strategy = widget.initialStrategy;
    _remainingIds = List<int>.of(widget.assetIds);
    Future<void>.microtask(() {
      if (!mounted) return;
      ref.read(trashControllerProvider.notifier).clearDeleteFeedback();
    });
  }

  bool _isBusy(TrashUiState state) => _submitting || state.deleting;

  void _selectStrategy(DeleteStrategy strategy, TrashUiState state) {
    if (_isBusy(state) || _strategy == strategy) return;
    setState(() {
      _strategy = strategy;
      _confirmingFile = false;
      _message = null;
    });
    ref.read(trashControllerProvider.notifier).clearDeleteFeedback();
  }

  void _onConfirm() {
    final TrashUiState state = ref.read(trashControllerProvider);
    if (_isBusy(state) || _remainingIds.isEmpty) return;
    if (_strategy == DeleteStrategy.deleteFile && !_confirmingFile) {
      // 删除文件必须二次确认：第一次只切到确认态，不调用后端。
      setState(() {
        _confirmingFile = true;
        _message = null;
      });
      return;
    }
    unawaited(_runDelete());
  }

  Future<void> _runDelete() async {
    if (_submitting || _remainingIds.isEmpty) return;
    final List<int> ids = List<int>.of(_remainingIds);
    final DeleteStrategy strategy = _strategy;
    setState(() {
      _submitting = true;
      _message = null;
    });
    final DeleteResult? result = await ref
        .read(trashControllerProvider.notifier)
        .deleteAssets(ids, strategy);
    if (!mounted) return;
    if (result == null) {
      setState(() {
        _submitting = false;
      });
      return;
    }
    // B03：磁盘删除失败的 id 不从库删——只移除成功的，提示失败数。
    final List<int> failedFiles = result.failedFiles;
    final List<int> successIds = ids
        .where((int id) => !failedFiles.contains(id))
        .toList(growable: false);
    if (successIds.isNotEmpty) {
      widget.onDeleted(successIds);
    }
    if (!mounted) return;
    if (failedFiles.isNotEmpty) {
      setState(() {
        _submitting = false;
        _remainingIds = List<int>.of(failedFiles);
        _message =
            '${failedFiles.length} 个文件删除失败（可能被占用），'
            '已从库中移除其余 ${result.deleted} 项';
      });
      return;
    }
    setState(() {
      _submitting = false;
      _remainingIds = const <int>[];
    });
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final TrashUiState state = ref.watch(trashControllerProvider);
    final bool busy = _isBusy(state);
    final TeaAppError? deleteError = state.deleteError;
    final String? errorText = _message ??
        (deleteError == null ? null : trashErrorText(deleteError));
    final int titleCount = widget.assetIds.length;

    return TeaDialog(
      key: const ValueKey<String>('delete-assets-dialog'),
      title: '删除 $titleCount 项素材',
      maxWidth: 460,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _StrategyOption(
            key: const ValueKey<String>('delete-strategy-remove'),
            selected: _strategy == DeleteStrategy.removeFromLibrary,
            title: '移入回收站（保留原文件）',
            subtitle: '可在回收站恢复；超期后自动清理（见设置）',
            onTap: busy
                ? null
                : () => _selectStrategy(
                    DeleteStrategy.removeFromLibrary,
                    state,
                  ),
          ),
          const SizedBox(height: 8),
          _StrategyOption(
            key: const ValueKey<String>('delete-strategy-file'),
            selected: _strategy == DeleteStrategy.deleteFile,
            title: '删除文件（不可恢复）',
            subtitle: '连同磁盘上的原始文件一起删除',
            danger: true,
            onTap: busy
                ? null
                : () => _selectStrategy(DeleteStrategy.deleteFile, state),
          ),
          if (_confirmingFile &&
              _strategy == DeleteStrategy.deleteFile) ...<Widget>[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: tea.surface,
                borderRadius: BorderRadius.circular(tea.radiusControl),
              ),
              child: Text(
                '二次确认：即将永久删除 $titleCount 个原始文件，此操作不可恢复！',
                key: const ValueKey<String>('delete-assets-second-confirm'),
                style: teaTextStyle(
                  context,
                  fontSize: 12,
                  color: tea.danger,
                  height: 1.45,
                ),
              ),
            ),
          ],
          if (errorText != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              errorText,
              key: const ValueKey<String>('delete-assets-error'),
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
          key: const ValueKey<String>('delete-assets-cancel'),
          label: '取消',
          onPressed: busy ? null : widget.onClose,
        ),
        TeaButton(
          key: const ValueKey<String>('delete-assets-confirm'),
          label: busy
              ? '删除中…'
              : (_confirmingFile &&
                    _strategy == DeleteStrategy.deleteFile
                ? '确认永久删除'
                : '确认删除'),
          variant: TeaButtonVariant.danger,
          loading: busy,
          autofocus: true,
          onPressed:
              busy || _remainingIds.isEmpty ? null : _onConfirm,
        ),
      ],
    );
  }
}

class _StrategyOption extends StatelessWidget {
  const _StrategyOption({
    super.key,
    required this.selected,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.danger = false,
  });

  final bool selected;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      enabled: onTap != null,
      label: '$title，$subtitle',
      child: TeaPressable(
        enabled: onTap != null,
        onActivate: onTap,
        builder: (BuildContext context, TeaPressableState press) {
          return Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: selected
                  ? tea.surfaceHover
                  : (press.hovered ? tea.surfaceHover : tea.surface),
              borderRadius: BorderRadius.circular(tea.radiusControl),
              border: Border.all(
                color: selected ? tea.accent : tea.border,
                width: 1,
              ),
              boxShadow: press.focused
                  ? teaFocusRing(tea, spread: 1.5)
                  : null,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    selected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 16,
                    color: selected ? tea.accent : tea.textTertiary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: teaTextStyle(
                          context,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: danger ? tea.danger : tea.text,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: teaTextStyle(
                          context,
                          fontSize: 11,
                          color: tea.textSecondary,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// 打开普通删除确认弹窗；永久清空请使用 [TrashPurgeDialog]。
Future<void> showDeleteAssetsDialog({
  required BuildContext context,
  required List<int> assetIds,
  required ValueChanged<List<int>> onDeleted,
  DeleteStrategy initialStrategy = DeleteStrategy.removeFromLibrary,
  bool barrierDismissible = true,
}) {
  return showTeaDialog<void>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (BuildContext dialogContext) {
      return DeleteAssetsDialog(
        assetIds: assetIds,
        initialStrategy: initialStrategy,
        onDeleted: onDeleted,
        onClose: () => Navigator.of(dialogContext).pop(),
      );
    },
  );
}
