import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable, listEquals;

/// SearchPlanV3 版本常量（与 Rust `db::search_plan` 单点声明对齐）。
abstract final class SuperSearchPlanVersions {
  static const int planSchemaVersion = 3;
  static const int normalizationVersion = 1;
  static const int compilerVersion = 1;
  static const int maxShouldClauses = 12;
}

/// 三区标识（必须 / 优先 / 排除）。
enum SuperSearchZone {
  filter('filter', '必须'),
  should('should', '优先'),
  mustNot('mustNot', '排除');

  const SuperSearchZone(this.wire, this.label);

  final String wire;
  final String label;

  static SuperSearchZone fromWire(String wire) {
    return switch (wire) {
      'should' => SuperSearchZone.should,
      'mustNot' => SuperSearchZone.mustNot,
      _ => SuperSearchZone.filter,
    };
  }
}

/// 排除区两态（C-03）：`any` = 命中任一条即排除（mustNot 为 OR），
/// `all` = 全部命中才排除（mustNot 为 AND）。
enum SuperSearchExcludeMode {
  any('any', '命中任一即排除'),
  all('all', '全部命中才排除');

  const SuperSearchExcludeMode(this.wire, this.label);

  final String wire;
  final String label;

  SuperSearchExcludeMode get toggled =>
      this == SuperSearchExcludeMode.any
          ? SuperSearchExcludeMode.all
          : SuperSearchExcludeMode.any;
}

/// 允许出现在叶子条件里的元数据/数值分面操作符。
const List<String> superSearchMetadataOps = <String>[
  'eq',
  'in',
  'contains',
  'gt',
  'gte',
  'lt',
  'lte',
  'between',
];

/// 数值分面操作符（与 `LeafCond::FacetNumber` 校验白名单一致）。
const List<String> superSearchFacetNumberOps = <String>[
  'eq',
  'gte',
  'lte',
  'gt',
  'lt',
  'between',
];

/// 可检索的元数据 key（与 Rust `search_query::ALL_METADATA_KEYS` 对齐）。
const List<String> superSearchMetadataKeys = <String>[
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
  'width',
  'height',
  'resolution',
  'aspect_ratio',
  'file_size',
  'duration_ms',
  'taken_at',
  'created_at',
  'modified_at',
  'video_codec',
  'audio_codec',
  'dominant_hue',
  'dominant_sat',
  'dominant_lum',
  'palette_dominant',
  'palette_top3',
];

/// 排序字段（与 `search_query::ALL_SORT_KEYS` 对齐）。
const List<String> superSearchSortKeys = <String>[
  'created_at',
  'taken_at',
  'modified_at',
  'name',
  'size',
  'resolution',
  'rating',
];

String superSearchOpLabel(String op) {
  return switch (op) {
    'eq' => '等于',
    'in' => '属于',
    'contains' => '包含',
    'gt' => '大于',
    'gte' => '大于等于',
    'lt' => '小于',
    'lte' => '小于等于',
    'between' => '介于',
    _ => op,
  };
}

String superSearchSortLabel(String key) {
  return switch (key) {
    'created_at' => '入库时间',
    'taken_at' => '拍摄时间',
    'modified_at' => '修改时间',
    'name' => '文件名',
    'size' => '文件大小',
    'resolution' => '分辨率',
    'rating' => '评级',
    _ => key,
  };
}

/// 深拷贝 JSON 值，避免调用方与计划共享可变集合。
Object? superSearchJsonCopy(Object? value) {
  if (value is Map) {
    final Map<String, Object?> out = <String, Object?>{};
    for (final MapEntry<Object?, Object?> entry in value.entries) {
      if (entry.key is String) {
        out[entry.key! as String] = superSearchJsonCopy(entry.value);
      }
    }
    return out;
  }
  if (value is List) {
    return value.map(superSearchJsonCopy).toList(growable: false);
  }
  return value;
}

Map<String, Object?> superSearchJsonMap(Object? value) {
  if (value is Map<String, Object?>) {
    return Map<String, Object?>.unmodifiable(
      <String, Object?>{
        for (final MapEntry<String, Object?> entry in value.entries)
          entry.key: superSearchJsonCopy(entry.value),
      },
    );
  }
  if (value is Map) {
    final Map<String, Object?> out = <String, Object?>{};
    for (final MapEntry<Object?, Object?> entry in value.entries) {
      if (entry.key is String) {
        out[entry.key! as String] = superSearchJsonCopy(entry.value);
      }
    }
    return Map<String, Object?>.unmodifiable(out);
  }
  throw ArgumentError('期望 JSON 对象，实际为 ${value.runtimeType}');
}

/// 元数据过滤条件（与 Rust `search_query::MetadataFilter` camelCase 对齐）。
@immutable
class SuperSearchMetadataFilter {
  const SuperSearchMetadataFilter({
    required this.key,
    required this.op,
    this.value,
    this.values,
    this.min,
    this.max,
  });

  factory SuperSearchMetadataFilter.fromJson(Object? raw) {
    final Map<String, Object?> map = superSearchJsonMap(raw);
    final Object? rawValues = map['values'];
    return SuperSearchMetadataFilter(
      key: map['key'] is String ? map['key']! as String : '',
      op: map['op'] is String ? map['op']! as String : '',
      value: map['value'],
      values: rawValues is List
          ? List<Object?>.unmodifiable(rawValues.cast<Object?>())
          : null,
      min: map['min'],
      max: map['max'],
    );
  }

