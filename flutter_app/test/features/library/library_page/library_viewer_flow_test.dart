import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/app/app_navigation.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs_provider.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_backend.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_models.dart';
import 'package:teacell_ai_media_manager/features/library/handoff/handoff.dart';
import 'package:teacell_ai_media_manager/features/library/trash/trash.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_controller.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_gateway.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_models.dart';
import 'package:teacell_ai_media_manager/features/viewer/viewer.dart'
    show
        ViewerAsset,
        ViewerTag,
        ViewerTagFacet,
        viewerGatewayProvider,
        viewerImageBuilderProvider;

import '../../../app/app_test_support.dart';
import '../../super_search/page_support.dart' as ss;
import '../../super_search/support.dart';
import '../../viewer/viewer_test_support.dart';
import '../grid/support.dart';
import '../handoff/support.dart';

/// 查看器写入与素材库共享同一后端：在查看器里打的标签同步落到素材库替身，
/// 用来验证「查看器打标 → 关闭 → 网格刷新计数 +1」的跨页 D-11 链路。
class _SharedTagViewerGateway extends FakeViewerGateway {
  _SharedTagViewerGateway(this.backend);

  final FakeLibraryBackend backend;

  @override
  Future<void> assignTags(List<int> assetIds, List<int> tagIds) async {
    await super.assignTags(assetIds, tagIds);
    await backend.assignTags(assetIds: assetIds, tagIds: tagIds);
    final Set<int> wanted = tagIds.toSet();
    for (final int assetId in assetIds) {
      final ViewerAsset? asset = assets[assetId];
      if (asset == null) continue;
      final List<ViewerTag> next = List<ViewerTag>.of(asset.tags);
      for (final ViewerTag tag in tags) {
        if (wanted.contains(tag.id) &&
            !next.any((ViewerTag item) => item.id == tag.id)) {
          next.add(tag);
        }
      }
      assets[assetId] = asset.copyWith(
        tags: List<ViewerTag>.unmodifiable(next),
      );
    }
  }

  @override
  Future<void> removeTags(List<int> assetIds, List<int> tagIds) async {
    await super.removeTags(assetIds, tagIds);
    await backend.removeTags(assetIds: assetIds, tagIds: tagIds);
    final Set<int> wanted = tagIds.toSet();
    for (final int assetId in assetIds) {
      final ViewerAsset? asset = assets[assetId];
      if (asset == null) continue;
      assets[assetId] = asset.copyWith(
        tags: List<ViewerTag>.unmodifiable(
          asset.tags.where((ViewerTag tag) => !wanted.contains(tag.id)),
        ),
      );
    }
  }

  @override
  Future<int> setRating(List<int> ids, int rating) async {
    final int written = await super.setRating(ids, rating);
    await backend.setRating(ids: ids, rating: rating);
    for (final int assetId in ids) {
      final ViewerAsset? asset = assets[assetId];
      if (asset != null) assets[assetId] = asset.copyWith(rating: rating);
    }
    return written;
  }
}

List<LibraryAsset> _gridAssets() => <LibraryAsset>[
  for (int i = 1; i <= 24; i += 1) buildAsset(i, fileName: 'asset$i.jpg'),
];

FakeLibraryBackend _libraryBackend() {
  return FakeLibraryBackend(
    assets: _gridAssets(),
    tagTree: <LibraryTagNode>[
      buildNode(
        buildTag(1, '茶', facetKey: 'custom', totalCount: 0, assetCount: 0),
      ),
      buildNode(buildTag(2, '红', facetKey: 'custom', totalCount: 0, assetCount: 0)),
    ],
    tagFacets: <LibraryTagFacet>[buildFacet('custom', '自定义')],
  );
}

_SharedTagViewerGateway _viewerGateway(FakeLibraryBackend backend) {
  final _SharedTagViewerGateway gateway = _SharedTagViewerGateway(backend);
  for (int i = 1; i <= 24; i += 1) {
    gateway.assets[i] = testImageAsset(i, fileName: 'asset$i.jpg');
  }
  gateway.tags.addAll(<ViewerTag>[
    testTag(1, '茶', path: '/custom/茶'),
    testTag(2, '红', path: '/custom/红'),
  ]);
  gateway.facets.addAll(<ViewerTagFacet>[testFacet('custom', '自定义')]);
  return gateway;
}

