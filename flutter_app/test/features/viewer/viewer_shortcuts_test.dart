import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/features/viewer/viewer.dart';

import '../../helpers/pump_tea_app.dart';
import 'viewer_test_support.dart';

FakeViewerGateway _imageGateway() {
  return FakeViewerGateway()
    ..assets[1] = testImageAsset(1, fileName: 'a.jpg')
    ..assets[2] = testImageAsset(2, fileName: 'b.jpg')
    ..assets[3] = testImageAsset(3, fileName: 'c.jpg')
    ..pageItems.addAll(<ViewerAsset>[
      testImageAsset(1, fileName: 'a.jpg'),
      testImageAsset(2, fileName: 'b.jpg'),
      testImageAsset(3, fileName: 'c.jpg'),
    ]);
}

bool _starSelected(WidgetTester tester, int star) {
  return tester
      .widget<ViewerIconButton>(find.byKey(Key('viewer-star-$star')))
      .selected;
}

bool _favoriteSelected(WidgetTester tester) {
  return tester
      .widget<ViewerIconButton>(find.byKey(const Key('viewer-favorite')))
      .selected;
}

void main() {
  group('F-05 评级快捷键与失败回滚', () {
    testWidgets('1–5 写入评级：乐观更新并调用 setRating([id], value)', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _imageGateway();
      await pumpViewer(tester, gateway: gateway);
      expect(_starSelected(tester, 1), isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
      await tester.pumpAndSettle();

      expect(gateway.setRatingCalls.length, 1);
      expect(gateway.setRatingCalls.single.ids, <int>[1]);
      expect(gateway.setRatingCalls.single.rating, 3);
      expect(_starSelected(tester, 3), isTrue);
      expect(_starSelected(tester, 4), isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
      await tester.pumpAndSettle();
      expect(gateway.setRatingCalls.last.rating, 5);
      expect(_starSelected(tester, 5), isTrue);

      // 0 清除评级
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.pumpAndSettle();
      expect(gateway.setRatingCalls.last.rating, 0);
      expect(_starSelected(tester, 1), isFalse);
    });

    testWidgets('评级写入失败回滚到之前值并播报错误', (WidgetTester tester) async {
      final FakeViewerGateway gateway = _imageGateway();
      gateway.assets[1] = testImageAsset(1, fileName: 'a.jpg', rating: 2);
      gateway.setRatingError = const BridgeFailure(
        code: TeaErrorCodes.internal,
        message: 'database busy',
      );
      await pumpViewer(tester, gateway: gateway);
      expect(_starSelected(tester, 2), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
      await tester.pumpAndSettle();

      expect(gateway.setRatingCalls.single.rating, 4);
      // 回滚：仍为 2 星
      expect(_starSelected(tester, 2), isTrue);
      expect(_starSelected(tester, 4), isFalse);
      expect(find.byKey(const Key('viewer-rating-error')), findsOneWidget);
      expect(
        find.text('评级/收藏没有保存：database busy'),
        findsOneWidget,
      );
    });

    testWidgets('F 切换收藏：true / false 往返并更新按钮状态', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _imageGateway();
      await pumpViewer(tester, gateway: gateway);
      expect(_favoriteSelected(tester), isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pumpAndSettle();
      expect(gateway.setFavoriteCalls.length, 1);
      expect(gateway.setFavoriteCalls.single.ids, <int>[1]);
      expect(gateway.setFavoriteCalls.single.favorite, isTrue);
      expect(_favoriteSelected(tester), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pumpAndSettle();
      expect(gateway.setFavoriteCalls.length, 2);
      expect(gateway.setFavoriteCalls.last.favorite, isFalse);
      expect(_favoriteSelected(tester), isFalse);
    });

    testWidgets('收藏写入失败回滚并播报错误', (WidgetTester tester) async {
      final FakeViewerGateway gateway = _imageGateway();
      gateway.setFavoriteError = const BridgeFailure(
        code: TeaErrorCodes.internal,
        message: 'write failed',
      );
      await pumpViewer(tester, gateway: gateway);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pumpAndSettle();

      expect(_favoriteSelected(tester), isFalse);
      expect(find.byKey(const Key('viewer-rating-error')), findsOneWidget);
      expect(find.text('评级/收藏没有保存：write failed'), findsOneWidget);
    });

    testWidgets('点击属性栏星标与收藏按钮走同一写入路径；点当前星清零', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _imageGateway();
      await pumpViewer(tester, gateway: gateway);

      await tester.tap(find.byKey(const Key('viewer-star-4')));
      await tester.pumpAndSettle();
      expect(gateway.setRatingCalls.single.rating, 4);
      expect(_starSelected(tester, 4), isTrue);

      // 再点当前星 → 清除为 0
      await tester.tap(find.byKey(const Key('viewer-star-4')));
      await tester.pumpAndSettle();
      expect(gateway.setRatingCalls.last.rating, 0);
      expect(_starSelected(tester, 1), isFalse);

      await tester.tap(find.byKey(const Key('viewer-favorite')));
      await tester.pumpAndSettle();
      expect(gateway.setFavoriteCalls.single.favorite, isTrue);
      expect(_favoriteSelected(tester), isTrue);
    });

    testWidgets('带修饰键或数字 6 不触发评级', (WidgetTester tester) async {
      final FakeViewerGateway gateway = _imageGateway();
      await pumpViewer(tester, gateway: gateway);

      await tester.sendKeyEvent(LogicalKeyboardKey.digit6);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();

      expect(gateway.setRatingCalls, isEmpty);
    });
  });

  group('快捷键与焦点隔离', () {
    testWidgets('←/→ 在顺序列表中切换素材并夹紧边界', (WidgetTester tester) async {
      final FakeViewerGateway gateway = _imageGateway();
      await pumpViewer(
        tester,
        gateway: gateway,
        request: const ViewerOpenRequest(
          assetId: 2,
          orderedAssetIds: <int>[1, 2, 3],
        ),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('viewer-toolbar-filename'))).data,
        'b.jpg',
      );
      expect(find.text('2 / 3'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('viewer-toolbar-filename'))).data,
        'c.jpg',
      );
      expect(find.text('3 / 3'), findsOneWidget);

      // 到末尾继续 → 夹紧，不环绕、不请求其它素材
      final int callsBefore = gateway.getAssetCalls.length;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(gateway.getAssetCalls.length, callsBefore);
      expect(
        tester.widget<Text>(find.byKey(const Key('viewer-toolbar-filename'))).data,
        'c.jpg',
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('viewer-toolbar-filename'))).data,
        'a.jpg',
      );
      expect(find.text('1 / 3'), findsOneWidget);

      // 到开头继续 → 夹紧
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('viewer-toolbar-filename'))).data,
        'a.jpg',
      );
    });

    testWidgets('未带顺序列表时通过 listAssets(limit:200) 装载胶片条与总数', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _imageGateway();
      gateway.pageTotal = 10;
      await pumpViewer(
        tester,
        gateway: gateway,
        request: const ViewerOpenRequest(assetId: 2),
      );

      expect(gateway.listAssetsCalls.length, 1);
      expect(gateway.listAssetsCalls.single.offset, 0);
      expect(gateway.listAssetsCalls.single.limit, 200);
      expect(find.text('2 / 10'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(find.text('3 / 10'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('viewer-toolbar-filename'))).data,
        'c.jpg',
      );
    });

    testWidgets('Esc 首次退出沉浸、再次关闭查看器', (WidgetTester tester) async {
      final FakeViewerGateway gateway = _imageGateway();
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
      );
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byKey(const Key('viewer-root'))),
      );

      await tester.tap(findViewerTooltip('全屏浏览'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('viewer-toolbar')), findsNothing);
      expect(container.read(viewerImmersiveProvider), isTrue);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(fixture.closeCalls, isEmpty);
      expect(container.read(viewerImmersiveProvider), isFalse);
      expect(find.byKey(const Key('viewer-toolbar')), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(fixture.closeCalls.length, 1);
      expect(container.read(viewerImmersiveProvider), isFalse);
    });

    testWidgets('工具栏返回素材库 / 关闭查看器按钮都触发 onClose', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _imageGateway();
      final ViewerFixture fixture = await pumpViewer(tester, gateway: gateway);

      await tester.tap(findViewerTooltip('返回素材库'));
      await tester.pumpAndSettle();
      expect(fixture.closeCalls.length, 1);

      await tester.tap(findViewerTooltip('关闭查看器'));
      await tester.pumpAndSettle();
      expect(fixture.closeCalls.length, 2);
    });

    testWidgets('视频播放器聚焦时屏蔽评级 / 收藏 / 切张快捷键', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = FakeViewerGateway()
        ..assets[1] = testVideoAsset(1, fileName: 'v1.mp4')
        ..assets[2] = testVideoAsset(2, fileName: 'v2.mp4');
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
        request: const ViewerOpenRequest(
          assetId: 1,
          orderedAssetIds: <int>[1, 2],
        ),
      );
      expect(find.byKey(const Key('viewer-video-player')), findsOneWidget);

      final BuildContext videoContext = tester.element(
        find.byKey(const Key('viewer-video-player')),
      );
      Focus.of(videoContext).requestFocus();
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();

      expect(gateway.setRatingCalls, isEmpty);
      expect(gateway.setFavoriteCalls, isEmpty);
      // 焦点在播放器内：←/→ 用于跳 5 秒，而不是切换素材
      expect(
        tester.widget<Text>(find.byKey(const Key('viewer-toolbar-filename'))).data,
        'v1.mp4',
      );
      expect(find.text('1 / 2'), findsOneWidget);
      expect(fixture.engines.single.seeks, isNotEmpty);

      // 焦点在播放器内：F 切换沉浸，而不是收藏
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.pumpAndSettle();
      expect(gateway.setFavoriteCalls, isEmpty);
      expect(find.byKey(const Key('viewer-toolbar')), findsNothing);

      // Esc 仍由查看器处理：退出沉浸，工具栏恢复且素材未被切换
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('viewer-toolbar')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('viewer-toolbar-filename'))).data,
        'v1.mp4',
      );
      expect(find.text('1 / 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('视频播放器聚焦时 Space / K 播放暂停，且不触发查看器快捷键', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = FakeViewerGateway()
        ..assets[1] = testVideoAsset(1, fileName: 'v1.mp4');
      final ViewerFixture fixture = await pumpViewer(
        tester,
        gateway: gateway,
      );
      final FakeViewerVideoEngine engine = fixture.engines.single;
      final BuildContext videoContext = tester.element(
        find.byKey(const Key('viewer-video-player')),
      );
      Focus.of(videoContext).requestFocus();
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(engine.operations.contains('play'), isTrue);

      // 播放中暂停，避免自动隐藏计时器悬挂
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(engine.operations.contains('pause'), isTrue);
      expect(find.byKey(const Key('viewer-video-play')), findsOneWidget);
      expect(gateway.setRatingCalls, isEmpty);
    });

    testWidgets('标签搜索框聚焦时数字按键不触发评级', (WidgetTester tester) async {
      final FakeViewerGateway gateway = _imageGateway();
      gateway.tags.add(testTag(11, '城市', facetKey: 'scene'));
      gateway.facets.add(testFacet('scene', '场景'));
      await pumpViewer(tester, gateway: gateway);

      await tester.tap(findViewerTooltip('添加标签'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '3');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.digit3);
      await tester.pumpAndSettle();

      expect(gateway.setRatingCalls, isEmpty);
      expect(find.text('添加标签'), findsWidgets);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
    });

    testWidgets('查看器打开时底部导航等宿主内容被卸载（ViewerHost 默认页）', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _imageGateway();
      await pumpTeaPage(
        tester,
        page: Consumer(
          builder: (BuildContext context, WidgetRef ref, Widget? child) {
            return Column(
              children: <Widget>[
                const Expanded(
                  child: ViewerHost(
                    child: Column(
                      key: Key('app-body'),
                      children: <Widget>[
                        Text('library-page'),
                        Text('bottom-nav', key: Key('bottom-nav')),
                      ],
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    ref.read(viewerOpenRequestProvider.notifier).open(assetId: 1);
                  },
                  child: const Text('open-viewer'),
                ),
              ],
            );
          },
        ),
        overrides: <Override>[
          viewerGatewayProvider.overrideWithValue(gateway),
          viewerImageBuilderProvider.overrideWithValue(testImageViewerBuilder()),
          viewerVideoEngineFactoryProvider.overrideWithValue(
            FakeViewerVideoEngine.new,
          ),
        ],
      );

      expect(find.byKey(const Key('bottom-nav')), findsOneWidget);
      await tester.tap(find.text('open-viewer'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('viewer-root')), findsOneWidget);
      expect(find.byKey(const Key('app-body')), findsNothing);
      expect(find.byKey(const Key('bottom-nav')), findsNothing);
    });
  });
}