  final String key;
  final String op;
  final Object? value;
  final List<Object?>? values;
  final Object? min;
  final Object? max;

  bool get isComplete {
    if (key.trim().isEmpty || !superSearchMetadataOps.contains(op)) {
      return false;
    }
    if (op == 'in') {
      final List<Object?>? list = values;
      return list != null && list.isNotEmpty;
    }
    if (op == 'between') {
      final num? lo = _numOf(min);
      final num? hi = _numOf(max);
      if (min == null || max == null) return false;
      if (lo != null && hi != null && lo > hi) return false;
      return true;
    }
    final Object? v = value;
    if (v == null) return false;
    if (v is String && v.trim().isEmpty) return false;
    return true;
  }

  static num? _numOf(Object? value) {
    if (value is num) return value;
    if (value is String) return num.tryParse(value);
    return null;
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'key': key,
    'op': op,
    if (value != null) 'value': value,
    if (values != null) 'values': values,
    if (min != null) 'min': min,
    if (max != null) 'max': max,
  };

  String describe() {
    final String head = '$key ${superSearchOpLabel(op)}';
    switch (op) {
      case 'in':
        return '$head ${(values ?? const <Object?>[]).join(' / ')}';
      case 'between':
        return '$head ${min ?? '?'} ~ ${max ?? '?'}';
      default:
        return '$head ${value ?? '?'}';
    }
  }

  @override
  bool operator ==(Object other) {
    return other is SuperSearchMetadataFilter &&
        other.key == key &&
        other.op == op &&
        other.value == value &&
        listEquals(other.values, values) &&
        other.min == min &&
        other.max == max;
  }

  @override
  int get hashCode => Object.hash(
    key,
    op,
    value,
    values == null ? null : Object.hashAll(values!),
    min,
    max,
  );
}

/// 单一叶子条件，同时是 `QueryExpr::Leaf{cond}` 的 `cond` 形状。
@immutable
class SuperSearchLeaf {
  const SuperSearchLeaf._(this.cond);

  factory SuperSearchLeaf.fromJson(Map<String, Object?> json) {
    return SuperSearchLeaf._(superSearchJsonMap(json));
  }

  factory SuperSearchLeaf.tag({
    String facetKey = '',
    List<int> tagIds = const <int>[],
    String mode = 'any',
    bool includeDescendants = true,
    String? termQuery,
    String termMatch = 'alias',
  }) {
    return SuperSearchLeaf._(
      Map<String, Object?>.unmodifiable(<String, Object?>{
        'type': 'tag',
        'facetKey': facetKey,
        'tagIds': List<int>.unmodifiable(tagIds),
        'mode': mode,
        'includeDescendants': includeDescendants,
        if (termQuery != null && termQuery.trim().isNotEmpty)
          'termQuery': termQuery.trim(),
        if (termQuery != null && termQuery.trim().isNotEmpty)
          'termMatch': termMatch,
      }),
    );
  }

  factory SuperSearchLeaf.excludeTag({
    String facetKey = '',
    required List<int> tagIds,
  }) {
    return SuperSearchLeaf._(
      Map<String, Object?>.unmodifiable(<String, Object?>{
        'type': 'excludeTag',
        'facetKey': facetKey,
        'tagIds': List<int>.unmodifiable(tagIds),
      }),
    );
  }

  factory SuperSearchLeaf.assetType(String value) {
    return SuperSearchLeaf._(<String, Object?>{
      'type': 'assetType',
      'value': value,
    });
  }

  factory SuperSearchLeaf.untagged() {
    return const SuperSearchLeaf._(<String, Object?>{'type': 'untagged'});
  }

  factory SuperSearchLeaf.metadata(SuperSearchMetadataFilter filter) {
    return SuperSearchLeaf._(<String, Object?>{
      'type': 'metadata',
      'filter': filter.toJson(),
    });
  }

  factory SuperSearchLeaf.search(String value, {String scope = 'all'}) {
    return SuperSearchLeaf._(<String, Object?>{
      'type': 'search',
      'value': value,
      'scope': scope,
    });
  }

  factory SuperSearchLeaf.facetHasAny(String facetKey) {
    return SuperSearchLeaf._(<String, Object?>{
      'type': 'facetHasAny',
      'facetKey': facetKey,
    });
  }

  factory SuperSearchLeaf.facetMissing(String facetKey) {
    return SuperSearchLeaf._(<String, Object?>{
      'type': 'facetMissing',
      'facetKey': facetKey,
    });
  }

  factory SuperSearchLeaf.facetNumber({
    required String facetKey,
    required String op,
    required double value,
    double? maxValue,
  }) {
    return SuperSearchLeaf._(<String, Object?>{
      'type': 'facetNumber',
      'facetKey': facetKey,
      'op': op,
      'value': value,
      if (op == 'between' && maxValue != null) 'maxValue': maxValue,
    });
  }

  final Map<String, Object?> cond;

  String get type => cond['type'] is String ? cond['type']! as String : '';

  String get facetKey =>
      cond['facetKey'] is String ? cond['facetKey']! as String : '';

  List<int> get tagIds {
    final Object? raw = cond['tagIds'];
    if (raw is! List) return const <int>[];
    return raw
        .map((Object? item) => item is num ? item.toInt() : 0)
        .toList(growable: false);
  }

