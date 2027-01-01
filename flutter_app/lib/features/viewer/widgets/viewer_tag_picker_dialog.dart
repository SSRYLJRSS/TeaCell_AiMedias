import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/state/state.dart';
import '../../../core/theme/tea_theme.dart';
import '../../../core/widgets/tea_button.dart';
import '../../../core/widgets/tea_dialog.dart';
import '../../../core/widgets/tea_focus.dart';
import '../../../core/widgets/tea_input.dart';
import '../viewer_errors.dart';
import '../viewer_gateway.dart';
import '../viewer_models.dart';

/// 标签选择结果：已成功挂到素材上的标签列表（供查看器本地更新与撤销）。
@immutable
class ViewerTagPickerResult {
  const ViewerTagPickerResult({required this.tags});

  final List<ViewerTag> tags;
}

/// 查看器「添加标签」对话框：
/// - 加载非系统标签树（扁平）与分面；
/// - 按路径 / 别名搜索；按分面分组展示可选标签；
/// - 在所选分面下新建标签（`createCanonicalTag`）；
/// - 确认后调用 `assignTags([assetId], selectedIds)`，失败在对话框内播报。
class ViewerTagPickerDialog extends ConsumerStatefulWidget {
  const ViewerTagPickerDialog({
    super.key,
    required this.assetId,
    this.existingTagIds = const <int>[],
  });

  final int assetId;
  final List<int> existingTagIds;

  @override
  ConsumerState<ViewerTagPickerDialog> createState() =>
      _ViewerTagPickerDialogState();
}

