import 'dart:async';

import 'package:flutter/services.dart'
    show
        HardwareKeyboard,
        KeyDownEvent,
        KeyEvent,
        KeyRepeatEvent,
        LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/library/dialogs/library_dialogs.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_asset_grid.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_backend.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_controller.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_selection.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_toolbar.dart';
import 'package:teacell_ai_media_manager/features/library/sidebar/library_sidebar.dart';

/// 素材库网格工作区：左侧栏 + 顶栏 + 提示横幅 + 网格。
///
/// 打开打标 / 导出 / 移动弹窗时捕获当时的选中集合，后续选择变化不会偷偷改变
/// 已经打开的批量操作目标。工作区级快捷键只处理主修饰键（后端
/// [PlatformCapabilities.primaryModifier]）决定的全选 / 反选与 Esc 清空；
/// 评级 / 收藏快捷键只在素材卡片自身持有焦点时生效（QA J-02）。
class LibraryGridWorkspace extends ConsumerStatefulWidget {
  const LibraryGridWorkspace({super.key, this.onGoImport});

  final VoidCallback? onGoImport;

  @override
  ConsumerState<LibraryGridWorkspace> createState() =>
      _LibraryGridWorkspaceState();
}

class _LibraryGridWorkspaceState extends ConsumerState<LibraryGridWorkspace> {
  late final FocusNode _workspaceFocusNode;

  @override
  void initState() {
    super.initState();
    _workspaceFocusNode = FocusNode(debugLabel: 'library-workspace');
  }

  @override
  void dispose() {
    _workspaceFocusNode.dispose();
    super.dispose();
  }

  List<int> _selectedIds() {
    return selectedIdsInOrder(
      ref.read(libraryControllerProvider),
      ref.read(librarySelectionProvider),
    );
  }

  void _openTagDialog(List<int> ids) {
    if (ids.isEmpty) return;
    unawaited(
      _guardTruncated(ids, '批量打标', (List<int> targets) {
        unawaited(
          showTeaDialog<void>(
            context: context,
            builder: (BuildContext context) =>
                TagAssignDialog(assetIds: List<int>.unmodifiable(targets)),
          ),
        );
      }),
    );
  }

  void _openExportDialog(List<int> ids) {
    if (ids.isEmpty) return;
    unawaited(
      _guardTruncated(ids, '导出', (List<int> targets) {
        unawaited(
          showTeaDialog<void>(
            context: context,
            builder: (BuildContext context) =>
                ExportDialog(assetIds: List<int>.unmodifiable(targets)),
          ),
        );
      }),
    );
  }

  void _openMoveDialog(List<int> ids) {
    if (ids.isEmpty) return;
    unawaited(
      _guardTruncated(ids, '移动', (List<int> targets) {
        unawaited(
          showTeaDialog<void>(
            context: context,
            builder: (BuildContext context) =>
                MoveDialog(assetIds: List<int>.unmodifiable(targets)),
          ),
        );
      }),
    );
  }

