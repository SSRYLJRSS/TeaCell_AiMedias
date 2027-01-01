import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_controller.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_filter.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_selection.dart';

/// 素材库顶栏：搜索、筛选摘要、排序、视图切换、总项数、选择计数与批量动作。
class LibraryToolbar extends ConsumerStatefulWidget {
  const LibraryToolbar({
    super.key,
    required this.onTagSelected,
    required this.onExportSelected,
    required this.onMoveSelected,
  });

  final VoidCallback onTagSelected;
  final VoidCallback onExportSelected;
  final VoidCallback onMoveSelected;

  @override
  ConsumerState<LibraryToolbar> createState() => _LibraryToolbarState();
}

class _LibraryToolbarState extends ConsumerState<LibraryToolbar> {
  late final TextEditingController _searchController;
  final GlobalKey _sortAnchorKey = GlobalKey(debugLabel: 'library-sort-anchor');

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController(
      text: ref.read(libraryControllerProvider).filter.search,
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openSortMenu(BuildContext anchorContext) {
    final RenderBox? box = anchorContext.findRenderObject() as RenderBox?;
    final Offset position = box == null
        ? const Offset(240, 88)
        : box.localToGlobal(Offset(0, box.size.height + 2));
    final LibraryFilter filter = ref.read(libraryControllerProvider).filter;
    unawaited(
      TeaContextMenu.show(
        context: anchorContext,
        globalPosition: position,
        semanticLabel: '排序方式',
        entries: <TeaMenuEntry>[
          for (final LibrarySortField field in LibrarySortField.values)
            TeaMenuItem(
              label: field == filter.sortBy ? '✓ ${field.label}' : field.label,
              onSelected: () {
                ref
                    .read(libraryControllerProvider.notifier)
                    .setFilter(filter.copyWith(sortBy: field));
              },
            ),
        ],
      ),
    );
  }

  void _onSearchChanged(String value) {
    final LibraryController controller = ref.read(
      libraryControllerProvider.notifier,
    );
    final LibraryFilter filter = ref.read(libraryControllerProvider).filter;
    controller.setFilter(filter.copyWith(search: value));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<LibraryState>(libraryControllerProvider, (
      LibraryState? previous,
      LibraryState next,
    ) {
      if (_searchController.text != next.filter.search) {
        _searchController.text = next.filter.search;
      }
    });
    final LibraryState state = ref.watch(libraryControllerProvider);
    final SelectionSnapshot snapshot = ref.watch(librarySelectionProvider);
    final PlatformCapabilities capabilities = watchLibraryCapabilities(ref);
    final LibraryController controller = ref.read(
      libraryControllerProvider.notifier,
    );
    final LibrarySelectionNotifier selection = ref.read(
      librarySelectionProvider.notifier,
    );
    final TeaThemeExtension tea = context.tea;
    final LibraryFilter filter = state.filter;
    final bool selectedAny = snapshot.count > 0;
    final bool truncated = snapshot.truncated;
    final String selectionLabel = truncated
        ? '已选中 ${snapshot.count} / ${snapshot.selectionTotal} 项'
        : '已选中 ${snapshot.count} 项';
    final bool noResults = state.items.isEmpty && state.total == 0;
    final String modifier = capabilities.primaryModifierLabel;

    return Container(
      key: const ValueKey<String>('library-toolbar'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: tea.surface,
        border: Border(bottom: BorderSide(color: tea.border, width: 1)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          SizedBox(
            width: 220,
            child: SearchInput(
              key: const ValueKey<String>('library-search'),
              controller: _searchController,
              hintText: '搜索标题 / 文件名 / 标签…',
              semanticLabel: '搜索素材',
              onChanged: _onSearchChanged,
              onSubmitted: _onSearchChanged,
            ),
          ),
          Builder(
            key: _sortAnchorKey,
            builder: (BuildContext anchorContext) => TeaButton(
              key: const ValueKey<String>('library-sort-button'),
              label: '排序：${filter.sortBy.label}',
              size: TeaButtonSize.small,
              tooltip: '排序方式',
              onPressed: () => _openSortMenu(anchorContext),
            ),
          ),
          TeaButton(
            key: const ValueKey<String>('library-sort-dir'),
            label: filter.sortDir.glyph,
            size: TeaButtonSize.small,
            tooltip: filter.sortDir.toggleHint,
            semanticLabel: '切换排序方向，${filter.sortDir.toggleHint}',
            onPressed: () => controller.setFilter(
              filter.copyWith(sortDir: filter.sortDir.toggled),
            ),
          ),
          TeaButton(
            key: const ValueKey<String>('library-view-grid'),
            label: LibraryViewMode.grid.label,
            size: TeaButtonSize.small,
            variant: state.viewMode == LibraryViewMode.grid
                ? TeaButtonVariant.primary
                : TeaButtonVariant.secondary,
            onPressed: () => controller.setViewMode(LibraryViewMode.grid),
          ),
          TeaButton(
            key: const ValueKey<String>('library-view-poster'),
            label: LibraryViewMode.posterWall.label,
            size: TeaButtonSize.small,
            variant: state.viewMode == LibraryViewMode.posterWall
                ? TeaButtonVariant.primary
                : TeaButtonVariant.secondary,
            onPressed: () => controller.setViewMode(LibraryViewMode.posterWall),
          ),
          Text(
            '${state.total} 项',
            key: const ValueKey<String>('library-total-count'),
            style: teaTextStyle(
              context,
              fontSize: 12,
              color: tea.textSecondary,
              height: 1.2,
            ),
          ),
          if (state.loading)
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(
                strokeWidth: 1.6,
                color: tea.accent,
              ),
            ),
          TeaButton(
            key: const ValueKey<String>('toolbar-select-all'),
            label: '全选',
            size: TeaButtonSize.small,
            variant: TeaButtonVariant.ghost,
            tooltip: '全选当前筛选结果（$modifier+A）',
            onPressed: noResults
                ? null
                : () => unawaited(controller.selectAll()),
          ),
          TeaButton(
            key: const ValueKey<String>('toolbar-invert'),
            label: '反选',
            size: TeaButtonSize.small,
            variant: TeaButtonVariant.ghost,
            tooltip: truncated
                ? '当前结果超过 100000 张，反选在截断集合上没有定义，请先收窄条件'
                : '反选当前筛选结果（$modifier+I）',
            onPressed: noResults || truncated
                ? null
                : () => unawaited(controller.invertSelection()),
          ),
          if (filter.hasActiveFilter) ...<Widget>[
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Text(
                describeLibraryFilter(filter),
                key: const ValueKey<String>('library-filter-summary'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.textTertiary,
                  height: 1.2,
                ),
              ),
            ),
            TeaButton(
              key: const ValueKey<String>('toolbar-clear-filter'),
              label: '清除筛选',
              size: TeaButtonSize.small,
              variant: TeaButtonVariant.ghost,
              onPressed: controller.clearFilter,
            ),
          ],
          if (selectedAny) ...<Widget>[
            Text(
              selectionLabel,
              key: const ValueKey<String>('library-selection-count'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                fontWeight: truncated ? FontWeight.w600 : FontWeight.w400,
                color: truncated ? tea.status : tea.textSecondary,
                height: 1.2,
              ),
            ),
            TeaButton(
              key: const ValueKey<String>('toolbar-tag'),
              label: '打标',
              size: TeaButtonSize.small,
              tooltip: '为所选素材挂标签',
              onPressed: widget.onTagSelected,
            ),
            TeaButton(
              key: const ValueKey<String>('toolbar-export'),
              label: '导出',
              size: TeaButtonSize.small,
              tooltip: '复制导出所选素材',
              onPressed: widget.onExportSelected,
            ),
            TeaButton(
              key: const ValueKey<String>('toolbar-move'),
              label: '移动',
              size: TeaButtonSize.small,
              tooltip: '在总仓内移动到分库',
              onPressed: widget.onMoveSelected,
            ),
            TeaButton(
              key: const ValueKey<String>('toolbar-favorite'),
              label: '收藏',
              icon: Icons.star_border,
              size: TeaButtonSize.small,
              tooltip: '收藏 / 取消收藏所选素材',
              onPressed: () => unawaited(
                controller.toggleFavorite(
                  ids: selectedIdsInOrder(
                    ref.read(libraryControllerProvider),
                    ref.read(librarySelectionProvider),
                  ),
                ),
              ),
            ),
            TeaButton(
              key: const ValueKey<String>('toolbar-clear-selection'),
              label: '取消选择',
              size: TeaButtonSize.small,
              variant: TeaButtonVariant.ghost,
              onPressed: selection.clear,
            ),
          ],
        ],
      ),
    );
  }
}
