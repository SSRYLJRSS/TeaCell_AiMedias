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
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_context_menu.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_backend.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_color.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_controller.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_filter.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_models.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_selection.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_thumbnail.dart';

/// 网格 / 海报墙共用素材卡片。
///
/// 交互语义：
/// - 单击：替换选中为当前张；按后端声明的主修饰键（Win/Linux `Ctrl`、macOS `⌘`）加选/减选；
///   `Shift` 范围选；双击经 [ViewerLauncher] 打开查看器；右键将未选中项加入选择后开菜单。
/// - 键盘：聚焦后 `Space` 切换选中、`Enter` 打开查看器、`1–5` 评级、`0` 清除评级、`F` 收藏；
///   这些快捷键只在卡片焦点内生效，不会干扰搜索框（QA J-02）。
class LibraryAssetCard extends ConsumerStatefulWidget {
  const LibraryAssetCard({
    super.key,
    required this.asset,
    required this.index,
    required this.selected,
    required this.orderedIds,
    required this.viewMode,
    required this.colorStrip,
    required this.onTagAssets,
    required this.onExportAssets,
    required this.onMoveAssets,
    this.onSearchDominant,
  });

  final LibraryAsset asset;
  final int index;
  final bool selected;
  final List<int> orderedIds;
  final LibraryViewMode viewMode;
  final ColorStripConfig colorStrip;
  final ValueChanged<List<int>> onTagAssets;
  final ValueChanged<List<int>> onExportAssets;
  final ValueChanged<List<int>> onMoveAssets;
  final ValueChanged<ColorStripSegment>? onSearchDominant;

  @override
  ConsumerState<LibraryAssetCard> createState() => _LibraryAssetCardState();
}

class _LibraryAssetCardState extends ConsumerState<LibraryAssetCard> {
  late final FocusNode _focusNode;
  bool _hovered = false;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode(debugLabel: 'library-card-${widget.asset.id}');
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  void _applySelection({required bool additive, required bool range}) {
    final LibrarySelectionNotifier selection = ref.read(
      librarySelectionProvider.notifier,
    );
    if (range || HardwareKeyboard.instance.isShiftPressed) {
      selection.rangeTo(widget.index, widget.orderedIds);
    } else {
      selection.toggle(widget.asset.id, widget.index, additive: additive);
    }
  }

  void _onTap() {
    if (!mounted) return;
    _focusNode.requestFocus();
    final PlatformCapabilities capabilities = readLibraryCapabilities(ref);
    _applySelection(
      additive: isAdditiveSelectionPressed(capabilities),
      range: false,
    );
  }

  void _onDoubleTap() {
    if (!mounted) return;
    _focusNode.requestFocus();
    unawaited(
      ref
          .read(libraryViewerLauncherProvider)
          .open(
            assetId: widget.asset.id,
            orderedAssetIds: widget.orderedIds,
            startIndex: widget.index,
          ),
    );
  }

  List<int> _keyboardTargets() {
    final SelectionSnapshot snapshot = ref.read(librarySelectionProvider);
    if (!snapshot.isSelected(widget.asset.id)) {
      return <int>[widget.asset.id];
    }
    final List<int> ordered = selectedIdsInOrder(
      ref.read(libraryControllerProvider),
      snapshot,
    );
    return ordered.isEmpty ? <int>[widget.asset.id] : ordered;
  }

