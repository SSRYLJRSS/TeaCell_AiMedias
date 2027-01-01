import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs_provider.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_backend.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_controller.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_filter.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_models.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_selection.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_controller.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_gateway.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_models.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_plan.dart';

import '../library/grid/support.dart';
import 'page_support.dart';
import 'support.dart';

List<LibraryAsset> _libraryAssets() => <LibraryAsset>[
  buildAsset(1, fileName: 'night.jpg', tags: <LibraryTag>[buildTag(1, '夜景', facetKey: 'scene')]),
  buildAsset(2, fileName: 'portrait.jpg', tags: <LibraryTag>[buildTag(2, '人像', facetKey: 'scene')]),
  buildAsset(3, fileName: 'night_portrait.mp4', video: true, tags: <LibraryTag>[buildTag(1, '夜景'), buildTag(2, '人像')]),
  buildAsset(4, fileName: 'plain.jpg'),
];

Future<void> _waitUntil(
  ProviderContainer container,
  bool Function() predicate, {
  int maxTicks = 200,
}) async {
  for (int i = 0; i < maxTicks; i++) {
    if (predicate()) return;
    await Future<void>.delayed(const Duration(milliseconds: 1));
    await pumpEventQueue(times: 2);
  }
  expect(predicate(), isTrue, reason: '等待异步状态超时');
}

