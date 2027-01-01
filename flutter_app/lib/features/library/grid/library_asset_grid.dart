import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_asset_card.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_controller.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_filter.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_models.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_selection.dart';

/// 素材库主网格：标准视图固定 5 列，海报墙 3 列放大卡片。
class LibraryAssetGrid extends ConsumerStatefulWidget {
  const LibraryAssetGrid({
    super.key,
    required this.onTagAssets,
    required this.onExportAssets,
    required this.onMoveAssets,
    this.onGoImport,
  });

  static const int gridColumns = 5;
  static const int posterWallColumns = 3;
  static const double gap = 8;
  static const double padding = 12;

  final ValueChanged<List<int>> onTagAssets;
  final ValueChanged<List<int>> onExportAssets;
  final ValueChanged<List<int>> onMoveAssets;
  final VoidCallback? onGoImport;

  @override
  ConsumerState<LibraryAssetGrid> createState() => _LibraryAssetGridState();
}

class _LibraryAssetGridState extends ConsumerState<LibraryAssetGrid> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final ScrollPosition position = _scrollController.position;
    if (position.maxScrollExtent - position.pixels > 320) return;
    final LibraryState state = ref.read(libraryControllerProvider);
    if (state.loading ||
        state.loadingMore ||
        state.items.length >= state.total) {
      return;
    }
    unawaited(ref.read(libraryControllerProvider.notifier).loadMore());
  }

  @override
  Widget build(BuildContext context) {
    final LibraryState state = ref.watch(libraryControllerProvider);
    final SelectionSnapshot snapshot = ref.watch(librarySelectionProvider);
    final LibraryController controller = ref.read(
      libraryControllerProvider.notifier,
    );
    if (state.items.isEmpty) {
      return _buildEmptyState(context, state, controller);
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final bool poster = state.viewMode == LibraryViewMode.posterWall;
        final int columns = poster
            ? LibraryAssetGrid.posterWallColumns
            : LibraryAssetGrid.gridColumns;
        const double gap = LibraryAssetGrid.gap;
        const double padding = LibraryAssetGrid.padding;
        final double usable = math.max(
          1,
          constraints.maxWidth - padding * 2 - gap * (columns - 1),
        );
        final double cellWidth = usable / columns;
        // 标准网格 4:3；海报墙 16:10。
        final double aspect = poster ? 10 / 16 : 3 / 4;
        final double stripSlot = state.colorStrip.visibleInGrid
            ? state.colorStrip.gridSlotHeight
            : 0;
        final double mainAxisExtent = cellWidth * aspect + stripSlot + 2;
        final List<int> orderedIds = state.orderedIds;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (!mounted) return;
            ref.read(librarySelectionProvider.notifier).clear();
          },
          child: CustomScrollView(
            key: const ValueKey<String>('library-grid-scroll'),
            controller: _scrollController,
            slivers: <Widget>[
              SliverPadding(
                padding: const EdgeInsets.all(padding),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: gap,
                    crossAxisSpacing: gap,
                    mainAxisExtent: mainAxisExtent,
                  ),
                  itemCount: state.items.length,
                  itemBuilder: (BuildContext context, int index) {
                    final LibraryAsset asset = state.items[index];
                    return LibraryAssetCard(
                      key: ValueKey<int>(asset.id),
                      asset: asset,
                      index: index,
                      selected: snapshot.isSelected(asset.id),
                      orderedIds: orderedIds,
                      viewMode: state.viewMode,
                      colorStrip: state.colorStrip,
                      onTagAssets: widget.onTagAssets,
                      onExportAssets: widget.onExportAssets,
                      onMoveAssets: widget.onMoveAssets,
                      onSearchDominant: controller.applyDominantColorSegment,
                    );
                  },
                ),
              ),
              SliverToBoxAdapter(
                child: _GridFooter(state: state, controller: controller),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildEmptyState(
    BuildContext context,
    LibraryState state,
    LibraryController controller,
  ) {
    final TeaThemeExtension tea = context.tea;
    if (state.loading) {
      return Center(
        key: const ValueKey<String>('library-empty-loading'),
        child: Text(
          '加载中…',
          style: teaTextStyle(context, fontSize: 13, color: tea.textSecondary),
        ),
      );
    }
    if (state.error != null) {
      return Center(
        key: const ValueKey<String>('library-empty-error'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.error_outline, size: 24, color: tea.danger),
            const SizedBox(height: 8),
            Text(
              '素材加载失败',
              style: teaTextStyle(
                context,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            TeaButton(
              key: const ValueKey<String>('library-retry'),
              label: '重试',
              size: TeaButtonSize.small,
              onPressed: () => unawaited(controller.refresh()),
            ),
          ],
        ),
      );
    }
    if (state.total == 0 && state.hasActiveFilter) {
      return Center(
        key: const ValueKey<String>('library-empty-filtered'),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.filter_alt_off_outlined,
                size: 24,
                color: tea.textTertiary,
              ),
              const SizedBox(height: 8),
              Text(
                '没有符合条件的素材',
                style: teaTextStyle(
                  context,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                describeLibraryFilter(state.filter),
                textAlign: TextAlign.center,
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.textTertiary,
                ),
              ),
              const SizedBox(height: 10),
              TeaButton(
                key: const ValueKey<String>('library-clear-filter'),
                label: '清除筛选条件',
                size: TeaButtonSize.small,
                onPressed: controller.clearFilter,
              ),
            ],
          ),
        ),
      );
    }
    if (state.total == 0) {
      return Center(
        key: const ValueKey<String>('library-empty-library'),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.photo_library_outlined,
                size: 26,
                color: tea.textTertiary,
              ),
              const SizedBox(height: 8),
              Text(
                '素材库还是空的',
                style: teaTextStyle(
                  context,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '先导入一些图片或视频，再配置 AI 打标',
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.textTertiary,
                ),
              ),
              if (widget.onGoImport != null) ...<Widget>[
                const SizedBox(height: 10),
                TeaButton(
                  key: const ValueKey<String>('library-go-import'),
                  label: '去导入素材',
                  variant: TeaButtonVariant.primary,
                  size: TeaButtonSize.small,
                  onPressed: widget.onGoImport,
                ),
              ],
            ],
          ),
        ),
      );
    }
    return Center(
      key: const ValueKey<String>('library-empty-page'),
      child: Text(
        '没有匹配的素材',
        style: teaTextStyle(context, fontSize: 13, color: tea.textSecondary),
      ),
    );
  }
}

class _GridFooter extends StatelessWidget {
  const _GridFooter({required this.state, required this.controller});

  final LibraryState state;
  final LibraryController controller;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final bool hasMore = state.items.length < state.total;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          if (state.loadingMore) ...<Widget>[
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(
                strokeWidth: 1.6,
                color: tea.accent,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '加载更多…',
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                color: tea.textSecondary,
              ),
            ),
          ] else if (hasMore)
            TeaButton(
              key: const ValueKey<String>('library-load-more'),
              label: '加载更多（已显示 ${state.items.length} / ${state.total}）',
              size: TeaButtonSize.small,
              onPressed: () => unawaited(controller.loadMore()),
            )
          else
            Text(
              '已显示全部 ${state.total} 项',
              key: const ValueKey<String>('library-grid-footer-count'),
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.textTertiary,
              ),
            ),
        ],
      ),
    );
  }
}
