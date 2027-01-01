import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_backend.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_controller.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_models.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_selection.dart';

import 'library_dialog_support.dart';

/// 「移动到分库」弹窗（G-06 库外移动由后端拒绝，前端只列总仓内分库）。
///
/// - 目标来自后端 `listMoveTargets`，不手输路径；
/// - 完成后刷新当前结果；
/// - 全部成功才清空选择；部分失败 / 取消 / 结果不明时保留未提交项的选中态。
class MoveDialog extends ConsumerStatefulWidget {
  const MoveDialog({super.key, this.assetIds, this.onClose});

  /// 显式目标（右键菜单场景）；为 null 时读取 [librarySelectionProvider]。
  final List<int>? assetIds;
  final VoidCallback? onClose;

  @override
  ConsumerState<MoveDialog> createState() => _MoveDialogState();
}

class _MoveDialogState extends ConsumerState<MoveDialog> {
  List<LibraryMoveTarget> _targets = const <LibraryMoveTarget>[];
  String _targetRef = '';
  bool _loading = true;
  bool _busy = false;
  String? _targetsError;
  String? _error;
  LibraryMoveReport? _report;

  @override
  void initState() {
    super.initState();
    unawaited(_loadTargets());
  }

  List<int> _currentIds() {
    final List<int>? explicit = widget.assetIds;
    if (explicit != null) return explicit;
    return selectedIdsInOrder(
      ref.read(libraryControllerProvider),
      ref.read(librarySelectionProvider),
    );
  }

  Future<void> _loadTargets() async {
    if (mounted && !_loading) {
      setState(() {
        _loading = true;
        _targetsError = null;
      });
    }
    try {
      final List<LibraryMoveTarget> targets = await ref
          .read(libraryBackendProvider)
          .listMoveTargets();
      if (!mounted) return;
      setState(() {
        _targets = targets;
        _loading = false;
        _targetsError = null;
        if (!targets.any(
          (LibraryMoveTarget target) => target.collectionRef == _targetRef,
        )) {
          _targetRef = '';
        }
      });
    } catch (error) {
      if (!mounted) return;
      final TeaAppError mapped = libraryDialogError(error, 'move-targets');
      setState(() {
        _targets = const <LibraryMoveTarget>[];
        _loading = false;
        _targetsError = libraryDialogErrorMessage(mapped, action: '读取分库');
      });
    }
  }

  void _close() {
    if (_busy) return;
    final VoidCallback? onClose = widget.onClose;
    if (onClose != null) {
      onClose();
    } else {
      unawaited(Navigator.of(context).maybePop());
    }
  }

