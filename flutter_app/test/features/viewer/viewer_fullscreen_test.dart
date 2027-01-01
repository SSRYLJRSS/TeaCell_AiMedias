import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/app/window_chrome.dart';
import 'package:teacell_ai_media_manager/features/viewer/viewer.dart';

import 'viewer_test_support.dart';

/// 记录型窗口控制替身：断言查看器沉浸模式是否驱动原生全屏。
class _RecordingWindowChrome implements WindowChromeController {
  final List<bool> fullScreenCalls = <bool>[];

  @override
  bool get showsWindowButtons => true;

  @override
  double get leadingInset => 0;

  @override
  bool get supportsResizeHandles => true;

  @override
  Future<void> minimize() async {}

  @override
  Future<void> toggleMaximize() async {}

  @override
  Future<void> close() async {}

  @override
  Future<void> startDragging() async {}

  @override
  Future<void> startResizing(WindowResizeEdge edge) async {}

  @override
  Future<void> setFullScreen(bool fullScreen) async {
    fullScreenCalls.add(fullScreen);
  }
}

List<Override> _chromeOverride(_RecordingWindowChrome chrome) {
  return <Override>[
    windowChromeControllerProvider.overrideWithValue(chrome),
  ];
}

FakeViewerGateway _imageGateway() {
  return FakeViewerGateway()
    ..assets[1] = testImageAsset(1, fileName: 'a.jpg');
}

