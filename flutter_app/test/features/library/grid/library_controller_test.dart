import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_backend.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_color.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_controller.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_filter.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_models.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_selection.dart';

import 'support.dart';

Future<void> flush([int turns = 4]) async {
  for (int i = 0; i < turns; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

ProviderContainer makeContainer(
  FakeLibraryBackend backend, {
  SelectionContract? selection,
}) {
  final ProviderContainer container = ProviderContainer(
    overrides: <Override>[
      libraryBackendProvider.overrideWithValue(backend),
      if (selection != null)
        librarySelectionContractProvider.overrideWithValue(selection),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

FakeSelectionContract makeSelection({
  Set<int> selected = const <int>{},
  int? anchorIndex,
}) {
  final FakeSelectionContract contract = FakeSelectionContract(
    selected: selected,
    anchorIndex: anchorIndex,
  );
  addTearDown(contract.dispose);
  return contract;
}

void main() {
  group('加载与分页', () {
    test('refresh 加载第一页、总数与警告并结束 loading', () async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1), buildAsset(2), buildAsset(3)],
      )..pageWarnings = <String>['缩略图缺失'];
      final ProviderContainer container = makeContainer(backend);
      container.read(libraryControllerProvider);
      await flush();
      final LibraryState state = container.read(libraryControllerProvider);
      expect(state.items.map((LibraryAsset a) => a.id), <int>[1, 2, 3]);
      expect(state.orderedIds, <int>[1, 2, 3]);
      expect(state.total, 3);
      expect(state.loading, isFalse);
      expect(state.error, isNull);
      expect(state.warnings, <String>['缩略图缺失']);
      expect(backend.listAssetsCalls.length, 1);
      expect(backend.listAssetsCalls.single.offset, 0);
      expect(backend.listAssetsCalls.single.limit, LibraryController.pageSize);
      expect(backend.listAssetsCalls.single.filter, LibraryFilter.initial);
    });

    test('loadMore 追加下一页、按 id 去重，到总数后停止请求', () async {
      final FakeLibraryBackend backend = FakeLibraryBackend();
      backend.onListAssets =
          (LibraryFilter filter, int offset, int limit) async {
            if (offset == 0) {
              return buildPage(<LibraryAsset>[
                buildAsset(1),
                buildAsset(2),
              ], total: 4);
            }
            if (offset == 2) {
              return buildPage(<LibraryAsset>[
                buildAsset(2),
                buildAsset(3),
              ], total: 4);
            }
            return buildPage(<LibraryAsset>[buildAsset(4)], total: 4);
          };
      final ProviderContainer container = makeContainer(backend);
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      await flush();
      expect(
        container
            .read(libraryControllerProvider)
            .items
            .map((LibraryAsset a) => a.id),
        <int>[1, 2],
      );
      await controller.loadMore();
      LibraryState state = container.read(libraryControllerProvider);
      expect(state.items.map((LibraryAsset a) => a.id), <int>[1, 2, 3]);
      expect(state.total, 4);
      expect(state.loadingMore, isFalse);
      await controller.loadMore();
      state = container.read(libraryControllerProvider);
      expect(state.items.map((LibraryAsset a) => a.id), <int>[1, 2, 3, 4]);
      final int callsBefore = backend.listAssetsCalls.length;
      await controller.loadMore();
      expect(backend.listAssetsCalls.length, callsBefore);
      expect(backend.listAssetsCalls.map((c) => c.offset), <int>[0, 2, 3]);
    });

    test('筛选代次变化时丢弃迟到的旧响应', () async {
      final FakeLibraryBackend backend = FakeLibraryBackend();
      final List<Completer<LibraryAssetPage>> pending =
          <Completer<LibraryAssetPage>>[];
      backend.onListAssets = (LibraryFilter filter, int offset, int limit) {
        final Completer<LibraryAssetPage> completer =
            Completer<LibraryAssetPage>();
        pending.add(completer);
        return completer.future;
      };
      final ProviderContainer container = makeContainer(backend);
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      await flush();
      expect(pending.length, 1);
      pending[0].complete(buildPage(<LibraryAsset>[buildAsset(1)], total: 1));
      await flush();
      expect(container.read(libraryControllerProvider).items.single.id, 1);

      // 旧筛选请求与筛选切换后的新请求交错返回。
      unawaited(controller.refresh());
      controller.setFilter(LibraryFilter.initial.copyWith(search: '茶'));
      expect(pending.length, 3);
      pending[2].complete(buildPage(<LibraryAsset>[buildAsset(2)], total: 1));
      await flush();
      pending[1].complete(buildPage(<LibraryAsset>[buildAsset(9)], total: 1));
      await flush();
      final LibraryState state = container.read(libraryControllerProvider);
      expect(state.filter.search, '茶');
      expect(state.items.single.id, 2);
      expect(state.loading, isFalse);
    });

    test('刷新错误按 BridgeFailure code 映射为 TeaAppError', () async {
      final FakeLibraryBackend backend = FakeLibraryBackend();
      backend.onListAssets =
          (LibraryFilter filter, int offset, int limit) async {
            throw const BridgeFailure(
              code: TeaErrorCodes.maintenanceActive,
              message: '总仓维护中',
            );
          };
      final ProviderContainer container = makeContainer(backend);
      container.read(libraryControllerProvider);
      await flush();
      final LibraryState state = container.read(libraryControllerProvider);
      expect(state.loading, isFalse);
      expect(state.error, isNotNull);
      expect(state.error!.code, TeaErrorCodes.maintenanceActive);
      expect(state.error!.message, '总仓维护中');
      expect(libraryErrorHint(state.error!), contains('维护'));
      expect(state.items, isEmpty);
    });

    test('错误横幅可清除，refresh 成功后错误消失', () async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
      );
      bool fail = true;
      backend
          .onListAssets = (LibraryFilter filter, int offset, int limit) async {
        if (fail) {
          throw const BridgeFailure(code: TeaErrorCodes.timeout, message: '超时');
        }
        return buildPage(<LibraryAsset>[buildAsset(1)], total: 1);
      };
      final ProviderContainer container = makeContainer(backend);
      container.read(libraryControllerProvider);
      await flush();
      expect(
        container.read(libraryControllerProvider).error!.code,
        TeaErrorCodes.timeout,
      );
      container.read(libraryControllerProvider.notifier).clearError();
      expect(container.read(libraryControllerProvider).error, isNull);
      fail = false;
      await container.read(libraryControllerProvider.notifier).refresh();
      expect(container.read(libraryControllerProvider).items.single.id, 1);
      expect(container.read(libraryControllerProvider).error, isNull);
    });
  });

  group('筛选与标签树', () {
    test('setFilter 清空选择并增加筛选代次；相同筛选不重复刷新', () async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
      );
      final FakeSelectionContract selection = makeSelection(selected: <int>{1});
      final ProviderContainer container = makeContainer(
        backend,
        selection: selection,
      );
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      await flush();
      final int callsBefore = backend.listAssetsCalls.length;
      controller.setFilter(LibraryFilter.initial);
      expect(backend.listAssetsCalls.length, callsBefore);
      final LibraryFilter next = LibraryFilter.initial.copyWith(
        assetType: LibraryAssetType.image,
      );
      controller.setFilter(next);
      expect(selection.snapshot.selected, isEmpty);
      expect(container.read(libraryControllerProvider).filter, next);
      expect(container.read(libraryControllerProvider).revision, 1);
      await flush();
      expect(backend.listAssetsCalls.last.filter, next);
    });

    test('clearFilter 清空筛选条件并保留排序与回收站状态', () async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
      );
      final ProviderContainer container = makeContainer(backend);
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      await flush();
      controller.setFilter(
        LibraryFilter.initial.copyWith(
          assetType: LibraryAssetType.video,
          untaggedOnly: true,
          tagId: 3,
          facetFilters: const <LibraryFacetTagFilter>[
            LibraryFacetTagFilter(facetKey: 'scene', tagIds: <int>[1]),
          ],
          excludeTagIds: const <int>[2],
          metadataFilters: const <LibraryMetadataFilter>[
            LibraryMetadataFilter(key: 'width', op: 'gte', value: 100),
          ],
          rating: LibraryRatingFilter.five,
          search: 'x',
          sortBy: LibrarySortField.rating,
          sortDir: LibrarySortDirection.asc,
          trashOnly: true,
        ),
      );
      await flush();
      controller.clearFilter();
      await flush();
      final LibraryFilter cleared = container
          .read(libraryControllerProvider)
          .filter;
      expect(cleared.assetType, LibraryAssetType.all);
      expect(cleared.untaggedOnly, isFalse);
      expect(cleared.tagId, isNull);
      expect(cleared.facetFilters, isEmpty);
      expect(cleared.excludeTagIds, isEmpty);
      expect(cleared.metadataFilters, isEmpty);
      expect(cleared.rating, LibraryRatingFilter.all);
      expect(cleared.search, '');
      expect(cleared.sortBy, LibrarySortField.rating);
      expect(cleared.sortDir, LibrarySortDirection.asc);
      expect(cleared.trashOnly, isTrue);
    });

    test('reloadTags 加载树与分面，失败按 code 映射且保留旧树', () async {
      final LibraryTag tag = buildTag(1, '茶', totalCount: 2);
      final LibraryTagFacet facet = buildFacet('custom', '自定义', sortOrder: 1);
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
        tagTree: <LibraryTagNode>[buildNode(tag)],
        tagFacets: <LibraryTagFacet>[facet],
      );
      final ProviderContainer container = makeContainer(backend);
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      await flush();
      await controller.reloadTags();
      LibraryState state = container.read(libraryControllerProvider);
      expect(state.tagTree.single.tag.name, '茶');
      expect(state.tagFacets.single.displayName, '自定义');
      expect(state.tagsLoading, isFalse);
      expect(state.tagsError, isNull);
      backend.onListTags = () async {
        throw const BridgeFailure(
          code: TeaErrorCodes.grantRevoked,
          message: '授权失效',
        );
      };
      await controller.reloadTags();
      state = container.read(libraryControllerProvider);
      expect(state.tagsError!.code, TeaErrorCodes.grantRevoked);
      expect(state.tagTree.single.tag.name, '茶');
      expect(state.tagsLoading, isFalse);
    });

    test('视图模式、色条配置与主色筛选更新本地状态', () async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
      );
      final FakeSelectionContract selection = makeSelection(selected: <int>{1});
      final ProviderContainer container = makeContainer(
        backend,
        selection: selection,
      );
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      await flush();
      controller.setViewMode(LibraryViewMode.posterWall);
      expect(
        container.read(libraryControllerProvider).viewMode,
        LibraryViewMode.posterWall,
      );
      const ColorStripConfig config = ColorStripConfig(
        height: ColorStripHeight.thick,
        mode: ColorStripMode.equal,
        count: 4,
      );
      controller.setColorStripConfig(config);
      expect(
        container.read(libraryControllerProvider).colorStrip.height,
        ColorStripHeight.thick,
      );
      controller.applyDominantColorSegment(
        const ColorStripSegment(
          hex: '#ff0000',
          ratio: 1,
          hue: 10,
          sat: 50,
          lum: 100,
        ),
      );
      await flush();
      final LibraryState state = container.read(libraryControllerProvider);
      expect(selection.snapshot.selected, isEmpty);
      expect(
        state.filter.metadataFilters.map((LibraryMetadataFilter f) => f.key),
        <String>['dominant_hue', 'dominant_sat'],
      );
      expect(state.filter.untaggedOnly, isFalse);
      expect(state.filter.trashOnly, isFalse);
    });
  });

  group('全选 / 反选与截断', () {
    test('selectAll 选中当前筛选全部 ID 并写入 meta', () async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1), buildAsset(2), buildAsset(3)],
      );
      final FakeSelectionContract selection = makeSelection();
      final ProviderContainer container = makeContainer(
        backend,
        selection: selection,
      );
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      await flush();
      await controller.selectAll();
      expect(selection.snapshot.selected, <int>{1, 2, 3});
      expect(selection.snapshot.truncated, isFalse);
      expect(selection.snapshot.selectionTotal, 3);
      expect(backend.listAssetIdsCalls.single, LibraryFilter.initial);
    });

    test('selectAll 触顶 100000 记录 truncated 与匹配总数', () async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
      )..totalOverride = 123456;
      backend.onListAssetIds = (LibraryFilter filter) async {
        return List<int>.generate(100000, (int i) => i + 1);
      };
      final FakeSelectionContract selection = makeSelection();
      final ProviderContainer container = makeContainer(
        backend,
        selection: selection,
      );
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      await flush();
      expect(container.read(libraryControllerProvider).total, 123456);
      await controller.selectAll();
      expect(selection.snapshot.count, 100000);
      expect(selection.snapshot.truncated, isTrue);
      expect(selection.snapshot.selectionTotal, 123456);
    });

    test('selectAll 返回时筛选代次已变则丢弃结果', () async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1), buildAsset(2)],
      );
      final Completer<List<int>> pending = Completer<List<int>>();
      backend.onListAssetIds = (LibraryFilter filter) => pending.future;
      final FakeSelectionContract selection = makeSelection();
      final ProviderContainer container = makeContainer(
        backend,
        selection: selection,
      );
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      await flush();
      final Future<void> selectFuture = controller.selectAll();
      controller.setFilter(LibraryFilter.initial.copyWith(search: '茶'));
      pending.complete(<int>[1, 2]);
      await selectFuture;
      await flush();
      expect(selection.snapshot.selected, isEmpty);
    });

    test('invertSelection 取补集；截断集合拒绝反选并提示', () async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[
          buildAsset(1),
          buildAsset(2),
          buildAsset(3),
          buildAsset(4),
        ],
      );
      final FakeSelectionContract selection = makeSelection(
        selected: <int>{1, 3},
      );
      final ProviderContainer container = makeContainer(
        backend,
        selection: selection,
      );
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      await flush();
      await controller.invertSelection();
      expect(selection.snapshot.selected, <int>{2, 4});
      expect(selection.snapshot.selectionTotal, 4);

      backend.onListAssetIds = (LibraryFilter filter) async =>
          List<int>.generate(100000, (int i) => i + 1);
      await controller.invertSelection();
      expect(selection.snapshot.selected, <int>{2, 4});
      final LibraryState state = container.read(libraryControllerProvider);
      expect(state.error, isNotNull);
      expect(state.error!.code, TeaErrorCodes.invalidArg);
      expect(state.error!.message, contains('100000'));
    });
  });

  group('打标与撤销（D-11 / D-12）', () {
    test('单图手动打标立即回写、标签计数 +1、撤销入口可用', () async {
      final LibraryTag tea = buildTag(1, '茶');
      final LibraryTag red = buildTag(2, '红');
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[
          buildAsset(1, tags: <LibraryTag>[tea]),
        ],
        tagTree: <LibraryTagNode>[buildNode(tea), buildNode(red)],
        tagFacets: <LibraryTagFacet>[buildFacet('custom', '自定义')],
      );
      final ProviderContainer container = makeContainer(backend);
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      await flush();
      final bool ok = await controller.assignTags(
        assetIds: <int>[1],
        tagIds: <int>[2],
      );
      expect(ok, isTrue);
      expect(backend.assignCalls.single.assetIds, <int>[1]);
      expect(backend.assignCalls.single.tagIds, <int>[2]);
      LibraryState state = container.read(libraryControllerProvider);
      expect(state.items.single.tags.map((LibraryTag tag) => tag.id), <int>[
        1,
        2,
      ]);
      expect(state.lastTagUndo, isNotNull);
      expect(state.lastTagUndo!.links.length, 1);
      expect(state.lastTagUndo!.links.single.assetId, 1);
      expect(state.lastTagUndo!.links.single.tagId, 2);
      expect(state.lastTagUndo!.links.single.tagName, '红');
      expect(state.lastTagUndo!.links.single.assetName, 'asset1.jpg');
      expect(state.lastTagUndo!.message, '已给「asset1.jpg」打上「红」');
      expect(
        state.tagTree
            .firstWhere((LibraryTagNode n) => n.tag.id == 2)
            .tag
            .totalCount,
        1,
      );
      expect(
        state.tagTree
            .firstWhere((LibraryTagNode n) => n.tag.id == 1)
            .tag
            .totalCount,
        0,
      );

      // 再次挂已存在的标签不产生新的“可撤销新增”，不误删旧关联。
      final bool again = await controller.assignTags(
        assetIds: <int>[1],
        tagIds: <int>[1],
      );
      expect(again, isTrue);
      state = container.read(libraryControllerProvider);
      expect(state.lastTagUndo, isNull);
      expect(state.items.single.tags.map((LibraryTag tag) => tag.id), <int>[
        1,
        2,
      ]);
    });

    test('ManualTagUndo 文案区分单图/单标签多图/多标签', () {
      const ManualTagLink linkOne = ManualTagLink(
        assetId: 1,
        tagId: 2,
        assetName: 'a.jpg',
        tagName: '红',
      );
      const ManualTagLink linkTwo = ManualTagLink(
        assetId: 2,
        tagId: 2,
        assetName: 'b.jpg',
        tagName: '红',
      );
      const ManualTagLink linkThree = ManualTagLink(
        assetId: 2,
        tagId: 3,
        assetName: 'b.jpg',
        tagName: '蓝',
      );
      expect(
        const ManualTagUndo(links: <ManualTagLink>[linkOne]).message,
        '已给「a.jpg」打上「红」',
      );
      expect(
        const ManualTagUndo(links: <ManualTagLink>[linkOne, linkTwo]).message,
        '已为 2 项素材打上「红」',
      );
      expect(
        const ManualTagUndo(links: <ManualTagLink>[linkOne, linkThree]).message,
        '已为 2 项素材关联打上标签',
      );
    });

    test('批量 20 张打标后撤销只移除新增关联，保留原有标签', () async {
      final LibraryTag existing = buildTag(1, '原有');
      final LibraryTag batchTag = buildTag(2, '批次');
      final List<LibraryAsset> assets = <LibraryAsset>[
        buildAsset(1, tags: <LibraryTag>[existing]),
        for (int id = 2; id <= 20; id++) buildAsset(id),
      ];
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: assets,
        tagTree: <LibraryTagNode>[buildNode(existing), buildNode(batchTag)],
      );
      final ProviderContainer container = makeContainer(backend);
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      await flush();
      final bool ok = await controller.assignTags(
        assetIds: List<int>.generate(20, (int i) => i + 1),
        tagIds: <int>[2],
      );
      expect(ok, isTrue);
      expect(backend.assignCalls.single.assetIds.length, 20);
      LibraryState state = container.read(libraryControllerProvider);
      expect(state.lastTagUndo!.links.length, 20);
      expect(
        state.items.every(
          (LibraryAsset asset) =>
              asset.tags.any((LibraryTag tag) => tag.id == 2),
        ),
        isTrue,
      );
      expect(
        state.tagTree
            .firstWhere((LibraryTagNode n) => n.tag.id == 2)
            .tag
            .totalCount,
        20,
      );

      final bool undone = await controller.undoLastManualTag();
      expect(undone, isTrue);
      expect(backend.removeCalls.length, 1);
      expect(backend.removeCalls.single.tagIds, <int>[2]);
      expect(backend.removeCalls.single.assetIds.length, 20);
      state = container.read(libraryControllerProvider);
      expect(state.lastTagUndo, isNull);
      final LibraryAsset first = state.items.firstWhere(
        (LibraryAsset a) => a.id == 1,
      );
      expect(first.tags.map((LibraryTag tag) => tag.id), <int>[1]);
      expect(
        state.items.any(
          (LibraryAsset asset) =>
              asset.tags.any((LibraryTag tag) => tag.id == 2),
        ),
        isFalse,
      );
      expect(
        state.tagTree
            .firstWhere((LibraryTagNode n) => n.tag.id == 2)
            .tag
            .totalCount,
        0,
      );
    });

    test('中间插入其他打标时按批次 ID 撤销只回滚对应批次（D-12）', () async {
      final LibraryTag tagB = buildTag(2, '批次一');
      final LibraryTag tagC = buildTag(3, '批次二');
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[for (int id = 1; id <= 20; id++) buildAsset(id)],
        tagTree: <LibraryTagNode>[buildNode(tagB), buildNode(tagC)],
      );
      final ProviderContainer container = makeContainer(backend);
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      await flush();
      await controller.assignTags(
        assetIds: List<int>.generate(20, (int i) => i + 1),
        tagIds: <int>[2],
      );
      await controller.assignTags(assetIds: <int>[1], tagIds: <int>[3]);
      expect(backend.assignCalls.length, 2);
      expect(backend.assignCalls[0].batchId, 1);
      expect(backend.assignCalls[1].batchId, 2);
      expect(
        container
            .read(libraryControllerProvider)
            .lastTagUndo!
            .links
            .single
            .tagId,
        3,
      );

      final bool undone = await controller.undoTagBatch(1);
      expect(undone, isTrue);
      expect(backend.undoTagBatchCalls, <int>[1]);
      final LibraryState state = container.read(libraryControllerProvider);
      expect(state.lastTagUndo, isNull);
      final LibraryAsset first = state.items.firstWhere(
        (LibraryAsset a) => a.id == 1,
      );
      expect(first.tags.map((LibraryTag tag) => tag.id), <int>[3]);
      expect(
        state.items
            .where((LibraryAsset a) => a.id != 1)
            .any(
              (LibraryAsset asset) =>
                  asset.tags.any((LibraryTag tag) => tag.id == 2),
            ),
        isFalse,
      );
    });

    test('打标失败返回 false、按 code 记录错误且不生成撤销入口', () async {
      final LibraryTag tag = buildTag(2, '红');
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
        tagTree: <LibraryTagNode>[buildNode(tag)],
      );
      backend.onAssignTags = (List<int> assetIds, List<int> tagIds) async {
        throw const BridgeFailure(
          code: TeaErrorCodes.conflict,
          message: '标签已停用',
        );
      };
      final ProviderContainer container = makeContainer(backend);
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      await flush();
      final bool ok = await controller.assignTags(
        assetIds: <int>[1],
        tagIds: <int>[2],
      );
      expect(ok, isFalse);
      final LibraryState state = container.read(libraryControllerProvider);
      expect(state.error!.code, TeaErrorCodes.conflict);
      expect(state.lastTagUndo, isNull);
      expect(state.items.single.tags, isEmpty);
    });

    test('撤销失败保留撤销入口并记录错误', () async {
      final LibraryTag tag = buildTag(2, '红');
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
        tagTree: <LibraryTagNode>[buildNode(tag)],
      );
      final ProviderContainer container = makeContainer(backend);
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      await flush();
      await controller.assignTags(assetIds: <int>[1], tagIds: <int>[2]);
      expect(container.read(libraryControllerProvider).lastTagUndo, isNotNull);
      backend.onRemoveTags = (List<int> assetIds, List<int> tagIds) async {
        throw const BridgeFailure(
          code: TeaErrorCodes.fileLocked,
          message: '文件被占用',
        );
      };
      final bool undone = await controller.undoLastManualTag();
      expect(undone, isFalse);
      final LibraryState state = container.read(libraryControllerProvider);
      expect(state.error!.code, TeaErrorCodes.fileLocked);
      expect(state.lastTagUndo, isNotNull);
    });
  });

  group('评级与收藏（J-01 / J-03）', () {
    test('单张与批量评级走数值接口并刷新，批量 20 张全部生效', () async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[for (int id = 1; id <= 20; id++) buildAsset(id)],
      );
      final ProviderContainer container = makeContainer(backend);
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      await flush();
      final bool single = await controller.applyRating(
        ids: <int>[1],
        rating: 4,
      );
      expect(single, isTrue);
      expect(backend.setRatingCalls.last.ids, <int>[1]);
      expect(backend.setRatingCalls.last.rating, 4);
      expect(
        container
            .read(libraryControllerProvider)
            .items
            .firstWhere((LibraryAsset a) => a.id == 1)
            .rating,
        4,
      );
      final List<int> batchIds = List<int>.generate(20, (int i) => i + 1);
      final bool batch = await controller.applyRating(ids: batchIds, rating: 5);
      expect(batch, isTrue);
      expect(backend.setRatingCalls.last.ids.length, 20);
      expect(backend.setRatingCalls.last.rating, 5);
      final LibraryState state = container.read(libraryControllerProvider);
      expect(
        state.items.every((LibraryAsset asset) => asset.rating == 5),
        isTrue,
      );
      final bool clear = await controller.applyRating(ids: batchIds, rating: 0);
      expect(clear, isTrue);
      expect(
        container
            .read(libraryControllerProvider)
            .items
            .every((LibraryAsset asset) => asset.rating == 0),
        isTrue,
      );
    });

    test('评级失败按 code 记录错误且不改本地评分', () async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1, rating: 3)],
      );
      backend.onSetRating = (List<int> ids, int rating) async {
        throw const BridgeFailure(
          code: TeaErrorCodes.maintenanceActive,
          message: '维护中',
        );
      };
      final ProviderContainer container = makeContainer(backend);
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      await flush();
      final bool ok = await controller.applyRating(ids: <int>[1], rating: 5);
      expect(ok, isFalse);
      final LibraryState state = container.read(libraryControllerProvider);
      expect(state.error!.code, TeaErrorCodes.maintenanceActive);
      expect(state.items.single.rating, 3);
      expect(await controller.applyRating(ids: <int>[], rating: 5), isFalse);
    });

    test('收藏批量取反：有未收藏则全收藏，全已收藏则全取消', () async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[
          buildAsset(1, favorite: 0),
          buildAsset(2, favorite: 1),
        ],
      );
      final ProviderContainer container = makeContainer(backend);
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      await flush();
      final bool favorited = await controller.toggleFavorite(ids: <int>[1, 2]);
      expect(favorited, isTrue);
      expect(backend.setFavoriteCalls.last.favorite, isTrue);
      LibraryState state = container.read(libraryControllerProvider);
      expect(
        state.items.every((LibraryAsset asset) => asset.isFavorite),
        isTrue,
      );
      final bool unfavorited = await controller.toggleFavorite(
        ids: <int>[1, 2],
      );
      expect(unfavorited, isTrue);
      expect(backend.setFavoriteCalls.last.favorite, isFalse);
      state = container.read(libraryControllerProvider);
      expect(
        state.items.every((LibraryAsset asset) => !asset.isFavorite),
        isTrue,
      );
      expect(await controller.toggleFavorite(ids: <int>[]), isFalse);
    });

    test('收藏失败按 code 记录错误', () async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
      );
      backend.onSetFavorite = (List<int> ids, bool favorite) async {
        throw const BridgeFailure(
          code: TeaErrorCodes.grantRevoked,
          message: '授权失效',
        );
      };
      final ProviderContainer container = makeContainer(backend);
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      await flush();
      final bool ok = await controller.toggleFavorite(ids: <int>[1]);
      expect(ok, isFalse);
      final LibraryState state = container.read(libraryControllerProvider);
      expect(state.error!.code, TeaErrorCodes.grantRevoked);
      expect(state.items.single.isFavorite, isFalse);
    });
  });

  group('选择顺序与撤销入口状态', () {
    test('selectedIdsInOrder 按网格顺序排列并追加页面外选中项', () {
      final LibraryState state = LibraryState(
        filter: LibraryFilter.initial,
        items: <LibraryAsset>[buildAsset(3), buildAsset(1)],
      );
      final SelectionSnapshot snapshot = SelectionSnapshot(
        selected: <int>{1, 3, 9},
      );
      expect(selectedIdsInOrder(state, snapshot), <int>[3, 1, 9]);
    });

    test('dismissTagUndo 只清除撤销入口，reportError 设置可清除错误', () {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
      );
      final ProviderContainer container = makeContainer(backend);
      final LibraryController controller = container.read(
        libraryControllerProvider.notifier,
      );
      controller.reportError(
        const BridgeFailure(code: TeaErrorCodes.internal, message: '内部错误'),
        operation: 'test-op',
      );
      expect(
        container.read(libraryControllerProvider).error!.code,
        TeaErrorCodes.internal,
      );
      controller.clearError();
      expect(container.read(libraryControllerProvider).error, isNull);
      controller.dismissTagUndo();
      expect(container.read(libraryControllerProvider).lastTagUndo, isNull);
    });
  });
}
