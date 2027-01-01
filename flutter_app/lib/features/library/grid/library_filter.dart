import 'package:flutter/foundation.dart' show immutable, listEquals;

enum LibraryAssetType {
  all('all', '全部'),
  image('image', '图片'),
  video('video', '视频');

  const LibraryAssetType(this.wire, this.label);

  final String wire;
  final String label;
}

enum LibrarySortField {
  createdAt('created_at', '入库时间'),
  takenAt('taken_at', '拍摄时间'),
  modifiedAt('modified_at', '修改时间'),
  name('name', '文件名'),
  size('size', '文件大小'),
  resolution('resolution', '分辨率'),
  rating('rating', '评级');

  const LibrarySortField(this.wire, this.label);

  final String wire;
  final String label;
}

enum LibrarySortDirection {
  desc('desc', '↓', '当前降序，点击切换升序'),
  asc('asc', '↑', '当前升序，点击切换降序');

  const LibrarySortDirection(this.wire, this.glyph, this.toggleHint);

  final String wire;
  final String glyph;
  final String toggleHint;

  LibrarySortDirection get toggled => this == desc ? asc : desc;
}

enum LibraryRatingFilter {
  all('全部评级'),
  five('5 星'),
  fourPlus('4 星及以上'),
  threePlus('3 星及以上'),
  onePlus('1 星及以上'),
  unrated('未评级');

  const LibraryRatingFilter(this.label);

  final String label;

  /// 评级是后端数值字段（`rating` 0–5），筛选用数值比较而非字符串比较。
  LibraryMetadataFilter? get metadataFilter => switch (this) {
    LibraryRatingFilter.all => null,
    LibraryRatingFilter.five => const LibraryMetadataFilter(
      key: 'rating',
      op: 'eq',
      value: 5,
    ),
    LibraryRatingFilter.fourPlus => const LibraryMetadataFilter(
      key: 'rating',
      op: 'gte',
      value: 4,
    ),
    LibraryRatingFilter.threePlus => const LibraryMetadataFilter(
      key: 'rating',
      op: 'gte',
      value: 3,
    ),
    LibraryRatingFilter.onePlus => const LibraryMetadataFilter(
      key: 'rating',
      op: 'gte',
      value: 1,
    ),
    LibraryRatingFilter.unrated => const LibraryMetadataFilter(
      key: 'rating',
      op: 'eq',
      value: 0,
    ),
  };
}

enum LibraryViewMode {
  grid('网格'),
  posterWall('海报墙');

  const LibraryViewMode(this.label);

  final String label;
}

@immutable
class LibraryFacetTagFilter {
  const LibraryFacetTagFilter({
    required this.facetKey,
    required this.tagIds,
    this.mode = 'any',
    this.includeDescendants = true,
  });

  final String facetKey;
  final List<int> tagIds;
  final String mode;
  final bool includeDescendants;

  Map<String, Object?> toJson() => <String, Object?>{
    'facetKey': facetKey,
    'tagIds': tagIds,
    'mode': mode,
    'includeDescendants': includeDescendants,
  };

  @override
  bool operator ==(Object other) {
    return other is LibraryFacetTagFilter &&
        other.facetKey == facetKey &&
        listEquals(other.tagIds, tagIds) &&
        other.mode == mode &&
        other.includeDescendants == includeDescendants;
  }

  @override
  int get hashCode =>
      Object.hash(facetKey, Object.hashAll(tagIds), mode, includeDescendants);
}

@immutable
class LibraryMetadataFilter {
  const LibraryMetadataFilter({
    required this.key,
    required this.op,
    this.value,
    this.values,
    this.min,
    this.max,
  });

  final String key;
  final String op;
  final Object? value;
  final List<Object?>? values;
  final Object? min;
  final Object? max;

  Map<String, Object?> toJson() => <String, Object?>{
    'key': key,
    'op': op,
    if (value != null) 'value': value,
    if (values != null) 'values': values,
    if (min != null) 'min': min,
    if (max != null) 'max': max,
  };