  int? _ratingForKey(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.digit0 || key == LogicalKeyboardKey.numpad0) {
      return 0;
    }
    if (key == LogicalKeyboardKey.digit1 || key == LogicalKeyboardKey.numpad1) {
      return 1;
    }
    if (key == LogicalKeyboardKey.digit2 || key == LogicalKeyboardKey.numpad2) {
      return 2;
    }
    if (key == LogicalKeyboardKey.digit3 || key == LogicalKeyboardKey.numpad3) {
      return 3;
    }
    if (key == LogicalKeyboardKey.digit4 || key == LogicalKeyboardKey.numpad4) {
      return 4;
    }
    if (key == LogicalKeyboardKey.digit5 || key == LogicalKeyboardKey.numpad5) {
      return 5;
    }
    return null;
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final LogicalKeyboardKey key = event.logicalKey;
    if (key == LogicalKeyboardKey.space) {
      _applySelection(
        additive: true,
        range: HardwareKeyboard.instance.isShiftPressed,
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      unawaited(
        ref
            .read(libraryViewerLauncherProvider)
            .open(
              assetId: widget.asset.id,
              orderedAssetIds: widget.orderedIds,
              startIndex: widget.index,
            ),
      );
      return KeyEventResult.handled;
    }
    final HardwareKeyboard keyboard = HardwareKeyboard.instance;
    final bool hasModifier =
        keyboard.isControlPressed ||
        keyboard.isMetaPressed ||
        keyboard.isAltPressed;
    if (hasModifier) return KeyEventResult.ignored;
    final int? rating = _ratingForKey(key);
    if (rating != null) {
      unawaited(
        ref
            .read(libraryControllerProvider.notifier)
            .applyRating(ids: _keyboardTargets(), rating: rating),
      );
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyF) {
      unawaited(
        ref
            .read(libraryControllerProvider.notifier)
            .toggleFavorite(ids: _keyboardTargets()),
      );
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _onSecondaryTapDown(TapDownDetails details) {
    if (!mounted) return;
    _focusNode.requestFocus();
    final SelectionSnapshot snapshot = ref.read(librarySelectionProvider);
    if (!snapshot.isSelected(widget.asset.id)) {
      ref
          .read(librarySelectionProvider.notifier)
          .toggle(widget.asset.id, widget.index, additive: true);
    }
    _openContextMenu(details.globalPosition);
  }

  void _openContextMenu(Offset globalPosition) {
    final SelectionSnapshot snapshot = ref.read(librarySelectionProvider);
    final LibraryState state = ref.read(libraryControllerProvider);
    final List<int> ordered = selectedIdsInOrder(state, snapshot);
    final List<int> targets = ordered.isEmpty
        ? <int>[widget.asset.id]
        : ordered;
    final LibraryController controller = ref.read(
      libraryControllerProvider.notifier,
    );
    final Map<int, LibraryAsset> byId = <int, LibraryAsset>{
      for (final LibraryAsset asset in state.items) asset.id: asset,
    };
    final bool allFavorite =
        targets.isNotEmpty &&
        targets.every((int id) => byId[id]?.isFavorite ?? false);
    final bool single = targets.length == 1;
    final bool truncated = snapshot.truncated;
    final List<TeaMenuEntry> entries = <TeaMenuEntry>[
      TeaMenuItem(
        label: '打标…',
        icon: Icons.sell_outlined,
        onSelected: () => widget.onTagAssets(targets),
      ),
      TeaMenuItem(
        label: '复制导出…',
        icon: Icons.copy_outlined,
        onSelected: () => widget.onExportAssets(targets),
      ),
      TeaMenuItem(
        label: '移动到分库…',
        icon: Icons.drive_file_move_outlined,
        onSelected: () => widget.onMoveAssets(targets),
      ),
      const TeaMenuDivider(),
      for (final int star in const <int>[5, 4, 3, 2, 1])
        TeaMenuItem(
          label: '设为 $star 星',
          onSelected: () =>
              unawaited(controller.applyRating(ids: targets, rating: star)),
        ),
      TeaMenuItem(
        label: '清除评级',
        onSelected: () =>
            unawaited(controller.applyRating(ids: targets, rating: 0)),
      ),
      TeaMenuItem(
        label: allFavorite ? '取消收藏' : '收藏',
        icon: Icons.star_border,
        onSelected: () => unawaited(controller.toggleFavorite(ids: targets)),
      ),
      const TeaMenuDivider(),
      TeaMenuItem(
        label: '在文件夹中显示',
        icon: Icons.folder_open_outlined,
        enabled: single,
        onSelected: () => unawaited(_revealAsset(targets.first)),
      ),
      TeaMenuItem(
        label: '用默认程序打开',
        icon: Icons.open_in_new,
        enabled: single,
        onSelected: () => unawaited(_openAssetExternal(targets.first)),
      ),
      const TeaMenuDivider(),
      TeaMenuItem(
        label: '全选',
        shortcut: '${readLibraryCapabilities(ref).primaryModifierLabel}+A',
        onSelected: () => unawaited(controller.selectAll()),
      ),
      TeaMenuItem(
        label: '反选',
        shortcut: '${readLibraryCapabilities(ref).primaryModifierLabel}+I',
        enabled: !truncated,
        onSelected: () => unawaited(controller.invertSelection()),
      ),
      TeaMenuItem(
        label: '取消选择',
        onSelected: () => ref.read(librarySelectionProvider.notifier).clear(),
      ),
    ];
    unawaited(
      TeaContextMenu.show(
        context: context,
        globalPosition: globalPosition,
        entries: entries,
        semanticLabel: '素材操作',
      ),
    );
  }

  Future<String?> _firstPath(int assetId) async {
    final List<String> paths = await ref
        .read(libraryBackendProvider)
        .getAssetUrls(<int>[assetId]);
    return paths.isEmpty ? null : paths.first;
  }

  Future<void> _revealAsset(int assetId) async {
    try {
      final String? path = await _firstPath(assetId);
      if (path == null || path.isEmpty) {
        _reportPathUnavailable();
        return;
      }
      await ref.read(libraryBackendProvider).revealInFolder(path);
    } catch (error) {
      _reportActionError(error, 'library-reveal');
    }
  }

  Future<void> _openAssetExternal(int assetId) async {
    try {
      final String? path = await _firstPath(assetId);
      if (path == null || path.isEmpty) {
        _reportPathUnavailable();
        return;
      }
      await ref.read(libraryBackendProvider).openFileExternal(path);
    } catch (error) {
      _reportActionError(error, 'library-open-external');
    }
  }

  void _reportPathUnavailable() {
    _reportActionError(
      TeaAppError(
        code: TeaErrorCodes.notFound,
        message: '未找到素材路径。',
        requestId: RequestId.next('library-path'),
        durationMs: 0,
      ),
      'library-path',
    );
  }

  void _reportActionError(Object error, String operation) {
    if (!mounted) return;
    ref
        .read(libraryControllerProvider.notifier)
        .reportError(error, operation: operation);
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final LibraryAsset asset = widget.asset;
    final bool stripVisible =
        widget.colorStrip.visibleInGrid && asset.palette.isNotEmpty;
    final double stripSlot = widget.colorStrip.visibleInGrid
        ? widget.colorStrip.gridSlotHeight
        : 0;
    final List<ColorStripSegment> segments = stripVisible
        ? segmentsFromPalette(asset.palette)
        : const <ColorStripSegment>[];
    final String sizeLabel = asset.resolutionLabel.isNotEmpty
        ? asset.resolutionLabel
        : formatFileSize(asset.fileSize);
    final String infoLine = <String>[
      asset.fileName,
      sizeLabel,
      ...asset.tags.take(2).map((LibraryTag tag) => tag.name),
    ].where((String part) => part.isNotEmpty).join(' · ');
    final String kindLabel = asset.isVideo ? '视频' : '图片';
    final String semanticLabel =
        '${asset.fileName}，$kindLabel'
        '${asset.rating > 0 ? '，评级 ${asset.rating} 星' : ''}'
        '${asset.isFavorite ? '，已收藏' : ''}'
        '${widget.selected ? '，已选中' : ''}';
    final BorderRadius radius = BorderRadius.circular(tea.radiusCard);
    final bool poster = widget.viewMode == LibraryViewMode.posterWall;

    final Widget media = Stack(
      fit: StackFit.expand,
      children: <Widget>[
        LibraryThumbnail(asset: asset),
        if (asset.isVideo)
          Positioned(
            right: 4,
            bottom: 4,
            child: _Badge(
              background: tea.overlay,
              child: asset.durationMs != null
                  ? Text(
                      formatDuration(asset.durationMs!),
                      style: teaTextStyle(
                        context,
                        fontSize: 9.5,
                        color: tea.stageImage,
                        height: 1.2,
                      ),
                    )
                  : Icon(
                      Icons.videocam_outlined,
                      size: 10,
                      color: tea.stageImage,
                    ),
            ),
          ),
        if (asset.rating > 0)
          Positioned(
            left: 4,
            bottom: 4,
            child: _Badge(
              key: ValueKey<String>('card-rating-${asset.id}'),
              background: tea.overlay,
              child: Text(
                '★' * asset.rating,
                style: TextStyle(fontSize: 9.5, color: tea.rating, height: 1.1),
              ),
            ),
          ),
        if (widget.selected)
          Positioned(
            left: 4,
            top: 4,
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: tea.accent,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.check, size: 12, color: tea.onAccent),
            ),
          ),
        if (asset.isFavorite)
          Positioned(
            right: 4,
            top: 4,
            child: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: tea.overlay,
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.star, size: 11, color: tea.rating),
            ),
          ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: _hovered ? 1 : 0,
              duration: const Duration(milliseconds: 120),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                color: tea.overlay.withValues(alpha: 0.62),
                child: Text(
                  infoLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: teaTextStyle(
                    context,
                    fontSize: poster ? 11.5 : 10.5,
                    fontWeight: FontWeight.w500,
                    color: tea.stageImage,
                    height: 1.2,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );

    return Tooltip(
      message: infoLine,
      waitDuration: const Duration(milliseconds: 350),
      child: Semantics(
        container: true,
        button: true,
        selected: widget.selected,
        label: semanticLabel,
        onTap: _onTap,
        child: Focus(
          focusNode: _focusNode,
          onKeyEvent: _onKeyEvent,
          onFocusChange: (bool focused) {
            if (focused != _focused && mounted) {
              setState(() => _focused = focused);
            }
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) {
              if (!_hovered && mounted) setState(() => _hovered = true);
            },
            onExit: (_) {
              if (_hovered && mounted) setState(() => _hovered = false);
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _onTap,
              onDoubleTap: _onDoubleTap,
              onSecondaryTapDown: _onSecondaryTapDown,
              child: Container(
                key: ValueKey<String>('library-card-${asset.id}'),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: tea.surfaceRaised,
                  borderRadius: radius,
                  border: Border.all(
                    color: widget.selected
                        ? tea.accent
                        : _hovered
                        ? tea.borderStrong
                        : tea.border,
                    width: widget.selected ? 2 : 1,
                  ),
                  boxShadow: _focused ? teaFocusRing(tea) : null,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(child: media),
                    if (stripSlot > 0)
                      SizedBox(
                        height: stripSlot,
                        child: segments.isEmpty
                            ? ColoredBox(color: tea.surface)
                            : ColorStrip(
                                palette: segments,
                                mode: widget.colorStrip.mode,
                                height: widget.colorStrip.height,
                                count: widget.colorStrip.count,
                                dominantKey: ValueKey<String>(
                                  'color-dominant-${asset.id}',
                                ),
                                onSearchDominant: widget.onSearchDominant,
                              ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({super.key, required this.background, required this.child});

  final Color background;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(tea.radiusControl / 2),
      ),
      child: child,
    );
  }
}
