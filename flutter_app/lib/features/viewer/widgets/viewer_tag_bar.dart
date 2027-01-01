import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tea_theme.dart';
import '../../../core/widgets/tea_focus.dart';
import '../viewer_models.dart';
import 'viewer_icon_button.dart';

/// 舞台下方标签栏（展开 128 / 收起 32）：
/// - 一句话描述只读展示（非空才显示）；
/// - 标签按分面分组（未知分面归入「其他」）；
/// - 空标签显示「未打标」；
/// - 每个 chip 可移除，头部可打开添加标签对话框。
class ViewerTagBar extends StatelessWidget {
  const ViewerTagBar({
    super.key,
    required this.tags,
    required this.contentDescription,
    required this.collapsed,
    required this.onToggleCollapsed,
    required this.onRemoveTag,
    required this.onAddTag,
    this.facets = const <ViewerTagFacet>[],
  });

  final List<ViewerTag> tags;
  final String contentDescription;
  final bool collapsed;
  final VoidCallback onToggleCollapsed;
  final ValueChanged<ViewerTag> onRemoveTag;
  final VoidCallback onAddTag;
  final List<ViewerTagFacet> facets;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return SizedBox(
      key: const Key('viewer-tagbar'),
      height: collapsed ? 32 : 128,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tea.bg,
          border: Border(top: BorderSide(color: tea.border)),
        ),
        child: Column(
          children: <Widget>[
            SizedBox(
              height: 32,
              child: Padding(
                padding: const EdgeInsets.only(left: 8, right: 6),
                child: Row(
                  children: <Widget>[
                    ViewerIconButton(
                      label: collapsed ? '展开' : '收起',
                      icon: collapsed ? Icons.expand_more : Icons.expand_less,
                      size: 24,
                      iconSize: 18,
                      onPressed: onToggleCollapsed,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      '标签',
                      style: teaTextStyle(
                        context,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${tags.length} 项',
                      key: const Key('viewer-tagbar-count'),
                      style: teaTextStyle(
                        context,
                        fontSize: 11,
                        color: tea.textSecondary,
                      ),
                    ),
                    const Spacer(),
                    ViewerIconButton(
                      label: '添加标签',
                      icon: Icons.add,
                      size: 24,
                      iconSize: 18,
                      onPressed: onAddTag,
                    ),
                  ],
                ),
              ),
            ),
            if (!collapsed)
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (contentDescription.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            contentDescription,
                            key: const Key('viewer-content-description'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: teaTextStyle(
                              context,
                              fontSize: 11,
                              color: tea.textSecondary,
                            ),
                          ),
                        ),
                      if (tags.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            '未打标',
                            key: const Key('viewer-tagbar-empty'),
                            style: teaTextStyle(
                              context,
                              fontSize: 12,
                              color: tea.textTertiary,
                            ),
                          ),
                        )
                      else
                        LayoutBuilder(
                          builder:
                              (BuildContext context, BoxConstraints constraints) {
                                final bool twoColumns =
                                    constraints.maxWidth >= 520;
                                final double groupWidth = twoColumns
                                    ? (constraints.maxWidth - 16) / 2
                                    : constraints.maxWidth;
                                final List<_TagGroup> groups = _groupTags();
                                return Wrap(
                                  spacing: 16,
                                  runSpacing: 6,
                                  children: <Widget>[
                                    for (final _TagGroup group in groups)
                                      SizedBox(
                                        width: groupWidth,
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            SizedBox(
                                              width: 72,
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.only(
                                                      top: 4,
                                                    ),
                                                child: Text(
                                                  group.label,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: teaTextStyle(
                                                    context,
                                                    fontSize: 11,
                                                    color: tea.textSecondary,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            Expanded(
                                              child: Wrap(
                                                spacing: 6,
                                                runSpacing: 4,
                                                children: <Widget>[
                                                  for (final ViewerTag tag
                                                      in group.tags)
                                                    _ViewerTagChip(
                                                      tag: tag,
                                                      onRemove: () =>
                                                          onRemoveTag(tag),
                                                    ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                );
                              },
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<_TagGroup> _groupTags() {
    final Map<String, String> facetNames = <String, String>{
      for (final ViewerTagFacet facet in facets)
        facet.key: facet.displayName,
    };
    final List<String> knownKeys = <String>[
      for (final ViewerTagFacet facet in facets)
        if (facet.key.isNotEmpty) facet.key,
    ];
    final Map<String, List<ViewerTag>> byFacet = <String, List<ViewerTag>>{};
    for (final ViewerTag tag in tags) {
      byFacet.putIfAbsent(tag.facetKey, () => <ViewerTag>[]).add(tag);
    }
    final List<_TagGroup> groups = <_TagGroup>[];
    final Set<String> seen = <String>{};
    for (final String key in knownKeys) {
      final List<ViewerTag>? list = byFacet[key];
      if (list == null || list.isEmpty) continue;
      seen.add(key);
      groups.add(_TagGroup(facetNames[key] ?? key, list));
    }
    final List<String> unknownKeys = byFacet.keys
        .where((String key) => !seen.contains(key))
        .toList(growable: false);
    for (final String key in unknownKeys) {
      final List<ViewerTag> list = byFacet[key]!;
      if (list.isEmpty) continue;
      groups.add(_TagGroup(facetNames[key] ?? '其他', list));
    }
    return groups;
  }
}

class _TagGroup {
  const _TagGroup(this.label, this.tags);

  final String label;
  final List<ViewerTag> tags;
}

class _ViewerTagChip extends StatelessWidget {
  const _ViewerTagChip({required this.tag, required this.onRemove});

  final ViewerTag tag;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final Widget body = Container(
      height: 24,
      padding: const EdgeInsets.only(left: 8, right: 0),
      decoration: BoxDecoration(
        color: tea.surface,
        borderRadius: BorderRadius.circular(tea.radiusControl),
        border: Border.all(color: tea.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            tag.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: teaTextStyle(context, fontSize: 11, color: tea.text),
          ),
          ViewerIconButton(
            label: '移除标签 ${tag.name}',
            icon: Icons.close,
            size: 22,
            iconSize: 12,
            foreground: tea.textSecondary,
            onPressed: onRemove,
          ),
        ],
      ),
    );
    return Tooltip(
      message: tag.path.isNotEmpty ? tag.path : tag.name,
      excludeFromSemantics: true,
      waitDuration: const Duration(milliseconds: 400),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 200),
        child: body,
      ),
    );
  }
}