  @override
  bool operator ==(Object other) {
    return other is LibraryMetadataFilter &&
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

const Object _unset = Object();

/// 素材库筛选与排序状态（对应旧 Tauri `LibraryFilter` 与 `AssetFilter` 序列化）。
@immutable
class LibraryFilter {
  const LibraryFilter({
    this.assetType = LibraryAssetType.all,
    this.untaggedOnly = false,
    this.tagId,
    this.facetFilters = const <LibraryFacetTagFilter>[],
    this.excludeTagIds = const <int>[],
    this.metadataFilters = const <LibraryMetadataFilter>[],
    this.rating = LibraryRatingFilter.all,
    this.search = '',
    this.sortBy = LibrarySortField.createdAt,
    this.sortDir = LibrarySortDirection.desc,
    this.trashOnly = false,
  });

  static const LibraryFilter initial = LibraryFilter();

  final LibraryAssetType assetType;
  final bool untaggedOnly;
  final int? tagId;
  final List<LibraryFacetTagFilter> facetFilters;
  final List<int> excludeTagIds;
  final List<LibraryMetadataFilter> metadataFilters;
  final LibraryRatingFilter rating;
  final String search;
  final LibrarySortField sortBy;
  final LibrarySortDirection sortDir;
  final bool trashOnly;

  /// 是否有筛选 / 搜索条件（排序不算筛选；用于区分「库为空」与「筛选无结果」）。
  bool get hasActiveFilter =>
      assetType != LibraryAssetType.all ||
      untaggedOnly ||
      tagId != null ||
      facetFilters.isNotEmpty ||
      excludeTagIds.isNotEmpty ||
      metadataFilters.isNotEmpty ||
      rating != LibraryRatingFilter.all ||
      search.trim().isNotEmpty ||
      trashOnly;

  List<LibraryMetadataFilter> get effectiveMetadataFilters {
    final LibraryMetadataFilter? ratingFilter = rating.metadataFilter;
    return <LibraryMetadataFilter>[
      ...metadataFilters,
      if (ratingFilter != null) ratingFilter,
    ];
  }

  LibraryFilter copyWith({
    LibraryAssetType? assetType,
    bool? untaggedOnly,
    Object? tagId = _unset,
    List<LibraryFacetTagFilter>? facetFilters,
    List<int>? excludeTagIds,
    List<LibraryMetadataFilter>? metadataFilters,
    LibraryRatingFilter? rating,
    String? search,
    LibrarySortField? sortBy,
    LibrarySortDirection? sortDir,
    bool? trashOnly,
  }) {
    return LibraryFilter(
      assetType: assetType ?? this.assetType,
      untaggedOnly: untaggedOnly ?? this.untaggedOnly,
      tagId: identical(tagId, _unset) ? this.tagId : tagId as int?,
      facetFilters: facetFilters ?? this.facetFilters,
      excludeTagIds: excludeTagIds ?? this.excludeTagIds,
      metadataFilters: metadataFilters ?? this.metadataFilters,
      rating: rating ?? this.rating,
      search: search ?? this.search,
      sortBy: sortBy ?? this.sortBy,
      sortDir: sortDir ?? this.sortDir,
      trashOnly: trashOnly ?? this.trashOnly,
    );
  }

  /// 给 `assets.listAssets` / `assets.listAssetIds` 的 `filter` 参数。
  Map<String, Object?> toApiJson({required int offset, required int limit}) {
    final String keyword = search.trim();
    return <String, Object?>{
      'assetType': assetType.wire,
      'untaggedOnly': untaggedOnly,
      if (tagId != null) 'tagId': tagId,
      'facetFilters': facetFilters
          .map((LibraryFacetTagFilter item) => item.toJson())
          .toList(growable: false),
      'excludeTagIds': excludeTagIds,
      'metadataFilters': effectiveMetadataFilters
          .map((LibraryMetadataFilter item) => item.toJson())
          .toList(growable: false),
      if (keyword.isNotEmpty) 'search': keyword,
      'sortBy': sortBy.wire,
      'sortDir': sortDir.wire,
      'trashOnly': trashOnly,
      'offset': offset,
      'limit': limit,
    };
  }

  LibraryFilter withDominantColorFilters(List<LibraryMetadataFilter> next) {
    final Set<String> keys = next
        .map((LibraryMetadataFilter f) => f.key)
        .toSet();
    return copyWith(
      metadataFilters: <LibraryMetadataFilter>[
        ...metadataFilters.where(
          (LibraryMetadataFilter f) => !keys.contains(f.key),
        ),
        ...next,
      ],
      untaggedOnly: false,
      trashOnly: false,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is LibraryFilter &&
        other.assetType == assetType &&
        other.untaggedOnly == untaggedOnly &&
        other.tagId == tagId &&
        listEquals(other.facetFilters, facetFilters) &&
        listEquals(other.excludeTagIds, excludeTagIds) &&
        listEquals(other.metadataFilters, metadataFilters) &&
        other.rating == rating &&
        other.search == search &&
        other.sortBy == sortBy &&
        other.sortDir == sortDir &&
        other.trashOnly == trashOnly;
  }

  @override
  int get hashCode => Object.hash(
    assetType,
    untaggedOnly,
    tagId,
    Object.hashAll(facetFilters),
    Object.hashAll(excludeTagIds),
    Object.hashAll(metadataFilters),
    rating,
    search,
    sortBy,
    sortDir,
    trashOnly,
  );
}

/// 色条主色段 → 「同色系」检索条件（与旧 Tauri `dominantFiltersFor` 语义一致）。
///
/// - 色相窗口 ±15°，跨 0° 时故意 `min > max`，后端对环形量编译为双区间 OR；
/// - 低饱和（sat < 10）只看饱和度上限 10，避免灰阶素材被色相误伤；
/// - 其余按饱和度 ±25°（夹在 0–100）；亮度不设约束。
List<LibraryMetadataFilter> dominantColorFilters({
  required double hue,
  required double sat,
}) {
  const double hueWindow = 15;
  const double satWindow = 25;
  final double lo = (((hue - hueWindow) % 360) + 360) % 360;
  final double hi = (hue + hueWindow) % 360;
  if (sat < 10) {
    return const <LibraryMetadataFilter>[
      LibraryMetadataFilter(key: 'dominant_sat', op: 'lte', value: 10),
    ];
  }
  return <LibraryMetadataFilter>[
    LibraryMetadataFilter(key: 'dominant_hue', op: 'between', min: lo, max: hi),
    LibraryMetadataFilter(
      key: 'dominant_sat',
      op: 'between',
      min: (sat - satWindow).clamp(0, 100),
      max: (sat + satWindow).clamp(0, 100),
    ),
  ];
}

/// 把筛选条件转成 `assets.listAssetIds` 的参数（offset 固定 0，limit 由后端钳制）。
Map<String, Object?> libraryFilterApiArgs(LibraryFilter filter, {int? limit}) {
  final Map<String, Object?> json = filter.toApiJson(offset: 0, limit: 200);
  if (limit == null) {
    json.remove('limit');
  } else {
    json['limit'] = limit;
  }
  return <String, Object?>{'filter': json};
}

/// 素材搜索查询的可读摘要（错误 / 空态 / 调试用）。
String describeLibraryFilter(LibraryFilter filter) {
  final List<String> parts = <String>[];
  if (filter.assetType != LibraryAssetType.all) {
    parts.add(filter.assetType.label);
  }
  if (filter.untaggedOnly) parts.add('未打标');
  if (filter.tagId != null) parts.add('标签 #${filter.tagId}');
  if (filter.rating != LibraryRatingFilter.all) parts.add(filter.rating.label);
  if (filter.metadataFilters.isNotEmpty) {
    parts.add('元数据 ${filter.metadataFilters.length} 项');
  }
  if (filter.search.trim().isNotEmpty) parts.add('搜索「${filter.search.trim()}」');
  return parts.isEmpty ? '全部素材' : parts.join(' · ');
}

/// 标签树点击：在标签所属分面内切换该标签（同分面 any，含后代）。
///
/// 与旧 `TagTree.tsx` 一致：切换标签会清掉未打标 / 回收站 / 旧 `tagId` 条件，
/// 但保留其他分面和其他筛选（评级、搜索、元数据、排序）。
LibraryFilter toggleFacetTagFilter(
  LibraryFilter filter, {
  required String facetKey,
  required int tagId,
  String mode = 'any',
  bool includeDescendants = true,
}) {
  final List<LibraryFacetTagFilter> rest = filter.facetFilters
      .where((LibraryFacetTagFilter item) => item.facetKey != facetKey)
      .toList(growable: false);
  LibraryFacetTagFilter? existing;
  for (final LibraryFacetTagFilter item in filter.facetFilters) {
    if (item.facetKey == facetKey) {
      existing = item;
      break;
    }
  }
  final List<int> currentIds = existing?.tagIds ?? const <int>[];
  final List<int> nextIds = currentIds.contains(tagId)
      ? currentIds.where((int id) => id != tagId).toList(growable: false)
      : <int>[...currentIds, tagId];
  return filter.copyWith(
    tagId: null,
    untaggedOnly: false,
    trashOnly: false,
    facetFilters: nextIds.isEmpty
        ? rest
        : <LibraryFacetTagFilter>[
            ...rest,
            LibraryFacetTagFilter(
              facetKey: facetKey,
              tagIds: nextIds,
              mode: existing?.mode ?? mode,
              includeDescendants:
                  existing?.includeDescendants ?? includeDescendants,
            ),
          ],
  );
}

/// 在保留其它条件的前提下切换「排除此标签」。
LibraryFilter toggleExcludeTagId(LibraryFilter filter, int tagId) {
  final List<int> next = filter.excludeTagIds.contains(tagId)
      ? filter.excludeTagIds
            .where((int id) => id != tagId)
            .toList(growable: false)
      : <int>[...filter.excludeTagIds, tagId];
  return filter.copyWith(excludeTagIds: next);
}

/// 类型筛选：切到「全部/图片/视频」并关闭未打标与回收站。
LibraryFilter withAssetTypeFilter(LibraryFilter filter, LibraryAssetType type) {
  return filter.copyWith(
    assetType: type,
    untaggedOnly: false,
    trashOnly: false,
  );
}

/// 「未打标」筛选：清空标签条件并退出回收站。
LibraryFilter withUntaggedOnly(LibraryFilter filter, {bool enabled = true}) {
  return filter.copyWith(
    untaggedOnly: enabled,
    tagId: null,
    facetFilters: const <LibraryFacetTagFilter>[],
    excludeTagIds: const <int>[],
    trashOnly: false,
  );
}

/// 回收站模式：清空标签与未打标条件；不改变排序。
LibraryFilter withTrashOnly(LibraryFilter filter, {bool enabled = true}) {
  return filter.copyWith(
    trashOnly: enabled,
    untaggedOnly: false,
    tagId: null,
    facetFilters: const <LibraryFacetTagFilter>[],
  );
}