  String? get termQuery {
    final Object? raw = cond['termQuery'];
    return raw is String && raw.trim().isNotEmpty ? raw.trim() : null;
  }

  SuperSearchMetadataFilter? get metadataFilter {
    final Object? raw = cond['filter'];
    if (raw is! Map) return null;
    return SuperSearchMetadataFilter.fromJson(raw);
  }

  num? get numericValue {
    final Object? raw = cond['value'];
    if (raw is num) return raw;
    if (raw is String) return num.tryParse(raw);
    return null;
  }

  /// 叶子是否完整可执行（半成品草稿不得进入计划）。
  bool get isComplete {
    switch (type) {
      case 'tag':
        final bool hasTerm = termQuery != null;
        final bool hasTags = tagIds.isNotEmpty;
        return hasTerm || hasTags;
      case 'excludeTag':
        return tagIds.isNotEmpty;
      case 'assetType':
        final Object? value = cond['value'];
        return value == 'image' || value == 'video' || value == 'all';
      case 'untagged':
        return true;
      case 'search':
        final Object? value = cond['value'];
        return value is String && value.trim().isNotEmpty;
      case 'metadata':
        return metadataFilter?.isComplete ?? false;
      case 'facetHasAny':
      case 'facetMissing':
        return facetKey.trim().isNotEmpty;
      case 'facetNumber':
        final num? value = numericValue;
        if (facetKey.trim().isEmpty || value == null) return false;
        final Object? op = cond['op'];
        if (op is! String || !superSearchFacetNumberOps.contains(op)) {
          return false;
        }
        if (op == 'between') {
          final Object? rawMax = cond['maxValue'];
          final num? max = rawMax is num
              ? rawMax
              : (rawMax is String ? num.tryParse(rawMax) : null);
          return max != null && max >= value;
        }
        return true;
      default:
        return false;
    }
  }

  String label([Map<int, String>? tagNames]) {
    switch (type) {
      case 'tag':
        final List<String> parts = <String>[];
        if (tagIds.isNotEmpty) {
          final String names = tagIds
              .map((int id) => tagNames?[id] ?? '#$id')
              .join('、');
          parts.add('标签：$names');
        }
        if (termQuery != null) {
          parts.add('按词查「${termQuery!}」');
        }
        if (cond['mode'] == 'all' && tagIds.length > 1) {
          parts.add('全部命中');
        }
        return parts.isEmpty ? '标签条件' : parts.join(' · ');
      case 'excludeTag':
        return '排除标签：${tagIds.map((int id) => tagNames?[id] ?? '#$id').join('、')}';
      case 'assetType':
        final String value = cond['value'] is String
            ? cond['value']! as String
            : 'all';
        return '素材类型：${switch (value) {
          'image' => '图片',
          'video' => '视频',
          _ => '全部',
        }}';
      case 'untagged':
        return '未打标';
      case 'metadata':
        final SuperSearchMetadataFilter? filter = metadataFilter;
        return filter == null ? '元数据条件' : '元数据：${filter.describe()}';
      case 'search':
        final Object? value = cond['value'];
        return '关键词「${value is String ? value : ''}」';
      case 'facetHasAny':
        return '分面「$facetKey」有任意标签';
      case 'facetMissing':
        return '分面「$facetKey」没有标签';
      case 'facetNumber':
        final String op = cond['op'] is String ? cond['op']! as String : 'eq';
        final Object? rawMax = cond['maxValue'];
        final String range = op == 'between'
            ? '${numericValue ?? '?'} ~ ${rawMax ?? '?'}'
            : '${numericValue ?? '?'}';
        return '数值分面：$facetKey ${superSearchOpLabel(op)} $range';
      default:
        return '条件（$type）';
    }
  }

  @override
  bool operator ==(Object other) {
    return other is SuperSearchLeaf &&
        jsonEncode(other.cond) == jsonEncode(cond);
  }

  @override
  int get hashCode => jsonEncode(cond).hashCode;

  @override
  String toString() => 'SuperSearchLeaf($type)';
}

/// 叶子在 AST 中的位置与是否位于 NOT 子树。
@immutable
class SuperSearchExprLeaf {
  const SuperSearchExprLeaf({
    required this.leaf,
    required this.path,
    this.negated = false,
  });

  final SuperSearchLeaf leaf;
  final List<int> path;
  final bool negated;
}

Map<String, Object?> superSearchLeafExpr(SuperSearchLeaf leaf) {
  return <String, Object?>{'op': 'leaf', 'cond': leaf.cond};
}

/// 按 DFS 顺序列出表达式里的全部叶子；路径规则与 Rust `collect_leaves` 一致
/// （`Not` 子树按下标 0 展开）。
List<SuperSearchExprLeaf> superSearchFlattenExpr(
  Map<String, Object?>? expr, {
  List<int> basePath = const <int>[],
}) {
  final List<SuperSearchExprLeaf> out = <SuperSearchExprLeaf>[];
  void visit(Map<String, Object?> node, List<int> path, bool negated) {
    final Object? op = node['op'];
    if (op == 'leaf') {
      final Object? rawCond = node['cond'];
      if (rawCond is Map) {
        out.add(
          SuperSearchExprLeaf(
            leaf: SuperSearchLeaf.fromJson(superSearchJsonMap(rawCond)),
            path: List<int>.unmodifiable(path),
            negated: negated,
          ),
        );
      }
      return;
    }
    if (op == 'not') {
      final Object? child = node['child'];
      if (child is Map) {
        visit(
          superSearchJsonMap(child),
          <int>[...path, 0],
          !negated,
        );
      }
      return;
    }
    final Object? children = node['children'];
    if (children is List) {
      for (int i = 0; i < children.length; i++) {
        final Object? child = children[i];
        if (child is Map) {
          visit(superSearchJsonMap(child), <int>[...path, i], negated);
        }
      }
    }
  }

  if (expr != null) visit(expr, basePath, false);
  return List<SuperSearchExprLeaf>.unmodifiable(out);
}