Future<void> _pumpShell(
  WidgetTester tester, {
  required FakeLibraryBackend backend,
  required FakeViewerGateway viewer,
  FakeSuperSearchGateway? superSearch,
  InMemorySuperSearchPrefsNotifier? prefs,
}) async {
  await pumpTeaApp(
    tester,
    initialTab: TeaTab.library,
    overrides: <Override>[
      libraryBackendProvider.overrideWithValue(backend),
      handoffGatewayProvider.overrideWithValue(FakeHandoffGateway()),
      trashGatewayProvider.overrideWithValue(FakeTrashGateway()),
      viewerGatewayProvider.overrideWithValue(viewer),
      viewerImageBuilderProvider.overrideWithValue(testImageViewerBuilder()),
      if (superSearch != null)
        superSearchGatewayProvider.overrideWithValue(superSearch),
      if (prefs != null) uiPrefsProvider.overrideWith(() => prefs),
    ],
  );
}

Finder _key(String key, {bool skipOffstage = true}) =>
    find.byKey(ValueKey<String>(key), skipOffstage: skipOffstage);

Future<void> _doubleTapCard(WidgetTester tester, Finder card) async {
  await tester.tap(card);
  await tester.pump(const Duration(milliseconds: 60));
  await tester.tap(card);
  await tester.pumpAndSettle();
}

ScrollableState _gridScrollState(WidgetTester tester) {
  final Finder scrollable = find
      .descendant(
        of: _key('library-grid-scroll'),
        matching: find.byType(Scrollable),
      )
      .first;
  return tester.state<ScrollableState>(scrollable);
}

