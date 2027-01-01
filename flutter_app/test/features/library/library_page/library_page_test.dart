import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart'
    show BridgeFailure;
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_backend.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_models.dart';
import 'package:teacell_ai_media_manager/features/library/handoff/handoff.dart';
import 'package:teacell_ai_media_manager/features/library/library_page.dart';
import 'package:teacell_ai_media_manager/features/library/trash/trash.dart';
import 'package:teacell_ai_media_manager/features/viewer/viewer.dart'
    show viewerLauncherProvider;

import '../../../helpers/pump_tea_app.dart';
import '../grid/support.dart';
import '../handoff/support.dart';

Finder keyFinder(String key, {bool skipOffstage = true}) =>
    find.byKey(ValueKey<String>(key), skipOffstage: skipOffstage);

Future<void> tapKey(WidgetTester tester, String key) async {
  final Finder finder = keyFinder(key);
  expect(finder, findsWidgets, reason: '找不到控件 $key');
  await tester.tap(finder.first);
  await tester.pumpAndSettle();
}

Future<void> tapCard(
  WidgetTester tester,
  int id, {
  LogicalKeyboardKey? modifier,
}) async {
  final Finder card = find.byKey(ValueKey<String>('library-card-$id'));
  expect(card, findsOneWidget, reason: '找不到素材卡片 $id');
  if (modifier != null) await tester.sendKeyDownEvent(modifier);
  try {
    await tester.tap(card);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  } finally {
    if (modifier != null) await tester.sendKeyUpEvent(modifier);
  }
  await tester.pumpAndSettle();
}

String selectedCountText(WidgetTester tester) {
  final Text text = tester.widget<Text>(keyFinder('library-selected-count'));
  return text.data ?? '';
}

bool gridOffstage(WidgetTester tester) {
  final Finder scope = keyFinder('library-grid-scope', skipOffstage: false);
  expect(scope, findsOneWidget);
  final Offstage offstage = tester.widget<Offstage>(
    find
        .ancestor(of: scope, matching: find.byType(Offstage))
        .first,
  );
  return offstage.offstage;
}

Future<TeaAppHarness> pumpLibraryPage(
  WidgetTester tester, {
  required FakeLibraryBackend backend,
  FakeHandoffGateway? handoff,
  FakeTrashGateway? trash,
  FakeViewerLauncher? viewer,
  VoidCallback? onOpenImport,
  VoidCallback? onOpenSuperSearch,
  ValueChanged<String>? onOpenAssistant,
}) {
  final FakeHandoffGateway resolvedHandoff = handoff ?? FakeHandoffGateway();
  final FakeTrashGateway resolvedTrash = trash ?? FakeTrashGateway();
  final List<Override> overrides = <Override>[
    libraryBackendProvider.overrideWithValue(backend),
    handoffGatewayProvider.overrideWithValue(resolvedHandoff),
    trashGatewayProvider.overrideWithValue(resolvedTrash),
    if (viewer != null) viewerLauncherProvider.overrideWithValue(viewer),
  ];
  return pumpTeaPage(
    tester,
    page: Scaffold(
      body: LibraryPage(
        onOpenImport: onOpenImport,
        onOpenSuperSearch: onOpenSuperSearch,
        onOpenAssistant: onOpenAssistant,
      ),
    ),
    overrides: overrides,
  );
}

