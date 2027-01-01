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

/// 导出弹窗：只做「复制导出」（G-01..G-09）。
///
/// 1. 目标目录必须经后端目录授权选择，前端不传裸路径；
/// 2. 库内原文件、原路径与标签保持不变，界面不提供移动模式（G-06）；
/// 3. 摘要给出目标位置、复制 / 失败 / 未开始计数与逐条失败原因（G-07 / G-08）。
class ExportDialog extends ConsumerStatefulWidget {
  const ExportDialog({super.key, this.assetIds, this.onClose});

  /// 显式目标（右键菜单场景）；为 null 时读取 [librarySelectionProvider]。
  final List<int>? assetIds;
  final VoidCallback? onClose;

  @override
  ConsumerState<ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends ConsumerState<ExportDialog> {
  LibraryDirectoryGrant? _grant;
  String _layout = 'flat';
  bool _withCsv = false;
  bool _busy = false;
  LibraryExportReport? _report;
  String? _csvPath;
  String? _error;

  List<int> _currentIds() {
    final List<int>? explicit = widget.assetIds;
    if (explicit != null) return explicit;
    return selectedIdsInOrder(
      ref.read(libraryControllerProvider),
      ref.read(librarySelectionProvider),
    );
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

  Future<void> _chooseDirectory() async {
    if (_busy) return;
    setState(() => _error = null);
    try {
      final LibraryDirectoryGrant? grant = await ref
          .read(libraryBackendProvider)
          .pickExportDirectory();
      if (!mounted || grant == null) return;
      final String? directoryRef = grant.directoryRef;
      if (!grant.available || directoryRef == null || directoryRef.isEmpty) {
        setState(() {
          _grant = null;
          _error = '所选目录授权无效，请重新选择。';
        });
        return;
      }
      setState(() {
        _grant = grant;
        _report = null;
        _csvPath = null;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      final TeaAppError mapped = libraryDialogError(error, 'export-pick-dir');
      setState(
        () => _error = libraryDialogErrorMessage(mapped, action: '选择导出目录'),
      );
    }
  }

  Future<void> _run() async {
    final String? directoryRef = _grant?.directoryRef;
    final List<int> ids = _currentIds();
    if (_busy || directoryRef == null || directoryRef.isEmpty || ids.isEmpty) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _report = null;
      _csvPath = null;
    });
    final LibraryBackend backend = ref.read(libraryBackendProvider);
    try {
      final LibraryExportTask task = await backend.exportLocalFiles(
        assetIds: ids,
        directoryRef: directoryRef,
        layout: _layout,
      );
      final LibraryExportReport report = await backend.exportReport(task.id);
      if (!mounted) return;
      setState(() => _report = report);
      if (_withCsv && report.counts.copied > 0) {
        try {
          final String csvPath = await backend.exportCsvManifest(
            assetIds: ids,
            directoryRef: directoryRef,
          );
          if (!mounted) return;
          setState(() => _csvPath = csvPath);
        } catch (error) {
          if (!mounted) return;
          final TeaAppError mapped = libraryDialogError(error, 'export-csv');
          setState(
            () => _error =
                '清单生成失败：${libraryDialogErrorMessage(mapped, action: '生成清单')}',
          );
        }
      }
    } catch (error) {
      if (!mounted) return;
      final TeaAppError mapped = libraryDialogError(error, 'export-run');
      setState(() => _error = libraryDialogErrorMessage(mapped, action: '导出'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final LibraryState state = ref.watch(libraryControllerProvider);
    final List<int> ids =
        widget.assetIds ??
        selectedIdsInOrder(state, ref.watch(librarySelectionProvider));
    final LibraryDirectoryGrant? grant = _grant;
    final String destLabel = grant == null
        ? ''
        : (grant.displayPath.isNotEmpty
              ? grant.displayPath
              : grant.displayName);
    final String? directoryRef = grant?.directoryRef;
    final bool hasGrant = directoryRef != null && directoryRef.isNotEmpty;
    final bool canRun = hasGrant && !_busy && ids.isNotEmpty;
    final LibraryExportReport? report = _report;
    final TeaThemeExtension tea = context.tea;

    return TeaDialog(
      key: const ValueKey<String>('export-dialog'),
      title: '复制导出 ${ids.length} 项素材',
      icon: Icons.copy_outlined,
      maxWidth: 540,
      description:
          '复制导出只写出副本：库内原文件、原路径与标签保持不变。目标目录里已有同名文件时会自动改用'
          '「名称(1)」，不会覆盖。',
      actions: <Widget>[
        TeaButton(
          key: const ValueKey<String>('export-close'),
          label: '关闭',
          size: TeaButtonSize.small,
          onPressed: _busy ? null : _close,
        ),
        TeaButton(
          key: const ValueKey<String>('export-run'),
          label: _busy ? '复制中…' : '开始复制导出',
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
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(
                child: TeaInput(
                  key: const ValueKey<String>('export-dest'),
                  initialValue: destLabel,
                  readOnly: true,
                  hintText: '选择目标目录…',
                  semanticLabel: '目标目录',
                  enabled: !_busy,
                ),
              ),
              const SizedBox(width: 8),
              TeaButton(
                key: const ValueKey<String>('export-choose-dir'),
                label: '浏览…',
                size: TeaButtonSize.small,
                onPressed: _busy ? null : () => unawaited(_chooseDirectory()),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '目录组织',
            style: teaTextStyle(
              context,
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: tea.textTertiary,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final (String value, String label)
                  in const <(String, String)>[
                    ('flat', '平铺（不分目录）'),
                    ('by_tag', '按标签分目录'),
                    ('by_date', '按拍摄月份分目录'),
                  ])
                TeaButton(
                  key: ValueKey<String>('export-layout-$value'),
                  label: label,
                  size: TeaButtonSize.small,
                  variant: _layout == value
                      ? TeaButtonVariant.primary
                      : TeaButtonVariant.secondary,
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                          _layout = value;
                          _report = null;
                          _csvPath = null;
                          _error = null;
                        }),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              TeaSwitch(
                key: const ValueKey<String>('export-csv-switch'),
                value: _withCsv,
                semanticLabel: '附 CSV 清单（文件名/标签/EXIF）',
                onChanged: _busy
                    ? null
                    : (bool value) => setState(() => _withCsv = value),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '附 CSV 清单（文件名/标签/EXIF）',
                  style: teaTextStyle(
                    context,
                    fontSize: 12,
                    color: tea.textSecondary,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
          if (report != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              _summaryText(report, destLabel),
              key: const ValueKey<String>('export-summary'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: tea.text,
                height: 1.45,
              ),
            ),
            if (report.task.warning != null && report.task.warning!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  report.task.warning!,
                  key: const ValueKey<String>('export-warning'),
                  style: teaTextStyle(
                    context,
                    fontSize: 11.5,
                    color: tea.status,
                    height: 1.45,
                  ),
                ),
              ),
            for (final LibraryExportItem item in visibleExportFailures(report))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '失败：${item.fileName} —— ${exportErrorLabel(item)}',
                  key: ValueKey<String>('export-failure-${item.id}'),
                  style: teaTextStyle(
                    context,
                    fontSize: 11.5,
                    color: tea.danger,
                    height: 1.45,
                  ),
                ),
              ),
            if (report.counts.failed > visibleExportFailures(report).length)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '另有 ${report.counts.failed - visibleExportFailures(report).length} 个文件失败',
                  key: const ValueKey<String>('export-failure-overflow'),
                  style: teaTextStyle(
                    context,
                    fontSize: 11.5,
                    color: tea.danger,
                    height: 1.45,
                  ),
                ),
              ),
            if (_csvPath != null && _csvPath!.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '清单：$_csvPath',
                  key: const ValueKey<String>('export-csv-path'),
                  style: teaTextStyle(
                    context,
                    fontSize: 11.5,
                    color: tea.textSecondary,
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
                key: const ValueKey<String>('export-error'),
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

  String _summaryText(LibraryExportReport report, String destLabel) {
    final String target = report.task.destDir ?? destLabel;
    final StringBuffer buffer = StringBuffer(
      report.counts.copied > 0
          ? '已复制 ${report.counts.copied} 个文件到 $target'
          : '没有文件被复制',
    );
    if (report.counts.skipped > 0) {
      buffer.write('，${report.counts.skipped} 个未开始（已取消）');
    }
    if (report.counts.failed > 0) {
      buffer.write('，${report.counts.failed} 个失败');
    }
    return buffer.toString();
  }
}