  /// 截断集合（全选/反选触顶 100000）上的批量操作先二次确认；取消不进入操作。
  Future<void> _guardTruncated(
    List<int> ids,
    String noun,
    void Function(List<int> ids) open,
  ) async {
    final SelectionSnapshot snapshot = ref.read(librarySelectionProvider);
    if (!snapshot.truncated) {
      open(ids);
      return;
    }
    final bool? confirmed = await showTeaDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => TeaDialog(
        key: const ValueKey<String>('truncated-confirm-dialog'),
        title: '确认$noun',
        icon: Icons.warning_amber_rounded,
        maxWidth: 420,
        description:
            '当前选择来自超过 100000 张的截断集合，仅会处理已选中的 ${ids.length} 项素材'
            '（匹配总数 ${snapshot.selectionTotal}）。是否继续？',
        actions: <Widget>[
          TeaButton(
            key: const ValueKey<String>('truncated-confirm-cancel'),
            label: '取消',
            size: TeaButtonSize.small,
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          TeaButton(
            key: const ValueKey<String>('truncated-confirm-continue'),
            label: '继续$noun',
            size: TeaButtonSize.small,
            variant: TeaButtonVariant.primary,
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    open(ids);
  }

  bool _textInputHasFocus() {
    final BuildContext? focusContext =
        FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    if (focusContext.widget is EditableText) return true;
    return focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  KeyEventResult _onWorkspaceKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    // 焦点在搜索框 / 任意文本输入时，快捷键不得拦截输入（QA J-02）。
    if (_textInputHasFocus()) return KeyEventResult.ignored;
    final LogicalKeyboardKey key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (event is! KeyDownEvent) return KeyEventResult.ignored;
      if (ref.read(librarySelectionProvider).count == 0) {
        return KeyEventResult.ignored;
      }
      ref.read(librarySelectionProvider.notifier).clear();
      return KeyEventResult.handled;
    }
    final PlatformCapabilities capabilities = readLibraryCapabilities(ref);
    final bool primaryModifier = isPrimaryModifierPressed(capabilities);
    final HardwareKeyboard keyboard = HardwareKeyboard.instance;
    if (!primaryModifier || keyboard.isShiftPressed || keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }
    if (key != LogicalKeyboardKey.keyA && key != LogicalKeyboardKey.keyI) {
      return KeyEventResult.ignored;
    }
    if (event is! KeyDownEvent) return KeyEventResult.handled;
    final LibraryController controller = ref.read(
      libraryControllerProvider.notifier,
    );
    if (key == LogicalKeyboardKey.keyA) {
      unawaited(controller.selectAll());
      return KeyEventResult.handled;
    }
    if (!ref.read(librarySelectionProvider).truncated) {
      unawaited(controller.invertSelection());
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final LibraryState state = ref.watch(libraryControllerProvider);
    final TeaThemeExtension tea = context.tea;
    final LibraryController controller = ref.read(
      libraryControllerProvider.notifier,
    );
    final ManualTagUndo? undo = state.lastTagUndo;
    return Focus(
      focusNode: _workspaceFocusNode,
      autofocus: true,
      onKeyEvent: _onWorkspaceKey,
      child: Material(
        key: const ValueKey<String>('library-workspace'),
        color: tea.bg,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const LibrarySidebar(),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  LibraryToolbar(
                    onTagSelected: () => _openTagDialog(_selectedIds()),
                    onExportSelected: () => _openExportDialog(_selectedIds()),
                    onMoveSelected: () => _openMoveDialog(_selectedIds()),
                  ),
                  if (state.error != null && state.items.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: TeaBanner(
                        key: const ValueKey<String>('library-error-banner'),
                        message: libraryErrorHint(state.error!),
                        tone: TeaBannerTone.danger,
                        onDismiss: controller.clearError,
                      ),
                    ),
                  if (state.tagsError != null && state.tagTree.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: TeaBanner(
                        key: const ValueKey<String>(
                          'library-tags-error-banner',
                        ),
                        message: '标签刷新失败：${libraryErrorHint(state.tagsError!)}',
                        tone: TeaBannerTone.status,
                      ),
                    ),
                  if (state.warnings.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: TeaBanner(
                        key: const ValueKey<String>('library-warnings'),
                        title: '部分素材未能完整显示',
                        message: state.warnings.join('\n'),
                        tone: TeaBannerTone.status,
                      ),
                    ),
                  if (undo != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: TeaBanner(
                        key: const ValueKey<String>('library-tag-undo'),
                        message: undo.message,
                        tone: TeaBannerTone.success,
                        actionLabel: '撤销',
                        onAction: () =>
                            unawaited(controller.undoLastManualTag()),
                        onDismiss: controller.dismissTagUndo,
                      ),
                    ),
                  Expanded(
                    child: LibraryAssetGrid(
                      onTagAssets: _openTagDialog,
                      onExportAssets: _openExportDialog,
                      onMoveAssets: _openMoveDialog,
                      onGoImport: widget.onGoImport,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