void main() {
  group('LibraryPage 收口组合', () {
    testWidgets('组合网格+侧栏+动作栏：无选择时交接/删除禁用，入口按钮按回调渲染与触发', (
      WidgetTester tester,
    ) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[for (int id = 1; id <= 5; id++) buildAsset(id)],
      );
      int importClicks = 0;
      int searchClicks = 0;
      await pumpLibraryPage(
        tester,
        backend: backend,
        onOpenImport: () => importClicks += 1,
        onOpenSuperSearch: () => searchClicks += 1,
      );

      expect(keyFinder('library-action-bar'), findsOneWidget);
      expect(keyFinder('library-workspace'), findsOneWidget);
      expect(keyFinder('library-sidebar'), findsOneWidget);
      expect(keyFinder('library-toolbar'), findsOneWidget);
      expect(keyFinder('library-grid-scroll'), findsOneWidget);
      expect(selectedCountText(tester), '已选 0 项');

      expect(
        tester.widget<TeaButton>(keyFinder('library-handoff')).onPressed,
        isNull,
      );
      expect(
        tester.widget<TeaButton>(keyFinder('library-delete')).onPressed,
        isNull,
      );

      await tapKey(tester, 'library-open-super-search');
      expect(searchClicks, 1);
      await tapKey(tester, 'library-open-import');
      expect(importClicks, 1);

      // 未提供回调时不渲染入口，避免死按钮。
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await pumpLibraryPage(tester, backend: backend);
      expect(keyFinder('library-open-super-search'), findsNothing);
      expect(keyFinder('library-open-import'), findsNothing);
      expect(keyFinder('library-action-bar'), findsOneWidget);
    });

    testWidgets('交给助手：取消不调用网关；确认后固定快照并进入结果视图，退出后选择保持', (
      WidgetTester tester,
    ) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[for (int id = 1; id <= 4; id++) buildAsset(id)],
      );
      final FakeHandoffGateway handoff = FakeHandoffGateway();
      final List<String> assistantRefs = <String>[];
      await pumpLibraryPage(
        tester,
        backend: backend,
        handoff: handoff,
        onOpenAssistant: assistantRefs.add,
      );

      await tapCard(tester, 1);
      expect(selectedCountText(tester), '已选 1 项');
      expect(
        tester.widget<TeaButton>(keyFinder('library-handoff')).onPressed,
        isNotNull,
      );
      expect(
        tester.widget<TeaButton>(keyFinder('library-delete')).onPressed,
        isNotNull,
      );

      await tapKey(tester, 'library-handoff');
      expect(keyFinder('handoff-dialog'), findsOneWidget);
      expect(find.text('将把 1 项素材交给助手。交接是固定快照：之后你在素材库里改选、换筛选，都不会改变这份集合。'), findsOneWidget);

      // 取消：不调用任何交接网关，选择不变，仍停留在网格。
      await tapKey(tester, 'handoff-cancel');
      expect(keyFinder('handoff-dialog'), findsNothing);
      expect(handoff.snapshotCalls, 0);
      expect(handoff.createCalls, 0);
      expect(handoff.linkCalls, 0);
      expect(selectedCountText(tester), '已选 1 项');
      expect(gridOffstage(tester), isFalse);

      // 确认：固定快照 → 建会话 → 关联会话 → 结果视图。
      await tapKey(tester, 'library-handoff');
      await tapKey(tester, 'handoff-confirm');

      expect(handoff.snapshotCalls, 1);
      expect(handoff.snapshotRequests.single.query, '素材库中的选择');
      expect(handoff.snapshotRequests.single.assetIds, <int>[1]);
      expect(handoff.snapshotRequests.single.total, 1);
      expect(handoff.createdTitles, <String>['素材库交接']);
      expect(handoff.linkRequests.length, 1);
      expect(handoff.linkRequests.single.conversationRef, 'conv_created');
      expect(handoff.linkRequests.single.kind, 'selection');
      expect(handoff.linkRequests.single.reference, 'sel_1');
      expect(assistantRefs, <String>['conv_created']);

      expect(keyFinder('library-selection-result'), findsOneWidget);
      expect(keyFinder('selection-result-view'), findsOneWidget);
      expect(find.textContaining('交接的 1 项 · 来自素材库中的选择'), findsOneWidget);
      expect(gridOffstage(tester), isTrue);

      // 退出结果视图：网格恢复显示，选择未被交接流程清空。
      await tapKey(tester, 'selection-result-exit');
      expect(keyFinder('library-selection-result'), findsNothing);
      expect(keyFinder('selection-result-view'), findsNothing);
      expect(gridOffstage(tester), isFalse);
      expect(selectedCountText(tester), '已选 1 项');
      expect(keyFinder('library-card-1'), findsOneWidget);
    });

    testWidgets('回收站入口：切入回收站加载列表，返回后网格与选择保持', (
      WidgetTester tester,
    ) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[for (int id = 1; id <= 3; id++) buildAsset(id)],
      );
      final FakeTrashGateway trash = FakeTrashGateway()
        ..entries = <TrashEntry>[trashEntry(7, fileName: '旧素材7.jpg')];
      await pumpLibraryPage(tester, backend: backend, trash: trash);

      await tapCard(tester, 2);
      expect(selectedCountText(tester), '已选 1 项');
      expect(gridOffstage(tester), isFalse);

      await tapKey(tester, 'library-mode-trash');
      expect(keyFinder('library-trash-view'), findsOneWidget);
      expect(keyFinder('trash-view'), findsOneWidget);
      expect(keyFinder('trash-entry-7'), findsOneWidget);
      expect(trash.listCalls, 1);
      expect(gridOffstage(tester), isTrue);

      await tapKey(tester, 'library-mode-grid');
      expect(keyFinder('library-trash-view'), findsNothing);
      expect(keyFinder('trash-view'), findsNothing);
      expect(gridOffstage(tester), isFalse);
      expect(keyFinder('library-card-2'), findsOneWidget);
      expect(selectedCountText(tester), '已选 1 项');
    });

    testWidgets('删除所选：确认走 DeleteAssetsDialog 默认移入回收站，清空选择并刷新网格；失败保留选择', (
      WidgetTester tester,
    ) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[for (int id = 1; id <= 4; id++) buildAsset(id)],
      );
      final FakeTrashGateway trash = FakeTrashGateway();
      await pumpLibraryPage(tester, backend: backend, trash: trash);

      await tapCard(tester, 1);
      await tapCard(tester, 2, modifier: LogicalKeyboardKey.controlLeft);
      expect(selectedCountText(tester), '已选 2 项');
      final int listCallsBefore = backend.listAssetsCalls.length;

      await tapKey(tester, 'library-delete');
      expect(keyFinder('delete-assets-dialog'), findsOneWidget);
      expect(find.text('删除 2 项素材'), findsOneWidget);
      await tapKey(tester, 'delete-assets-confirm');

      expect(trash.deleteCalls, 1);
      expect(trash.deleteRequests.single, <int>[1, 2]);
      expect(trash.deleteStrategies.single, DeleteStrategy.removeFromLibrary);
      expect(trash.emptyCalls, 0);
      expect(keyFinder('delete-assets-dialog'), findsNothing);
      expect(selectedCountText(tester), '已选 0 项');
      expect(backend.listAssetsCalls.length, greaterThan(listCallsBefore));
      expect(
        tester.widget<TeaButton>(keyFinder('library-handoff')).onPressed,
        isNull,
      );

      // 失败诚实性：后端抛错时不清空选择、不关闭弹窗、显示错误。
      trash.onDelete = (List<int> ids, DeleteStrategy strategy) async {
        throw const BridgeFailure(code: TeaErrorCodes.internal, message: '磁盘只读');
      };
      await tapCard(tester, 3);
      expect(selectedCountText(tester), '已选 1 项');
      await tapKey(tester, 'library-delete');
      await tapKey(tester, 'delete-assets-confirm');
      expect(keyFinder('delete-assets-dialog'), findsOneWidget);
      expect(keyFinder('delete-assets-error'), findsOneWidget);
      expect(selectedCountText(tester), '已选 1 项');
      expect(trash.deleteCalls, 2);
      expect(trash.deleteRequests.last, <int>[3]);
      await tapKey(tester, 'delete-assets-cancel');
      expect(keyFinder('delete-assets-dialog'), findsNothing);
      expect(selectedCountText(tester), '已选 1 项');
    });

    testWidgets('空库引导：网格空态「去入库」经 LibraryPage 转发到 onOpenImport', (
      WidgetTester tester,
    ) async {
      final FakeLibraryBackend backend = FakeLibraryBackend();
      int importClicks = 0;
      await pumpLibraryPage(
        tester,
        backend: backend,
        onOpenImport: () => importClicks += 1,
      );

      expect(keyFinder('library-empty-library'), findsOneWidget);
      expect(keyFinder('library-go-import'), findsOneWidget);
      await tapKey(tester, 'library-go-import');
      expect(importClicks, 1);
    });
  });
}