void main() {
  group('跨网格/查看器（D-11）与上下文恢复（F-12）', () {
    testWidgets('D-11 查看器内打标后关闭：网格刷新标签计数 +1，选择与滚动位置保持', (
      WidgetTester tester,
    ) async {
      final FakeLibraryBackend backend = _libraryBackend();
      final _SharedTagViewerGateway viewer = _viewerGateway(backend);
      int tagListCalls = 0;
      backend.onListTags = () async {
        tagListCalls += 1;
        return List<LibraryTagNode>.unmodifiable(backend.tagTree);
      };
      await _pumpShell(tester, backend: backend, viewer: viewer);

      // 选中素材 1，随后把网格滚离顶部并记录滚动上下文。
      await tester.tap(_key('library-card-1'));
      // 卡片同时登记单击与双击手势：等过双击判定窗口让单击生效。
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(_key('library-selected-count')).data,
        '已选 1 项',
      );
      expect(
        tester.widget<Text>(_key('sidebar-tag-count-1')).data,
        '0',
      );

      await tester.drag(_key('library-grid-scroll'), const Offset(0, -360));
      await tester.pumpAndSettle();
      final ScrollableState scrollState = _gridScrollState(tester);
      final double pixelsBefore = scrollState.position.pixels;
      expect(pixelsBefore, greaterThan(0));

      // 选一张滚动后仍完全落在视口内的卡片双击打开查看器。
      final Rect viewport = tester.getRect(_key('library-grid-scroll'));
      int? targetId;
      for (int id = 2; id <= 24; id += 1) {
        final Finder card = _key('library-card-$id');
        if (card.evaluate().isEmpty) continue;
        final Rect rect = tester.getRect(card);
        if (rect.height > 24 && viewport.contains(rect.center)) {
          targetId = id;
          break;
        }
      }
      expect(targetId, isNotNull, reason: '滚动后应有可见素材卡片');
      final int openedId = targetId!;
      await _doubleTapCard(tester, _key('library-card-$openedId'));

      // 查看器叠层打开时：底栏隐藏、网格子树不卸载（Offstage 保留上下文）。
      expect(_key('viewer-overlay'), findsOneWidget);
      expect(_key('nav-library'), findsNothing);
      expect(_key('library-grid-scope', skipOffstage: false), findsOneWidget);
      expect(viewer.getAssetCalls, contains(openedId));

      // 查看器内给当前素材挂上分面标签「茶」。
      await tester.tap(findViewerTooltip('添加标签'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('viewer-tag-option-1')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('viewer-tag-assign')));
      await tester.pumpAndSettle();
      expect(viewer.assignTagsCalls.length, 1);
      expect(viewer.assignTagsCalls.single.assetIds, <int>[openedId]);
      expect(viewer.assignTagsCalls.single.tagIds, <int>[1]);
      expect(backend.assignCalls.length, 1);
      expect(find.text('茶'), findsOneWidget);

      final int assetsBeforeClose = backend.listAssetsCalls.length;
      await tester.tap(findViewerTooltip('关闭查看器'));
      await tester.pumpAndSettle();

      // 关闭查看器：网格子树仍是同一个挂载实例，并已刷回查看器里的写入。
      expect(_key('viewer-overlay'), findsNothing);
      expect(_key('nav-library'), findsOneWidget);
      expect(backend.listAssetsCalls.length, greaterThan(assetsBeforeClose));
      expect(tagListCalls, greaterThan(1));
      expect(
        tester.widget<Text>(_key('sidebar-tag-count-1')).data,
        '1',
        reason: '查看器里打的标签应回写到素材库侧栏计数（D-11）',
      );
      expect(
        tester.widget<Text>(_key('library-selected-count')).data,
        '已选 1 项',
        reason: '查看器往返不丢网格选择',
      );
      expect(
        _gridScrollState(tester).position.pixels,
        pixelsBefore,
        reason: '查看器往返不跳回网格顶部（F-12）',
      );

      // 再开一次查看器：查看器读到同一素材已挂「茶」，网格计数保持 1。
      await _doubleTapCard(tester, _key('library-card-$openedId'));
      expect(_key('viewer-overlay'), findsOneWidget);
      expect(find.text('茶'), findsOneWidget);
      await tester.tap(findViewerTooltip('关闭查看器'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(_key('sidebar-tag-count-1')).data,
        '1',
      );
    });

    testWidgets('超搜里打开查看器并关闭：条件、结果与排序保持（D-11 / 上下文恢复）', (
      WidgetTester tester,
    ) async {
      final FakeLibraryBackend backend = _libraryBackend();
      final _SharedTagViewerGateway viewer = _viewerGateway(backend);
      final FakeSuperSearchGateway superGateway = ss.uiGateway();
      final InMemorySuperSearchPrefsNotifier prefs =
          InMemorySuperSearchPrefsNotifier(superSearchPrefs());
      await _pumpShell(
        tester,
        backend: backend,
        viewer: viewer,
        superSearch: superGateway,
        prefs: prefs,
      );

      // 双击底栏「素材库」进入真实超级搜索页（不再是占位）。
      await doubleTapKey(tester, const ValueKey<String>('nav-library'));
      await tester.pumpAndSettle();
      expect(_key('page-super-search'), findsOneWidget);
      expect(_key('super-search-ai-input'), findsOneWidget);
      expect(_key('super-search-zone-summary'), findsOneWidget);

      // 加必须条件「夜景」，结果集为素材 3（视频，夜景+人像）与 1。
      await addTagCondition(tester, zone: 'filter', tagIds: <int>[1]);
      await tester.pumpAndSettle();
      expect(ss.cardOrder(tester), <int>[3, 1]);
      final SuperSearchState before = readState(tester);
      expect(before.total, 2);
      expect(before.plan.mustLeaves.length, 1);

      // 双击结果卡片打开查看器：有序 id 与起点来自超搜结果列表。
      final Finder card3 = _key('super-search-card-3');
      await tester.ensureVisible(card3);
      await tester.pumpAndSettle();
      await _doubleTapCard(tester, card3);
      expect(_key('viewer-overlay'), findsOneWidget);
      expect(_key('nav-library'), findsNothing);
      expect(_key('page-super-search', skipOffstage: false), findsOneWidget);
      expect(viewer.getAssetCalls.first, 3);
      expect(viewer.getAssetCalls, contains(1));

      await tester.tap(findViewerTooltip('关闭查看器'));
      await tester.pumpAndSettle();

      // 关闭查看器回到超搜：条件、结果顺序与摘要保持一致。
      expect(_key('viewer-overlay'), findsNothing);
      expect(_key('page-super-search'), findsOneWidget);
      expect(ss.cardOrder(tester), <int>[3, 1]);
      final SuperSearchState after = readState(tester);
      expect(after.plan.mustLeaves.length, 1);
      expect(after.plan, before.plan);
      expect(after.total, 2);
      expect(
        after.items.map((SuperSearchAsset asset) => asset.id).toList(),
        <int>[3, 1],
      );
      expect(
        tester.widget<Text>(_key('super-search-zone-summary')).data,
        contains('必须 1'),
      );
    });

    testWidgets(
      '超搜→查看器改标签/评级→关闭→返回素材库：网格与标签计数已刷新（D-11 跨 feature）',
      (WidgetTester tester) async {
        final FakeLibraryBackend backend = _libraryBackend();
        final _SharedTagViewerGateway viewer = _viewerGateway(backend);
        int tagListCalls = 0;
        backend.onListTags = () async {
          tagListCalls += 1;
          return List<LibraryTagNode>.unmodifiable(backend.tagTree);
        };
        final FakeSuperSearchGateway superGateway = ss.uiGateway();
        final InMemorySuperSearchPrefsNotifier prefs =
            InMemorySuperSearchPrefsNotifier(superSearchPrefs());
        await _pumpShell(
          tester,
          backend: backend,
          viewer: viewer,
          superSearch: superGateway,
          prefs: prefs,
        );

        // 先在素材库选中素材 1 并滚离顶部，记录网格上下文。
        await tester.tap(_key('library-card-1'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(
          tester.widget<Text>(_key('library-selected-count')).data,
          '已选 1 项',
        );
        await tester.drag(_key('library-grid-scroll'), const Offset(0, -360));
        await tester.pumpAndSettle();
        final double pixelsBefore = _gridScrollState(tester).position.pixels;
        expect(pixelsBefore, greaterThan(0));

        // 超搜叠层打开时 LibraryPage 保持挂载（Offstage），网格上下文不卸载。
        await doubleTapKey(tester, const ValueKey<String>('nav-library'));
        await tester.pumpAndSettle();
        expect(_key('page-super-search'), findsOneWidget);
        expect(_key('page-library', skipOffstage: false), findsOneWidget);

        await addTagCondition(tester, zone: 'filter', tagIds: <int>[1]);
        await tester.pumpAndSettle();
        expect(ss.cardOrder(tester), <int>[3, 1]);
        expect(
          tester
              .widget<Text>(_key('sidebar-tag-count-1', skipOffstage: false))
              .data,
          '0',
        );

        // 从超搜结果卡 3 打开查看器。
        final Finder card3 = _key('super-search-card-3');
        await tester.ensureVisible(card3);
        await tester.pumpAndSettle();
        await _doubleTapCard(tester, card3);
        expect(_key('viewer-overlay'), findsOneWidget);
        expect(viewer.getAssetCalls.first, 3);

        // 查看器内改评级为 4 星并挂上标签「茶」，写入共享后端。
        await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
        await tester.pumpAndSettle();
        expect(viewer.setRatingCalls.length, 1);
        expect(viewer.setRatingCalls.single.ids, <int>[3]);
        expect(viewer.setRatingCalls.single.rating, 4);
        expect(backend.setRatingCalls.length, 1);

        await tester.tap(findViewerTooltip('添加标签'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('viewer-tag-option-1')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('viewer-tag-assign')));
        await tester.pumpAndSettle();
        expect(backend.assignCalls.single.assetIds, <int>[3]);
        expect(backend.assignCalls.single.tagIds, <int>[1]);

        final int assetsBeforeClose = backend.listAssetsCalls.length;
        final int tagsBeforeClose = tagListCalls;
        await tester.tap(findViewerTooltip('关闭查看器'));
        await tester.pumpAndSettle();

        // 关闭查看器（仍停留在超搜）：外壳统一刷新素材库网格与标签。
        expect(_key('viewer-overlay'), findsNothing);
        expect(_key('page-super-search'), findsOneWidget);
        expect(backend.listAssetsCalls.length, greaterThan(assetsBeforeClose));
        expect(tagListCalls, greaterThan(tagsBeforeClose));

        // 返回素材库：网格与标签已是最新（评级 4 星、标签「茶」计数 1），
        // 且选择与滚动位置保持（D-11 / F-12）。
        await tester.tap(_key('super-search-back'));
        await tester.pumpAndSettle();
        expect(_key('page-super-search'), findsNothing);
        expect(_key('page-library'), findsOneWidget);
        expect(
          tester.widget<Text>(_key('sidebar-tag-count-1')).data,
          '1',
          reason: '查看器里打的标签应回写到素材库侧栏计数（D-11 跨 feature）',
        );
        expect(
          tester.widget<Text>(_key('library-selected-count')).data,
          '已选 1 项',
          reason: '超搜叠层往返不丢网格选择（F-12）',
        );
        expect(
          _gridScrollState(tester).position.pixels,
          pixelsBefore,
          reason: '超搜叠层往返不跳回网格顶部（F-12）',
        );

        // 网格按需构建，素材 3 不在当前滚动视口内：回到顶部后核对卡片评级徽标。
        _gridScrollState(tester).position.jumpTo(0);
        await tester.pumpAndSettle();
        expect(_key('card-rating-3'), findsOneWidget);
        expect(
          tester
              .widget<Text>(
                find.descendant(
                  of: _key('card-rating-3'),
                  matching: find.byType(Text),
                ),
              )
              .data,
          '★★★★',
          reason: '查看器里改的评级应回写到素材库网格卡片（D-11 跨 feature）',
        );
      },
    );
  });
}