class _ViewerTagPickerDialogState
    extends ConsumerState<ViewerTagPickerDialog> {
  final TextEditingController _searchController = TextEditingController();
  List<ViewerTag> _tags = const <ViewerTag>[];
  List<ViewerTagFacet> _facets = const <ViewerTagFacet>[];
  final Set<int> _selectedIds = <int>{};
  String _query = '';
  String _facetKey = 'custom';
  bool _loading = true;
  bool _creating = false;
  bool _assigning = false;
  String? _loadError;
  String? _actionError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final ViewerGateway gateway = ref.read(viewerGatewayProvider);
      final List<ViewerTag> tags = await gateway.listTags();
      final List<ViewerTagFacet> facets = await gateway.listTagFacets();
      if (!mounted) return;
      final List<ViewerTagFacet> activeFacets = facets
          .where((ViewerTagFacet f) => f.isActive)
          .toList(growable: false);
      String facetKey = 'custom';
      if (activeFacets.isNotEmpty &&
          !activeFacets.any((ViewerTagFacet f) => f.key == facetKey)) {
        facetKey = activeFacets.first.key;
      }
      setState(() {
        _tags = tags.where((ViewerTag t) => !t.isSystem).toList(growable: false);
        _facets = activeFacets;
        _facetKey = facetKey;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      final TeaAppError err = viewerToTeaAppError(error, 'viewer.listTags');
      setState(() {
        _loading = false;
        _loadError = err.message;
      });
    }
  }

  List<ViewerTag> get _availableTags {
    final Set<int> existing = widget.existingTagIds.toSet();
    final String q = _query.trim().toLowerCase();
    return _tags
        .where((ViewerTag tag) => !existing.contains(tag.id))
        .where((ViewerTag tag) => q.isEmpty || tag.matchesQuery(q))
        .toList(growable: false);
  }

  Future<void> _createTag() async {
    final String name = _query.trim();
    if (name.isEmpty || _creating) return;
    setState(() {
      _creating = true;
      _actionError = null;
    });
    try {
      final ViewerTag created = await ref
          .read(viewerGatewayProvider)
          .createCanonicalTag(name: name, facetKey: _facetKey);
      if (!mounted) return;
      setState(() {
        _creating = false;
        _tags = <ViewerTag>[
          ..._tags.where((ViewerTag t) => t.id != created.id),
          created,
        ];
        _selectedIds.add(created.id);
        _query = '';
        _searchController.clear();
      });
    } catch (error) {
      if (!mounted) return;
      final TeaAppError err = viewerToTeaAppError(
        error,
        'viewer.createCanonicalTag',
      );
      setState(() {
        _creating = false;
        _actionError = err.isConflict
            ? err.message
            : '新建标签失败：${err.message}';
      });
    }
  }

  Future<void> _assign() async {
    if (_selectedIds.isEmpty || _assigning) return;
    setState(() {
      _assigning = true;
      _actionError = null;
    });
    try {
      final List<int> ids = _selectedIds.toList(growable: false);
      await ref
          .read(viewerGatewayProvider)
          .assignTags(<int>[widget.assetId], ids);
      if (!mounted) return;
      final List<ViewerTag> picked = _tags
          .where((ViewerTag tag) => _selectedIds.contains(tag.id))
          .toList(growable: false);
      Navigator.of(context).pop(ViewerTagPickerResult(tags: picked));
    } catch (error) {
      if (!mounted) return;
      final TeaAppError err = viewerToTeaAppError(error, 'viewer.assignTags');
      setState(() {
        _assigning = false;
        _actionError = err.isConflict
            ? err.message
            : '标签没有挂上：${err.message}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final String facetKeyForDropdown =
        _facets.any((ViewerTagFacet f) => f.key == _facetKey)
        ? _facetKey
        : (_facets.isEmpty ? 'custom' : _facets.first.key);
    final List<ViewerTag> available = _availableTags;
    final String trimmedQuery = _query.trim();
    return TeaDialog(
      title: '添加标签',
      description: '选择或新建标签后挂到当前素材',
      maxWidth: 560,
      child: SizedBox(
        width: 500,
        height: 360,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TeaInput(
              key: const Key('viewer-tag-search'),
              controller: _searchController,
              hintText: '搜索标签（名称 / 路径 / 别名）',
              prefixIcon: const Icon(Icons.search),
              onChanged: (String value) => setState(() => _query = value),
            ),
            const SizedBox(height: 8),
            Row(
              children: <Widget>[
                Text(
                  '新建标签所属分面',
                  style: teaTextStyle(
                    context,
                    fontSize: 11,
                    color: tea.textSecondary,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButton<String>(
                    key: const Key('viewer-tag-facet-dropdown'),
                    value: facetKeyForDropdown,
                    isDense: true,
                    isExpanded: true,
                    items: <DropdownMenuItem<String>>[
                      if (_facets.isEmpty)
                        const DropdownMenuItem<String>(
                          value: 'custom',
                          child: Text('自定义'),
                        )
                      else
                        for (final ViewerTagFacet facet in _facets)
                          DropdownMenuItem<String>(
                            value: facet.key,
                            child: Text(
                              facet.displayName.isEmpty
                                  ? facet.key
                                  : facet.displayName,
                            ),
                          ),
                    ],
                    onChanged: (String? value) {
                      if (value == null) return;
                      setState(() => _facetKey = value);
                    },
                  ),
                ),
                if (trimmedQuery.isNotEmpty)
                  TeaButton(
                    key: const Key('viewer-tag-create'),
                    label: '新建 “$trimmedQuery”',
                    size: TeaButtonSize.small,
                    variant: TeaButtonVariant.secondary,
                    loading: _creating,
                    onPressed: _creating ? null : _createTag,
                  ),
              ],
            ),
            if (_actionError != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _actionError!,
                    key: const Key('viewer-tag-dialog-error'),
                    style: teaTextStyle(
                      context,
                      fontSize: 12,
                      color: tea.danger,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Expanded(child: _buildList(context, available)),
          ],
        ),
      ),
      actions: <Widget>[
        TeaButton(
          label: '取消',
          variant: TeaButtonVariant.secondary,
          onPressed: _assigning ? null : () => Navigator.of(context).pop(),
        ),
        TeaButton(
          key: const Key('viewer-tag-assign'),
          label: _selectedIds.isEmpty
              ? '挂上标签'
              : '挂上 ${_selectedIds.length} 个标签',
          loading: _assigning,
          onPressed: _selectedIds.isEmpty || _assigning ? null : _assign,
        ),
      ],
    );
  }

  Widget _buildList(BuildContext context, List<ViewerTag> available) {
    final TeaThemeExtension tea = context.tea;
    if (_loading) {
      return Center(
        child: Text(
          '加载中…',
          style: teaTextStyle(context, fontSize: 12, color: tea.textSecondary),
        ),
      );
    }
    if (_loadError != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              _loadError!,
              style: teaTextStyle(context, fontSize: 12, color: tea.danger),
            ),
            const SizedBox(height: 8),
            TeaButton(
              label: '重试',
              size: TeaButtonSize.small,
              onPressed: _load,
            ),
          ],
        ),
      );
    }
    if (available.isEmpty) {
      return Center(
        child: Text(
          _query.trim().isEmpty ? '没有可添加的标签' : '没有匹配的标签，可新建',
          style: teaTextStyle(context, fontSize: 12, color: tea.textSecondary),
        ),
      );
    }
    final Map<String, List<ViewerTag>> byFacet = <String, List<ViewerTag>>{};
    for (final ViewerTag tag in available) {
      byFacet.putIfAbsent(tag.facetKey, () => <ViewerTag>[]).add(tag);
    }
    final Map<String, String> facetNames = <String, String>{
      for (final ViewerTagFacet facet in _facets)
        facet.key: facet.displayName.isEmpty ? facet.key : facet.displayName,
    };
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (final MapEntry<String, List<ViewerTag>> entry
              in byFacet.entries) ...<Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 4),
              child: Text(
                facetNames[entry.key] ?? '其他',
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  color: tea.textSecondary,
                ),
              ),
            ),
            for (final ViewerTag tag in entry.value)
              _TagOptionRow(
                tag: tag,
                selected: _selectedIds.contains(tag.id),
                onToggle: () {
                  setState(() {
                    if (!_selectedIds.add(tag.id)) {
                      _selectedIds.remove(tag.id);
                    }
                  });
                },
              ),
          ],
        ],
      ),
    );
  }
}

class _TagOptionRow extends StatelessWidget {
  const _TagOptionRow({
    required this.tag,
    required this.selected,
    required this.onToggle,
  });

  final ViewerTag tag;
  final bool selected;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final String subtitle = tag.aliases.isEmpty
        ? ''
        : '别名：${tag.aliases.join('、')}';
    return Semantics(
      label: tag.displayLabel,
      button: true,
      selected: selected,
      child: TeaPressable(
        key: ValueKey<String>('viewer-tag-option-${tag.id}'),
        onActivate: onToggle,
        builder: (BuildContext context, TeaPressableState state) {
          return Container(
            margin: const EdgeInsets.only(bottom: 2),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            decoration: BoxDecoration(
              color: selected
                  ? tea.surface
                  : (state.hovered ? tea.surfaceHover : null),
              borderRadius: BorderRadius.circular(tea.radiusControl),
              boxShadow: state.focused ? teaFocusRing(tea) : null,
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  selected
                      ? Icons.check_box_rounded
                      : Icons.check_box_outline_blank_rounded,
                  size: 16,
                  color: selected ? tea.accent : tea.textSecondary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        tag.path.isNotEmpty ? tag.path : tag.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: teaTextStyle(
                          context,
                          fontSize: 12,
                          color: tea.text,
                        ),
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: teaTextStyle(
                            context,
                            fontSize: 10,
                            color: tea.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
