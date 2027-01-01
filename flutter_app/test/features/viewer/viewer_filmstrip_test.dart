import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/features/viewer/viewer.dart';

import 'viewer_test_support.dart';

FakeViewerGateway _filmGateway({int count = 3}) {
  final FakeViewerGateway gateway = FakeViewerGateway();
  for (int i = 1; i <= count; i++) {
    gateway.assets[i] = testImageAsset(i, fileName: 'f$i.jpg');
  }
  return gateway;
}

ViewerOpenRequest _request(int count) {
  return ViewerOpenRequest(
    assetId: 1,
    orderedAssetIds: <int>[for (int i = 1; i <= count; i++) i],
  );
}

String? _toolbarFilename(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('viewer-toolbar-filename'))).data;

String? _toolbarPosition(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('viewer-toolbar-position'))).data;

Container _tileBox(WidgetTester tester, int id) {
  final Finder tile = find.byKey(ValueKey<String>('filmstrip-item-$id'));
  return tester.widget<Container>(
    find.descendant(of: tile, matching: find.byType(Container)).first,
  );
}

Semantics _tileSemantics(WidgetTester tester, int id) {
  final Finder tile = find.byKey(ValueKey<String>('filmstrip-item-$id'));
  return tester
      .widgetList<Semantics>(
        find.descendant(of: tile, matching: find.byType(Semantics)),
      )
      .firstWhere(
        (Semantics s) => s.properties.label?.startsWith('第 ') ?? false,
      );
}

Border _tileBorder(WidgetTester tester, int id) {
  final BoxDecoration decoration = _tileBox(tester, id).decoration! as BoxDecoration;
  return decoration.border! as Border;
}

void main() {
  group('胶片条与素材切换', () {
    testWidgets('懒加载：胶片条为页面未预取的远端素材调用 getAsset 并显示编号语义', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _filmGateway(count: 6);
      await pumpViewer(
        tester,
        gateway: gateway,
        request: _request(6),
      );

      expect(find.byKey(const Key('viewer-filmstrip')), findsOneWidget);
      final List<int> requested = gateway.getAssetCalls;
      // 首屏 + 前后两个邻居由页面预取；第 4–6 张由胶片条懒加载
      expect(requested, containsAll(<int>[1, 2, 3, 4, 5, 6]));
      expect(_toolbarPosition(tester), '1 / 6');
      for (int i = 1; i <= 6; i++) {
        expect(
          _tileSemantics(tester, i).properties.label,
          '第 $i 张：f$i.jpg',
        );
      }
    });

    testWidgets('选中项使用强调色 2px 边框并标记 selected；点击切换素材更新舞台 / 工具栏 / 侧栏', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _filmGateway();
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
        request: _request(3),
      );
      final TeaThemeExtension tea = Theme.of(
        tester.element(find.byKey(const Key('viewer-filmstrip'))),
      ).extension<TeaThemeExtension>()!;

      expect(_toolbarFilename(tester), 'f1.jpg');
      expect(_toolbarPosition(tester), '1 / 3');
      expect(_tileBorder(tester, 1).top.color, tea.accent);
      expect(_tileBorder(tester, 1).top.width, 2);
      expect(_tileBorder(tester, 2).top.color, tea.border);
      expect(_tileBorder(tester, 2).top.width, 1);
      expect(_tileSemantics(tester, 1).properties.selected, isTrue);
      expect(_tileSemantics(tester, 2).properties.selected, isFalse);

      await tester.tap(find.byKey(const ValueKey<String>('filmstrip-item-2')));
      await tester.pumpAndSettle();

      expect(_toolbarFilename(tester), 'f2.jpg');
      expect(_toolbarPosition(tester), '2 / 3');
      expect(fixture.renderedImagePaths.last, '/hd/2.jpg');
      expect(
        gateway.hdThumbnailCalls.any((c) => c.assetId == 2),
        isTrue,
      );
      expect(_tileBorder(tester, 2).top.color, tea.accent);
      expect(_tileBorder(tester, 2).top.width, 2);
      expect(_tileBorder(tester, 1).top.color, tea.border);
      expect(_tileBorder(tester, 1).top.width, 1);
      expect(_tileSemantics(tester, 2).properties.selected, isTrue);
      expect(_tileSemantics(tester, 1).properties.selected, isFalse);
      expect(find.byKey(const Key('viewer-sidebar')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('filmstrip-item-3')));
      await tester.pumpAndSettle();
      expect(_toolbarFilename(tester), 'f3.jpg');
      expect(_toolbarPosition(tester), '3 / 3');
      expect(fixture.renderedImagePaths.last, '/hd/3.jpg');
    });

    testWidgets('上一张 / 下一张：首尾夹紧不越界，点击移动选中项', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _filmGateway();
      await pumpViewer(
        tester,
        gateway: gateway,
        request: _request(3),
      );

      await tester.tap(findViewerTooltip('上一张'));
      await tester.pumpAndSettle();
      expect(_toolbarFilename(tester), 'f1.jpg');
      expect(_toolbarPosition(tester), '1 / 3');

      await tester.tap(findViewerTooltip('下一张'));
      await tester.pumpAndSettle();
      expect(_toolbarFilename(tester), 'f2.jpg');
      expect(_toolbarPosition(tester), '2 / 3');

      await tester.tap(findViewerTooltip('下一张'));
      await tester.pumpAndSettle();
      expect(_toolbarFilename(tester), 'f3.jpg');
      expect(_toolbarPosition(tester), '3 / 3');

      // 末尾再次“下一张”保持末项
      await tester.tap(findViewerTooltip('下一张'));
      await tester.pumpAndSettle();
      expect(_toolbarFilename(tester), 'f3.jpg');
      expect(_toolbarPosition(tester), '3 / 3');

      await tester.tap(findViewerTooltip('上一张'));
      await tester.pumpAndSettle();
      expect(_toolbarFilename(tester), 'f2.jpg');
      expect(_toolbarPosition(tester), '2 / 3');
    });

    testWidgets('沉浸模式卸载胶片条，Esc 退出后恢复', (WidgetTester tester) async {
      final FakeViewerGateway gateway = _filmGateway();
      await pumpViewer(
        tester,
        gateway: gateway,
        request: _request(3),
      );
      expect(find.byKey(const Key('viewer-filmstrip')), findsOneWidget);

      await tester.tap(findViewerTooltip('全屏浏览'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('viewer-filmstrip')), findsNothing);
      expect(find.byKey(const Key('viewer-toolbar')), findsNothing);
      expect(find.byKey(const Key('viewer-sidebar')), findsNothing);
      expect(find.byKey(const Key('viewer-tagbar')), findsNothing);
      expect(find.byKey(const Key('viewer-stage')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('viewer-filmstrip')), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('filmstrip-item-1')),
        findsOneWidget,
      );
    });
  });
}
