import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_backend.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_controller.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_filter.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_models.dart';

/// 素材库左侧栏：类型筛选、评级筛选与按分面分组的标签树。
class LibrarySidebar extends ConsumerStatefulWidget {
  const LibrarySidebar({super.key});

  @override
  ConsumerState<LibrarySidebar> createState() => _LibrarySidebarState();
}

class _LibrarySidebarState extends ConsumerState<LibrarySidebar> {
  final TextEditingController _tagSearchController = TextEditingController();
  final Set<String> _collapsedFacets = <String>{};
  String _query = '';

  @override
  void dispose() {
    _tagSearchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final LibraryState state = ref.watch(libraryControllerProvider);
    final LibraryController controller = ref.read(
      libraryControllerProvider.notifier,
    );
    final TeaThemeExtension tea = context.tea;
    final LibraryFilter filter = state.filter;
    return Container(
      key: const ValueKey<String>('library-sidebar'),
      width: 224,
      decoration: BoxDecoration(
        color: tea.surface,
        border: Border(right: BorderSide(color: tea.border, width: 1)),
      ),
      child: ListView(
        padding: const EdgeInsets.only(top: 8, bottom: 16),
        children: <Widget>[
          _sectionTitle(context, '素材筛选'),
          TeaListItem(
            key: const ValueKey<String>('sidebar-type-all'),
            title: '全部',
            dense: true,
            leading: const Icon(Icons.photo_library_outlined),
            selected:
                !filter.trashOnly &&
                !filter.untaggedOnly &&
                filter.assetType == LibraryAssetType.all,
            onTap: () => controller.setFilter(
              withAssetTypeFilter(filter, LibraryAssetType.all),
            ),
          ),
          TeaListItem(
            key: const ValueKey<String>('sidebar-type-image'),
            title: '图片',
            dense: true,
            leading: const Icon(Icons.image_outlined),
            selected:
                !filter.trashOnly &&
                !filter.untaggedOnly &&
                filter.assetType == LibraryAssetType.image,
            onTap: () => controller.setFilter(
              withAssetTypeFilter(filter, LibraryAssetType.image),
            ),
          ),
          TeaListItem(
            key: const ValueKey<String>('sidebar-type-video'),
            title: '视频',
            dense: true,
            leading: const Icon(Icons.movie_outlined),
            selected:
                !filter.trashOnly &&
                !filter.untaggedOnly &&
                filter.assetType == LibraryAssetType.video,
            onTap: () => controller.setFilter(
              withAssetTypeFilter(filter, LibraryAssetType.video),
            ),
          ),
          TeaListItem(
            key: const ValueKey<String>('sidebar-type-untagged'),
            title: '未打标',
            dense: true,
            leading: const Icon(Icons.label_off_outlined),
            selected: filter.untaggedOnly && !filter.trashOnly,
            onTap: () => controller.setFilter(
              filter.untaggedOnly
                  ? withAssetTypeFilter(filter, filter.assetType)
                  : withUntaggedOnly(filter),
            ),
          ),
          TeaListItem(
            key: const ValueKey<String>('sidebar-type-trash'),
            title: '回收站',
            dense: true,
            leading: const Icon(Icons.delete_outline),
            selected: filter.trashOnly,
            onTap: () => controller.setFilter(
              withTrashOnly(filter, enabled: !filter.trashOnly),
            ),
          ),
          _divider(tea),
          _sectionTitle(context, '评级'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: <Widget>[
                for (final LibraryRatingFilter rating
                    in LibraryRatingFilter.values)
                  TeaButton(
                    key: ValueKey<String>('sidebar-rating-${rating.name}'),
                    label: rating.label,
                    size: TeaButtonSize.small,
                    variant: filter.rating == rating
                        ? TeaButtonVariant.primary
                        : TeaButtonVariant.secondary,
                    semanticLabel: '按评级筛选：${rating.label}',
                    onPressed: () =>
                        controller.setFilter(filter.copyWith(rating: rating)),
                  ),
              ],
            ),
          ),
          _divider(tea),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: <Widget>[
                Expanded(child: _sectionTitle(context, '标签')),
                TeaButton(
                  key: const ValueKey<String>('sidebar-tags-refresh'),
                  label: '刷新',
                  size: TeaButtonSize.small,
                  variant: TeaButtonVariant.ghost,
                  tooltip: '重新读取标签',
                  onPressed: () => unawaited(controller.reloadTags()),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
            child: TeaInput(
              key: const ValueKey<String>('sidebar-tag-search'),
              controller: _tagSearchController,
              hintText: '筛选标签…',
              prefixIcon: const Icon(Icons.search),
              semanticLabel: '筛选标签',
              onChanged: (String value) =>
                  setState(() => _query = value.trim().toLowerCase()),
            ),
          ),
          ..._buildTags(context, state, controller, tea),
        ],
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String label) {
    final TeaThemeExtension tea = context.tea;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      child: Semantics(
        header: true,
        child: Text(
          label,
          style: teaTextStyle(
            context,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: tea.textTertiary,
            height: 1.2,
          ),
        ),
      ),
    );
  }

  Widget _divider(TeaThemeExtension tea) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Container(height: 1, color: tea.hairline),
    );
  }

  List<Widget> _buildTags(
    BuildContext context,
    LibraryState state,
    LibraryController controller,
    TeaThemeExtension tea,
  ) {
    if (state.tagsLoading && state.tagTree.isEmpty) {
      return <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            '标签加载中…',
            style: teaTextStyle(
              context,
              fontSize: 11.5,
              color: tea.textTertiary,
            ),
          ),
        ),
      ];
    }
    if (state.tagsError != null && state.tagTree.isEmpty) {
      return <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '标签加载失败：${libraryErrorHint(state.tagsError!)}',
                key: const ValueKey<String>('sidebar-tags-error'),
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.danger,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 6),
              TeaButton(
                key: const ValueKey<String>('sidebar-tags-retry'),
                label: '重试',
                size: TeaButtonSize.small,
                onPressed: () => unawaited(controller.reloadTags()),
              ),
            ],
          ),
        ),
      ];
    }
    if (state.tagTree.isEmpty) {
      return <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            '还没有标签',
            style: teaTextStyle(
              context,
              fontSize: 11.5,
              color: tea.textTertiary,
            ),
          ),
        ),
      ];
    }
    final List<_FacetGroup> groups = _groupByFacet(state);
    if (groups.isEmpty) {
      return <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(
            '没有匹配的标签',
            style: teaTextStyle(
              context,
              fontSize: 11.5,
              color: tea.textTertiary,
            ),
          ),
        ),
      ];
    }
    final List<Widget> rows = <Widget>[];
    for (final _FacetGroup group in groups) {
      final bool collapsed =
          _query.isEmpty && _collapsedFacets.contains(group.facetKey);
      rows.add(
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: TeaListItem(
            key: ValueKey<String>('sidebar-facet-${group.facetKey}'),
            title: group.displayName,
            dense: true,
            trailing: Text(collapsed ? '▸' : '▾'),
            semanticLabel:
                '${group.displayName}分面，${collapsed ? '已折叠' : '已展开'}',
            onTap: () {
              setState(() {
                if (collapsed) {
                  _collapsedFacets.remove(group.facetKey);
                } else {
                  _collapsedFacets.add(group.facetKey);
                }
              });
            },
          ),
        ),
      );
      if (!collapsed) {
        for (final LibraryTagNode node in group.nodes) {
          _appendTagNodes(rows, context, state, controller, node, 0);
        }
      }
    }
    return rows;
  }

  void _appendTagNodes(
    List<Widget> rows,
    BuildContext context,
    LibraryState state,
    LibraryController controller,
    LibraryTagNode node,
    int depth,
  ) {
    final LibraryTag tag = node.tag;
    final bool active =
        !state.filter.untaggedOnly &&
        state.filter.facetFilters.any(
          (LibraryFacetTagFilter item) =>
              item.facetKey == tag.facetKey && item.tagIds.contains(tag.id),
        );
    final bool excluded = state.filter.excludeTagIds.contains(tag.id);
    rows.add(
      GestureDetector(
        onSecondaryTapDown: (TapDownDetails details) => _openTagMenu(
          context,
          controller,
          tag,
          excluded,
          details.globalPosition,
        ),
        child: Padding(
          padding: EdgeInsets.only(left: 8 + depth * 12.0),
          child: TeaListItem(
            key: ValueKey<String>('sidebar-tag-${tag.id}'),
            title: tag.name,
            dense: true,
            trailing: Text(
              excluded ? '${tag.totalCount} · 已排除' : '${tag.totalCount}',
              key: ValueKey<String>('sidebar-tag-count-${tag.id}'),
            ),
            selected: active,
            semanticLabel:
                '${tag.name}，${tag.totalCount} 项${excluded ? '，已排除' : ''}',
            onTap: () => controller.setFilter(
              toggleFacetTagFilter(
                state.filter,
                facetKey: tag.facetKey,
                tagId: tag.id,
              ),
            ),
          ),
        ),
      ),
    );
    for (final LibraryTagNode child in node.children) {
      _appendTagNodes(rows, context, state, controller, child, depth + 1);
    }
  }

  void _openTagMenu(
    BuildContext context,
    LibraryController controller,
    LibraryTag tag,
    bool excluded,
    Offset globalPosition,
  ) {
    unawaited(
      TeaContextMenu.show(
        context: context,
        globalPosition: globalPosition,
        semanticLabel: '标签操作',
        entries: <TeaMenuEntry>[
          TeaMenuItem(
            label: excluded ? '取消排除' : '排除此标签',
            onSelected: () {
              final LibraryFilter filter = ref
                  .read(libraryControllerProvider)
                  .filter;
              controller.setFilter(toggleExcludeTagId(filter, tag.id));
            },
          ),
        ],
      ),
    );
  }

  List<_FacetGroup> _groupByFacet(LibraryState state) {
    List<LibraryTagNode> filterNodes(List<LibraryTagNode> nodes) {
      final List<LibraryTagNode> result = <LibraryTagNode>[];
      for (final LibraryTagNode node in nodes) {
        final List<LibraryTagNode> children = filterNodes(node.children);
        final LibraryTag tag = node.tag;
        final String haystack = <String>[
          tag.name,
          tag.path,
          ...tag.aliases,
        ].join(' ').toLowerCase();
        final bool matches = _query.isEmpty || haystack.contains(_query);
        if (matches) {
          result.add(node);
        } else if (children.isNotEmpty) {
          result.add(LibraryTagNode(tag: tag, children: children));
        }
      }
      return result;
    }

    final Map<String, List<LibraryTagNode>> grouped =
        <String, List<LibraryTagNode>>{};
    for (final LibraryTagNode node in filterNodes(state.tagTree)) {
      grouped
          .putIfAbsent(node.tag.facetKey, () => <LibraryTagNode>[])
          .add(node);
    }
    String displayNameFor(String key) {
      for (final LibraryTagFacet facet in state.tagFacets) {
        if (facet.key == key) {
          return facet.displayName.isEmpty ? facet.key : facet.displayName;
        }
      }
      return key;
    }

    int orderFor(String key) {
      for (int i = 0; i < state.tagFacets.length; i++) {
        if (state.tagFacets[i].key == key) return state.tagFacets[i].sortOrder;
      }
      return 9999;
    }

    final List<String> keys = grouped.keys.toList(growable: false)
      ..sort((String a, String b) {
        final int order = orderFor(a).compareTo(orderFor(b));
        return order != 0 ? order : a.compareTo(b);
      });
    return <_FacetGroup>[
      for (final String key in keys)
        _FacetGroup(
          facetKey: key,
          displayName: displayNameFor(key),
          nodes: grouped[key]!,
        ),
    ];
  }
}

class _FacetGroup {
  const _FacetGroup({
    required this.facetKey,
    required this.displayName,
    required this.nodes,
  });

  final String facetKey;
  final String displayName;
  final List<LibraryTagNode> nodes;
}
