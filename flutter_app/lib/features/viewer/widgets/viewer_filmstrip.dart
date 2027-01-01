import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tea_theme.dart';
import '../../../core/widgets/tea_focus.dart';
import '../viewer_models.dart';
import 'viewer_icon_button.dart';

/// 底部胶片条：单行横向滚动缩略图（56×56），当前项 accent 描边；
/// 两侧上一张/下一张按钮；未加载的条目由瓦片懒请求补齐元数据。
class ViewerFilmstrip extends StatelessWidget {
  const ViewerFilmstrip({
    super.key,
    required this.order,
    required this.assets,
    required this.currentId,
    required this.onJump,
    required this.onRequestAsset,
    this.height = 80,
  });

  final List<int> order;
  final Map<int, ViewerAsset> assets;
  final int currentId;
  final ValueChanged<int> onJump;
  final ValueChanged<int> onRequestAsset;
  final double height;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final int index = order.indexOf(currentId);
    final bool canStep = order.isNotEmpty;
    return SizedBox(
      key: const Key('viewer-filmstrip'),
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tea.bg,
          border: Border(top: BorderSide(color: tea.border)),
        ),
        child: Row(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: ViewerIconButton(
                label: '上一张',
                icon: Icons.chevron_left,
                size: 36,
                iconSize: 22,
                onPressed: canStep && index > 0
                    ? () => onJump(index - 1)
                    : (canStep ? () => onJump(0) : null),
              ),
            ),
            Expanded(
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(vertical: 12),
                itemCount: order.length,
                separatorBuilder: (BuildContext context, int i) =>
                    const SizedBox(width: 4),
                itemBuilder: (BuildContext context, int i) {
                  final int id = order[i];
                  return _FilmstripTile(
                    key: ValueKey<String>('filmstrip-item-$id'),
                    id: id,
                    asset: assets[id],
                    index: i,
                    selected: id == currentId,
                    onTap: () => onJump(i),
                    onRequestAsset: onRequestAsset,
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: ViewerIconButton(
                label: '下一张',
                icon: Icons.chevron_right,
                size: 36,
                iconSize: 22,
                onPressed: canStep
                    ? () => onJump(
                        index < 0
                            ? 0
                            : (index + 1 < order.length
                                  ? index + 1
                                  : order.length - 1),
                      )
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilmstripTile extends StatefulWidget {
  const _FilmstripTile({
    super.key,
    required this.id,
    required this.asset,
    required this.index,
    required this.selected,
    required this.onTap,
    required this.onRequestAsset,
  });

  final int id;
  final ViewerAsset? asset;
  final int index;
  final bool selected;
  final VoidCallback onTap;
  final ValueChanged<int> onRequestAsset;

  @override
  State<_FilmstripTile> createState() => _FilmstripTileState();
}

class _FilmstripTileState extends State<_FilmstripTile> {
  @override
  void initState() {
    super.initState();
    _requestIfNeeded();
  }

  @override
  void didUpdateWidget(covariant _FilmstripTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset == null && widget.asset == null) return;
    _requestIfNeeded();
  }

  void _requestIfNeeded() {
    if (widget.asset != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.asset == null) {
        widget.onRequestAsset(widget.id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final ViewerAsset? asset = widget.asset;
    final String label = '第 ${widget.index + 1} 张：${asset?.fileName ?? ''}';
    final Widget placeholder = ColoredBox(
      color: tea.surface,
      child: Center(
        child: Icon(
          asset?.isVideo == true
              ? Icons.movie_outlined
              : Icons.image_outlined,
          size: 18,
          color: tea.textTertiary,
        ),
      ),
    );
    final String? placeholderPath = asset?.placeholderPath;
    final Widget thumb = placeholderPath != null && placeholderPath.isNotEmpty
        ? Image.file(
            File(placeholderPath),
            fit: BoxFit.cover,
            filterQuality: FilterQuality.low,
            errorBuilder:
                (BuildContext context, Object error, StackTrace? stack) =>
                    placeholder,
          )
        : placeholder;
    return Semantics(
      label: label,
      button: true,
      selected: widget.selected,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        waitDuration: const Duration(milliseconds: 400),
        child: TeaPressable(
          onActivate: widget.onTap,
          builder: (BuildContext context, TeaPressableState state) {
            return Container(
              width: 56,
              height: 56,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: tea.surface,
                borderRadius: BorderRadius.circular(tea.radiusControl),
                border: Border.all(
                  color: widget.selected ? tea.accent : tea.border,
                  width: widget.selected ? 2 : 1,
                ),
                boxShadow: state.focused ? teaFocusRing(tea) : null,
              ),
              child: thumb,
            );
          },
        ),
      ),
    );
  }
}
