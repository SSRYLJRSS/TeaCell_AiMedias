import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import '../viewer/viewer.dart'
    show viewerLauncherProvider, viewerOpenRequestProvider, ViewerOpenRequest;
import 'grid/library_controller.dart';
import 'grid/library_grid_workspace.dart';
import 'grid/library_selection.dart';
import 'handoff/handoff.dart';
import 'trash/trash.dart';

ViewerLauncher _libraryViewerLauncher(Ref ref) => ref.watch(viewerLauncherProvider);

/// 素材库收口页（W2-D）：把网格 + 侧栏 + 批量弹窗（网格自带）与
/// 交接 / 回收站 / 删除入口、本次结果视图、查看器启动器组合为一个页面。
///
/// 上下文恢复（D-11 / F-12）：
/// - 网格工作区始终挂载，进入回收站或结果视图时只 `Offstage`，返回后选择、
///   滚动位置与结果视图状态原样保留；
/// - 查看器由外壳以 keep-alive 叠层方式挂载（见 `app_shell.dart`），关闭后
///   网格子树未卸载，滚动位置不丢；关闭瞬间刷新网格与标签，让查看器里的
///   评级 / 打标回写到网格（跨网格/查看器 D-11）。
class LibraryPage extends ConsumerStatefulWidget {
  const LibraryPage({
    super.key,
    this.onOpenImport,
    this.onOpenSuperSearch,
    this.onOpenAssistant,
  });

  final VoidCallback? onOpenImport;
  final VoidCallback? onOpenSuperSearch;

  /// 交接成功后的会话切换钩子；会话页未接入时为空（结果视图留在素材库）。
  final ValueChanged<String>? onOpenAssistant;

  @override
  ConsumerState<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends ConsumerState<LibraryPage> {
  bool _showTrash = false;
  late final List<Override> _gridScopeOverrides = <Override>[
    libraryViewerLauncherProvider.overrideWith(_libraryViewerLauncher),
  ];

  void _showGrid() {
    final SelectionResultState result = ref.read(selectionResultProvider);
    if (result.target != null) {
      ref.read(selectionResultProvider.notifier).close();
    }
    if (_showTrash) {
      setState(() {
        _showTrash = false;
      });
    }
  }

  void _showTrashView() {
    final SelectionResultState result = ref.read(selectionResultProvider);
    if (result.target != null) {
      ref.read(selectionResultProvider.notifier).close();
    }
    if (!_showTrash) {
      setState(() {
        _showTrash = true;
      });
    }
  }

  Future<void> _openHandoff(SelectionSnapshot snapshot, String query) async {
    if (snapshot.count == 0) return;
    await showTeaDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => HandoffDialog(
        snapshot: snapshot,
        query: query,
        onClose: () => Navigator.of(dialogContext).pop(),
        onHandedOff: (HandoffResult result) {
          Navigator.of(dialogContext).pop();
          if (!mounted) return;
          setState(() {
            _showTrash = false;
          });
          ref.read(selectionResultProvider.notifier).open(
            result.toResultTarget(),
          );
          widget.onOpenAssistant?.call(result.conversationRef);
        },
      ),
    );
  }

