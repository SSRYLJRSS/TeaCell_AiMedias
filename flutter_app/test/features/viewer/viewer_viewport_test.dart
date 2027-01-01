import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/features/viewer/viewer.dart';

import 'viewer_test_support.dart';

FakeViewerGateway _gateway() {
  return FakeViewerGateway()
    ..assets[1] = testImageAsset(
      1,
      fileName: 'a.jpg',
      width: 1000,
      height: 800,
    )
    ..assets[2] = testImageAsset(
      2,
      fileName: 'b.jpg',
      width: 800,
      height: 600,
    );
}

Transform _transform(WidgetTester tester) =>
    tester.widget<Transform>(find.byKey(const Key('viewer-image-transform')));

Matrix4 _matrix(WidgetTester tester) => _transform(tester).transform;

double _scale(WidgetTester tester) => math.sqrt(
  _matrix(tester).storage[0] * _matrix(tester).storage[0] +
      _matrix(tester).storage[1] * _matrix(tester).storage[1],
);

Future<void> _doubleTapAt(WidgetTester tester, Offset position) async {
  await tester.tapAt(position);
  await tester.pump(const Duration(milliseconds: 40));
  await tester.tapAt(position);
  await tester.pumpAndSettle();
}

Future<void> _altScroll(
  WidgetTester tester,
  Offset at,
  double dy, {
  int times = 1,
}) async {
  final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
  pointer.hover(at);
  await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  for (int i = 0; i < times; i++) {
    await tester.sendEventToBinding(pointer.scroll(Offset(0, dy)));
  }
  await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  await tester.pump();
}