Map<String, Object?>? _normalizeExprNode(Map<String, Object?>? node) {
  if (node == null) return null;
  final Object? op = node['op'];
  if (op == 'leaf') {
    return Map<String, Object?>.unmodifiable(
      superSearchJsonMap(node),
    );
  }
  if (op == 'not') {
    final Object? child = node['child'];
    if (child is! Map) return null;
    final Map<String, Object?>? next = _normalizeExprNode(
      superSearchJsonMap(child),
    );
    if (next == null) return null;
    return <String, Object?>{'op': 'not', 'child': next};
  }
  if (op == 'and' || op == 'or') {
    final Object? rawChildren = node['children'];
    if (rawChildren is! List) return null;
    final List<Map<String, Object?>> children = <Map<String, Object?>>[];
    for (final Object? child in rawChildren) {
      if (child is! Map) continue;
      final Map<String, Object?>? next = _normalizeExprNode(
        superSearchJsonMap(child),
      );
      if (next != null) children.add(next);
    }
    if (children.isEmpty) return null;
    if (children.length == 1) return children.single;
    return <String, Object?>{
      'op': op,
      'children': List<Map<String, Object?>>.unmodifiable(children),
    };
  }
  return null;
}

/// 在表达式 AST 中按路径移除叶子并规范化（空组剪枝、单子节点上提）。
Map<String, Object?>? superSearchRemoveExprAtPath(
  Map<String, Object?>? expr,
  List<int> path,
) {
  if (expr == null) return null;
  if (path.isEmpty) return null;
  Map<String, Object?>? remove(
    Map<String, Object?> node,
    int depth,
  ) {
    final Object? op = node['op'];
    final int? index = path[depth];
    if (index == null) return node;
    if (op == 'leaf') {
      return depth == 0 ? null : node;
    }
    if (op == 'not') {
      final Object? child = node['child'];
      if (child is! Map) return null;
      final Map<String, Object?> childMap = superSearchJsonMap(child);
      if (depth == path.length - 1) {
        // Not 子树下标恒为 0；删除其子节点即删除整个 NOT 分支。
        return index == 0 ? null : node;
      }
      if (index != 0) return node;
      final Map<String, Object?>? next = remove(childMap, depth + 1);
      return next == null
          ? null
          : _normalizeExprNode(<String, Object?>{'op': 'not', 'child': next});
    }
    if (op == 'and' || op == 'or') {
      final Object? rawChildren = node['children'];
      if (rawChildren is! List) return null;
      final List<Object?> children = List<Object?>.of(rawChildren);
      if (depth == path.length - 1) {
        if (index < 0 || index >= children.length) return node;
        children.removeAt(index);
      } else {
        if (index < 0 || index >= children.length) return node;
        final Object? target = children[index];
        if (target is! Map) return node;
        final Map<String, Object?>? next = remove(
          superSearchJsonMap(target),
          depth + 1,
        );
        if (next == null) {
          children.removeAt(index);
        } else {
          children[index] = next;
        }
      }
      return _normalizeExprNode(<String, Object?>{
        'op': op,
        'children': children,
      });
    }
    return null;
  }

  return _normalizeExprNode(remove(expr, 0));
}

String _exprKey(Map<String, Object?> child) => jsonEncode(child);

/// filter 按 AND 合并（保留内部 OR/AND 分组），按序列化去重。
Map<String, Object?>? superSearchMergeAndExpr(
  Map<String, Object?>? a,
  Map<String, Object?>? b,
) {
  if (a == null) return b;
  if (b == null) return a;
  final List<Object?> children = <Object?>[];
  final Set<String> seen = <String>{};
  void add(Map<String, Object?> node) {
    if (node['op'] == 'and' && node['children'] is List) {
      for (final Object? child in node['children']! as List<Object?>) {
        if (child is Map) {
          final Map<String, Object?> c = superSearchJsonMap(child);
          if (seen.add(_exprKey(c))) children.add(c);
        }
      }
      return;
    }
    if (seen.add(_exprKey(node))) children.add(node);
  }

  add(a);
  add(b);
  return _normalizeExprNode(<String, Object?>{
    'op': 'and',
    'children': children,
  });
}