  Future<void> _run() async {
    final List<int> ids = _currentIds();
    if (_busy || _targetRef.isEmpty || ids.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
      _report = null;
    });
    try {
      final LibraryMoveReport result = await ref
          .read(libraryBackendProvider)
          .moveAssets(assetIds: ids, collectionRef: _targetRef);
      if (!mounted) return;
      setState(() => _report = result);
      await ref.read(libraryControllerProvider.notifier).refresh();
      if (!mounted) return;
      final LibrarySelectionNotifier selection = ref.read(
        librarySelectionProvider.notifier,
      );
      final bool unsettled =
          result.failed > 0 || result.skipped > 0 || result.unknown > 0;
      if (unsettled) {
        final List<int> kept = result.items
            .where((LibraryMoveItem item) => !item.isCommitted)
            .map((LibraryMoveItem item) => item.assetId)
            .toList(growable: false);
        if (kept.isNotEmpty) {
          selection.setAll(kept);
        } else {
          selection.clear();
        }
      } else {
        selection.clear();
      }
      setState(() => _busy = false);
    } catch (error) {
      if (!mounted) return;
      final TeaAppError mapped = libraryDialogError(error, 'move-run');
      setState(() {
        _busy = false;
        _error = libraryDialogErrorMessage(mapped, action: '移动');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final LibraryState state = ref.watch(libraryControllerProvider);
    final List<int> ids =
        widget.assetIds ??
        selectedIdsInOrder(state, ref.watch(librarySelectionProvider));
    final LibraryMoveTarget? chosen = _targets
        .where((LibraryMoveTarget target) => target.collectionRef == _targetRef)
        .firstOrNull;
    final bool canRun = _targetRef.isNotEmpty && !_busy && ids.isNotEmpty;
    final LibraryMoveReport? report = _report;
    final TeaThemeExtension tea = context.tea;
    final bool hasUnknown = report != null && report.unknown > 0;

    return TeaDialog(
      key: const ValueKey<String>('move-dialog'),
      title: '移动 ${ids.length} 项素材到分库',
      icon: Icons.drive_file_move_outlined,
      maxWidth: 540,
      description:
          '移动只改变文件在总仓内的位置：素材 ID、标签、评分与历史都保留。目标分库里已有同名文件时会自动改用'
          '「名称(1)」，不会覆盖。',
      actions: <Widget>[
        TeaButton(
          key: const ValueKey<String>('move-close'),
          label: '关闭',
          size: TeaButtonSize.small,
          onPressed: _busy ? null : _close,
        ),
        TeaButton(
          key: const ValueKey<String>('move-run'),
          label: _busy ? '移动中…' : '开始移动',
          size: TeaButtonSize.small,
          variant: TeaButtonVariant.primary,
          loading: _busy,
          onPressed: canRun ? () => unawaited(_run()) : null,
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '目标分库',
            style: teaTextStyle(
              context,
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: tea.textTertiary,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 4),
          if (_loading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                '正在读取分库…',
                key: const ValueKey<String>('move-targets-loading'),
                style: teaTextStyle(
                  context,
                  fontSize: 12,
                  color: tea.textSecondary,
                ),
              ),
            )
          else if (_targetsError != null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  _targetsError!,
                  key: const ValueKey<String>('move-targets-error'),
                  style: teaTextStyle(
                    context,
                    fontSize: 11.5,
                    color: tea.danger,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 6),
                TeaButton(
                  key: const ValueKey<String>('move-targets-retry'),
                  label: '重试',
                  size: TeaButtonSize.small,
                  onPressed: _busy ? null : () => unawaited(_loadTargets()),
                ),
              ],
            )
          else if (_targets.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                '当前总仓没有可移动的目标分库',
                key: const ValueKey<String>('move-targets-empty'),
                style: teaTextStyle(
                  context,
                  fontSize: 12,
                  color: tea.textSecondary,
                ),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 176),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (final LibraryMoveTarget target in _targets)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: TeaListItem(
                          key: ValueKey<String>(
                            'move-target-${target.collectionRef}',
                          ),
                          title: target.label,
                          subtitle: target.relativePath.isEmpty
                              ? null
                              : target.relativePath,
                          dense: true,
                          selected: _targetRef == target.collectionRef,
                          enabled: !_busy,
                          semanticLabel: '目标分库：${target.label}',
                          onTap: _busy
                              ? null
                              : () => setState(() {
                                  _targetRef = target.collectionRef;
                                  _report = null;
                                  _error = null;
                                }),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if (chosen != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '将移动到：${chosen.label}',
                key: const ValueKey<String>('move-destination'),
                style: teaTextStyle(
                  context,
                  fontSize: 12,
                  color: tea.textSecondary,
                  height: 1.4,
                ),
              ),
            ),
          if (report != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              _summaryText(report),
              key: const ValueKey<String>('move-summary'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: tea.text,
                height: 1.45,
              ),
            ),
            for (final LibraryMoveItem item in visibleMoveFailures(report))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '未移动：${item.fileName} —— ${moveErrorLabel(item)}',
                  key: ValueKey<String>('move-failure-${item.itemId}'),
                  style: teaTextStyle(
                    context,
                    fontSize: 11.5,
                    color: tea.danger,
                    height: 1.45,
                  ),
                ),
              ),
            if (report.failed > visibleMoveFailures(report).length)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '另有 ${report.failed - visibleMoveFailures(report).length} 个文件未移动',
                  key: const ValueKey<String>('move-failure-overflow'),
                  style: teaTextStyle(
                    context,
                    fontSize: 11.5,
                    color: tea.danger,
                    height: 1.45,
                  ),
                ),
              ),
            for (final LibraryMoveItem item in visibleUnknownMoves(report))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '需核对：${item.fileName}',
                  key: ValueKey<String>('move-unknown-${item.itemId}'),
                  style: teaTextStyle(
                    context,
                    fontSize: 11.5,
                    color: tea.status,
                    height: 1.45,
                  ),
                ),
              ),
            if (report.unknown > visibleUnknownMoves(report).length)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '另有 ${report.unknown - visibleUnknownMoves(report).length} 项待核对',
                  key: const ValueKey<String>('move-unknown-overflow'),
                  style: teaTextStyle(
                    context,
                    fontSize: 11.5,
                    color: tea.status,
                    height: 1.45,
                  ),
                ),
              ),
            if (hasUnknown)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '结果不明的素材已保留选中：文件可能已移动但库记录未更新，请到目标位置核对后再处理。',
                  key: const ValueKey<String>('move-unknown-note'),
                  style: teaTextStyle(
                    context,
                    fontSize: 11.5,
                    color: tea.status,
                    height: 1.45,
                  ),
                ),
              ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                key: const ValueKey<String>('move-error'),
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.danger,
                  height: 1.45,
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _summaryText(LibraryMoveReport report) {
    final StringBuffer buffer = StringBuffer(
      report.moved > 0
          ? '已移动 ${report.moved} 个文件到 ${report.collectionPath.isEmpty ? '总仓根目录' : report.collectionPath}'
          : '没有文件被移动',
    );
    if (report.skipped > 0) {
      buffer.write('，${report.skipped} 个未开始（已取消）');
    }
    if (report.failed > 0) {
      buffer.write('，${report.failed} 个失败（仍留在原位置）');
    }
    if (report.unknown > 0) {
      buffer.write('，${report.unknown} 项结果不明（文件可能已移动但记录未更新，需人工核对）');
    }
    return buffer.toString();
  }
}