Future<void> _hoverAt(WidgetTester tester, Offset at) async {
  final TestPointer pointer = TestPointer(2, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(pointer.hover(at));
  await tester.pump();
}

Finder _rotateButton() => find.ancestor(
  of: findViewerTooltip('顺时针旋转'),
  matching: find.byType(ViewerIconButton),
);

void main() {
  group('F-01 图片缩放 / 平移 / 旋转', () {
    testWidgets('双击以指针为锚点在 1x↔2x 切换并显示缩放徽标', (
      WidgetTester tester,
    ) async {
      await pumpViewer(tester, gateway: _gateway());
      final Rect rect = tester.getRect(
        find.byKey(const Key('viewer-image-transform')),
      );
      expect(_scale(tester), 1);
      expect(find.byKey(const Key('viewer-zoom-badge')), findsNothing);

      // 中心双击 → 2x，偏移为 0
      await _doubleTapAt(tester, rect.center);
      expect(_scale(tester), closeTo(2, 1e-6));
      expect(find.text('200%'), findsOneWidget);
      expect(_matrix(tester).getTranslation().x, closeTo(0, 1e-6));
      expect(_matrix(tester).getTranslation().y, closeTo(0, 1e-6));

      // 再次双击还原 1x
      await _doubleTapAt(tester, rect.center);
      expect(_scale(tester), closeTo(1, 1e-6));
      expect(find.byKey(const Key('viewer-zoom-badge')), findsNothing);
      expect(_matrix(tester).getTranslation().x, closeTo(0, 1e-6));

      // 离中心 100px 处双击 → 以指针为锚点，偏移 -100
      await _doubleTapAt(tester, rect.center + const Offset(100, 0));
      expect(_scale(tester), closeTo(2, 1e-6));
      expect(_matrix(tester).getTranslation().x, closeTo(-100, 1));
      expect(_matrix(tester).getTranslation().y, closeTo(0, 1));
    });

    testWidgets('Alt+滚轮以指针为锚点步进 1.15，并钳制在 20%–800%', (
      WidgetTester tester,
    ) async {
      await pumpViewer(tester, gateway: _gateway());
      final Rect rect = tester.getRect(
        find.byKey(const Key('viewer-image-transform')),
      );

      // 不按 Alt 的滚轮不缩放
      final TestPointer pointer = TestPointer(3, PointerDeviceKind.mouse);
      pointer.hover(rect.center);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -100)));
      await tester.pump();
      expect(_scale(tester), closeTo(1, 1e-6));

      // Alt + 上滚一次 → 1.15x
      await _altScroll(tester, rect.center, -100);
      expect(_scale(tester), closeTo(1.15, 1e-6));
      expect(find.text('115%'), findsOneWidget);

      // 下滚一次回到 1x（无浮点残留徽标）
      await _altScroll(tester, rect.center, 100);
      expect(_scale(tester), closeTo(1, 1e-6));
      expect(find.byKey(const Key('viewer-zoom-badge')), findsNothing);

      // 连续放大 → 上限 8x
      await _altScroll(tester, rect.center, -100, times: 20);
      expect(_scale(tester), closeTo(8, 1e-6));
      expect(find.text('800%'), findsOneWidget);

      // 连续缩小 → 下限 0.2x
      await _altScroll(tester, rect.center, 100, times: 30);
      expect(_scale(tester), closeTo(0.2, 1e-6));
      expect(find.text('20%'), findsOneWidget);
    });

    testWidgets('1x 非沉浸不响应主键拖拽；中键可拖拽；放大后主键可平移', (
      WidgetTester tester,
    ) async {
      await pumpViewer(tester, gateway: _gateway());
      final Rect rect = tester.getRect(
        find.byKey(const Key('viewer-image-transform')),
      );

      // 1x 非沉浸：主键拖拽无效
      await tester.dragFrom(rect.center, const Offset(60, 40));
      await tester.pump();
      expect(_matrix(tester).getTranslation().x, closeTo(0, 1e-6));
      expect(_matrix(tester).getTranslation().y, closeTo(0, 1e-6));

      // 中键拖拽有效
      final TestGesture middle = await tester.startGesture(
        rect.center,
        kind: PointerDeviceKind.mouse,
        buttons: kMiddleMouseButton,
      );
      await middle.moveBy(const Offset(50, 30));
      await middle.up();
      await tester.pump(const Duration(milliseconds: 400));
      expect(_matrix(tester).getTranslation().x, closeTo(50, 1));
      expect(_matrix(tester).getTranslation().y, closeTo(30, 1));
    });

    testWidgets('放大后主键拖拽平移', (WidgetTester tester) async {
      await pumpViewer(tester, gateway: _gateway());
      final Rect rect = tester.getRect(
        find.byKey(const Key('viewer-image-transform')),
      );
      await _doubleTapAt(tester, rect.center);
      expect(_scale(tester), closeTo(2, 1e-6));

      await tester.dragFrom(rect.center, const Offset(60, 40));
      await tester.pump(const Duration(milliseconds: 400));
      expect(_matrix(tester).getTranslation().x, closeTo(60, 1));
      expect(_matrix(tester).getTranslation().y, closeTo(40, 1));
    });

    testWidgets('旋转按钮悬停才显现；每次顺时针 +90° 且重置偏移', (
      WidgetTester tester,
    ) async {
      await pumpViewer(tester, gateway: _gateway());
      final Rect rect = tester.getRect(
        find.byKey(const Key('viewer-image-transform')),
      );

      // 未悬停：按钮禁用（隐藏且不参与键盘 / 语义）
      expect(_rotateButton(), findsOneWidget);
      expect(
        tester.widget<ViewerIconButton>(_rotateButton()).onPressed,
        isNull,
      );

      // 悬停舞台底部热区 → 按钮可用
      await _hoverAt(tester, rect.bottomCenter - const Offset(0, 30));
      expect(
        tester.widget<ViewerIconButton>(_rotateButton()).onPressed,
        isNotNull,
      );

      // 先放大并平移产生偏移
      await _doubleTapAt(tester, rect.center + const Offset(80, 0));
      await tester.dragFrom(rect.center, const Offset(30, 20));
      await tester.pump(const Duration(milliseconds: 400));
      expect(_matrix(tester).getTranslation().x, isNot(closeTo(0, 1)));

      // 旋转 +90°：偏移清零，矩阵 = scale * R(90)
      await tester.tap(findViewerTooltip('顺时针旋转'));
      await tester.pump();
      final double scale = _scale(tester);
      expect(scale, closeTo(2, 1e-6));
      Matrix4 m = _matrix(tester);
      expect(m.storage[0], closeTo(0, 1e-6));
      expect(m.storage[1], closeTo(scale, 1e-6));
      expect(m.getTranslation().x, closeTo(0, 1e-6));
      expect(m.getTranslation().y, closeTo(0, 1e-6));

      // 再旋转 +90° → 180°
      await tester.tap(findViewerTooltip('顺时针旋转'));
      await tester.pump();
      m = _matrix(tester);
      expect(m.storage[0], closeTo(-scale, 1e-6));
      expect(m.storage[1], closeTo(0, 1e-6));
    });

    testWidgets('切换素材重置缩放 / 偏移 / 旋转', (WidgetTester tester) async {
      final FakeViewerGateway gateway = _gateway();
      await pumpViewer(
        tester,
        gateway: gateway,
        request: const ViewerOpenRequest(
          assetId: 1,
          orderedAssetIds: <int>[1, 2],
        ),
      );
      final Rect rect = tester.getRect(
        find.byKey(const Key('viewer-image-transform')),
      );
      await _doubleTapAt(tester, rect.center);
      await _hoverAt(tester, rect.bottomCenter - const Offset(0, 30));
      await tester.tap(findViewerTooltip('顺时针旋转'));
      await tester.pump();
      expect(_scale(tester), closeTo(2, 1e-6));
      expect(_matrix(tester).storage[1], isNot(closeTo(0, 1e-6)));

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();

      // 新素材视图已重置
      expect(_scale(tester), closeTo(1, 1e-6));
      expect(_matrix(tester).storage[1], closeTo(0, 1e-6));
      expect(_matrix(tester).storage[0], closeTo(1, 1e-6));
      expect(_matrix(tester).getTranslation().x, closeTo(0, 1e-6));
      expect(find.byKey(const Key('viewer-zoom-badge')), findsNothing);
    });

    testWidgets('切换沉浸重置缩放 / 偏移 / 旋转', (WidgetTester tester) async {
      final FakeViewerGateway gateway = _gateway();
      await pumpViewer(tester, gateway: gateway);
      final Rect rect = tester.getRect(
        find.byKey(const Key('viewer-image-transform')),
      );
      await _doubleTapAt(tester, rect.center);
      await _hoverAt(tester, rect.bottomCenter - const Offset(0, 30));
      await tester.tap(findViewerTooltip('顺时针旋转'));
      await tester.pump();
      expect(_scale(tester), closeTo(2, 1e-6));
      expect(_matrix(tester).storage[1], isNot(closeTo(0, 1e-6)));

      await tester.tap(findViewerTooltip('全屏浏览'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('viewer-toolbar')), findsNothing);
      expect(_scale(tester), closeTo(1, 1e-6));
      expect(_matrix(tester).storage[1], closeTo(0, 1e-6));
      expect(_matrix(tester).storage[0], closeTo(1, 1e-6));
      expect(_matrix(tester).getTranslation().x, closeTo(0, 1e-6));
      expect(find.byKey(const Key('viewer-zoom-badge')), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('viewer-toolbar')), findsOneWidget);
    });

    testWidgets('加载中显示静态 128×128 占位；加载完成切换到图片', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _gateway();
      final Completer<String> hd = Completer<String>();
      gateway.onHdThumbnail = (int assetId, int size) => hd.future;
      await pumpViewer(tester, gateway: gateway, settle: false);
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const Key('viewer-image-placeholder')), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const Key('viewer-image-placeholder'))),
        const Size(128, 128),
      );
      expect(find.byKey(const Key('viewer-image-transform')), findsNothing);

      hd.complete('/hd/1.jpg');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('viewer-image-placeholder')), findsNothing);
      expect(find.byKey(const Key('viewer-image-transform')), findsOneWidget);
      expect(find.byKey(const Key('viewer-image')), findsOneWidget);
    });
  });

  group('图片取源与致命错误兜底', () {
    testWidgets('优先加载高清缩略图路径', (WidgetTester tester) async {
      final FakeViewerGateway gateway = _gateway();
      gateway.hdPaths[1] = '/hd/custom/1.jpg';
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
      );
      expect(gateway.hdThumbnailCalls.single.assetId, 1);
      expect(gateway.hdThumbnailCalls.single.size, 1920);
      expect(fixture.renderedImagePaths, <String>['/hd/custom/1.jpg']);
      expect(find.byKey(const Key('viewer-image')), findsOneWidget);
    });

    testWidgets('高清路径失败回退到原始文件路径', (WidgetTester tester) async {
      final FakeViewerGateway gateway = _gateway();
      gateway.hdErrors[1] = const BridgeFailure(
        code: TeaErrorCodes.internal,
        message: 'thumbnail failed',
      );
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
      );
      expect(fixture.renderedImagePaths, <String>['C:/media/1.jpg']);
      expect(find.byKey(const Key('viewer-image')), findsOneWidget);
      expect(find.text('当前素材暂时无法显示'), findsNothing);
    });

    testWidgets('高清与原件都解码失败进入致命兜底，重新加载可恢复', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _gateway();
      final Set<String> failing = <String>{'/hd/1.jpg', 'C:/media/1.jpg'};
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
        imageBuilder: testImageViewerBuilder(
          failingPaths: failing,
          renderedPaths: <String>[],
        ),
      );

      expect(find.text('当前素材暂时无法显示'), findsOneWidget);
      expect(find.text('可能是文件损坏、路径不可用或媒体解码失败。'), findsOneWidget);
      expect(find.text('重新加载当前素材'), findsOneWidget);
      expect(find.text('返回素材库'), findsOneWidget);
      expect(find.byKey(const Key('viewer-image-transform')), findsNothing);
      expect(find.byTooltip('顺时针旋转'), findsNothing);

      // 修复高清图后重试 → 重新走高清路径并显示
      failing.remove('/hd/1.jpg');
      await tester.tap(find.text('重新加载当前素材'));
      await tester.pumpAndSettle();
      expect(find.text('当前素材暂时无法显示'), findsNothing);
      expect(find.byKey(const Key('viewer-image')), findsOneWidget);
      expect(gateway.hdThumbnailCalls.length, 2);
      expect(fixture.closeCalls, isEmpty);
    });

    testWidgets('致命兜底的「返回素材库」触发 onClose', (WidgetTester tester) async {
      final FakeViewerGateway gateway = _gateway();
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
        imageBuilder: testImageViewerBuilder(
          failingPaths: <String>{'/hd/1.jpg', 'C:/media/1.jpg'},
        ),
      );
      expect(find.text('当前素材暂时无法显示'), findsOneWidget);
      await tester.tap(find.text('返回素材库'));
      await tester.pump();
      expect(fixture.closeCalls.length, 1);
    });

    testWidgets('素材加载 NOT_FOUND 按 code 显示文案，重试可恢复', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = FakeViewerGateway();
      gateway.getAssetErrors[1] = const BridgeFailure(
        code: TeaErrorCodes.notFound,
        message: 'gone',
      );
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
      );
      expect(find.byKey(const Key('viewer-load-error')), findsOneWidget);
      expect(find.text('无法打开当前素材'), findsOneWidget);
      expect(find.text('素材不存在或已被删除'), findsOneWidget);

      gateway.assets[1] = testImageAsset(1);
      gateway.getAssetErrors.remove(1);
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('viewer-load-error')), findsNothing);
      expect(find.byKey(const Key('viewer-image')), findsOneWidget);
      expect(fixture.closeCalls, isEmpty);

      await tester.tap(findViewerTooltip('返回素材库'));
      await tester.pump();
      expect(fixture.closeCalls.length, 1);
    });

    testWidgets('素材加载其它错误显示通用失败文案', (WidgetTester tester) async {
      final FakeViewerGateway gateway = FakeViewerGateway();
      gateway.getAssetErrors[1] = const BridgeFailure(
        code: TeaErrorCodes.internal,
        message: 'disk fail',
      );
      await pumpViewer(tester, gateway: gateway);
      expect(find.byKey(const Key('viewer-load-error')), findsOneWidget);
      expect(find.text('加载素材失败：disk fail'), findsOneWidget);
    });
  });
}
