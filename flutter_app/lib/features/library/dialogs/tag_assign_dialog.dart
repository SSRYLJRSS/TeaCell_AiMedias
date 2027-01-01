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

/// 挂标签弹窗：勾选现有标签 / 新建标签，批量挂到选中素材（D-11 / D-12）。
///
/// 只新增本次选中的标签关联；已有标签保留。成功后清除选择，网格横幅提供
/// 上一笔手工打标的撤销入口。
class TagAssignDialog extends ConsumerStatefulWidget {
  const TagAssignDialog({super.key, this.assetIds, this.onClose});

  /// 显式目标（右键菜单场景）；为 null 时读取 [librarySelectionProvider]。
  final List<int>? assetIds;
  final VoidCallback? onClose;

  @override
  ConsumerState<TagAssignDialog> createState() => _TagAssignDialogState();
}

class _TagAssignDialogState extends ConsumerState<TagAssignDialog> {
  final TextEditingController _queryController = TextEditingController();
  final TextEditingController _newNameController = TextEditingController();
  final Set<int> _picked = <int>{};
  String _query = '';
  String _facetKey = 'custom';
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final LibraryState state = ref.read(libraryControllerProvider);
      if ((state.tagTree.isEmpty || state.tagFacets.isEmpty) &&
          !state.tagsLoading) {
        unawaited(ref.read(libraryControllerProvider.notifier).reloadTags());
      }
    });
  }

  @override
  void dispose() {
    _queryController.dispose();
    _newNameController.dispose();
    super.dispose();
  }

  List<int> _resolvedIds() {
    final List<int>? explicit = widget.assetIds;
    if (explicit != null) return explicit;
    return ref.read(librarySelectionProvider).selected.toList(growable: false);
  }

  void _close() {
    final VoidCallback? onClose = widget.onClose;
    if (onClose != null) {
      onClose();
    } else {
      unawaited(Navigator.of(context).maybePop());
    }
  }

  void _toggleTag(int tagId) {
    if (_busy) return;
    setState(() {
      if (!_picked.add(tagId)) _picked.remove(tagId);
      _error = null;
    });
  }

  List<_TagGroup> _groupedTags(LibraryState state) {
    final String query = _query.trim().toLowerCase();
    final List<LibraryTag> visible = <LibraryTag>[];
    void visit(LibraryTagNode node) {
      final LibraryTag tag = node.tag;
      if (!tag.isSystem) {
        final String haystack = <String>[
          tag.name,
          tag.path,
          ...tag.aliases,
        ].join(' ').toLowerCase();
        if (query.isEmpty || haystack.contains(query)) visible.add(tag);
      }
      node.children.forEach(visit);
    }

    state.tagTree.forEach(visit);
    final Map<String, List<LibraryTag>> grouped = <String, List<LibraryTag>>{};
    for (final LibraryTag tag in visible) {
      grouped.putIfAbsent(tag.facetKey, () => <LibraryTag>[]).add(tag);
    }
    int orderFor(String key) {
      for (final LibraryTagFacet facet in state.tagFacets) {
        if (facet.key == key) return facet.sortOrder;
      }
      return 9999;
    }

    String nameFor(String key) {
      for (final LibraryTagFacet facet in state.tagFacets) {
        if (facet.key == key) {
          return facet.displayName.isEmpty ? facet.key : facet.displayName;
        }
      }
      return key;
    }

    final List<String> keys = grouped.keys.toList(growable: false)
      ..sort((String a, String b) {
        final int byOrder = orderFor(a).compareTo(orderFor(b));
        return byOrder != 0 ? byOrder : a.compareTo(b);
      });
    return <_TagGroup>[
      for (final String key in keys)
        _TagGroup(key: key, displayName: nameFor(key), tags: grouped[key]!),
    ];
  }

  String _effectiveFacetKey(List<LibraryTagFacet> facets) {
    if (facets.isEmpty) return _facetKey.isEmpty ? 'custom' : _facetKey;
    if (facets.any((LibraryTagFacet facet) => facet.key == _facetKey)) {
      return _facetKey;
    }
    for (final LibraryTagFacet facet in facets) {
      if (facet.key == 'custom') return 'custom';
    }
    return facets.first.key;
  }

  Future<void> _createAndPick() async {
    final String name = _newNameController.text.trim();
    if (name.isEmpty || _busy) return;
    final List<LibraryTagFacet> facets = ref
        .read(libraryControllerProvider)
        .tagFacets;
    final String facetKey = _effectiveFacetKey(facets);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final LibraryTag created = await ref
          .read(libraryBackendProvider)
          .createCanonicalTag(name: name, facetKey: facetKey, parentId: null);
      await ref.read(libraryControllerProvider.notifier).reloadTags();
      if (!mounted) return;
      setState(() {
        _picked.add(created.id);
        _newNameController.clear();
        _facetKey = facetKey;
        _busy = false;
      });
    } catch (error) {
      if (!mounted) return;
      final TeaAppError mapped = libraryDialogError(error, 'tag-create');
      setState(() {
        _busy = false;
        _error = libraryDialogErrorMessage(mapped, action: '新建标签');
      });
    }
  }

  Future<void> _apply() async {
    if (_picked.isEmpty || _busy) return;
    final List<int> ids = _resolvedIds();
    if (ids.isEmpty) {
      setState(() => _error = '没有可打标的素材。');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final bool ok = await ref
        .read(libraryControllerProvider.notifier)
        .assignTags(assetIds: ids, tagIds: _picked.toList(growable: false));
    if (!mounted) return;
    if (!ok) {
      final TeaAppError? error = ref.read(libraryControllerProvider).error;
      setState(() {
        _busy = false;
        _error = error == null
            ? '打标失败。'
            : libraryDialogErrorMessage(error, action: '打标');
      });
      return;
    }
    ref.read(librarySelectionProvider.notifier).clear();
    setState(() => _busy = false);
    _close();
  }

  @override
  Widget build(BuildContext context) {
    final LibraryState state = ref.watch(libraryControllerProvider);
    final List<int> ids =
        widget.assetIds ??
        selectedIdsInOrder(state, ref.watch(librarySelectionProvider));
    final List<_TagGroup> groups = _groupedTags(state);
    final List<LibraryTagFacet> facets = state.tagFacets;
    final String effectiveFacet = _effectiveFacetKey(facets);
    final String title = '为 ${ids.length} 项素材挂标签';

    return TeaDialog(
      key: const ValueKey<String>('tag-assign-dialog'),
      title: title,
      icon: Icons.sell_outlined,
      maxWidth: 560,
      description: '只新增本次勾选的标签关联，已有标签不会被覆盖；成功后可在素材库横幅撤销。',
      actions: <Widget>[
        TeaButton(
          key: const ValueKey<String>('tag-assign-cancel'),
          label: '取消',
          size: TeaButtonSize.small,
          onPressed: _busy ? null : _close,
        ),
        TeaButton(
          key: const ValueKey<String>('tag-assign-apply'),
          label: _busy ? '处理中…' : '挂上 ${_picked.length} 个标签',
          size: TeaButtonSize.small,
          variant: TeaButtonVariant.primary,
          loading: _busy,
          onPressed: _picked.isEmpty || _busy
              ? null
              : () => unawaited(_apply()),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TeaInput(
            key: const ValueKey<String>('tag-assign-search'),
            controller: _queryController,
            hintText: '搜索标签、路径或别名…',
            prefixIcon: const Icon(Icons.search),
            semanticLabel: '搜索标签',
            enabled: !_busy,
            onChanged: (String value) => setState(() => _query = value),
          ),
          const SizedBox(height: 8),
          if (state.tagsLoading && state.tagTree.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                '标签加载中…',
                style: teaTextStyle(
                  context,
                  fontSize: 12,
                  color: context.tea.textTertiary,
                ),
              ),
            )
          else if (groups.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                '还没有可匹配的标签，先在下方新建一个',
                style: teaTextStyle(
                  context,
                  fontSize: 12,
                  color: context.tea.textSecondary,
                ),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 216),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (final _TagGroup group in groups)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              group.displayName,
                              key: ValueKey<String>('tag-group-${group.key}'),
                              style: teaTextStyle(
                                context,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: context.tea.textTertiary,
                                height: 1.25,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: <Widget>[
                                for (final LibraryTag tag in group.tags)
                                  _TagChoiceChip(
                                    key: ValueKey<String>(
                                      'tag-option-${tag.id}',
                                    ),
                                    label: tag.displayPath,
                                    selected: _picked.contains(tag.id),
                                    onTap: _busy
                                        ? null
                                        : () => _toggleTag(tag.id),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            '新标签所属分面',
            style: teaTextStyle(
              context,
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: context.tea.textTertiary,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              if (facets.isEmpty)
                const TeaButton(
                  key: ValueKey<String>('tag-assign-facet-custom'),
                  label: '自定义',
                  size: TeaButtonSize.small,
                  variant: TeaButtonVariant.primary,
                  onPressed: null,
                )
              else
                for (final LibraryTagFacet facet in facets)
                  TeaButton(
                    key: ValueKey<String>('tag-assign-facet-${facet.key}'),
                    label: facet.displayName.isEmpty
                        ? facet.key
                        : facet.displayName,
                    size: TeaButtonSize.small,
                    variant: effectiveFacet == facet.key
                        ? TeaButtonVariant.primary
                        : TeaButtonVariant.secondary,
                    onPressed: _busy
                        ? null
                        : () => setState(() => _facetKey = facet.key),
                  ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(
                child: TeaInput(
                  key: const ValueKey<String>('tag-assign-new-input'),
                  controller: _newNameController,
                  hintText: '新建标签…',
                  semanticLabel: '新标签名称',
                  enabled: !_busy,
                  onSubmitted: (_) => unawaited(_createAndPick()),
                ),
              ),
              const SizedBox(width: 8),
              TeaButton(
                key: const ValueKey<String>('tag-assign-new'),
                label: '新建并勾选',
                size: TeaButtonSize.small,
                onPressed: _busy ? null : () => unawaited(_createAndPick()),
              ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                key: const ValueKey<String>('tag-assign-error'),
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: context.tea.danger,
                  height: 1.4,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _TagChoiceChip extends StatelessWidget {
  const _TagChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final bool enabled = onTap != null;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      enabled: enabled,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: TeaPressable(
        enabled: enabled,
        onActivate: onTap,
        builder: (BuildContext context, TeaPressableState state) {
          final Color background = selected
              ? (state.hovered ? tea.accentHover : tea.accent)
              : (state.hovered || state.pressed
                    ? tea.surfaceHover
                    : tea.surfaceRaised);
          final Color foreground = !enabled
              ? tea.textTertiary
              : selected
              ? tea.onAccent
              : tea.text;
          final Color borderColor = selected
              ? tea.accent
              : state.hovered
              ? tea.borderStrong
              : tea.border;
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(tea.radiusControl),
              border: Border.all(color: borderColor, width: 1),
              boxShadow: state.focused ? teaFocusRing(tea, spread: 1.5) : null,
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: foreground,
                height: 1.2,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _TagGroup {
  const _TagGroup({
    required this.key,
    required this.displayName,
    required this.tags,
  });

  final String key;
  final String displayName;
  final List<LibraryTag> tags;
}
