import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'super_search_controller.dart';
import 'super_search_gateway.dart';
import 'super_search_plan.dart';

/// 添加条件对话框的返回值：叶子 + 用于 `superSearchRecentFields` 的字段 key。
class SuperSearchAddedCondition {
  const SuperSearchAddedCondition({
    required this.leaf,
    required this.fieldKey,
  });

  final SuperSearchLeaf leaf;
  final String fieldKey;
}

const Map<String, String> kSuperSearchConditionTypes = <String, String>{
  'metadata': '元数据',
  'facetNumber': '数值分面',
  'tag': '标签',
  'facetHasAny': '分面：有任意标签',
  'facetMissing': '分面：无标签',
  'assetType': '素材类型',
  'search': '关键词',
  'untagged': '未打标',
};

const Set<String> _numericMetadataKeys = <String>{
  'iso',
  'aperture',
  'focal',
  'width',
  'height',
  'aspect_ratio',
  'file_size',
  'duration_ms',
  'taken_at',
  'created_at',
  'modified_at',
  'dominant_hue',
  'dominant_sat',
  'dominant_lum',
};

const List<String> _metadataKeyOptions = <String>[
  'file_size',
  'width',
  'height',
  'duration_ms',
  'taken_at',
  'created_at',
  'modified_at',
  'folder',
  'taken_month',
  'camera',
  'lens',
  'iso',
  'aperture',
  'shutter',
  'focal',
  'file_ext',
  'mime_type',
  'resolution',
  'aspect_ratio',
  'video_codec',
  'audio_codec',
  'dominant_hue',
  'dominant_sat',
  'dominant_lum',
  'palette_dominant',
  'palette_top3',
];

/// 添加一个条件（元数据 / 数值分面 / 标签 / 分面 / 素材类型 / 关键词 / 未打标）。
class SuperSearchConditionDialog extends ConsumerStatefulWidget {
  const SuperSearchConditionDialog({super.key, required this.zone});

  final SuperSearchZone zone;

  @override
  ConsumerState<SuperSearchConditionDialog> createState() =>
      _SuperSearchConditionDialogState();
}

