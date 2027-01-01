import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';

import 'viewer_test_support.dart';

Color _stageColor(WidgetTester tester) =>
    tester.widget<ColoredBox>(find.byKey(const Key('viewer-stage'))).color;

Color _shellColor(WidgetTester tester) =>
    tester.widget<ColoredBox>(find.byKey(const Key('viewer-shell'))).color;

TeaThemeExtension _tea(WidgetTester tester, [Key key = const Key('viewer-stage')]) {
  return Theme.of(tester.element(find.byKey(key))).extension<TeaThemeExtension>()!;
}

void main() {
  group('舞台底色与沉浸模式', () {
    testWidgets('浅色普通模式：图片舞台底色为 tea.bg，顶部 / 侧栏 / 标签栏 / 胶片条齐全', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = FakeViewerGateway()
        ..assets[1] = testImageAsset(1, fileName: 'a.jpg');
      await pumpViewer(tester, gateway: gateway, themeMode: ThemeMode.light);
      final TeaThemeExtension tea = _tea(tester);

      expect(tea.stageImage, const Color(0xFFFFFFFF));
      expect(tea.stageVideo, const Color(0xFF000000));
      expect(_stageColor(tester), tea.bg);
      expect(_shellColor(tester), tea.bg);
      expect(find.byKey(const Key('viewer-toolbar')), findsOneWidget);
      expect(find.byKey(const Key('viewer-sidebar')), findsOneWidget);
      expect(find.byKey(const Key('viewer-tagbar')), findsOneWidget);
      expect(find.byKey(const Key('viewer-filmstrip')), findsOneWidget);
      expect(find.byKey(const Key('viewer-sidebar-divider')), findsOneWidget);
    });

    testWidgets('浅色图片沉浸：固定纯白舞台，隐藏工具栏 / 侧栏 / 标签栏 / 胶片条', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = FakeViewerGateway()
        ..assets[1] = testImageAsset(1, fileName: 'a.jpg');
      await pumpViewer(tester, gateway: gateway, themeMode: ThemeMode.light);
      final TeaThemeExtension tea = _tea(tester);

      await tester.tap(findViewerTooltip('全屏浏览'));
      await tester.pumpAndSettle();

      expect(_stageColor(tester), const Color(0xFFFFFFFF));
      expect(_stageColor(tester), tea.stageImage);
      expect(_stageColor(tester), isNot(tea.bg));
      expect(_shellColor(tester), tea.bg);
      expect(find.byKey(const Key('viewer-toolbar')), findsNothing);
      expect(find.byKey(const Key('viewer-sidebar')), findsNothing);
      expect(find.byKey(const Key('viewer-tagbar')), findsNothing);
      expect(find.byKey(const Key('viewer-filmstrip')), findsNothing);
      expect(find.byKey(const Key('viewer-sidebar-divider')), findsNothing);
      expect(find.byKey(const Key('viewer-root')), findsOneWidget);
      expect(find.byKey(const Key('viewer-stage')), findsOneWidget);

      // Esc 退出沉浸：恢复普通底色与全部 chrome
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_stageColor(tester), tea.bg);
      expect(find.byKey(const Key('viewer-toolbar')), findsOneWidget);
      expect(find.byKey(const Key('viewer-sidebar')), findsOneWidget);
      expect(find.byKey(const Key('viewer-tagbar')), findsOneWidget);
      expect(find.byKey(const Key('viewer-filmstrip')), findsOneWidget);
    });

    testWidgets('浅色视频沉浸：固定纯黑舞台，播放器保留且 chrome 全部隐藏', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = FakeViewerGateway()
        ..assets[1] = testVideoAsset(1, fileName: 'v1.mp4');
      await pumpViewer(tester, gateway: gateway, themeMode: ThemeMode.light);
      final TeaThemeExtension tea = _tea(tester);

      expect(_stageColor(tester), tea.bg);
      expect(find.byKey(const Key('viewer-video-player')), findsOneWidget);

      await tester.tap(findViewerTooltip('全屏浏览'));
      await tester.pumpAndSettle();

      expect(_stageColor(tester), const Color(0xFF000000));
      expect(_stageColor(tester), tea.stageVideo);
      expect(_shellColor(tester), tea.bg);
      expect(find.byKey(const Key('viewer-video-player')), findsOneWidget);
      expect(find.byKey(const Key('viewer-toolbar')), findsNothing);
      expect(find.byKey(const Key('viewer-sidebar')), findsNothing);
      expect(find.byKey(const Key('viewer-tagbar')), findsNothing);
      expect(find.byKey(const Key('viewer-filmstrip')), findsNothing);
    });

    testWidgets('深色普通与图片沉浸：普通跟随 tea.bg，图片沉浸仍固定纯白', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway imageGateway = FakeViewerGateway()
        ..assets[1] = testImageAsset(1, fileName: 'a.jpg');
      await pumpViewer(
        tester,
        gateway: imageGateway,
        themeMode: ThemeMode.dark,
      );
      final TeaThemeExtension darkTea = _tea(tester);
      expect(darkTea.bg, const Color(0xFF191919));
      expect(_stageColor(tester), darkTea.bg);
      expect(_stageColor(tester), isNot(const Color(0xFFFFFFFF)));

      await tester.tap(findViewerTooltip('全屏浏览'));
      await tester.pumpAndSettle();
      expect(_stageColor(tester), darkTea.stageImage);
      expect(_stageColor(tester), const Color(0xFFFFFFFF));

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(_stageColor(tester), darkTea.bg);
      expect(find.byKey(const Key('viewer-toolbar')), findsOneWidget);
    });

    testWidgets('深色视频：普通跟随 tea.bg，视频沉浸仍固定纯黑', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway videoGateway = FakeViewerGateway()
        ..assets[1] = testVideoAsset(1, fileName: 'v1.mp4');
      await pumpViewer(
        tester,
        gateway: videoGateway,
        themeMode: ThemeMode.dark,
      );
      final TeaThemeExtension videoTea = _tea(tester);
      expect(_stageColor(tester), videoTea.bg);
      await tester.tap(findViewerTooltip('全屏浏览'));
      await tester.pumpAndSettle();
      expect(_stageColor(tester), videoTea.stageVideo);
      expect(_stageColor(tester), const Color(0xFF000000));
    });

    testWidgets('沉浸模式与全屏按钮互切：工具栏显隐可恢复', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = FakeViewerGateway()
        ..assets[1] = testImageAsset(1, fileName: 'a.jpg');
      await pumpViewer(tester, gateway: gateway);
      expect(findViewerTooltip('全屏浏览'), findsOneWidget);

      await tester.tap(findViewerTooltip('全屏浏览'));
      await tester.pumpAndSettle();
      expect(findViewerTooltip('全屏浏览'), findsNothing);
      expect(find.byKey(const Key('viewer-zoom-badge')), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(findViewerTooltip('全屏浏览'), findsOneWidget);
      expect(find.byKey(const Key('viewer-toolbar')), findsOneWidget);
    });
  });
}
