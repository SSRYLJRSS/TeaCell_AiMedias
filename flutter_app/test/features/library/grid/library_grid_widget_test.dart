import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_backend.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_color.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_controller.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_filter.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_grid_workspace.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_models.dart';

import '../../../helpers/fake_bridge_client.dart';
import '../../../helpers/pump_tea_app.dart';
import 'support.dart';

Future<void> tapCard(WidgetTester tester, int id) async {
  await tester.tap(find.byKey(ValueKey<String>('library-card-$id')));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

Future<void> modifierTapCard(
  WidgetTester tester,
  int id,
  LogicalKeyboardKey modifier,
) async {
  await tester.sendKeyDownEvent(modifier);
  try {
    await tester.tap(find.byKey(ValueKey<String>('library-card-$id')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  } finally {
    await tester.sendKeyUpEvent(modifier);
  }
  await tester.pumpAndSettle();
}

Future<void> focusCard(WidgetTester tester, int id) async {
  final Finder focusFinder = find.descendant(
    of: find.byKey(ValueKey<int>(id)),
    matching: find.byType(Focus),
  );
  final Focus focus = tester.widget<Focus>(focusFinder.first);
  focus.focusNode!.requestFocus();
  await tester.pump();
}

Future<void> focusWorkspace(WidgetTester tester) async {
  final Finder focusFinder = find.ancestor(
    of: find.byKey(const ValueKey<String>('library-workspace')),
    matching: find.byType(Focus),
  );
  final Focus focus = tester.widget<Focus>(focusFinder.first);
  focus.focusNode!.requestFocus();
  await tester.pump();
}

Future<void> sendPrimaryShortcut(
  WidgetTester tester,
  LogicalKeyboardKey modifier,
  LogicalKeyboardKey key,
) async {
  await tester.sendKeyDownEvent(modifier);
  try {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  } finally {
    await tester.sendKeyUpEvent(modifier);
  }
  await tester.pump();
}

void main() {
  group('网格布局与视图切换', () {
    testWidgets('标准网格固定 5 列，海报墙切换 3 列并放大卡片', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[for (int id = 1; id <= 6; id++) buildAsset(id)],
      );
      await pumpLibraryWorkspace(tester, backend: backend);
      SliverGrid grid = tester.widget<SliverGrid>(find.byType(SliverGrid));
      SliverGridDelegateWithFixedCrossAxisCount delegate =
          grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(delegate.crossAxisCount, 5);
      final double gridExtent = delegate.mainAxisExtent!;
      expect(
        find.byKey(const ValueKey<String>('library-card-1')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('library-view-poster')),
      );
      await tester.pumpAndSettle();
      grid = tester.widget<SliverGrid>(find.byType(SliverGrid));
      delegate = grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(delegate.crossAxisCount, 3);
      expect(delegate.mainAxisExtent!, greaterThan(gridExtent));

      await tester.tap(find.byKey(const ValueKey<String>('library-view-grid')));
      await tester.pumpAndSettle();
      grid = tester.widget<SliverGrid>(find.byType(SliverGrid));
      delegate = grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(delegate.crossAxisCount, 5);
    });

    testWidgets('深色主题也可渲染网格与卡片', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
      );
      await pumpLibraryWorkspace(
        tester,
        backend: backend,
        themeMode: ThemeMode.dark,
        size: const Size(960, 640),
      );
      expect(
        find.byKey(const ValueKey<String>('library-workspace')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('library-card-1')),
        findsOneWidget,
      );
    });
  });

  group('多选交互（单击 / ⌘ / Ctrl / Shift）', () {
    testWidgets('普通点击单选替换，Ctrl 加选与减选，Shift 闭区间范围选', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[for (int id = 1; id <= 5; id++) buildAsset(id)],
      );
      final FakeSelectionContract selection = FakeSelectionContract();
      addTearDown(selection.dispose);
      await pumpLibraryWorkspace(
        tester,
        backend: backend,
        selection: selection,
      );
      await tapCard(tester, 1);
      expect(selection.snapshot.selected, <int>{1});
      await tapCard(tester, 2);
      expect(selection.snapshot.selected, <int>{2});
      await modifierTapCard(tester, 1, LogicalKeyboardKey.controlLeft);
      expect(selection.snapshot.selected, <int>{1, 2});
      await modifierTapCard(tester, 2, LogicalKeyboardKey.controlLeft);
      expect(selection.snapshot.selected, <int>{1});

      await tapCard(tester, 1);
      expect(selection.snapshot.selected, <int>{1});
      expect(selection.snapshot.anchorIndex, 0);
      await modifierTapCard(tester, 4, LogicalKeyboardKey.shiftLeft);
      expect(selection.snapshot.selected, <int>{1, 2, 3, 4});
      await modifierTapCard(tester, 2, LogicalKeyboardKey.shiftLeft);
      expect(selection.snapshot.selected, <int>{1});
      expect(find.textContaining('已选中'), findsOneWidget);
    });

    testWidgets('macOS 能力只认 ⌘ 加选，Ctrl 不加选；⌘+A/I 工作区快捷键', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[for (int id = 1; id <= 3; id++) buildAsset(id)],
      );
      final FakeSelectionContract selection = FakeSelectionContract();
      addTearDown(selection.dispose);
      final FakeBridgeClient bridge = FakeBridgeClient(
        platformCapabilities: FakeBridgeClient.defaultPlatformCapabilities(
          os: 'macos',
          arch: 'aarch64',
          primaryModifier: 'meta',
        ),
      );
      await pumpLibraryWorkspace(
        tester,
        backend: backend,
        selection: selection,
        bridge: bridge,
      );
      final Iterable<Tooltip> tooltips = tester.widgetList<Tooltip>(
        find.byType(Tooltip),
      );
      expect(
        tooltips.any(
          (Tooltip tooltip) => (tooltip.message ?? '').contains('⌘+A'),
        ),
        isTrue,
      );
      await tapCard(tester, 1);
      expect(selection.snapshot.selected, <int>{1});
      // Ctrl 在 macOS 能力下不是主修饰键：普通替换而非加选。
      await modifierTapCard(tester, 2, LogicalKeyboardKey.controlLeft);
      expect(selection.snapshot.selected, <int>{2});
      await modifierTapCard(tester, 1, LogicalKeyboardKey.metaLeft);
      expect(selection.snapshot.selected, <int>{1, 2});

      await focusWorkspace(tester);
      await sendPrimaryShortcut(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyA,
      );
      expect(backend.listAssetIdsCalls, isEmpty);
      await sendPrimaryShortcut(
        tester,
        LogicalKeyboardKey.metaLeft,
        LogicalKeyboardKey.keyA,
      );
      expect(selection.snapshot.selected, <int>{1, 2, 3});
      expect(backend.listAssetIdsCalls.length, 1);
      await sendPrimaryShortcut(
        tester,
        LogicalKeyboardKey.metaLeft,
        LogicalKeyboardKey.keyI,
      );
      expect(selection.snapshot.selected, isEmpty);
    });

    testWidgets('复制快捷键符号与控制台标签：Win/Linux 使用 Ctrl', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
      );
      await pumpLibraryWorkspace(tester, backend: backend);
      final Iterable<Tooltip> tooltips = tester.widgetList<Tooltip>(
        find.byType(Tooltip),
      );
      expect(
        tooltips.any(
          (Tooltip tooltip) => (tooltip.message ?? '').contains('Ctrl+A'),
        ),
        isTrue,
      );
      expect(
        tooltips.any(
          (Tooltip tooltip) => (tooltip.message ?? '').contains('⌘+A'),
        ),
        isFalse,
      );
    });
  });

  group('卡片键盘与查看器契约', () {
    testWidgets('Space 切换选择，1–5/0 评级，F 收藏，Enter 打开查看器', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[for (int id = 1; id <= 5; id++) buildAsset(id)],
      );
      final FakeSelectionContract selection = FakeSelectionContract();
      addTearDown(selection.dispose);
      final FakeViewerLauncher viewer = FakeViewerLauncher();
      addTearDown(viewer.dispose);
      await pumpLibraryWorkspace(
        tester,
        backend: backend,
        selection: selection,
        viewer: viewer,
      );
      await tapCard(tester, 1);
      expect(selection.snapshot.selected, <int>{1});

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(selection.snapshot.selected, isEmpty);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(selection.snapshot.selected, <int>{1});

      final Map<LogicalKeyboardKey, int> digitKeys = <LogicalKeyboardKey, int>{
        LogicalKeyboardKey.digit1: 1,
        LogicalKeyboardKey.digit2: 2,
        LogicalKeyboardKey.digit3: 3,
        LogicalKeyboardKey.digit4: 4,
        LogicalKeyboardKey.digit5: 5,
      };
      for (final MapEntry<LogicalKeyboardKey, int> entry in digitKeys.entries) {
        await tester.sendKeyEvent(entry.key);
        await tester.pumpAndSettle();
        expect(backend.setRatingCalls.last.rating, entry.value);
        expect(backend.setRatingCalls.last.ids, <int>[1]);
      }
      expect(
        find.byKey(const ValueKey<String>('card-rating-1')),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.pumpAndSettle();
      expect(backend.setRatingCalls.last.rating, 0);
      expect(find.byKey(const ValueKey<String>('card-rating-1')), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pumpAndSettle();
      expect(backend.setFavoriteCalls.last.favorite, isTrue);
      expect(backend.setFavoriteCalls.last.ids, <int>[1]);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pumpAndSettle();
      expect(backend.setFavoriteCalls.last.favorite, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(viewer.openCalls.length, 1);
      expect(viewer.openCalls.single.assetId, 1);
      expect(viewer.openCalls.single.orderedAssetIds, <int>[1, 2, 3, 4, 5]);
      expect(viewer.openCalls.single.startIndex, 0);
    });

    testWidgets('J-02 搜索框焦点时 1–5/0/F 不触发评级收藏，Ctrl+A 不全选', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[for (int id = 1; id <= 3; id++) buildAsset(id)],
      );
      final FakeSelectionContract selection = FakeSelectionContract();
      addTearDown(selection.dispose);
      await pumpLibraryWorkspace(
        tester,
        backend: backend,
        selection: selection,
      );
      await tester.tap(find.byKey(const ValueKey<String>('library-search')));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pumpAndSettle();
      expect(backend.setRatingCalls, isEmpty);
      expect(backend.setFavoriteCalls, isEmpty);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(backend.listAssetIdsCalls, isEmpty);
      expect(selection.snapshot.selected, isEmpty);

      // 离开输入框回到卡片焦点后快捷键恢复生效。
      await tapCard(tester, 2);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
      await tester.pumpAndSettle();
      expect(backend.setRatingCalls.last.rating, 4);
      expect(backend.setRatingCalls.last.ids, <int>[2]);
    });

    testWidgets('J-03 多选后卡片焦点批量评级 20 张并批量清除', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[for (int id = 1; id <= 20; id++) buildAsset(id)],
      );
      final Set<int> twenty = Set<int>.of(
        List<int>.generate(20, (int i) => i + 1),
      );
      final FakeSelectionContract selection = FakeSelectionContract(
        selected: twenty,
      );
      addTearDown(selection.dispose);
      await pumpLibraryWorkspace(
        tester,
        backend: backend,
        selection: selection,
      );
      await focusCard(tester, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
      await tester.pumpAndSettle();
      expect(backend.setRatingCalls.last.ids.length, 20);
      expect(backend.setRatingCalls.last.rating, 5);
      expect(
        backend.assets.every((LibraryAsset asset) => asset.rating == 5),
        isTrue,
      );
      expect(selection.snapshot.count, 20);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.pumpAndSettle();
      expect(backend.setRatingCalls.last.ids.length, 20);
      expect(backend.setRatingCalls.last.rating, 0);
      expect(
        backend.assets.every((LibraryAsset asset) => asset.rating == 0),
        isTrue,
      );
    });

    testWidgets('双击卡片与 Enter 经 ViewerLauncher 打开当前顺序与起点', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[for (int id = 1; id <= 5; id++) buildAsset(id)],
      );
      final FakeViewerLauncher viewer = FakeViewerLauncher();
      addTearDown(viewer.dispose);
      await pumpLibraryWorkspace(tester, backend: backend, viewer: viewer);
      final Finder card2 = find.byKey(const ValueKey<String>('library-card-2'));
      await tester.tap(card2);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(card2);
      await tester.pumpAndSettle();
      expect(viewer.openCalls.length, 1);
      expect(viewer.openCalls.single.assetId, 2);
      expect(viewer.openCalls.single.orderedAssetIds, <int>[1, 2, 3, 4, 5]);
      expect(viewer.openCalls.single.startIndex, 1);

      await focusCard(tester, 3);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(viewer.openCalls.length, 2);
      expect(viewer.openCalls.last.assetId, 3);
      expect(viewer.openCalls.last.startIndex, 2);
    });
  });

  group('选择清空、工作区快捷键与截断', () {
    testWidgets('点击空白与 Esc 清空选择；搜索框焦点 Esc 不清空', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[for (int id = 1; id <= 4; id++) buildAsset(id)],
      );
      final FakeSelectionContract selection = FakeSelectionContract();
      addTearDown(selection.dispose);
      await pumpLibraryWorkspace(
        tester,
        backend: backend,
        selection: selection,
      );
      await tapCard(tester, 1);
      await modifierTapCard(tester, 2, LogicalKeyboardKey.controlLeft);
      expect(selection.snapshot.selected, <int>{1, 2});
      await tester.tap(
        find.byKey(const ValueKey<String>('library-grid-footer-count')),
      );
      await tester.pumpAndSettle();
      expect(selection.snapshot.selected, isEmpty);

      await tapCard(tester, 1);
      expect(selection.snapshot.selected, <int>{1});
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(selection.snapshot.selected, isEmpty);

      await tapCard(tester, 2);
      await tester.tap(find.byKey(const ValueKey<String>('library-search')));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(selection.snapshot.selected, <int>{2});
    });

    testWidgets('Ctrl+A 全选、Ctrl+I 反选，工具栏取消选择', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[for (int id = 1; id <= 4; id++) buildAsset(id)],
      );
      final FakeSelectionContract selection = FakeSelectionContract();
      addTearDown(selection.dispose);
      await pumpLibraryWorkspace(
        tester,
        backend: backend,
        selection: selection,
      );
      await focusWorkspace(tester);
      await sendPrimaryShortcut(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyA,
      );
      expect(selection.snapshot.selected, <int>{1, 2, 3, 4});
      expect(find.text('已选中 4 项'), findsOneWidget);
      await sendPrimaryShortcut(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyI,
      );
      expect(selection.snapshot.selected, isEmpty);
      await tapCard(tester, 1);
      await focusWorkspace(tester);
      await sendPrimaryShortcut(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyI,
      );
      expect(selection.snapshot.selected, <int>{2, 3, 4});
      await tester.tap(
        find.byKey(const ValueKey<String>('toolbar-clear-selection')),
      );
      await tester.pumpAndSettle();
      expect(selection.snapshot.selected, isEmpty);
    });

    testWidgets('截断集合显示 N / total，禁用反选，批量操作先二次确认', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1), buildAsset(2)],
      );
      final FakeSelectionContract selection = FakeSelectionContract(
        selected: <int>{1, 2},
        truncated: true,
        selectionTotal: 200000,
      );
      addTearDown(selection.dispose);
      await pumpLibraryWorkspace(
        tester,
        backend: backend,
        selection: selection,
      );
      expect(find.text('已选中 2 / 200000 项'), findsOneWidget);
      final TeaButton invert = tester.widget<TeaButton>(
        find.byKey(const ValueKey<String>('toolbar-invert')),
      );
      expect(invert.onPressed, isNull);
      await focusWorkspace(tester);
      await sendPrimaryShortcut(
        tester,
        LogicalKeyboardKey.controlLeft,
        LogicalKeyboardKey.keyI,
      );
      expect(backend.listAssetIdsCalls, isEmpty);
      expect(selection.snapshot.selected, <int>{1, 2});

      await tester.tap(find.byKey(const ValueKey<String>('toolbar-export')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('truncated-confirm-dialog')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey<String>('export-dialog')), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey<String>('truncated-confirm-cancel')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('export-dialog')), findsNothing);

      await tester.tap(find.byKey(const ValueKey<String>('toolbar-export')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('truncated-confirm-continue')),
      );
      await tester.pumpAndSettle();
      final ExportDialogAssertion dialog = ExportDialogAssertion(tester);
      dialog.expectOpenWith('复制导出 2 项素材');
      await tester.tap(find.byKey(const ValueKey<String>('export-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('export-dialog')), findsNothing);
    });
  });

  group('工具栏与侧栏筛选', () {
    testWidgets('搜索、清除筛选、排序切换与排序方向', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1), buildAsset(2)],
      );
      await pumpLibraryWorkspace(tester, backend: backend);
      expect(find.text('2 项'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey<String>('library-search')),
        '茶室',
      );
      await tester.pumpAndSettle();
      expect(backend.listAssetsCalls.last.filter.search, '茶室');
      expect(
        find.byKey(const ValueKey<String>('library-filter-summary')),
        findsOneWidget,
      );
      expect(find.textContaining('搜索「茶室」'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('toolbar-clear-filter')),
      );
      await tester.pumpAndSettle();
      expect(backend.listAssetsCalls.last.filter, LibraryFilter.initial);

      await tester.tap(
        find.byKey(const ValueKey<String>('library-sort-button')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('评级').last);
      await tester.pumpAndSettle();
      expect(
        backend.listAssetsCalls.last.filter.sortBy,
        LibrarySortField.rating,
      );
      expect(find.text('排序：评级'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('library-sort-dir')));
      await tester.pumpAndSettle();
      expect(
        backend.listAssetsCalls.last.filter.sortDir,
        LibrarySortDirection.asc,
      );
      await tester.tap(find.byKey(const ValueKey<String>('library-sort-dir')));
      await tester.pumpAndSettle();
      expect(
        backend.listAssetsCalls.last.filter.sortDir,
        LibrarySortDirection.desc,
      );
      expect(find.byKey(const ValueKey<String>('toolbar-tag')), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey<String>('toolbar-select-all')),
      );
      await tester.pumpAndSettle();
      expect(find.text('已选中 2 项'), findsOneWidget);
    });

    testWidgets('侧栏类型、评级、标签筛选、分面排序与折叠、标签搜索', (tester) async {
      final LibraryTag greenTea = buildTag(
        1,
        '绿茶',
        facetKey: 'scene',
        totalCount: 2,
        path: '场景/绿茶',
      );
      final LibraryTag moodTag = buildTag(
        2,
        '安静',
        facetKey: 'mood',
        totalCount: 1,
      );
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1), buildAsset(2)],
        tagTree: <LibraryTagNode>[buildNode(moodTag), buildNode(greenTea)],
        tagFacets: <LibraryTagFacet>[
          buildFacet('scene', '场景', sortOrder: 0),
          buildFacet('mood', '情绪', sortOrder: 1),
        ],
      );
      await pumpLibraryWorkspace(tester, backend: backend);
      expect(
        find.byKey(const ValueKey<String>('sidebar-tag-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('sidebar-tag-2')),
        findsOneWidget,
      );
      final double sceneY = tester
          .getTopLeft(find.byKey(const ValueKey<String>('sidebar-facet-scene')))
          .dy;
      final double moodY = tester
          .getTopLeft(find.byKey(const ValueKey<String>('sidebar-facet-mood')))
          .dy;
      expect(sceneY, lessThan(moodY));

      await tester.tap(
        find.byKey(const ValueKey<String>('sidebar-type-video')),
      );
      await tester.pumpAndSettle();
      expect(
        backend.listAssetsCalls.last.filter.assetType,
        LibraryAssetType.video,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('sidebar-rating-fourPlus')),
      );
      await tester.pumpAndSettle();
      expect(
        backend.listAssetsCalls.last.filter.rating,
        LibraryRatingFilter.fourPlus,
      );
      await tester.tap(find.byKey(const ValueKey<String>('sidebar-tag-1')));
      await tester.pumpAndSettle();
      final LibraryFilter tagFilter = backend.listAssetsCalls.last.filter;
      expect(tagFilter.facetFilters.single.facetKey, 'scene');
      expect(tagFilter.facetFilters.single.tagIds, <int>[1]);
      expect(tagFilter.tagId, isNull);

      await tester.tap(
        find.byKey(const ValueKey<String>('sidebar-facet-scene')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('sidebar-tag-1')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('sidebar-tag-2')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('sidebar-facet-scene')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('sidebar-tag-1')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('sidebar-tag-search')),
        '绿茶',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('sidebar-tag-1')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey<String>('sidebar-tag-2')), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey<String>('sidebar-tag-search')),
        '不存在',
      );
      await tester.pumpAndSettle();
      expect(find.text('没有匹配的标签'), findsOneWidget);
    });

    testWidgets('侧栏右键排除/取消排除标签', (tester) async {
      final LibraryTag tag = buildTag(
        1,
        '绿茶',
        facetKey: 'scene',
        totalCount: 2,
      );
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
        tagTree: <LibraryTagNode>[buildNode(tag)],
        tagFacets: <LibraryTagFacet>[buildFacet('scene', '场景')],
      );
      await pumpLibraryWorkspace(tester, backend: backend);
      final Finder tagRow = find.byKey(const ValueKey<String>('sidebar-tag-1'));
      await tester.tap(
        tagRow,
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('排除此标签'));
      await tester.pumpAndSettle();
      expect(backend.listAssetsCalls.last.filter.excludeTagIds, <int>[1]);
      expect(find.textContaining('已排除'), findsOneWidget);

      await tester.tap(
        tagRow,
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消排除'));
      await tester.pumpAndSettle();
      expect(backend.listAssetsCalls.last.filter.excludeTagIds, isEmpty);
    });

    testWidgets('侧栏标签加载失败显示错误与重试恢复', (tester) async {
      final LibraryTag tag = buildTag(1, '茶');
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
        tagTree: <LibraryTagNode>[buildNode(tag)],
      );
      backend.onListTags = () async {
        throw const BridgeFailure(
          code: TeaErrorCodes.grantRevoked,
          message: '授权失效',
        );
      };
      await pumpLibraryWorkspace(tester, backend: backend);
      expect(
        find.byKey(const ValueKey<String>('sidebar-tags-error')),
        findsOneWidget,
      );
      expect(find.textContaining('目录授权已失效'), findsOneWidget);
      backend.onListTags = null;
      await tester.tap(
        find.byKey(const ValueKey<String>('sidebar-tags-retry')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('sidebar-tag-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('sidebar-tags-error')),
        findsNothing,
      );
    });
  });

  group('色条、空态、错误与横幅', () {
    testWidgets('卡片色条显示，点击主色段应用同色系筛选', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[
          buildAsset(
            1,
            palette: <LibraryPaletteSegment>[
              buildSegment(255, 0, 0, ratio: 0.6),
              buildSegment(0, 0, 255, ratio: 0.4),
            ],
          ),
        ],
      );
      await pumpLibraryWorkspace(tester, backend: backend);
      expect(find.byType(ColorStrip), findsOneWidget);
      final Finder dominant = find.byKey(
        const ValueKey<String>('color-dominant-1'),
      );
      expect(dominant, findsOneWidget);
      await tester.tap(dominant);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      final LibraryFilter filter = backend.listAssetsCalls.last.filter;
      final LibraryMetadataFilter hueFilter = filter.metadataFilters.firstWhere(
        (LibraryMetadataFilter f) => f.key == 'dominant_hue',
      );
      expect(hueFilter.op, 'between');
      expect(hueFilter.min, 345.0);
      expect(hueFilter.max, 15.0);
      final LibraryMetadataFilter satFilter = filter.metadataFilters.firstWhere(
        (LibraryMetadataFilter f) => f.key == 'dominant_sat',
      );
      expect(satFilter.min, 75.0);
      expect(satFilter.max, 100);

      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(LibraryGridWorkspace)),
      );
      container
          .read(libraryControllerProvider.notifier)
          .setColorStripConfig(const ColorStripConfig(enabled: false));
      await tester.pumpAndSettle();
      expect(find.byType(ColorStrip), findsNothing);
    });

    testWidgets('空库引导导入；筛选无结果可清除条件；警告横幅显示', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend();
      int importCalls = 0;
      final List<Override> overrides = <Override>[
        libraryBackendProvider.overrideWithValue(backend),
      ];
      await pumpTeaPage(
        tester,
        page: Scaffold(
          body: LibraryGridWorkspace(onGoImport: () => importCalls += 1),
        ),
        overrides: overrides,
      );
      expect(
        find.byKey(const ValueKey<String>('library-empty-library')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey<String>('library-go-import')));
      await tester.pump();
      expect(importCalls, 1);

      await tester.tap(
        find.byKey(const ValueKey<String>('sidebar-type-image')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('library-empty-filtered')),
        findsOneWidget,
      );
      expect(find.textContaining('图片'), findsWidgets);
      await tester.tap(
        find.byKey(const ValueKey<String>('library-clear-filter')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('library-empty-library')),
        findsOneWidget,
      );
    });

    testWidgets('加载失败显示空态错误并可重试恢复；非空数据警告显示横幅', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
      )..pageWarnings = <String>['缩略图缺失'];
      bool fail = true;
      backend.onListAssets =
          (LibraryFilter filter, int offset, int limit) async {
            if (fail) {
              throw const BridgeFailure(
                code: TeaErrorCodes.maintenanceActive,
                message: '维护中',
              );
            }
            return buildPage(
              <LibraryAsset>[buildAsset(1)],
              total: 1,
              warnings: <String>['缩略图缺失'],
            );
          };
      await pumpLibraryWorkspace(tester, backend: backend);
      expect(
        find.byKey(const ValueKey<String>('library-empty-error')),
        findsOneWidget,
      );
      fail = false;
      await tester.tap(find.byKey(const ValueKey<String>('library-retry')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('library-card-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('library-warnings')),
        findsOneWidget,
      );
      expect(find.textContaining('缩略图缺失'), findsOneWidget);
    });

    testWidgets('非空网格刷新失败显示错误横幅，按 code 映射并可关闭', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
      );
      await pumpLibraryWorkspace(tester, backend: backend);
      backend.onListAssets =
          (LibraryFilter filter, int offset, int limit) async {
            throw const BridgeFailure(
              code: TeaErrorCodes.maintenanceActive,
              message: '维护中',
            );
          };
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(LibraryGridWorkspace)),
      );
      await container.read(libraryControllerProvider.notifier).refresh();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('library-error-banner')),
        findsOneWidget,
      );
      expect(find.text('总仓正在维护，素材库暂时只读。'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey<String>('library-error-banner')),
          matching: find.byIcon(Icons.close),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('library-error-banner')),
        findsNothing,
      );
    });

    testWidgets('D-11 网格侧：打标后计数 +1、横幅撤销可用并恢复原状', (tester) async {
      final LibraryTag tea = buildTag(1, '茶');
      final LibraryTag red = buildTag(2, '红');
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[
          buildAsset(1, tags: <LibraryTag>[tea]),
        ],
        tagTree: <LibraryTagNode>[buildNode(tea), buildNode(red)],
        tagFacets: <LibraryTagFacet>[buildFacet('custom', '自定义')],
      );
      final FakeSelectionContract selection = FakeSelectionContract();
      addTearDown(selection.dispose);
      await pumpLibraryWorkspace(
        tester,
        backend: backend,
        selection: selection,
      );
      await tapCard(tester, 1);
      await tester.tap(find.byKey(const ValueKey<String>('toolbar-tag')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('tag-assign-dialog')),
        findsOneWidget,
      );
      expect(find.text('为 1 项素材挂标签'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('tag-option-2')));
      await tester.pump();
      expect(find.text('挂上 1 个标签'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('tag-assign-apply')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('tag-assign-dialog')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('library-tag-undo')),
        findsOneWidget,
      );
      expect(find.text('已给「asset1.jpg」打上「红」'), findsOneWidget);
      expect(selection.snapshot.selected, isEmpty);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('sidebar-tag-count-2')),
            )
            .data,
        '1',
      );
      expect(backend.assets.first.tags.map((LibraryTag tag) => tag.id), <int>[
        1,
        2,
      ]);

      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('library-tag-undo')),
        findsNothing,
      );
      expect(backend.removeCalls.single.assetIds, <int>[1]);
      expect(backend.removeCalls.single.tagIds, <int>[2]);
      expect(backend.assets.first.tags.map((LibraryTag tag) => tag.id), <int>[
        1,
      ]);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('sidebar-tag-count-2')),
            )
            .data,
        '0',
      );
    });

    testWidgets('右键卡片菜单捕获目标并打开打标弹窗', (tester) async {
      final LibraryTag tea = buildTag(1, '茶');
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1), buildAsset(2)],
        tagTree: <LibraryTagNode>[buildNode(tea)],
        tagFacets: <LibraryTagFacet>[buildFacet('custom', '自定义')],
      );
      final FakeSelectionContract selection = FakeSelectionContract();
      addTearDown(selection.dispose);
      await pumpLibraryWorkspace(
        tester,
        backend: backend,
        selection: selection,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('library-card-2')),
        buttons: kSecondaryMouseButton,
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(selection.snapshot.selected, <int>{2});
      expect(find.text('打标…'), findsOneWidget);
      expect(find.text('复制导出…'), findsOneWidget);
      expect(find.text('移动到分库…'), findsOneWidget);
      await tester.tap(find.text('打标…'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('tag-assign-dialog')),
        findsOneWidget,
      );
      expect(find.text('为 1 项素材挂标签'), findsOneWidget);
    });

    testWidgets('工具栏导出 / 移动 / 打标携带当时选中集', (tester) async {
      final FakeLibraryBackend backend =
          FakeLibraryBackend(
              assets: <LibraryAsset>[buildAsset(1), buildAsset(2)],
              tagTree: <LibraryTagNode>[buildNode(buildTag(1, '茶'))],
            )
            ..moveTargets = const <LibraryMoveTarget>[
              LibraryMoveTarget(
                collectionRef: 'col1',
                relativePath: '分库/春茶',
                label: '春茶',
              ),
            ];
      final FakeSelectionContract selection = FakeSelectionContract(
        selected: <int>{1, 2},
      );
      addTearDown(selection.dispose);
      await pumpLibraryWorkspace(
        tester,
        backend: backend,
        selection: selection,
      );
      await tester.tap(find.byKey(const ValueKey<String>('toolbar-export')));
      await tester.pumpAndSettle();
      ExportDialogAssertion(tester).expectOpenWith('复制导出 2 项素材');
      await tester.tap(find.byKey(const ValueKey<String>('export-close')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('toolbar-move')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('move-dialog')), findsOneWidget);
      expect(find.text('移动 2 项素材到分库'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('move-close')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('toolbar-tag')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('tag-assign-dialog')),
        findsOneWidget,
      );
      expect(find.text('为 2 项素材挂标签'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('tag-assign-cancel')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('tag-assign-dialog')),
        findsNothing,
      );
    });
  });
}

class ExportDialogAssertion {
  const ExportDialogAssertion(this.tester);

  final WidgetTester tester;

  void expectOpenWith(String title) {
    expect(find.byKey(const ValueKey<String>('export-dialog')), findsOneWidget);
    expect(find.text(title), findsOneWidget);
  }
}
