import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/features/viewer/viewer.dart';

import 'viewer_test_support.dart';

FakeViewerGateway _tagGateway({
  List<ViewerTag> assetTags = const <ViewerTag>[],
  String contentDescription = '',
}) {
  return FakeViewerGateway()
    ..assets[1] = testImageAsset(
      1,
      fileName: 'a.jpg',
      tags: assetTags,
      contentDescription: contentDescription,
    )
    ..tags.addAll(<ViewerTag>[
      testTag(1, '海边', path: '/tags/sea'),
      testTag(2, '人物', path: '/tags/person'),
    ])
    ..facets.addAll(<ViewerTagFacet>[
      testFacet('custom', '自定义'),
      testFacet('place', '地点'),
    ]);
}

String _tagbarHeight(WidgetTester tester) =>
    '${tester.getSize(find.byKey(const Key('viewer-tagbar'))).height}';

void main() {
  group('D-11 查看器内标签栏与标签选择器', () {
    testWidgets('未打标显示空态、内容描述与计数；收起 / 展开高度 128 ↔ 32', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _tagGateway(
        contentDescription: '海边傍晚的慢门',
      );
      await pumpViewer(tester, gateway: gateway);

      expect(find.byKey(const Key('viewer-tagbar')), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('viewer-tagbar-count')))
            .data,
        '0 项',
      );
      expect(find.byKey(const Key('viewer-tagbar-empty')), findsOneWidget);
      expect(find.text('未打标'), findsOneWidget);
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('viewer-content-description')),
            )
            .data,
        '海边傍晚的慢门',
      );
      expect(_tagbarHeight(tester), '128.0');

      await tester.tap(findViewerTooltip('收起'));
      await tester.pump();
      expect(_tagbarHeight(tester), '32.0');
      expect(find.byKey(const Key('viewer-tagbar-empty')), findsNothing);
      expect(
        find.byKey(const Key('viewer-content-description')),
        findsNothing,
      );
      expect(find.text('未打标'), findsNothing);

      await tester.tap(findViewerTooltip('展开'));
      await tester.pump();
      expect(_tagbarHeight(tester), '128.0');
      expect(find.byKey(const Key('viewer-tagbar-empty')), findsOneWidget);
      expect(
        find.byKey(const Key('viewer-content-description')),
        findsOneWidget,
      );
    });

    testWidgets('选择已有标签挂载：assignTags 参数、标签出现、撤销栏移除标签', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _tagGateway();
      await pumpViewer(tester, gateway: gateway);

      await tester.tap(findViewerTooltip('添加标签'));
      await tester.pumpAndSettle();
      expect(find.text('添加标签'), findsOneWidget);
      expect(find.text('选择或新建标签后挂到当前素材'), findsOneWidget);
      expect(gateway.listTagsCalls, 1);
      expect(gateway.listTagFacetsCalls, greaterThanOrEqualTo(1));

      final Finder option1 = find.byKey(
        const ValueKey<String>('viewer-tag-option-1'),
      );
      expect(option1, findsOneWidget);
      await tester.tap(option1);
      await tester.pump();
      expect(find.text('挂上 1 个标签'), findsOneWidget);

      await tester.tap(find.byKey(const Key('viewer-tag-assign')));
      await tester.pumpAndSettle();

      expect(gateway.assignTagsCalls.length, 1);
      expect(gateway.assignTagsCalls.single.assetIds, <int>[1]);
      expect(gateway.assignTagsCalls.single.tagIds, <int>[1]);
      expect(find.byKey(const Key('viewer-tag-search')), findsNothing);

      expect(find.text('海边'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('viewer-tagbar-count')))
            .data,
        '1 项',
      );
      expect(find.byKey(const Key('viewer-undo-bar')), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('viewer-undo-message')))
            .data,
        '已添加标签 海边',
      );

      await tester.tap(find.byKey(const Key('viewer-undo-tag')));
      await tester.pumpAndSettle();
      expect(gateway.removeTagsCalls.length, 1);
      expect(gateway.removeTagsCalls.single.assetIds, <int>[1]);
      expect(gateway.removeTagsCalls.single.tagIds, <int>[1]);
      expect(find.byKey(const Key('viewer-undo-bar')), findsNothing);
      expect(find.text('海边'), findsNothing);
      expect(find.byKey(const Key('viewer-tagbar-empty')), findsOneWidget);
    });

    testWidgets('移除已有标签失败时保留标签并显示错误条', (WidgetTester tester) async {
      final FakeViewerGateway gateway = _tagGateway(
        assetTags: <ViewerTag>[
          testTag(1, '海边', path: '/tags/sea'),
          testTag(2, '人物', path: '/tags/person'),
        ],
      );
      await pumpViewer(tester, gateway: gateway);
      expect(find.text('海边'), findsOneWidget);
      expect(find.text('人物'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('viewer-tagbar-count')))
            .data,
        '2 项',
      );

      await tester.tap(findViewerTooltip('移除标签 海边'));
      await tester.pumpAndSettle();
      expect(gateway.removeTagsCalls.length, 1);
      expect(gateway.removeTagsCalls.single.assetIds, <int>[1]);
      expect(gateway.removeTagsCalls.single.tagIds, <int>[1]);
      expect(find.text('海边'), findsNothing);
      expect(find.text('人物'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('viewer-tagbar-count')))
            .data,
        '1 项',
      );

      gateway.removeTagsError = const BridgeFailure(
        code: TeaErrorCodes.internal,
        message: 'database busy',
      );
      await tester.tap(findViewerTooltip('移除标签 人物'));
      await tester.pumpAndSettle();
      expect(gateway.removeTagsCalls.length, 2);
      expect(find.byKey(const Key('viewer-tag-error')), findsOneWidget);
      expect(find.text('标签没有删除：database busy'), findsOneWidget);
      expect(find.text('人物'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('viewer-tagbar-count')))
            .data,
        '1 项',
      );
    });

    testWidgets('选择器新建标签：按所选分面 createCanonicalTag 后挂载到素材', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = FakeViewerGateway()
        ..assets[1] = testImageAsset(1, fileName: 'a.jpg')
        ..tags.add(testTag(1, '海边', path: '/tags/sea'))
        ..facets.addAll(<ViewerTagFacet>[
          testFacet('place', '地点'),
          testFacet('mood', '情绪'),
        ]);
      await pumpViewer(tester, gateway: gateway);

      await tester.tap(findViewerTooltip('添加标签'));
      await tester.pumpAndSettle();

      // 初始分面取第一个 active 分面；切换为“情绪”
      await tester.tap(find.byKey(const Key('viewer-tag-facet-dropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('情绪').last);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('viewer-tag-search')),
        '夜景',
      );
      await tester.pump();
      final Finder createButton = find.byKey(const Key('viewer-tag-create'));
      expect(createButton, findsOneWidget);
      expect(find.text('新建 “夜景”'), findsOneWidget);
      await tester.tap(createButton);
      await tester.pumpAndSettle();

      expect(gateway.createCanonicalTagCalls.length, 1);
      expect(gateway.createCanonicalTagCalls.single.name, '夜景');
      expect(gateway.createCanonicalTagCalls.single.facetKey, 'mood');
      final int createdId = gateway.tags
          .where((ViewerTag t) => t.name == '夜景')
          .single
          .id;
      expect(createdId, greaterThanOrEqualTo(1000));
      expect(find.text('挂上 1 个标签'), findsOneWidget);

      await tester.tap(find.byKey(const Key('viewer-tag-assign')));
      await tester.pumpAndSettle();
      expect(gateway.assignTagsCalls.length, 1);
      expect(gateway.assignTagsCalls.single.assetIds, <int>[1]);
      expect(gateway.assignTagsCalls.single.tagIds, <int>[createdId]);
      expect(find.text('夜景'), findsOneWidget);
      expect(find.text('已添加标签 夜景'), findsOneWidget);
    });

    testWidgets('选择器挂载失败：保留对话框并显示错误，取消可关闭', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = _tagGateway();
      gateway.assignTagsError = const BridgeFailure(
        code: TeaErrorCodes.internal,
        message: 'network down',
      );
      await pumpViewer(tester, gateway: gateway);

      await tester.tap(findViewerTooltip('添加标签'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('viewer-tag-option-1')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('viewer-tag-assign')));
      await tester.pumpAndSettle();

      expect(gateway.assignTagsCalls.length, 1);
      expect(find.byKey(const Key('viewer-tag-search')), findsOneWidget);
      expect(find.byKey(const Key('viewer-tag-dialog-error')), findsOneWidget);
      expect(find.text('标签没有挂上：network down'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('viewer-tag-option-1')),
        findsOneWidget,
      );

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('viewer-tag-search')), findsNothing);
      expect(find.byKey(const Key('viewer-undo-bar')), findsNothing);
    });

    testWidgets('标签按分面分组展示（displayName），未知分面归入“其他”', (
      WidgetTester tester,
    ) async {
      final FakeViewerGateway gateway = FakeViewerGateway()
        ..assets[1] = testImageAsset(
          1,
          fileName: 'a.jpg',
          tags: <ViewerTag>[
            testTag(1, '海', facetKey: 'place'),
            testTag(2, '人', facetKey: 'custom'),
            testTag(3, '怪', facetKey: 'weird'),
          ],
        )
        ..facets.addAll(<ViewerTagFacet>[
          testFacet('place', '地点'),
          testFacet('custom', '自定义'),
        ]);
      await pumpViewer(tester, gateway: gateway);

      expect(find.text('地点'), findsOneWidget);
      expect(find.text('自定义'), findsOneWidget);
      expect(find.text('其他'), findsOneWidget);
      expect(find.text('海'), findsOneWidget);
      expect(find.text('人'), findsOneWidget);
      expect(find.text('怪'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('viewer-tagbar-count')))
            .data,
        '3 项',
      );
      expect(find.byKey(const Key('viewer-tagbar-empty')), findsNothing);
    });
  });
}
