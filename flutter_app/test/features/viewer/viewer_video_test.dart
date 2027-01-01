import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/contracts/platform_capabilities.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/features/viewer/viewer.dart';

import '../../helpers/fake_bridge_client.dart';
import 'viewer_test_support.dart';

FakeViewerGateway _videoGateway() {
  return FakeViewerGateway()
    ..assets[1] = testVideoAsset(1, fileName: 'v1.mp4')
    ..assets[2] = testVideoAsset(2, fileName: 'v2.mp4');
}

FakeViewerVideoEngine Function() _failFirstEngine(String message) {
  bool first = true;
  return () {
    if (first) {
      first = false;
      return FakeViewerVideoEngine(openErrorMessage: message);
    }
    return FakeViewerVideoEngine();
  };
}

Future<void> _focusVideo(WidgetTester tester) async {
  final BuildContext context = tester.element(
    find.byKey(const Key('viewer-video-player')),
  );
  Focus.of(context).requestFocus();
  await tester.pump();
}

String? _timeText(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('viewer-video-time'))).data;

void main() {
  group('F-02 视频播放', () {
    testWidgets('打开原文件并自动播放请求；控件初始显示播放按钮、时长与音量', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _videoGateway();
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
      );

      expect(fixture.engines.length, 1);
      final FakeViewerVideoEngine engine = fixture.engines.single;
      expect(engine.openCalls.length, 1);
      expect(engine.openCalls.single.path, 'C:/media/1.mp4');
      expect(engine.openCalls.single.play, isTrue);
      expect(engine.state.initialized, isTrue);

      expect(find.byKey(const Key('viewer-video-player')), findsOneWidget);
      expect(find.byKey(const Key('viewer-video-controls')), findsOneWidget);
      expect(find.text('0:00 / 2:00'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('viewer-video-rate'))).data,
        '1x',
      );
      expect(
        tester
            .widget<Slider>(find.byKey(const Key('viewer-video-progress')))
            .value,
        0,
      );
      expect(
        tester
            .widget<Slider>(find.byKey(const Key('viewer-video-volume')))
            .value,
        1,
      );
      expect(
        tester
            .widget<ViewerIconButton>(
              find.byKey(const Key('viewer-video-play')),
            )
            .label,
        '播放',
      );

      // 点击播放 → 暂停按钮；再点暂停 → 播放按钮
      await tester.tap(find.byKey(const Key('viewer-video-play')));
      await tester.pump();
      expect(engine.state.playing, isTrue);
      expect(engine.operations, contains('play'));
      expect(
        tester
            .widget<ViewerIconButton>(
              find.byKey(const Key('viewer-video-play')),
            )
            .label,
        '暂停',
      );

      await tester.tap(find.byKey(const Key('viewer-video-play')));
      await tester.pump();
      expect(engine.state.playing, isFalse);
      expect(engine.operations, contains('pause'));
      expect(
        tester
            .widget<ViewerIconButton>(
              find.byKey(const Key('viewer-video-play')),
            )
            .label,
        '播放',
      );
    });

    testWidgets('播放中控件 1800ms 自动隐藏；指针悬停后重新显示', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _videoGateway();
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
        engineFactory: () => FakeViewerVideoEngine(autoPlay: true),
      );
      final FakeViewerVideoEngine engine = fixture.engines.single;
      expect(engine.state.playing, isTrue);
      expect(find.byKey(const Key('viewer-video-controls')), findsOneWidget);

      // 播放中控件在 1800ms 无交互后自动隐藏
      await tester.pump(const Duration(milliseconds: 1801));
      expect(find.byKey(const Key('viewer-video-controls')), findsNothing);

      // 指针在画面上移动 → 控件重新出现（仍播放，隐藏计时重新开始）
      final TestPointer mouse = TestPointer(3, PointerDeviceKind.mouse);
      final Rect player = tester.getRect(
        find.byKey(const Key('viewer-video-player')),
      );
      await tester.sendEventToBinding(
        mouse.hover(player.topLeft + const Offset(4, 4)),
      );
      await tester.pump();
      await tester.sendEventToBinding(mouse.hover(player.center));
      await tester.pump();
      expect(find.byKey(const Key('viewer-video-controls')), findsOneWidget);

      // 暂停以取消隐藏计时，避免测试结束时残留定时器
      await tester.tap(find.byKey(const Key('viewer-video-play')));
      await tester.pump();
      expect(engine.state.playing, isFalse);
    });

    testWidgets('焦点在播放器内：Space / K 播放暂停、M 静音、← / → 跳 5 秒并夹紧', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _videoGateway();
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
      );
      final FakeViewerVideoEngine engine = fixture.engines.single;
      await _focusVideo(tester);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(engine.state.playing, isTrue);
      expect(engine.operations.last, 'play');

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(engine.state.playing, isFalse);
      expect(engine.operations.last, 'pause');

      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.pump();
      expect(engine.state.playing, isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.pump();
      expect(engine.state.playing, isFalse);

      // → 从 0 跳到 5 秒；← 回到 0；再 ← 夹紧在 0
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(engine.seeks.last, const Duration(seconds: 5));
      expect(engine.state.position, const Duration(seconds: 5));
      expect(_timeText(tester), '0:05 / 2:00');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(engine.seeks.last, Duration.zero);
      expect(_timeText(tester), '0:00 / 2:00');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(engine.seeks.last, Duration.zero);

      // 接近结尾时 → 夹紧到视频时长
      engine.setPlayback(
        const ViewerVideoPlaybackState(
          initialized: true,
          duration: Duration(minutes: 2),
          position: Duration(seconds: 118),
          muted: true,
          volume: 1,
          rate: 1,
        ),
      );
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(engine.seeks.last, const Duration(minutes: 2));
      expect(_timeText(tester), '2:00 / 2:00');

      // M 切换静音（初始静音 → 取消 → 再静音）
      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      await tester.pump();
      expect(engine.mutedCalls.last, isFalse);
      expect(engine.state.muted, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
      await tester.pump();
      expect(engine.mutedCalls.last, isTrue);
      expect(engine.state.muted, isTrue);
    });

    testWidgets('控件按钮：±5 秒、静音、音量滑块与倍速菜单', (WidgetTester tester) async {
      final FakeViewerGateway gateway = _videoGateway();
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
      );
      final FakeViewerVideoEngine engine = fixture.engines.single;

      await tester.tap(findViewerTooltip('前进 5 秒'));
      await tester.pump();
      expect(engine.seeks.last, const Duration(seconds: 5));
      expect(_timeText(tester), '0:05 / 2:00');

      await tester.tap(findViewerTooltip('后退 5 秒'));
      await tester.pump();
      expect(engine.seeks.last, Duration.zero);
      expect(_timeText(tester), '0:00 / 2:00');

      // 静音按钮标签随状态切换
      expect(findViewerTooltip('取消静音'), findsOneWidget);
      await tester.tap(findViewerTooltip('取消静音'));
      await tester.pump();
      expect(engine.mutedCalls.last, isFalse);
      expect(engine.state.muted, isFalse);
      expect(findViewerTooltip('静音'), findsOneWidget);

      // 音量滑块：点击左侧 25% 位置降低音量
      final Rect volumeRect = tester.getRect(
        find.byKey(const Key('viewer-video-volume')),
      );
      await tester.tapAt(
        Offset(volumeRect.left + volumeRect.width * 0.25, volumeRect.center.dy),
      );
      await tester.pump();
      expect(engine.volumes, isNotEmpty);
      expect(engine.state.volume, lessThan(1));

      // 倍速菜单：选择 1.5x
      await tester.tap(find.byKey(const Key('viewer-video-rate')));
      await tester.pumpAndSettle();
      expect(find.text('0.5x'), findsOneWidget);
      expect(find.text('1.5x'), findsOneWidget);
      expect(find.text('2x'), findsOneWidget);
      await tester.tap(find.text('1.5x'));
      await tester.pumpAndSettle();
      expect(engine.rates, isNotEmpty);
      expect(engine.rates.last, 1.5);
      expect(engine.state.rate, 1.5);
      expect(
        tester.widget<Text>(find.byKey(const Key('viewer-video-rate'))).data,
        '1.5x',
      );
    });

    testWidgets('加载中与缓冲中遮罩：未初始化显示加载中，缓冲显示缓冲中', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _videoGateway();
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
        engineFactory: () => FakeViewerVideoEngine(autoInitialize: false),
      );
      final FakeViewerVideoEngine engine = fixture.engines.single;

      expect(find.byKey(const Key('viewer-video-loading')), findsOneWidget);
      expect(find.text('加载中…'), findsOneWidget);
      expect(_timeText(tester), '0:00 / --:--');
      expect(
        tester
            .widget<Slider>(find.byKey(const Key('viewer-video-progress')))
            .onChanged,
        isNull,
      );

      engine.setPlayback(
        const ViewerVideoPlaybackState(
          initialized: true,
          buffering: true,
          duration: Duration(minutes: 2),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('viewer-video-loading')), findsNothing);
      expect(find.byKey(const Key('viewer-video-buffering')), findsOneWidget);
      expect(find.text('缓冲中…'), findsOneWidget);

      engine.setPlayback(
        const ViewerVideoPlaybackState(
          initialized: true,
          duration: Duration(minutes: 2),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('viewer-video-buffering')), findsNothing);
      expect(find.byKey(const Key('viewer-video-controls')), findsOneWidget);
      expect(_timeText(tester), '0:00 / 2:00');
    });

    testWidgets('原文件解码失败时按 Windows 平台能力请求 H.264/MP4 代理并切换播放源', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _videoGateway();
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
        os: 'windows',
        preferredVideoProxy: 'h264_mp4',
        engineFactory: _failFirstEngine('libmpv 无法解码原文件'),
      );

      expect(fixture.engines.length, 2);
      expect(fixture.engines[0].openedPaths, <String>['C:/media/1.mp4']);
      expect(fixture.engines[0].disposed, isTrue);
      expect(
        fixture.engines[1].openedPaths,
        <String>['/proxy/1-h264_mp4.mp4'],
      );
      expect(gateway.ensureProxyCalls.length, 1);
      expect(gateway.ensureProxyCalls.single.assetId, 1);
      expect(gateway.ensureProxyCalls.single.variant, 'h264_mp4');
      expect(find.byKey(const Key('viewer-proxy-overlay')), findsNothing);
      expect(find.byKey(const Key('viewer-video-player')), findsOneWidget);
      expect(fixture.engines[1].state.initialized, isTrue);
      expect(fixture.engines[1].state.error, isNull);
    });

    testWidgets('Linux 平台能力选择 VP8/WebM 代理变体并切换到 .webm 代理文件', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _videoGateway();
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
        os: 'linux',
        preferredVideoProxy: 'vp8_webm',
        engineFactory: _failFirstEngine('libmpv 无法解码原文件'),
      );

      expect(fixture.engines.length, 2);
      expect(
        fixture.engines[1].openedPaths,
        <String>['/proxy/1-vp8_webm.webm'],
      );
      expect(gateway.ensureProxyCalls.single.variant, 'vp8_webm');
      expect(find.byKey(const Key('viewer-proxy-error')), findsNothing);
    });

    testWidgets('代理生成失败显示错误与重试；重试成功后切换到代理文件', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _videoGateway();
      gateway.onEnsureProxy = (int assetId, String variant) => ViewerVideoProxy(
        assetId: assetId,
        variant: variant,
        status: 'failed',
        error: '转码失败',
      );
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
        engineFactory: _failFirstEngine('解码失败'),
      );

      expect(fixture.engines.length, 1);
      expect(gateway.ensureProxyCalls.length, 1);
      expect(find.byKey(const Key('viewer-proxy-error')), findsOneWidget);
      expect(find.text('转码失败'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);

      gateway.onEnsureProxy = (int assetId, String variant) => ViewerVideoProxy(
        assetId: assetId,
        variant: variant,
        status: 'ready',
        path: '/proxy/ready.mp4',
      );
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();

      expect(gateway.ensureProxyCalls.length, 2);
      expect(fixture.engines.length, 2);
      expect(fixture.engines[1].openedPaths, <String>['/proxy/ready.mp4']);
      expect(find.byKey(const Key('viewer-proxy-error')), findsNothing);
    });

    testWidgets('代理失败且后端未给出原因时显示默认提示', (WidgetTester tester) async {
      final FakeViewerGateway gateway = _videoGateway();
      gateway.onEnsureProxy = (int assetId, String variant) => ViewerVideoProxy(
        assetId: assetId,
        variant: variant,
        status: 'failed',
      );
      await pumpViewer(
        tester,
        gateway: gateway,
        engineFactory: _failFirstEngine('解码失败'),
      );
      expect(find.byKey(const Key('viewer-proxy-error')), findsOneWidget);
      expect(find.text('视频编码不兼容，且没有可用的兼容代理'), findsOneWidget);
    });

    testWidgets('代理能力不支持（UNSUPPORTED）显示平台不支持提示', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _videoGateway();
      gateway.ensureProxyError = const BridgeFailure(
        code: TeaErrorCodes.unsupported,
        message: 'proxying disabled',
      );
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
        engineFactory: _failFirstEngine('解码失败'),
      );
      expect(fixture.engines.length, 1);
      expect(find.byKey(const Key('viewer-proxy-error')), findsOneWidget);
      expect(find.text('当前平台不支持生成视频代理'), findsOneWidget);
    });

    testWidgets('代理请求被取消（CANCELLED）时复位并保留引擎错误遮罩', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _videoGateway();
      gateway.ensureProxyError = const BridgeFailure(
        code: TeaErrorCodes.cancelled,
        message: 'cancelled by backend',
      );
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
        engineFactory: _failFirstEngine('解码失败'),
      );
      expect(fixture.engines.length, 1);
      expect(find.byKey(const Key('viewer-proxy-error')), findsNothing);
      expect(find.byKey(const Key('viewer-video-error')), findsOneWidget);
      expect(find.text('无法播放该视频'), findsOneWidget);
      expect(find.text('解码失败'), findsOneWidget);
    });

    testWidgets('生成代理中点击取消：调用 cancelVideoProxy 并显示已取消，迟到的代理结果不覆盖', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _videoGateway();
      final Completer<ViewerVideoProxy> pending =
          Completer<ViewerVideoProxy>();
      gateway.onEnsureProxy = (int assetId, String variant) => pending.future;
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
        engineFactory: _failFirstEngine('解码失败'),
      );

      expect(find.byKey(const Key('viewer-proxy-overlay')), findsOneWidget);
      expect(find.text('正在生成兼容代理…'), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pump();
      expect(gateway.cancelProxyCalls.length, 1);
      expect(gateway.cancelProxyCalls.single.assetId, 1);
      expect(gateway.cancelProxyCalls.single.variant, 'h264_mp4');
      expect(find.byKey(const Key('viewer-proxy-overlay')), findsNothing);
      expect(find.byKey(const Key('viewer-proxy-error')), findsOneWidget);
      expect(find.text('已取消生成代理'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);

      // 取消后后台仍返回 ready：不得覆盖取消状态或切换播放源
      pending.complete(
        const ViewerVideoProxy(
          assetId: 1,
          variant: 'h264_mp4',
          status: 'ready',
          path: '/proxy/late.mp4',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('已取消生成代理'), findsOneWidget);
      expect(find.byKey(const Key('viewer-proxy-error')), findsOneWidget);
      expect(fixture.engines.length, 1);
      expect(fixture.engines.single.openedPaths, <String>['C:/media/1.mp4']);
    });
  });

  group('平台能力 → 代理变体映射', () {
    test('Windows 偏好 h264_mp4，Linux 偏好 vp8_webm，macOS 按能力字段映射', () {
      final PlatformCapabilities windows = PlatformCapabilities.fromBridgeJson(
        FakeBridgeClient.defaultPlatformCapabilities(
          os: 'windows',
          preferredVideoProxy: 'h264_mp4',
        ),
      );
      final PlatformCapabilities linux = PlatformCapabilities.fromBridgeJson(
        FakeBridgeClient.defaultPlatformCapabilities(
          os: 'linux',
          preferredVideoProxy: 'vp8_webm',
        ),
      );
      final PlatformCapabilities macos = PlatformCapabilities.fromBridgeJson(
        FakeBridgeClient.defaultPlatformCapabilities(
          os: 'macos',
          preferredVideoProxy: 'h264_mp4',
        ),
      );

      expect(viewerProxyVariantFor(windows), 'h264_mp4');
      expect(viewerProxyVariantFor(linux), 'vp8_webm');
      expect(viewerProxyVariantFor(macos), 'h264_mp4');
      expect(windows.preferredVideoProxy, VideoProxyVariant.h264Mp4);
      expect(linux.preferredVideoProxy, VideoProxyVariant.vp8Webm);

      final PlatformCapabilities macVp8 = PlatformCapabilities.fromBridgeJson(
        FakeBridgeClient.defaultPlatformCapabilities(
          os: 'macos',
          preferredVideoProxy: 'vp8_webm',
        ),
      );
      expect(viewerProxyVariantFor(macVp8), 'vp8_webm');
    });
  });
}