  Future<void> _openDelete(List<int> ids) async {
    if (ids.isEmpty) return;
    await showTeaDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) => DeleteAssetsDialog(
        assetIds: List<int>.unmodifiable(ids),
        onDeleted: (List<int> deletedIds) {
          if (!mounted) return;
          ref.read(librarySelectionProvider.notifier).clear();
          final LibraryController controller = ref.read(
            libraryControllerProvider.notifier,
          );
          unawaited(controller.refresh());
          unawaited(controller.reloadTags());
        },
        onClose: () => Navigator.of(dialogContext).pop(),
      ),
    );
  }

  void _refreshAfterViewerClose() {
    if (!mounted) return;
    final LibraryController controller = ref.read(
      libraryControllerProvider.notifier,
    );
    unawaited(controller.refresh());
    unawaited(controller.reloadTags());
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final LibraryState state = ref.watch(libraryControllerProvider);
    final SelectionSnapshot selection = ref.watch(librarySelectionProvider);
    final SelectionResultTarget? resultTarget = ref
        .watch(selectionResultProvider)
        .target;
    final bool showingResult = resultTarget != null;
    final bool overlay = _showTrash || showingResult;
    final List<int> selectedIds = selectedIdsInOrder(state, selection);

    // 查看器关闭（或切换素材后最终关闭）时刷新网格与标签，回写查看器里的
    // 评级 / 收藏 / 打标结果；网格子树在叠层期间保持挂载，上下文不丢。
    ref.listen<ViewerOpenRequest?>(viewerOpenRequestProvider, (
      ViewerOpenRequest? previous,
      ViewerOpenRequest? next,
    ) {
      if (previous != null && next == null) {
        _refreshAfterViewerClose();
      }
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildActionBar(
          context,
          tea,
          state,
          selection,
          selectedIds,
          showingResult,
        ),
        Expanded(
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: Offstage(
                  offstage: overlay,
                  child: ProviderScope(
                    key: const ValueKey<String>('library-grid-scope'),
                    overrides: _gridScopeOverrides,
                    child: LibraryGridWorkspace(
                      onGoImport: widget.onOpenImport,
                    ),
                  ),
                ),
              ),
              if (_showTrash && !showingResult)
                const Positioned.fill(
                  child: TrashView(
                    key: ValueKey<String>('library-trash-view'),
                  ),
                ),
              if (showingResult)
                Positioned.fill(
                  child: SelectionResultView(
                    key: const ValueKey<String>('library-selection-result'),
                    selectionRef: resultTarget.selectionRef,
                    title: resultTarget.title,
                    query: resultTarget.query,
                    onExit: () =>
                        ref.read(selectionResultProvider.notifier).close(),
                    onPreview: (SelectionAsset asset) {
                      unawaited(
                        ref
                            .read(viewerLauncherProvider)
                            .open(
                              assetId: asset.id,
                              orderedAssetIds: <int>[asset.id],
                              startIndex: 0,
                            ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildActionBar(
    BuildContext context,
    TeaThemeExtension tea,
    LibraryState state,
    SelectionSnapshot selection,
    List<int> selectedIds,
    bool showingResult,
  ) {
    final bool gridActive = !_showTrash && !showingResult;
    final bool trashActive = _showTrash && !showingResult;
    final String query = state.filter.search.trim();
    return Container(
      key: const ValueKey<String>('library-action-bar'),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: tea.surface,
        border: Border(bottom: BorderSide(color: tea.border, width: 1)),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: <Widget>[
          TeaButton(
            key: const ValueKey<String>('library-mode-grid'),
            label: '素材库',
            size: TeaButtonSize.small,
            variant: gridActive
                ? TeaButtonVariant.primary
                : TeaButtonVariant.secondary,
            onPressed: _showGrid,
          ),
          TeaButton(
            key: const ValueKey<String>('library-mode-trash'),
            label: '回收站',
            size: TeaButtonSize.small,
            icon: Icons.delete_outline,
            variant: trashActive
                ? TeaButtonVariant.primary
                : TeaButtonVariant.secondary,
            onPressed: _showTrashView,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Text(
              '已选 ${selection.count} 项',
              key: const ValueKey<String>('library-selected-count'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.3,
              ),
            ),
          ),
          TeaButton(
            key: const ValueKey<String>('library-handoff'),
            label: '交给助手',
            size: TeaButtonSize.small,
            icon: Icons.assignment_ind_outlined,
            onPressed: selection.count == 0
                ? null
                : () => unawaited(_openHandoff(selection, query)),
          ),
          TeaButton(
            key: const ValueKey<String>('library-delete'),
            label: '删除所选',
            size: TeaButtonSize.small,
            icon: Icons.delete_outline,
            onPressed: selectedIds.isEmpty
                ? null
                : () => unawaited(_openDelete(selectedIds)),
          ),
          if (widget.onOpenSuperSearch != null)
            TeaButton(
              key: const ValueKey<String>('library-open-super-search'),
              label: '超级搜索',
              size: TeaButtonSize.small,
              icon: Icons.travel_explore_outlined,
              onPressed: widget.onOpenSuperSearch,
            ),
          if (widget.onOpenImport != null)
            TeaButton(
              key: const ValueKey<String>('library-open-import'),
              label: '去入库',
              size: TeaButtonSize.small,
              icon: Icons.inbox_outlined,
              onPressed: widget.onOpenImport,
            ),
        ],
      ),
    );
  }
}
