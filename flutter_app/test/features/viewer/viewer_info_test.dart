import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/features/viewer/viewer.dart';

import 'viewer_test_support.dart';

Future<void> _openTab(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(Key(key)));
  await tester.pump();
}

void main() {
  group('F-11 / F-06 信息侧栏', () {
    testWidgets('图片默认图片分页；通用页文件 / 位置行；视频页不适用；JSON 折叠展开', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = FakeViewerGateway()
        ..assets[1] = testImageAsset(
          1,
          fileName: '海景.jpg',
          width: 4000,
          height: 3000,
          camera: 'Sony A7',
          lens: 'FE 24-70mm',
          focal: 35.0,
          aperture: 2.8,
          shutter: '1/250',
          iso: 100,
          colorSpace: 'sRGB',
          takenAt: DateTime(2025, 5, 1, 10, 30).millisecondsSinceEpoch,
          latitude: 31.230416,
          longitude: 121.473701,
          mediaMetadataJson: '{"camera":"Sony A7","iso":100}',
        );
      await pumpViewer(tester, gateway: gateway);

      expect(find.byKey(const Key('viewer-sidebar')), findsOneWidget);
      // 默认图片分页
      expect(find.text('4000×3000'), findsOneWidget);
      expect(find.text('Sony A7'), findsOneWidget);
      expect(find.text('FE 24-70mm'), findsOneWidget);
      expect(find.text('35.0mm'), findsOneWidget);
      expect(find.text('f/2.8'), findsOneWidget);
      expect(find.text('1/250s'), findsOneWidget);
      expect(find.text('100'), findsOneWidget);
      expect(find.text('sRGB'), findsOneWidget);
      expect(find.text('2025-05-01 10:30'), findsOneWidget);
      expect(find.byKey(const Key('viewer-meta-filename')), findsNothing);

      // 通用分页：文件名、文件大小、位置行
      await _openTab(tester, 'viewer-info-tab-general');
      expect(find.byKey(const Key('viewer-meta-filename')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('viewer-meta-filename')),
          matching: find.text('海景.jpg'),
        ),
        findsOneWidget,
      );
      expect(find.text('2.0 MB'), findsOneWidget);
      expect(find.byKey(const Key('viewer-meta-location')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('viewer-meta-location')),
          matching: find.text('31.230416, 121.473701'),
        ),
        findsOneWidget,
      );
      expect(find.text('已读取'), findsOneWidget);

      // 视频分页：图片素材不适用
      await _openTab(tester, 'viewer-info-tab-video');
      expect(find.text('此素材为图片，视频属性不适用。'), findsOneWidget);
      expect(find.text('4000×3000'), findsNothing);

      // 回到图片分页
      await _openTab(tester, 'viewer-info-tab-image');
      expect(find.text('4000×3000'), findsOneWidget);

      // 原始 JSON 折叠 / 展开
      expect(find.byType(SelectableText), findsNothing);
      final Finder disclosure = find.text('更多媒体元数据（原始 JSON）');
      expect(disclosure, findsOneWidget);
      await tester.ensureVisible(disclosure);
      await tester.pump();
      await tester.tap(disclosure);
      await tester.pump();
      expect(find.byType(SelectableText), findsOneWidget);
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        '{"camera":"Sony A7","iso":100}',
      );
      await tester.ensureVisible(disclosure);
      await tester.pump();
      await tester.tap(disclosure);
      await tester.pump();
      expect(find.byType(SelectableText), findsNothing);
    });

    testWidgets('无经纬度时不显示位置行', (WidgetTester tester) async {
      final FakeViewerGateway gateway = FakeViewerGateway()
        ..assets[1] = testImageAsset(1, fileName: 'noloc.jpg');
      await pumpViewer(tester, gateway: gateway);
      await _openTab(tester, 'viewer-info-tab-general');
      expect(find.byKey(const Key('viewer-meta-filename')), findsOneWidget);
      expect(find.byKey(const Key('viewer-meta-location')), findsNothing);
      expect(find.text('位置'), findsNothing);
    });

    testWidgets('重新读取：成功刷新字段并提示；失败显示错误消息', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = FakeViewerGateway()
        ..assets[1] = testImageAsset(
          1,
          fileName: 'a.jpg',
          camera: '旧相机',
          width: 4000,
          height: 3000,
        )
        ..rescanResults[1] = testImageAsset(
          1,
          fileName: 'a.jpg',
          camera: '新相机',
          width: 8000,
          height: 6000,
        );
      await pumpViewer(tester, gateway: gateway);
      expect(find.text('旧相机'), findsOneWidget);
      expect(find.text('4000×3000'), findsOneWidget);

      await tester.tap(find.byKey(const Key('viewer-info-rescan')));
      await tester.pumpAndSettle();
      expect(gateway.rescanCalls, <int>[1]);
      expect(find.byKey(const Key('viewer-info-rescan-message')), findsOneWidget);
      expect(find.text('已重新读取媒体属性'), findsOneWidget);
      expect(find.text('新相机'), findsOneWidget);
      expect(find.text('8000×6000'), findsOneWidget);

      gateway.rescanError = const BridgeFailure(
        code: TeaErrorCodes.internal,
        message: '读取失败',
      );
      await tester.tap(find.byKey(const Key('viewer-info-rescan')));
      await tester.pumpAndSettle();
      expect(gateway.rescanCalls, <int>[1, 1]);
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('viewer-info-rescan-message')),
            )
            .data,
        '读取失败',
      );
      expect(find.text('新相机'), findsOneWidget);
    });

    testWidgets('重新读取进行中：按钮禁用并显示“读取中…”，完成后恢复', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = FakeViewerGateway()
        ..assets[1] = testImageAsset(1, fileName: 'a.jpg', camera: '旧相机');
      final Completer<ViewerAsset> pending = Completer<ViewerAsset>();
      gateway.onRescan = (int assetId) => pending.future;
      await pumpViewer(tester, gateway: gateway);

      await tester.tap(find.byKey(const Key('viewer-info-rescan')));
      await tester.pump();
      expect(find.text('读取中…'), findsOneWidget);
      expect(find.text('重新读取'), findsNothing);
      expect(gateway.rescanCalls, <int>[1]);

      // 读取中再次点击不会重复发起
      await tester.tap(find.byKey(const Key('viewer-info-rescan')));
      await tester.pump();
      expect(gateway.rescanCalls, <int>[1]);

      pending.complete(
        testImageAsset(1, fileName: 'a.jpg', camera: '新相机'),
      );
      await tester.pumpAndSettle();
      expect(find.text('读取中…'), findsNothing);
      expect(find.text('重新读取'), findsOneWidget);
      expect(find.text('新相机'), findsOneWidget);
      expect(find.text('已重新读取媒体属性'), findsOneWidget);
    });

    testWidgets('视频默认视频分页：视频属性、探测失败提示、图片页不适用、通用页状态', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = FakeViewerGateway()
        ..assets[1] = testVideoAsset(
          1,
          fileName: 'v.mp4',
          width: 3840,
          height: 2160,
          durationMs: 65000,
          videoCodec: 'hevc',
          audioCodec: 'opus',
          containerFormat: 'mkv',
          videoProfile: 'Main 10',
          pixelFormat: 'yuv420p10le',
          frameRate: 59.94,
          videoBitRate: 8000000,
          colorRange: 'tv',
          colorSpace: 'bt2020',
          colorTransfer: 'pq',
          colorPrimaries: 'bt2020',
          audioSampleRate: 44100,
          audioChannels: 6,
          audioLayout: '5.1',
          metadataError: 'ffprobe failed',
        );
      await pumpViewer(tester, gateway: gateway);

      // 默认视频分页
      expect(find.text('3840×2160'), findsOneWidget);
      expect(find.text('1:05'), findsOneWidget);
      expect(find.text('mkv'), findsOneWidget);
      expect(find.text('hevc'), findsOneWidget);
      expect(find.text('Main 10'), findsOneWidget);
      expect(find.text('59.94 fps'), findsOneWidget);
      expect(find.text('8.00 Mbps'), findsOneWidget);
      expect(find.text('44.1 kHz'), findsOneWidget);
      expect(find.text('5.1'), findsOneWidget);
      expect(find.text('媒体探测失败，某些字段可能缺失。'), findsOneWidget);
      expect(find.byKey(const Key('viewer-meta-filename')), findsNothing);

      // 图片分页：视频素材不适用
      await _openTab(tester, 'viewer-info-tab-image');
      expect(find.text('此素材为视频，图片属性不适用。'), findsOneWidget);
      expect(find.text('3840×2160'), findsNothing);

      // 通用分页：文件名和探测失败状态
      await _openTab(tester, 'viewer-info-tab-general');
      expect(
        find.descendant(
          of: find.byKey(const Key('viewer-meta-filename')),
          matching: find.text('v.mp4'),
        ),
        findsOneWidget,
      );
      expect(find.text('读取失败'), findsOneWidget);
      expect(find.text('更多媒体元数据（原始 JSON）'), findsNothing);
    });
  });
}