void main() {
  test('C-13 与普通库状态隔离：超搜条件不污染普通库筛选/选择，普通库筛选不污染超搜计划/结果/偏好', () async {
    final FakeLibraryBackend backend = FakeLibraryBackend(
      assets: _libraryAssets(),
      tagTree: <LibraryTagNode>[
        buildNode(buildTag(1, '夜景', facetKey: 'scene', assetCount: 2)),
        buildNode(buildTag(2, '人像', facetKey: 'scene', assetCount: 2)),
      ],
      tagFacets: <LibraryTagFacet>[
        buildFacet('scene', '场景'),
      ],
    );
    backend.onListAssets =
        (LibraryFilter filter, int offset, int limit) async {
          final List<LibraryAsset> all = backend.assets;
          final String query = filter.search.trim().toLowerCase();
          final List<LibraryAsset> matched = query.isEmpty
              ? all
              : all
                    .where(
                      (LibraryAsset asset) =>
                          asset.fileName.toLowerCase().contains(query),
                    )
                    .toList(growable: false);
          final List<LibraryAsset> slice = matched
              .skip(offset)
              .take(limit)
              .toList(growable: false);
          return buildPage(slice, total: matched.length);
        };
    final FakeSuperSearchGateway gateway = FakeSuperSearchGateway(
      catalog: <FakeSuperItem>[
        superItem(1, fileName: 'night.jpg', tags: <int>[1]),
        superItem(2, fileName: 'portrait.jpg', tags: <int>[2]),
        superItem(3, fileName: 'night_portrait.mp4', video: true, tags: <int>[1, 2]),
        superItem(4, fileName: 'plain.jpg'),
      ],
      tags: uiTags,
      tagFacets: uiFacets,
    );
    final InMemorySuperSearchPrefsNotifier prefs =
        InMemorySuperSearchPrefsNotifier(superSearchPrefs());
    final ProviderContainer container = ProviderContainer(
      retry: (int count, Object error) => null,
      overrides: <Override>[
        libraryBackendProvider.overrideWithValue(backend),
        superSearchGatewayProvider.overrideWithValue(gateway),
        uiPrefsProvider.overrideWith(() => prefs),
      ],
    );
    addTearDown(container.dispose);

    final LibraryController library = container.read(
      libraryControllerProvider.notifier,
    );
    final SuperSearchController superSearch = container.read(
      superSearchControllerProvider.notifier,
    );
    await _waitUntil(
      container,
      () =>
          !container.read(libraryControllerProvider).loading &&
          container.read(libraryControllerProvider).items.isNotEmpty,
    );
    await superSearch.initialize();
    await _waitUntil(
      container,
      () =>
          !container.read(superSearchControllerProvider).loading &&
          container.read(superSearchControllerProvider).hydrated,
    );

    // 初始：普通库显示全部 4 张，超搜空计划等价全库浏览 4 项。
    expect(container.read(libraryControllerProvider).filter, LibraryFilter.initial);
    expect(container.read(libraryControllerProvider).items.length, 4);
    expect(container.read(superSearchControllerProvider).planEmpty, isTrue);
    expect(container.read(superSearchControllerProvider).total, 4);
    final int libraryCallsBefore = backend.listAssetsCalls.length;
    final int superCallsBefore = gateway.listByPlanCalls.length;

    // 1) 普通库先设筛选 + 选择一张：这是普通库自己的状态。
    library.setFilter(LibraryFilter.initial.copyWith(search: 'night'));
    container.read(librarySelectionProvider.notifier).toggle(1, 0, additive: true);
    await _waitUntil(
      container,
      () =>
          !container.read(libraryControllerProvider).loading &&
          container.read(libraryControllerProvider).items.length == 2,
    );
    final LibraryFilter libraryFilterBefore = container
        .read(libraryControllerProvider)
        .filter;
    expect(libraryFilterBefore.search, 'night');
    expect(
      container.read(libraryControllerProvider).items.map((LibraryAsset a) => a.id),
      <int>[1, 3],
    );
    expect(container.read(librarySelectionProvider).selected, <int>{1});
    // 普通库筛选不触发超搜查询、不改超搜计划与偏好。
    expect(gateway.listByPlanCalls.length, superCallsBefore);
    expect(container.read(superSearchControllerProvider).planEmpty, isTrue);
    expect(container.read(superSearchControllerProvider).total, 4);
    expect(prefs.writtenPlans, isEmpty);

    // 2) 超搜加必须条件（标签：夜景）：只影响超搜，不污染普通库筛选 / 选中 / 结果。
    superSearch.addMust(
      SuperSearchLeaf.tag(tagIds: <int>[1]),
      recentField: 'tag',
    );
    await _waitUntil(
      container,
      () =>
          gateway.listByPlanCalls.length > superCallsBefore &&
          !container.read(superSearchControllerProvider).loading &&
          container.read(superSearchControllerProvider).total == 2,
    );
    final SuperSearchState superState = container.read(
      superSearchControllerProvider,
    );
    expect(superState.plan.mustLeaves.length, 1);
    expect(superState.plan.mustLeaves.single.leaf.type, 'tag');
    expect(
      superState.items.map((SuperSearchAsset a) => a.id),
      <int>[3, 1],
    );
    expect(superState.total, 2);

    // 普通库筛选、选择、结果原样保持；普通库后端没有收到超搜计划。
    final LibraryState libraryAfter = container.read(libraryControllerProvider);
    expect(libraryAfter.filter, libraryFilterBefore);
    expect(libraryAfter.items.map((LibraryAsset a) => a.id), <int>[1, 3]);
    expect(libraryAfter.total, 2);
    expect(container.read(librarySelectionProvider).selected, <int>{1});
    expect(backend.listAssetsCalls.length, greaterThanOrEqualTo(libraryCallsBefore));
    for (final ({LibraryFilter filter, int offset, int limit}) call
        in backend.listAssetsCalls.skip(libraryCallsBefore)) {
      // 普通库后端只收到普通库筛选；超搜标签条件不会作为普通库 filter 下发。
      expect(call.filter.search, 'night');
      expect(call.filter.tagId, isNull);
      expect(call.filter.facetFilters, isEmpty);
    }
    // 超搜计划已通过偏好持久化，且不含普通库关键字。
    expect(prefs.writtenPlans, isNotEmpty);
    final Map<String, Object?> savedPlan = prefs.writtenPlans.last!;
    expect(savedPlan.toString(), isNot(contains('night')));
    expect(savedPlan.toString(), contains('tag'));

    // 3) 普通库再清筛选 / 全选 / 清空选择：超搜计划、结果、偏好保持不动。
    library.clearFilter();
    await library.selectAll();
    await _waitUntil(
      container,
      () =>
          !container.read(libraryControllerProvider).loading &&
          container.read(libraryControllerProvider).items.length == 4 &&
          container.read(librarySelectionProvider).count == 4,
    );
    expect(
      container.read(libraryControllerProvider).filter,
      LibraryFilter.initial,
    );
    container.read(librarySelectionProvider.notifier).clear();
    expect(container.read(librarySelectionProvider).count, 0);
    expect(container.read(superSearchControllerProvider).plan, superState.plan);
    expect(container.read(superSearchControllerProvider).total, 2);
    expect(
      container
          .read(superSearchControllerProvider)
          .items
          .map((SuperSearchAsset a) => a.id),
      <int>[3, 1],
    );
    expect(prefs.writtenPlans.length, 1);
    expect(gateway.idsPlanCalls, isEmpty);

    // 4) 普通库改变筛选（视频）也不触碰超搜执行结果。
    library.setFilter(
      LibraryFilter.initial.copyWith(assetType: LibraryAssetType.video),
    );
    await _waitUntil(
      container,
      () => !container.read(libraryControllerProvider).loading,
    );
    expect(container.read(libraryControllerProvider).filter.assetType, LibraryAssetType.video);
    expect(container.read(superSearchControllerProvider).plan.mustLeaves.length, 1);
    expect(container.read(superSearchControllerProvider).total, 2);
    expect(prefs.writtenPlans.length, 1);

    // 5) 超搜清除全部：不回头修改普通库筛选。此时普通库仍是视频筛选。
    superSearch.clearAll();
    await _waitUntil(
      container,
      () =>
          container.read(superSearchControllerProvider).planEmpty &&
          !container.read(superSearchControllerProvider).loading &&
          container.read(superSearchControllerProvider).total == 4,
    );
    expect(
      container.read(libraryControllerProvider).filter.assetType,
      LibraryAssetType.video,
    );
    expect(prefs.writtenPlans.last, isNull);
  });
}
