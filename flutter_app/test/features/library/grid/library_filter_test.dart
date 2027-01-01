import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_filter.dart';

void main() {
  group('LibraryFilter 序列化与排序', () {
    test('默认筛选序列化为 camelCase 字段且省略空搜索', () {
      final Map<String, Object?> json = LibraryFilter.initial.toApiJson(
        offset: 0,
        limit: 200,
      );
      expect(json['assetType'], 'all');
      expect(json['untaggedOnly'], isFalse);
      expect(json['tagId'], isNull);
      expect(json.containsKey('tagId'), isFalse);
      expect(json['facetFilters'], isEmpty);
      expect(json['excludeTagIds'], isEmpty);
      expect(json['metadataFilters'], isEmpty);
      expect(json.containsKey('search'), isFalse);
      expect(json['sortBy'], 'created_at');
      expect(json['sortDir'], 'desc');
      expect(json['trashOnly'], isFalse);
      expect(json['offset'], 0);
      expect(json['limit'], 200);
      expect(LibraryFilter.initial.hasActiveFilter, isFalse);
    });

    test('搜索词 trim 后写入 search，纯空白不视为筛选', () {
      final LibraryFilter filter = LibraryFilter.initial.copyWith(
        search: '  茶室  ',
      );
      expect(filter.toApiJson(offset: 0, limit: 20)['search'], '茶室');
      expect(filter.hasActiveFilter, isTrue);
      final LibraryFilter blank = LibraryFilter.initial.copyWith(search: '   ');
      expect(
        blank.toApiJson(offset: 0, limit: 20).containsKey('search'),
        isFalse,
      );
      expect(blank.hasActiveFilter, isFalse);
    });

    test('排序字段 wire 值与完整枚举一一对应', () {
      const Map<LibrarySortField, String> expected = <LibrarySortField, String>{
        LibrarySortField.createdAt: 'created_at',
        LibrarySortField.takenAt: 'taken_at',
        LibrarySortField.modifiedAt: 'modified_at',
        LibrarySortField.name: 'name',
        LibrarySortField.size: 'size',
        LibrarySortField.resolution: 'resolution',
        LibrarySortField.rating: 'rating',
      };
      expect(LibrarySortField.values.length, expected.length);
      for (final LibrarySortField field in LibrarySortField.values) {
        final Map<String, Object?> json = LibraryFilter.initial
            .copyWith(sortBy: field)
            .toApiJson(offset: 0, limit: 10);
        expect(json['sortBy'], expected[field]);
        expect(field.label, isNotEmpty);
      }
    });

    test('排序方向切换升降序与提示文案', () {
      expect(LibrarySortDirection.desc.wire, 'desc');
      expect(LibrarySortDirection.asc.wire, 'asc');
      expect(LibrarySortDirection.desc.toggled, LibrarySortDirection.asc);
      expect(LibrarySortDirection.asc.toggled, LibrarySortDirection.desc);
      expect(
        LibraryFilter.initial
            .copyWith(sortDir: LibrarySortDirection.asc)
            .toApiJson(offset: 0, limit: 10)['sortDir'],
        'asc',
      );
      expect(LibrarySortDirection.desc.glyph, '↓');
      expect(LibrarySortDirection.asc.glyph, '↑');
    });

    test('评级筛选映射到数值元数据比较并追加到有效过滤器', () {
      const Map<LibraryRatingFilter, (String, Object)?> expected =
          <LibraryRatingFilter, (String, Object)?>{
            LibraryRatingFilter.all: null,
            LibraryRatingFilter.five: ('eq', 5),
            LibraryRatingFilter.fourPlus: ('gte', 4),
            LibraryRatingFilter.threePlus: ('gte', 3),
            LibraryRatingFilter.onePlus: ('gte', 1),
            LibraryRatingFilter.unrated: ('eq', 0),
          };
      expect(LibraryRatingFilter.values.length, expected.length);
      for (final MapEntry<LibraryRatingFilter, (String, Object)?> entry
          in expected.entries) {
        final LibraryMetadataFilter? filter = entry.key.metadataFilter;
        if (entry.value == null) {
          expect(filter, isNull);
        } else {
          expect(filter!.key, 'rating');
          expect(filter.op, entry.value!.$1);
          expect(filter.value, entry.value!.$2);
          expect(filter.value, isA<int>());
        }
        final LibraryFilter library = LibraryFilter.initial.copyWith(
          rating: entry.key,
        );
        expect(library.hasActiveFilter, entry.key != LibraryRatingFilter.all);
      }
    });

    test('有效元数据过滤器合并显式条件与评级条件，数值保持 int', () {
      final LibraryFilter filter = LibraryFilter.initial.copyWith(
        metadataFilters: const <LibraryMetadataFilter>[
          LibraryMetadataFilter(key: 'width', op: 'gte', value: 1000),
        ],
        rating: LibraryRatingFilter.threePlus,
      );
      final List<LibraryMetadataFilter> effective =
          filter.effectiveMetadataFilters;
      expect(effective.map((LibraryMetadataFilter f) => f.key), <String>[
        'width',
        'rating',
      ]);
      expect(effective.last.op, 'gte');
      expect(effective.last.value, 3);
      final List<Object?> jsonMetadata =
          (filter.toApiJson(offset: 0, limit: 5)['metadataFilters']!
              as List<Object?>);
      expect(jsonMetadata.length, 2);
      expect((jsonMetadata.last! as Map<String, Object?>)['value'], isA<int>());
    });

    test('文件大小与分辨率排序是数值字段不由字符串比较决定', () {
      // 控件只发送排序字段 wire 名；后端按字段类型做数值比较（J-10）。
      // 这里锁定 wire 名，防止前端把数值字段拼成字符串或改名。
      expect(LibrarySortField.size.wire, 'size');
      expect(LibrarySortField.resolution.wire, 'resolution');
      expect(LibrarySortField.rating.wire, 'rating');
    });

    test('describeLibraryFilter 摘要串覆盖全部已激活条件', () {
      expect(describeLibraryFilter(LibraryFilter.initial), '全部素材');
      final LibraryFilter filter = LibraryFilter.initial.copyWith(
        assetType: LibraryAssetType.image,
        untaggedOnly: true,
        tagId: 7,
        rating: LibraryRatingFilter.fourPlus,
        metadataFilters: const <LibraryMetadataFilter>[
          LibraryMetadataFilter(key: 'width', op: 'gte', value: 1920),
        ],
        search: ' 茶 ',
      );
      final String summary = describeLibraryFilter(filter);
      expect(summary, contains('图片'));
      expect(summary, contains('未打标'));
      expect(summary, contains('标签 #7'));
      expect(summary, contains('4 星及以上'));
      expect(summary, contains('元数据 1 项'));
      expect(summary, contains('搜索「茶」'));
    });

    test('全部素材类型与视图标签非空', () {
      for (final LibraryAssetType type in LibraryAssetType.values) {
        expect(type.label, isNotEmpty);
        expect(type.wire, isNotEmpty);
      }
      expect(LibraryAssetType.all.wire, 'all');
      expect(LibraryAssetType.image.wire, 'image');
      expect(LibraryAssetType.video.wire, 'video');
      expect(LibraryViewMode.grid.label, '网格');
      expect(LibraryViewMode.posterWall.label, '海报墙');
    });

    test('withDominantColorFilters 替换同 key 条件并退出未打标与回收站', () {
      final LibraryFilter filter = LibraryFilter.initial.copyWith(
        untaggedOnly: true,
        trashOnly: true,
        metadataFilters: const <LibraryMetadataFilter>[
          LibraryMetadataFilter(
            key: 'dominant_hue',
            op: 'between',
            min: 1,
            max: 2,
          ),
          LibraryMetadataFilter(key: 'width', op: 'gte', value: 800),
        ],
      );
      final LibraryFilter next = filter.withDominantColorFilters(
        dominantColorFilters(hue: 120, sat: 50),
      );
      expect(next.untaggedOnly, isFalse);
      expect(next.trashOnly, isFalse);
      expect(
        next.metadataFilters.map((LibraryMetadataFilter f) => f.key),
        <String>['width', 'dominant_hue', 'dominant_sat'],
      );
      expect(next.hasActiveFilter, isTrue);
    });

    test('dominantColorFilters 色相 ±15° 跨 0° 用环形 min>max', () {
      final List<LibraryMetadataFilter> filters = dominantColorFilters(
        hue: 10,
        sat: 50,
      );
      expect(filters.length, 2);
      final LibraryMetadataFilter hueFilter = filters[0];
      expect(hueFilter.key, 'dominant_hue');
      expect(hueFilter.op, 'between');
      expect(hueFilter.min, 355.0);
      expect(hueFilter.max, 25.0);
      final LibraryMetadataFilter satFilter = filters[1];
      expect(satFilter.key, 'dominant_sat');
      expect(satFilter.min, 25.0);
      expect(satFilter.max, 75.0);
    });

    test('dominantColorFilters 普通色相窗口与饱和度夹断', () {
      final List<LibraryMetadataFilter> filters = dominantColorFilters(
        hue: 200,
        sat: 95,
      );
      expect(filters[0].min, 185.0);
      expect(filters[0].max, 215.0);
      expect(filters[1].max, 100);
      final List<LibraryMetadataFilter> lowSat = dominantColorFilters(
        hue: 350,
        sat: 5,
      );
      expect(lowSat.length, 1);
      expect(lowSat.single.key, 'dominant_sat');
      expect(lowSat.single.op, 'lte');
      expect(lowSat.single.value, 10);
    });

    test('toggleFacetTagFilter 同分面多选切换并清掉旧 tagId 特例', () {
      final LibraryFilter initial = LibraryFilter.initial.copyWith(
        tagId: 99,
        untaggedOnly: true,
        trashOnly: true,
        facetFilters: const <LibraryFacetTagFilter>[
          LibraryFacetTagFilter(
            facetKey: 'scene',
            tagIds: <int>[1],
            mode: 'all',
          ),
        ],
      );
      final LibraryFilter added = toggleFacetTagFilter(
        initial,
        facetKey: 'scene',
        tagId: 2,
      );
      expect(added.tagId, isNull);
      expect(added.untaggedOnly, isFalse);
      expect(added.trashOnly, isFalse);
      expect(added.facetFilters.length, 1);
      expect(added.facetFilters.single.tagIds, <int>[1, 2]);
      expect(added.facetFilters.single.mode, 'all');
      final LibraryFilter removed = toggleFacetTagFilter(
        added,
        facetKey: 'scene',
        tagId: 1,
      );
      expect(removed.facetFilters.single.tagIds, <int>[2]);
      final LibraryFilter emptied = toggleFacetTagFilter(
        removed,
        facetKey: 'scene',
        tagId: 2,
      );
      expect(emptied.facetFilters, isEmpty);
    });

    test('toggleFacetTagFilter 不同分面互不覆盖', () {
      final LibraryFilter scene = toggleFacetTagFilter(
        LibraryFilter.initial,
        facetKey: 'scene',
        tagId: 1,
      );
      final LibraryFilter mood = toggleFacetTagFilter(
        scene,
        facetKey: 'mood',
        tagId: 5,
        mode: 'any',
        includeDescendants: false,
      );
      expect(mood.facetFilters.length, 2);
      expect(mood.facetFilters[0].facetKey, 'scene');
      expect(mood.facetFilters[1].facetKey, 'mood');
      expect(mood.facetFilters[1].includeDescendants, isFalse);
      expect(facetJsonList(mood).last['includeDescendants'], isFalse);
    });

    test('toggleExcludeTagId 添加与移除排除标签', () {
      final LibraryFilter once = toggleExcludeTagId(LibraryFilter.initial, 11);
      expect(once.excludeTagIds, <int>[11]);
      expect(once.hasActiveFilter, isTrue);
      final LibraryFilter twice = toggleExcludeTagId(once, 12);
      expect(twice.excludeTagIds, <int>[11, 12]);
      final LibraryFilter removed = toggleExcludeTagId(twice, 11);
      expect(removed.excludeTagIds, <int>[12]);
    });

    test('withAssetTypeFilter / withUntaggedOnly / withTrashOnly 清理互斥条件', () {
      final LibraryFilter busy = LibraryFilter.initial.copyWith(
        assetType: LibraryAssetType.video,
        untaggedOnly: true,
        trashOnly: true,
        tagId: 3,
        facetFilters: const <LibraryFacetTagFilter>[
          LibraryFacetTagFilter(facetKey: 'scene', tagIds: <int>[1]),
        ],
        excludeTagIds: const <int>[4],
        sortBy: LibrarySortField.rating,
        sortDir: LibrarySortDirection.asc,
      );
      final LibraryFilter image = withAssetTypeFilter(
        busy,
        LibraryAssetType.image,
      );
      expect(image.assetType, LibraryAssetType.image);
      expect(image.untaggedOnly, isFalse);
      expect(image.trashOnly, isFalse);
      expect(image.tagId, 3);
      expect(image.facetFilters, isNotEmpty);
      expect(image.sortBy, LibrarySortField.rating);
      expect(image.sortDir, LibrarySortDirection.asc);

      final LibraryFilter untagged = withUntaggedOnly(image);
      expect(untagged.untaggedOnly, isTrue);
      expect(untagged.trashOnly, isFalse);
      expect(untagged.tagId, isNull);
      expect(untagged.facetFilters, isEmpty);
      expect(untagged.excludeTagIds, isEmpty);
      expect(untagged.assetType, LibraryAssetType.image);

      final LibraryFilter trash = withTrashOnly(untagged);
      expect(trash.trashOnly, isTrue);
      expect(trash.untaggedOnly, isFalse);
      expect(trash.tagId, isNull);
      expect(trash.facetFilters, isEmpty);
      expect(trash.assetType, LibraryAssetType.image);
    });

    test('copyWith 能显式清空 tagId 并由 == 比较全部字段', () {
      final LibraryFilter tagged = LibraryFilter.initial.copyWith(tagId: 8);
      final LibraryFilter cleared = tagged.copyWith(tagId: null);
      expect(cleared.tagId, isNull);
      expect(tagged == cleared, isFalse);
      expect(tagged == LibraryFilter.initial.copyWith(tagId: 8), isTrue);
      expect(
        tagged.hashCode,
        LibraryFilter.initial.copyWith(tagId: 8).hashCode,
      );
    });

    test('libraryFilterApiArgs 去掉默认 limit 或覆盖显式 limit', () {
      final Map<String, Object?> unlimited = libraryFilterApiArgs(
        LibraryFilter.initial,
      );
      final Map<String, Object?> filterJson =
          unlimited['filter']! as Map<String, Object?>;
      expect(filterJson.containsKey('limit'), isFalse);
      expect(filterJson['offset'], 0);
      final Map<String, Object?> limited = libraryFilterApiArgs(
        LibraryFilter.initial,
        limit: 100000,
      );
      expect((limited['filter']! as Map<String, Object?>)['limit'], 100000);
    });
  });
}

List<Map<String, Object?>> facetJsonList(LibraryFilter filter) {
  return (filter.toApiJson(offset: 0, limit: 1)['facetFilters']!
          as List<Object?>)
      .cast<Map<String, Object?>>();
}