void main() {
  group('查看器沉浸模式与原生窗口全屏联动（B1 / F-02）', () {
    testWidgets('全屏按钮进入沉浸 → setFullScreen(true)，Esc 退出 → setFullScreen(false)', (
      WidgetTester tester,
    ) async {
      final _RecordingWindowChrome chrome = _RecordingWindowChrome();
      final FakeViewerGateway gateway = _imageGateway();
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
        extraOverrides: _chromeOverride(chrome),
      );
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byKey(const Key('viewer-root'))),
      );
      expect(chrome.fullScreenCalls, isEmpty);
      expect(container.read(viewerImmersiveProvider), isFalse);

      await tester.tap(findViewerTooltip('全屏浏览'));
      await tester.pumpAndSettle();
      expect(chrome.fullScreenCalls, <bool>[true]);
      expect(container.read(viewerImmersiveProvider), isTrue);
      expect(find.byKey(const Key('viewer-toolbar')), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(chrome.fullScreenCalls, <bool>[true, false]);
      expect(container.read(viewerImmersiveProvider), isFalse);
      expect(find.byKey(const Key('viewer-toolbar')), findsOneWidget);
      expect(fixture.closeCalls, isEmpty);

      // 再次往返：按钮进入 → Esc 退出，路径一致
      await tester.tap(findViewerTooltip('全屏浏览'));
      await tester.pumpAndSettle();
      expect(chrome.fullScreenCalls, <bool>[true, false, true]);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(chrome.fullScreenCalls, <bool>[true, false, true, false]);
      expect(container.read(viewerImmersiveProvider), isFalse);
    });

    testWidgets('视频播放器聚焦按 F 切换沉浸同样驱动原生全屏，Esc 退出', (
      WidgetTester tester,
    ) async {
      final _RecordingWindowChrome chrome = _RecordingWindowChrome();
      final FakeViewerGateway gateway = FakeViewerGateway()
        ..assets[1] = testVideoAsset(1, fileName: 'v1.mp4');
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
        extraOverrides: _chromeOverride(chrome),
      );
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byKey(const Key('viewer-root'))),
      );
      expect(find.byKey(const Key('viewer-video-player')), findsOneWidget);

      final BuildContext videoContext = tester.element(
        find.byKey(const Key('viewer-video-player')),
      );
      Focus.of(videoContext).requestFocus();
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pumpAndSettle();
      expect(chrome.fullScreenCalls, <bool>[true]);
      expect(container.read(viewerImmersiveProvider), isTrue);
      expect(find.byKey(const Key('viewer-toolbar')), findsNothing);
      expect(gateway.setFavoriteCalls, isEmpty);

      // F 切换沉浸后焦点收回查看器根，Esc 退出沉浸
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(chrome.fullScreenCalls, <bool>[true, false]);
      expect(container.read(viewerImmersiveProvider), isFalse);
      expect(find.byKey(const Key('viewer-toolbar')), findsOneWidget);
      expect(fixture.closeCalls, isEmpty);
    });

    testWidgets('退出沉浸后 Esc 关闭确保原生退出全屏', (
      WidgetTester tester,
    ) async {
      final _RecordingWindowChrome chrome = _RecordingWindowChrome();
      final FakeViewerGateway gateway = _imageGateway();
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
        extraOverrides: _chromeOverride(chrome),
      );

      await tester.tap(findViewerTooltip('全屏浏览'));
      await tester.pumpAndSettle();
      expect(chrome.fullScreenCalls, <bool>[true]);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(chrome.fullScreenCalls, <bool>[true, false]);
      expect(fixture.closeCalls, isEmpty);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(fixture.closeCalls.length, 1);
      expect(chrome.fullScreenCalls.last, isFalse);
    });

    testWidgets('正常（非沉浸）打开后返回素材库：关闭路径也确保退出全屏', (
      WidgetTester tester,
    ) async {
      final _RecordingWindowChrome closeChrome = _RecordingWindowChrome();
      final ViewerFixture closeFixture = await pumpViewer(
        tester,
        gateway: _imageGateway(),
        extraOverrides: _chromeOverride(closeChrome),
      );
      await tester.tap(findViewerTooltip('返回素材库'));
      await tester.pumpAndSettle();
      expect(closeFixture.closeCalls.length, 1);
      expect(closeChrome.fullScreenCalls, <bool>[false]);
    });

    testWidgets('查看器卸载（未走关闭回调）时退出原生全屏', (
      WidgetTester tester,
    ) async {
      final _RecordingWindowChrome chrome = _RecordingWindowChrome();
      await pumpViewer(
        tester,
        gateway: _imageGateway(),
        extraOverrides: _chromeOverride(chrome),
      );

      await tester.tap(findViewerTooltip('全屏浏览'));
      await tester.pumpAndSettle();
      expect(chrome.fullScreenCalls, <bool>[true]);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(chrome.fullScreenCalls, <bool>[true, false]);
    });

    testWidgets('查看器请求切换（didUpdateWidget 重置沉浸）时退出原生全屏', (
      WidgetTester tester,
    ) async {
      final _RecordingWindowChrome chrome = _RecordingWindowChrome();
      final FakeViewerGateway gateway = FakeViewerGateway()
        ..assets[1] = testImageAsset(1, fileName: 'a.jpg')
        ..assets[2] = testImageAsset(2, fileName: 'b.jpg');
      const ViewerOpenRequest first = ViewerOpenRequest(
        assetId: 1,
        orderedAssetIds: <int>[1, 2],
      );
      const ViewerOpenRequest second = ViewerOpenRequest(
        assetId: 2,
        orderedAssetIds: <int>[1, 2],
      );
      await pumpViewer(
        tester,
        gateway: gateway,
        request: first,
        extraOverrides: _chromeOverride(chrome),
      );

      await tester.tap(findViewerTooltip('全屏浏览'));
      await tester.pumpAndSettle();
      expect(chrome.fullScreenCalls, <bool>[true]);

      await pumpViewer(
        tester,
        gateway: gateway,
        request: second,
        extraOverrides: _chromeOverride(chrome),
      );
      expect(chrome.fullScreenCalls, <bool>[true, false]);
      expect(find.byKey(const Key('viewer-toolbar')), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('viewer-toolbar-filename')))
            .data,
        'b.jpg',
      );
    });
  });
}