/// mustNot 按 OR 合并（任一命中即排除），同样去重。
Map<String, Object?>? superSearchMergeOrExpr(
  Map<String, Object?>? a,
  Map<String, Object?>? b,
) {
  if (a == null) return b;
  if (b == null) return a;
  final List<Object?> children = <Object?>[];
  final Set<String> seen = <String>{};
  void add(Map<String, Object?> node) {
    if (node['op'] == 'or' && node['children'] is List) {
      for (final Object? child in node['children']! as List<Object?>) {
        if (child is Map) {
          final Map<String, Object?> c = superSearchJsonMap(child);
          if (seen.add(_exprKey(c))) children.add(c);
        }
      }
      return;
    }
    if (seen.add(_exprKey(node))) children.add(node);
  }

  add(a);
  add(b);
  return _normalizeExprNode(<String, Object?>{
    'op': 'or',
    'children': children,
  });
}

/// 向表达式并入一个叶子：`and` 语义用于必须区，`or`/`and` 由调用方决定。
Map<String, Object?> superSearchJoinLeaf(
  Map<String, Object?>? expr,
  SuperSearchLeaf leaf, {
  String op = 'and',
}) {
  final Map<String, Object?> leafExpr = superSearchLeafExpr(leaf);
  if (expr == null) return leafExpr;
  if (expr['op'] == op && expr['children'] is List) {
    final List<Object?> children = List<Object?>.of(
      expr['children']! as List<Object?>,
    );
    if (!children.any((Object? c) => _exprKey(superSearchJsonMap(c)) == _exprKey(leafExpr))) {
      children.add(leafExpr);
    }
    return _normalizeExprNode(<String, Object?>{'op': op, 'children': children}) ??
        leafExpr;
  }
  return _normalizeExprNode(<String, Object?>{
        'op': op,
        'children': <Object?>[expr, leafExpr],
      }) ??
      leafExpr;
}

/// 修改 mustNot 顶层布尔连接词（C-03 两态）。
Map<String, Object?>? superSearchSetExprJoinOp(
  Map<String, Object?>? expr,
  String op,
) {
  if (expr == null) return null;
  final Object? current = expr['op'];
  if (current == 'and' || current == 'or') {
    final Object? children = expr['children'];
    if (children is List) {
      return _normalizeExprNode(<String, Object?>{
        'op': op,
        'children': List<Object?>.of(children),
      });
    }
  }
  return expr;
}

/// 优先区权重：与旧 TS `weightForShouldPosition` 一致（前 2/3 分两档、其余 0.5）。
double superSearchWeightForPosition(int index, int length) {
  if (length <= 0) return 0.5;
  final int first = (length / 3).ceil();
  final int second = (length * 2 / 3).ceil();
  if (index < first) return 2.0;
  if (index < second) return 1.0;
  return 0.5;
}

@immutable
class SuperSearchShouldClause {
  const SuperSearchShouldClause({
    required this.leaf,
    required this.weight,
    required this.label,
    this.evidence,
  });

  factory SuperSearchShouldClause.fromJson(Object? raw) {
    final Map<String, Object?> map = superSearchJsonMap(raw);
    final Object? rawCond = map['cond'];
    final Object? rawWeight = map['weight'];
    return SuperSearchShouldClause(
      leaf: SuperSearchLeaf.fromJson(
        rawCond is Map
            ? superSearchJsonMap(rawCond)
            : const <String, Object?>{},
      ),
      weight: rawWeight is num ? rawWeight.toDouble() : 1.0,
      label: map['label'] is String ? map['label']! as String : '',
      evidence: map['evidence'] is String ? map['evidence']! as String : null,
    );
  }

  final SuperSearchLeaf leaf;
  final double weight;
  final String label;
  final String? evidence;

  SuperSearchShouldClause withWeight(double next) {
    return SuperSearchShouldClause(
      leaf: leaf,
      weight: next,
      label: label,
      evidence: evidence,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'cond': leaf.cond,
    'weight': weight,
    'label': label,
    if (evidence != null) 'evidence': evidence,
  };

  String displayLabel([Map<int, String>? tagNames]) {
    final String base = label.trim().isNotEmpty
        ? label.trim()
        : leaf.label(tagNames);
    return evidence == null || evidence!.trim().isEmpty
        ? base
        : '$base（依据：${evidence!.trim()}）';
  }

  @override
  bool operator ==(Object other) {
    return other is SuperSearchShouldClause &&
        other.leaf == leaf &&
        other.weight == weight &&
        other.label == label &&
        other.evidence == evidence;
  }

  @override
  int get hashCode => Object.hash(leaf, weight, label, evidence);
}

@immutable
class SuperSearchZoneCounts {
  const SuperSearchZoneCounts({
    required this.must,
    required this.should,
    required this.exclude,
  });

  final int must;
  final int should;
  final int exclude;

  bool get isEmpty => must == 0 && should == 0 && exclude == 0;

  String get summary => '必须 $must · 优先 $should · 排除 $exclude';

  @override
  bool operator ==(Object other) {
    return other is SuperSearchZoneCounts &&
        other.must == must &&
        other.should == should &&
        other.exclude == exclude;
  }

  @override
  int get hashCode => Object.hash(must, should, exclude);
}

@immutable
class SuperSearchPlanDecodeResult {
  const SuperSearchPlanDecodeResult({this.plan, this.warning});

  final SuperSearchPlan? plan;
  final String? warning;

  bool get discarded => plan == null && warning != null;
}

/// SearchPlanV3 的 Flutter 侧模型：三区（filter / should / mustNot）+ 排序。
///
/// - `filter` / `mustNot` 保留原始 QueryExpr AST（AI 的嵌套组不被静默拍平）；
/// - `should` 顺序即优先级，权重由 [normalized] 统一按位置生成；
/// - `minimumShouldMatch` 恒为 0（优先区只调顺序，不淘汰结果）。
@immutable
class SuperSearchPlan {
  const SuperSearchPlan({
    required this.filter,
    required this.mustNot,
    required this.should,
    required this.excludeMode,
    required this.retrievers,
    required this.ranking,
  });