class _SuperSearchConditionDialogState
    extends ConsumerState<SuperSearchConditionDialog> {
  String _type = 'metadata';
  String? _error;

  String _metadataKey = 'file_size';
  String _metadataOp = 'gte';
  final TextEditingController _metadataValue = TextEditingController();
  final TextEditingController _metadataMin = TextEditingController();
  final TextEditingController _metadataMax = TextEditingController();

  final TextEditingController _facetNumberKey = TextEditingController();
  String _facetNumberOp = 'gte';
  final TextEditingController _facetNumberValue = TextEditingController();
  final TextEditingController _facetNumberMax = TextEditingController();

  String _tagFacetKey = '';
  final Set<int> _selectedTagIds = <int>{};
  String _tagMode = 'any';
  bool _tagIncludeDescendants = true;
  final TextEditingController _tagTerm = TextEditingController();
  String _tagTermMatch = 'alias';

  String? _facetKey;
  String _assetType = 'image';
  final TextEditingController _searchValue = TextEditingController();

  @override
  void dispose() {
    _metadataValue.dispose();
    _metadataMin.dispose();
    _metadataMax.dispose();
    _facetNumberKey.dispose();
    _facetNumberValue.dispose();
    _facetNumberMax.dispose();
    _tagTerm.dispose();
    _searchValue.dispose();
    super.dispose();
  }

  void _fail(String message) {
    setState(() {
      _error = message;
    });
  }

  /// 下拉框展示的分面即提交的有效分面：优先用户已选且仍存在的分面，
  /// 否则回退到首个可用分面；没有可用分面时返回 null。
  String? _effectiveFacetKey(List<SuperSearchTagFacet> facets) {
    if (facets.isEmpty) return null;
    final String? current = _facetKey;
    if (current != null &&
        facets.any((SuperSearchTagFacet facet) => facet.key == current)) {
      return current;
    }
    return facets.first.key;
  }

  bool _canConfirm(List<SuperSearchTagFacet> facets) {
    if ((_type == 'facetHasAny' || _type == 'facetMissing') &&
        facets.isEmpty) {
      return false;
    }
    return true;
  }

  SuperSearchLeaf? _buildMetadata() {
    final String key = _metadataKey;
    final String op = _metadataOp;
    final bool numeric = _numericMetadataKeys.contains(key);
    if (op == 'between') {
      final String loRaw = _metadataMin.text.trim();
      final String hiRaw = _metadataMax.text.trim();
      if (!numeric) {
        _fail('「介于」只支持数值型元数据');
        return null;
      }
      final num? lo = num.tryParse(loRaw);
      final num? hi = num.tryParse(hiRaw);
      if (lo == null || hi == null) {
        _fail('请输入有效的数值范围（下限与上限）');
        return null;
      }
      if (lo > hi) {
        _fail('下限不能大于上限');
        return null;
      }
      final SuperSearchMetadataFilter filter = SuperSearchMetadataFilter(
        key: key,
        op: op,
        min: lo,
        max: hi,
      );
      return SuperSearchLeaf.metadata(filter);
    }
    if (op == 'in') {
      final List<String> parts = _metadataValue.text
          .split(RegExp(r'[,，\s]+'))
          .map((String item) => item.trim())
          .where((String item) => item.isNotEmpty)
          .toList(growable: false);
      if (parts.isEmpty) {
        _fail('请输入至少一个可选值（用逗号分隔）');
        return null;
      }
      final List<Object?> values = <Object?>[];
      for (final String part in parts) {
        if (numeric) {
          final num? parsed = num.tryParse(part);
          if (parsed == null) {
            _fail('「属于」的数值列表里含无效数字：$part');
            return null;
          }
          values.add(parsed);
        } else {
          values.add(part);
        }
      }
      return SuperSearchLeaf.metadata(
        SuperSearchMetadataFilter(key: key, op: op, values: values),
      );
    }
    final String raw = _metadataValue.text.trim();
    if (raw.isEmpty) {
      _fail('请输入条件值');
      return null;
    }
    Object value;
    if (numeric) {
      final num? parsed = num.tryParse(raw);
      if (parsed == null) {
        _fail('「$key」需要输入数字');
        return null;
      }
      value = parsed;
    } else {
      value = raw;
    }
    return SuperSearchLeaf.metadata(
      SuperSearchMetadataFilter(key: key, op: op, value: value),
    );
  }

  SuperSearchLeaf? _buildFacetNumber() {
    final String key = _facetNumberKey.text.trim();
    if (key.isEmpty) {
      _fail('请输入数值分面的 key');
      return null;
    }
    final num? value = num.tryParse(_facetNumberValue.text.trim());
    if (value == null) {
      _fail('请输入有效的数值');
      return null;
    }
    final double lo = value.toDouble();
    double? hi;
    if (_facetNumberOp == 'between') {
      final num? parsedMax = num.tryParse(_facetNumberMax.text.trim());
      if (parsedMax == null) {
        _fail('「介于」需要填写上限数值');
        return null;
      }
      if (parsedMax.toDouble() < lo) {
        _fail('下限不能大于上限');
        return null;
      }
      hi = parsedMax.toDouble();
    }
    return SuperSearchLeaf.facetNumber(
      facetKey: key,
      op: _facetNumberOp,
      value: lo,
      maxValue: hi,
    );
  }

  SuperSearchLeaf? _buildTag() {
    final String term = _tagTerm.text.trim();
    final List<int> ids = _selectedTagIds.toList(growable: false)..sort();
    if (ids.isEmpty && term.isEmpty) {
      _fail('请至少选择一个标签，或输入按词查关键词');
      return null;
    }
    return SuperSearchLeaf.tag(
      facetKey: _tagFacetKey,
      tagIds: ids,
      mode: _tagMode,
      includeDescendants: _tagIncludeDescendants,
      termQuery: term.isEmpty ? null : term,
      termMatch: _tagTermMatch,
    );
  }

  void _confirm() {
    setState(() {
      _error = null;
    });
    final SuperSearchLeaf? leaf = switch (_type) {
      'metadata' => _buildMetadata(),
      'facetNumber' => _buildFacetNumber(),
      'tag' => _buildTag(),
      'facetHasAny' => _buildFacetLeaf(missing: false),
      'facetMissing' => _buildFacetLeaf(missing: true),
      'assetType' => SuperSearchLeaf.assetType(_assetType),
      'search' => _buildSearch(),
      'untagged' => SuperSearchLeaf.untagged(),
      _ => _unknownType(),
    };
    if (leaf == null) return;
    if (!leaf.isComplete) {
      _fail('条件不完整，请补全后重试');
      return;
    }
    Navigator.of(context).pop(
      SuperSearchAddedCondition(leaf: leaf, fieldKey: _type),
    );
  }

  SuperSearchLeaf? _buildFacetLeaf({required bool missing}) {
    final List<SuperSearchTagFacet> facets =
        ref.read(superSearchControllerProvider).tagFacets;
    final String? key = _effectiveFacetKey(facets);
    if (key == null) {
      _fail('没有可用分面（标签数据未加载）');
      return null;
    }
    return missing
        ? SuperSearchLeaf.facetMissing(key)
        : SuperSearchLeaf.facetHasAny(key);
  }

  SuperSearchLeaf? _buildSearch() {
    final String value = _searchValue.text.trim();
    if (value.isEmpty) {
      _fail('请输入关键词');
      return null;
    }
    return SuperSearchLeaf.search(value);
  }

  SuperSearchLeaf? _unknownType() {
    _fail('未知的条件类型');
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final List<SuperSearchTagFacet> facets = ref
        .watch(superSearchControllerProvider)
        .tagFacets;
    final List<SuperSearchTag> tags = ref
        .watch(superSearchControllerProvider)
        .tags;
    final String zoneLabel = switch (widget.zone) {
      SuperSearchZone.filter => '必须',
      SuperSearchZone.should => '优先',
      SuperSearchZone.mustNot => '排除',
    };
    final List<SuperSearchTag> visibleTags = tags
        .where(
          (SuperSearchTag tag) =>
              _tagFacetKey.isEmpty || tag.facetKey == _tagFacetKey,
        )
        .toList(growable: false);
    final String? error = _error;
    return TeaDialog(
      key: const ValueKey<String>('super-search-add-dialog'),
      title: '添加$zoneLabel条件',
      maxWidth: 520,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _label(context, '条件类型'),
          const SizedBox(height: 6),
          _dropdown<String>(
            context,
            key: const ValueKey<String>('super-search-condition-type'),
            value: _type,
            items: kSuperSearchConditionTypes.entries
                .map(
                  (MapEntry<String, String> e) =>
                      DropdownMenuItem<String>(value: e.key, child: Text(e.value)),
                )
                .toList(growable: false),
            onChanged: (String? value) {
              if (value == null) return;
              setState(() {
                _type = value;
                _error = null;
              });
            },
          ),
          const SizedBox(height: 12),
          ..._buildTypeFields(context, tea, facets, visibleTags),
          if (error != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              error,
              key: const ValueKey<String>('super-search-add-error'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.danger,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        TeaButton(
          key: const ValueKey<String>('super-search-add-cancel'),
          label: '取消',
          size: TeaButtonSize.small,
          onPressed: () => Navigator.of(context).pop(),
        ),
        TeaButton(
          key: const ValueKey<String>('super-search-add-confirm'),
          label: '添加',
          variant: TeaButtonVariant.primary,
          size: TeaButtonSize.small,
          onPressed: _canConfirm(facets) ? _confirm : null,
        ),
      ],
    );
  }

  List<Widget> _buildTypeFields(
    BuildContext context,
    TeaThemeExtension tea,
    List<SuperSearchTagFacet> facets,
    List<SuperSearchTag> visibleTags,
  ) {
    switch (_type) {
      case 'metadata':
        final bool numeric = _numericMetadataKeys.contains(_metadataKey);
        final bool between = _metadataOp == 'between';
        final bool inOp = _metadataOp == 'in';
        return <Widget>[
          _label(context, '元数据字段'),
          const SizedBox(height: 6),
          _dropdown<String>(
            context,
            key: const ValueKey<String>('super-search-metadata-key'),
            value: _metadataKey,
            items: _metadataKeyOptions
                .map(
                  (String key) => DropdownMenuItem<String>(
                    value: key,
                    child: Text(key),
                  ),
                )
                .toList(growable: false),
            onChanged: (String? value) {
              if (value == null) return;
              setState(() {
                _metadataKey = value;
                _error = null;
              });
            },
          ),
          const SizedBox(height: 10),
          _label(context, '比较方式'),
          const SizedBox(height: 6),
          _dropdown<String>(
            context,
            key: const ValueKey<String>('super-search-metadata-op'),
            value: _metadataOp,
            items: superSearchMetadataOps
                .map(
                  (String op) => DropdownMenuItem<String>(
                    value: op,
                    child: Text('${superSearchOpLabel(op)}（$op）'),
                  ),
                )
                .toList(growable: false),
            onChanged: (String? value) {
              if (value == null) return;
              setState(() {
                _metadataOp = value;
                _error = null;
              });
            },
          ),
          const SizedBox(height: 10),
          if (between) ...<Widget>[
            TeaInput(
              key: const ValueKey<String>('super-search-metadata-min'),
              controller: _metadataMin,
              label: '下限（含）',
              hintText: '如 500',
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 8),
            TeaInput(
              key: const ValueKey<String>('super-search-metadata-max'),
              controller: _metadataMax,
              label: '上限（含）',
              hintText: '如 4096',
              keyboardType: TextInputType.number,
            ),
          ] else ...<Widget>[
            TeaInput(
              key: const ValueKey<String>('super-search-metadata-value'),
              controller: _metadataValue,
              label: inOp ? '可选值（逗号分隔）' : '条件值',
              hintText: inOp
                  ? '如 image, jpg'
                  : (numeric ? '输入数字' : '输入文本'),
              keyboardType: numeric && !inOp
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : TextInputType.text,
            ),
          ],
          const SizedBox(height: 6),
          Text(
            numeric ? '数值型：等于 / 大于 / 介于 等按数值比较。' : '文本型：等于 / 包含 / 属于 等按文本比较。',
            style: teaTextStyle(
              context,
              fontSize: 11.5,
              color: tea.textTertiary,
              height: 1.4,
            ),
          ),
        ];
      case 'facetNumber':
        final bool between = _facetNumberOp == 'between';
        return <Widget>[
          TeaInput(
            key: const ValueKey<String>('super-search-facet-number-key'),
            controller: _facetNumberKey,
            label: '数值分面 key',
            hintText: '如 custom_score',
          ),
          const SizedBox(height: 8),
          _label(context, '比较方式'),
          const SizedBox(height: 6),
          _dropdown<String>(
            context,
            key: const ValueKey<String>('super-search-facet-number-op'),
            value: _facetNumberOp,
            items: superSearchFacetNumberOps
                .map(
                  (String op) => DropdownMenuItem<String>(
                    value: op,
                    child: Text('${superSearchOpLabel(op)}（$op）'),
                  ),
                )
                .toList(growable: false),
            onChanged: (String? value) {
              if (value == null) return;
              setState(() {
                _facetNumberOp = value;
                _error = null;
              });
            },
          ),
          const SizedBox(height: 8),
          TeaInput(
            key: const ValueKey<String>('super-search-facet-number-value'),
            controller: _facetNumberValue,
            label: between ? '下限（含）' : '条件值',
            hintText: '输入数字',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
          ),
          if (between) ...<Widget>[
            const SizedBox(height: 8),
            TeaInput(
              key: const ValueKey<String>('super-search-facet-number-max'),
              controller: _facetNumberMax,
              label: '上限（含）',
              hintText: '输入数字',
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
            ),
          ],
        ];
      case 'tag':
        return <Widget>[
          _label(context, '标签分面'),
          const SizedBox(height: 6),
          _dropdown<String>(
            context,
            key: const ValueKey<String>('super-search-tag-facet'),
            value: _tagFacetKey,
            items: <DropdownMenuItem<String>>[
              const DropdownMenuItem<String>(
                value: '',
                child: Text('全部分面'),
              ),
              ...facets.map(
                (SuperSearchTagFacet facet) => DropdownMenuItem<String>(
                  value: facet.key,
                  child: Text(facet.label),
                ),
              ),
            ],
            onChanged: (String? value) {
              if (value == null) return;
              setState(() {
                _tagFacetKey = value;
                _error = null;
              });
            },
          ),
          const SizedBox(height: 10),
          _label(context, '选择标签（可多选）'),
          const SizedBox(height: 6),
          if (visibleTags.isEmpty)
            Text(
              '暂无可用标签；仍可使用下方「按词查」。',
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textTertiary,
                height: 1.4,
              ),
            )
          else
            Container(
              constraints: const BoxConstraints(maxHeight: 168),
              decoration: BoxDecoration(
                border: Border.all(color: tea.border),
                borderRadius: BorderRadius.circular(tea.radiusControl),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (final SuperSearchTag tag in visibleTags)
                      TeaListItem(
                        key: ValueKey<String>(
                          'super-search-tag-option-${tag.id}',
                        ),
                        title: tag.name,
                        subtitle: tag.facetKey,
                        dense: true,
                        selected: _selectedTagIds.contains(tag.id),
                        onTap: () {
                          setState(() {
                            _error = null;
                            if (!_selectedTagIds.add(tag.id)) {
                              _selectedTagIds.remove(tag.id);
                            }
                          });
                        },
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: _label(context, '多标签命中方式'),
              ),
              _dropdown<String>(
                context,
                key: const ValueKey<String>('super-search-tag-mode'),
                value: _tagMode,
                width: 200,
                items: const <DropdownMenuItem<String>>[
                  DropdownMenuItem<String>(
                    value: 'any',
                    child: Text('任一命中（OR）'),
                  ),
                  DropdownMenuItem<String>(
                    value: 'all',
                    child: Text('全部命中（AND）'),
                  ),
                ],
                onChanged: (String? value) {
                  if (value == null) return;
                  setState(() {
                    _tagMode = value;
                    _error = null;
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              TeaSwitch(
                key: const ValueKey<String>('super-search-tag-descendants'),
                value: _tagIncludeDescendants,
                semanticLabel: '包含子标签',
                onChanged: (bool value) {
                  setState(() {
                    _tagIncludeDescendants = value;
                  });
                },
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '包含后代子标签',
                  style: teaTextStyle(
                    context,
                    fontSize: 12,
                    color: tea.textSecondary,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TeaInput(
            key: const ValueKey<String>('super-search-tag-term'),
            controller: _tagTerm,
            label: '按词查（可选）',
            hintText: '如 夜景',
          ),
          const SizedBox(height: 8),
          _label(context, '按词匹配方式'),
          const SizedBox(height: 6),
          _dropdown<String>(
            context,
            key: const ValueKey<String>('super-search-tag-term-match'),
            value: _tagTermMatch,
            items: const <DropdownMenuItem<String>>[
              DropdownMenuItem<String>(value: 'alias', child: Text('别名（alias）')),
              DropdownMenuItem<String>(value: 'exact', child: Text('精确（exact）')),
              DropdownMenuItem<String>(value: 'prefix', child: Text('前缀（prefix）')),
              DropdownMenuItem<String>(
                value: 'contains',
                child: Text('包含（contains）'),
              ),
              DropdownMenuItem<String>(value: 'fuzzy', child: Text('模糊（fuzzy）')),
            ],
            onChanged: (String? value) {
              if (value == null) return;
              setState(() {
                _tagTermMatch = value;
              });
            },
          ),
        ];
      case 'facetHasAny':
      case 'facetMissing':
        final String? facetKey = _effectiveFacetKey(facets);
        return <Widget>[
          _label(context, '选择标签分面'),
          const SizedBox(height: 6),
          if (facets.isEmpty)
            Text(
              '没有可用分面（标签数据未加载）。',
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textTertiary,
                height: 1.4,
              ),
            )
          else
            _dropdown<String>(
              context,
              key: const ValueKey<String>('super-search-facet-key'),
              value: facetKey!,
              items: facets
                  .map(
                    (SuperSearchTagFacet facet) => DropdownMenuItem<String>(
                      value: facet.key,
                      child: Text(facet.label),
                    ),
                  )
                  .toList(growable: false),
              onChanged: (String? value) {
                if (value == null) return;
                setState(() {
                  _facetKey = value;
                  _error = null;
                });
              },
            ),
        ];
      case 'assetType':
        return <Widget>[
          _label(context, '素材类型'),
          const SizedBox(height: 6),
          _dropdown<String>(
            context,
            key: const ValueKey<String>('super-search-asset-type'),
            value: _assetType,
            items: const <DropdownMenuItem<String>>[
              DropdownMenuItem<String>(value: 'image', child: Text('图片')),
              DropdownMenuItem<String>(value: 'video', child: Text('视频')),
            ],
            onChanged: (String? value) {
              if (value == null) return;
              setState(() {
                _assetType = value;
                _error = null;
              });
            },
          ),
        ];
      case 'search':
        return <Widget>[
          TeaInput(
            key: const ValueKey<String>('super-search-search-value'),
            controller: _searchValue,
            label: '关键词',
            hintText: '匹配文件名 / 标题 / 标签…',
          ),
        ];
      case 'untagged':
        return <Widget>[
          Text(
            '匹配尚未打任何标签的素材。',
            style: teaTextStyle(
              context,
              fontSize: 12.5,
              color: tea.textSecondary,
              height: 1.5,
            ),
          ),
        ];
      default:
        return const <Widget>[];
    }
  }

  Widget _label(BuildContext context, String text) {
    final TeaThemeExtension tea = context.tea;
    return Text(
      text,
      style: teaTextStyle(
        context,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: tea.textSecondary,
        height: 1.3,
      ),
    );
  }

  Widget _dropdown<T>(
    BuildContext context, {
    required Key key,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
    double? width,
  }) {
    final TeaThemeExtension tea = context.tea;
    final Widget dropdown = DropdownButton<T>(
      key: key,
      value: value,
      isExpanded: width == null,
      isDense: false,
      dropdownColor: tea.surfaceRaised,
      style: teaTextStyle(context, fontSize: 13, color: tea.text, height: 1.3),
      iconEnabledColor: tea.textTertiary,
      underline: const SizedBox.shrink(),
      items: items,
      onChanged: onChanged,
    );
    final Widget boxed = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      decoration: BoxDecoration(
        color: tea.surface,
        border: Border.all(color: tea.border),
        borderRadius: BorderRadius.circular(tea.radiusControl),
      ),
      child: dropdown,
    );
    if (width == null) return boxed;
    return SizedBox(width: width, child: boxed);
  }
}