  factory SuperSearchPlan.initial({String sortBy = 'created_at', String sortDir = 'desc'}) {
    return SuperSearchPlan(
      filter: null,
      mustNot: null,
      should: const <SuperSearchShouldClause>[],
      excludeMode: SuperSearchExcludeMode.any,
      retrievers: const <String, Object?>{'retrievers': <Object?>[], 'fusion': 'rrf'},
      ranking: <String, Object?>{'type': 'field', 'key': sortBy, 'dir': sortDir},
    );
  }

  final Map<String, Object?>? filter;
  final Map<String, Object?>? mustNot;
  final List<SuperSearchShouldClause> should;
  final SuperSearchExcludeMode excludeMode;
  final Map<String, Object?> retrievers;
  final Map<String, Object?> ranking;

  bool get isEmpty => filter == null && mustNot == null && should.isEmpty;

  String get sortBy =>
      ranking['type'] == 'field' && ranking['key'] is String
      ? ranking['key']! as String
      : 'created_at';

  String get sortDir =>
      ranking['type'] == 'field' && ranking['dir'] is String
      ? ranking['dir']! as String
      : 'desc';

  SuperSearchZoneCounts get counts => SuperSearchZoneCounts(
    must: superSearchFlattenExpr(filter).length,
    should: should.length,
    exclude: superSearchFlattenExpr(mustNot).length,
  );

  List<SuperSearchExprLeaf> get mustLeaves => superSearchFlattenExpr(filter);

  List<SuperSearchExprLeaf> get excludeLeaves => superSearchFlattenExpr(mustNot);

  /// 统一归一化边界：截断优先区前 12 条、按位置重算权重、min 恒 0。
  SuperSearchPlan normalized() {
    final List<SuperSearchShouldClause> kept = should
        .where((SuperSearchShouldClause clause) => clause.leaf.isComplete)
        .take(SuperSearchPlanVersions.maxShouldClauses)
        .toList(growable: false);
    final List<SuperSearchShouldClause> weighted = <SuperSearchShouldClause>[
      for (int i = 0; i < kept.length; i++)
        kept[i].withWeight(superSearchWeightForPosition(i, kept.length)),
    ];
    return SuperSearchPlan(
      filter: filter,
      mustNot: mustNot,
      should: List<SuperSearchShouldClause>.unmodifiable(weighted),
      excludeMode: excludeMode,
      retrievers: retrievers,
      ranking: ranking,
    );
  }

  SuperSearchPlan addMust(SuperSearchLeaf leaf) {
    if (!leaf.isComplete) return this;
    return SuperSearchPlan(
      filter: superSearchJoinLeaf(filter, leaf, op: 'and'),
      mustNot: mustNot,
      should: should,
      excludeMode: excludeMode,
      retrievers: retrievers,
      ranking: ranking,
    );
  }

  SuperSearchPlan addExclude(SuperSearchLeaf leaf) {
    if (!leaf.isComplete) return this;
    final String op = excludeMode == SuperSearchExcludeMode.all ? 'and' : 'or';
    return SuperSearchPlan(
      filter: filter,
      mustNot: superSearchJoinLeaf(mustNot, leaf, op: op),
      should: should,
      excludeMode: excludeMode,
      retrievers: retrievers,
      ranking: ranking,
    );
  }

  SuperSearchPlan addShould(
    SuperSearchLeaf leaf, {
    String label = '',
    String? evidence,
  }) {
    if (!leaf.isComplete) return this;
    if (should.length >= SuperSearchPlanVersions.maxShouldClauses) return this;
    return SuperSearchPlan(
      filter: filter,
      mustNot: mustNot,
      should: List<SuperSearchShouldClause>.unmodifiable(
        <SuperSearchShouldClause>[
          ...should,
          SuperSearchShouldClause(
            leaf: leaf,
            weight: 1.0,
            label: label,
            evidence: evidence,
          ),
        ],
      ),
      excludeMode: excludeMode,
      retrievers: retrievers,
      ranking: ranking,
    ).normalized();
  }

  SuperSearchPlan removeAt(SuperSearchZone zone, List<int> path) {
    switch (zone) {
      case SuperSearchZone.filter:
        return SuperSearchPlan(
          filter: superSearchRemoveExprAtPath(filter, path),
          mustNot: mustNot,
          should: should,
          excludeMode: excludeMode,
          retrievers: retrievers,
          ranking: ranking,
        ).normalized();
      case SuperSearchZone.mustNot:
        final Map<String, Object?>? next = superSearchRemoveExprAtPath(
          mustNot,
          path,
        );
        return SuperSearchPlan(
          filter: filter,
          mustNot: next,
          should: should,
          excludeMode: excludeModeForExpr(next, fallback: excludeMode),
          retrievers: retrievers,
          ranking: ranking,
        ).normalized();
      case SuperSearchZone.should:
        if (path.isEmpty) return this;
        final int index = path.first;
        if (index < 0 || index >= should.length) return this;
        return SuperSearchPlan(
          filter: filter,
          mustNot: mustNot,
          should: List<SuperSearchShouldClause>.unmodifiable(
            <SuperSearchShouldClause>[
              ...should.take(index),
              ...should.skip(index + 1),
            ],
          ),
          excludeMode: excludeMode,
          retrievers: retrievers,
          ranking: ranking,
        ).normalized();
    }
  }

  SuperSearchPlan removeShould(int index) {
    return removeAt(SuperSearchZone.should, <int>[index]);
  }

  SuperSearchPlan moveShould(int from, int delta) {
    final int to = from + delta;
    if (from < 0 || from >= should.length || to < 0 || to >= should.length) {
      return this;
    }
    final List<SuperSearchShouldClause> next = List<SuperSearchShouldClause>.of(
      should,
    );
    final SuperSearchShouldClause item = next.removeAt(from);
    next.insert(to, item);
    return SuperSearchPlan(
      filter: filter,
      mustNot: mustNot,
      should: List<SuperSearchShouldClause>.unmodifiable(next),
      excludeMode: excludeMode,
      retrievers: retrievers,
      ranking: ranking,
    ).normalized();
  }

  SuperSearchPlan newShould([String mode = 'any']) {
    final List<SuperSearchShouldClause> next = should
        .where((SuperSearchShouldClause clause) => clause.leaf.isComplete)
        .take(SuperSearchPlanVersions.maxShouldClauses)
        .toList(growable: false);
    return SuperSearchPlan(
      filter: filter,
      mustNot: mustNot,
      should: List<SuperSearchShouldClause>.unmodifiable(
        <SuperSearchShouldClause>[
          for (int i = 0; i < next.length; i++)
            next[i].withWeight(superSearchWeightForPosition(i, next.length)),
        ],
      ),
      excludeMode: excludeMode,
      retrievers: retrievers,
      ranking: ranking,
    );
  }

  SuperSearchPlan setExcludeMode(SuperSearchExcludeMode mode) {
    if (mode == excludeMode) return this;
    final String op = mode == SuperSearchExcludeMode.all ? 'and' : 'or';
    return SuperSearchPlan(
      filter: filter,
      mustNot: superSearchSetExprJoinOp(mustNot, op),
      should: should,
      excludeMode: mode,
      retrievers: retrievers,
      ranking: ranking,
    );
  }

  SuperSearchPlan clearZone(SuperSearchZone zone) {
    switch (zone) {
      case SuperSearchZone.filter:
        return SuperSearchPlan(
          filter: null,
          mustNot: mustNot,
          should: should,
          excludeMode: excludeMode,
          retrievers: retrievers,
          ranking: ranking,
        );
      case SuperSearchZone.should:
        return SuperSearchPlan(
          filter: filter,
          mustNot: mustNot,
          should: const <SuperSearchShouldClause>[],
          excludeMode: excludeMode,
          retrievers: retrievers,
          ranking: ranking,
        );
      case SuperSearchZone.mustNot:
        return SuperSearchPlan(
          filter: filter,
          mustNot: null,
          should: should,
          excludeMode: excludeMode,
          retrievers: retrievers,
          ranking: ranking,
        );
    }
  }

  SuperSearchPlan setSort(String key, String dir) {
    final String safeKey = superSearchSortKeys.contains(key)
        ? key
        : 'created_at';
    final String safeDir = dir == 'asc' ? 'asc' : 'desc';
    return SuperSearchPlan(
      filter: filter,
      mustNot: mustNot,
      should: should,
      excludeMode: excludeMode,
      retrievers: retrievers,
      ranking: Map<String, Object?>.unmodifiable(<String, Object?>{
        'type': 'field',
        'key': safeKey,
        'dir': safeDir,
      }),
    );
  }

  /// 执行/持久化用 wire JSON（camelCase，含三个版本号）。
  Map<String, Object?> toJson() {
    final SuperSearchPlan norm = normalized();
    return <String, Object?>{
      'planSchemaVersion': SuperSearchPlanVersions.planSchemaVersion,
      'normalizationVersion': SuperSearchPlanVersions.normalizationVersion,
      'compilerVersion': SuperSearchPlanVersions.compilerVersion,
      if (norm.filter != null) 'filter': norm.filter,
      if (norm.mustNot != null) 'mustNot': norm.mustNot,
      'should': norm.should
          .map((SuperSearchShouldClause clause) => clause.toJson())
          .toList(growable: false),
      'minimumShouldMatch': 0,
      'retrievers': norm.retrievers,
      'ranking': norm.ranking,
    };
  }

  /// 从持久化或 AI 结果解析；未来版本（降级应用场景）整份丢弃并给出 warning。
  static SuperSearchPlanDecodeResult decode(Object? raw) {
    if (raw == null) {
      return const SuperSearchPlanDecodeResult();
    }
    if (raw is! Map) {
      return const SuperSearchPlanDecodeResult(
        warning: '保存的搜索条件格式无效，已重置。',
      );
    }
    final Map<String, Object?> map = superSearchJsonMap(raw);
    final int schemaVersion = map['planSchemaVersion'] is num
        ? (map['planSchemaVersion']! as num).toInt()
        : SuperSearchPlanVersions.planSchemaVersion;
    final int normalizationVersion = map['normalizationVersion'] is num
        ? (map['normalizationVersion']! as num).toInt()
        : SuperSearchPlanVersions.normalizationVersion;
    if (schemaVersion > SuperSearchPlanVersions.planSchemaVersion ||
        normalizationVersion > SuperSearchPlanVersions.normalizationVersion) {
      return const SuperSearchPlanDecodeResult(
        warning: '保存的搜索条件来自更新版本，已重置。',
      );
    }
    final Object? rawFilter = map['filter'];
    final Object? rawMustNot = map['mustNot'];
    final Map<String, Object?>? filter = rawFilter is Map
        ? _normalizeExprNode(superSearchJsonMap(rawFilter))
        : null;
    final Map<String, Object?>? mustNot = rawMustNot is Map
        ? _normalizeExprNode(superSearchJsonMap(rawMustNot))
        : null;
    final Object? rawShould = map['should'];
    final List<SuperSearchShouldClause> should =
        <SuperSearchShouldClause>[];
    for (final Object? item in rawShould is List
        ? rawShould
        : const <Object?>[]) {
      if (item is! Map) continue;
      final SuperSearchShouldClause clause =
          SuperSearchShouldClause.fromJson(item);
      if (!clause.leaf.isComplete) continue;
      if (should.length >= SuperSearchPlanVersions.maxShouldClauses) break;
      should.add(clause);
    }
    final Object? rawRetrievers = map['retrievers'];
    final Map<String, Object?> retrievers = rawRetrievers is Map
        ? superSearchJsonMap(rawRetrievers)
        : const <String, Object?>{'retrievers': <Object?>[], 'fusion': 'rrf'};
    final Object? rawRanking = map['ranking'];
    final Map<String, Object?> ranking = rawRanking is Map
        ? superSearchJsonMap(rawRanking)
        : const <String, Object?>{
            'type': 'field',
            'key': 'created_at',
            'dir': 'desc',
          };
    final SuperSearchPlan plan = SuperSearchPlan(
      filter: filter,
      mustNot: mustNot,
      should: List<SuperSearchShouldClause>.unmodifiable(should),
      excludeMode: excludeModeForExpr(
        mustNot,
        fallback: SuperSearchExcludeMode.any,
      ),
      retrievers: retrievers,
      ranking: ranking,
    ).normalized();
    if (plan.isEmpty) {
      return const SuperSearchPlanDecodeResult();
    }
    return SuperSearchPlanDecodeResult(plan: plan);
  }

  static SuperSearchExcludeMode excludeModeForExpr(
    Map<String, Object?>? expr, {
    required SuperSearchExcludeMode fallback,
  }) {
    if (expr == null) return fallback;
    if (expr['op'] == 'and') return SuperSearchExcludeMode.all;
    return SuperSearchExcludeMode.any;
  }

  @override
  bool operator ==(Object other) {
    return other is SuperSearchPlan &&
        jsonEncode(toJson()) == jsonEncode(other.toJson());
  }

  @override
  int get hashCode => jsonEncode(toJson()).hashCode;
}

/// AI「追加模式」合并（SearchPlanV3 契约 §9）：只差 ranking / retrievers。
@immutable
class SuperSearchAppendMergeResult {
  const SuperSearchAppendMergeResult({
    required this.plan,
    required this.warnings,
  });

  final SuperSearchPlan plan;
  final List<String> warnings;
}

SuperSearchAppendMergeResult superSearchAppendPlanMerge(
  SuperSearchPlan base,
  SuperSearchPlan incoming,
) {
  final List<String> warnings = <String>[];
  final Map<String, Object?>? filter = superSearchMergeAndExpr(
    base.filter,
    incoming.filter,
  );
  final Map<String, Object?>? mustNot = superSearchMergeOrExpr(
    base.mustNot,
    incoming.mustNot,
  );
  final List<SuperSearchShouldClause> merged = <SuperSearchShouldClause>[];
  final Set<String> seen = <String>{};
  for (final SuperSearchShouldClause clause in <SuperSearchShouldClause>[
    ...base.should,
    ...incoming.should,
  ]) {
    if (seen.add(jsonEncode(clause.leaf.cond))) merged.add(clause);
  }
  final int dropped = math.max(
    0,
    merged.length - SuperSearchPlanVersions.maxShouldClauses,
  );
  if (dropped > 0) {
    warnings.add(
      '加分项超过 ${SuperSearchPlanVersions.maxShouldClauses} 条，已按当前优先顺序保留前 ${SuperSearchPlanVersions.maxShouldClauses} 条。',
    );
  }
  if (jsonEncode(base.ranking) != jsonEncode(incoming.ranking)) {
    warnings.add('AI 建议的排序方式未被采纳（追加模式保留当前排序）。');
  }
  if (jsonEncode(base.retrievers) != jsonEncode(incoming.retrievers)) {
    warnings.add('AI 建议的召回方式未被采纳（追加模式保留当前召回）。');
  }
  final SuperSearchPlan plan = SuperSearchPlan(
    filter: filter,
    mustNot: mustNot,
    should: List<SuperSearchShouldClause>.unmodifiable(merged),
    excludeMode: SuperSearchPlan.excludeModeForExpr(
      mustNot,
      fallback: base.excludeMode,
    ),
    retrievers: base.retrievers,
    ranking: base.ranking,
  ).normalized();
  return SuperSearchAppendMergeResult(
    plan: plan,
    warnings: List<String>.unmodifiable(warnings),
  );
}
