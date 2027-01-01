import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_controller.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_gateway.dart';

import 'support.dart';

const List<SuperSearchTag> uiTags = <SuperSearchTag>[
  SuperSearchTag(id: 1, name: '夜景', facetKey: 'scene'),
  SuperSearchTag(id: 2, name: '人像', facetKey: 'scene'),
  SuperSearchTag(id: 3, name: '模糊', facetKey: 'quality'),
];

const List<SuperSearchTagFacet> uiFacets = <SuperSearchTagFacet>[
  SuperSearchTagFacet(key: 'scene', displayName: '场景'),
  SuperSearchTagFacet(key: 'quality', displayName: '质量'),
];

/// 页面测试目录：1=夜景，2=人像，3=夜景+人像（视频），4=未打标。
/// 标签 3「模糊」没有任何素材，可构造 selfEmpty 条件。
List<FakeSuperItem> uiCatalog() => <FakeSuperItem>[
  superItem(
    1,
    fileName: 'night.jpg',
    tags: <int>[1],
    facets: <String>['scene'],
    meta: <String, Object?>{'camera': 'Sony'},
  ),
  superItem(
    2,
    fileName: 'portrait.jpg',
    tags: <int>[2],
    facets: <String>['scene'],
    meta: <String, Object?>{'camera': 'Canon'},
  ),
  superItem(
    3,
    fileName: 'night_portrait.mp4',
    video: true,
    tags: <int>[1, 2],
    facets: <String>['scene', 'quality'],
  ),
  superItem(4, fileName: 'plain.jpg'),
];

FakeSuperSearchGateway uiGateway({List<FakeSuperItem>? catalog}) {
  return FakeSuperSearchGateway(
    catalog: catalog ?? uiCatalog(),
    tags: uiTags,
    tagFacets: uiFacets,
  );
}

FakeSuperSearchGateway disjointUiGateway() {
  return FakeSuperSearchGateway(
    catalog: <FakeSuperItem>[
      superItem(1, fileName: 'night.jpg', tags: <int>[1]),
      superItem(2, fileName: 'portrait.jpg', tags: <int>[2]),
    ],
    tags: uiTags,
    tagFacets: uiFacets,
  );
}

Finder keyFinder(String key) => find.byKey(ValueKey<String>(key));

/// 滚动到可视区再点击（页面主体是 SingleChildScrollView，下方结果可能不在首屏）。
Future<void> tapKeyVisible(
  WidgetTester tester,
  String key, {
  bool settle = true,
}) async {
  final Finder finder = keyFinder(key);
  expect(finder, findsWidgets, reason: '找不到可点击控件 $key');
  await tester.ensureVisible(finder.first);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await pumpFrames(tester);
  }
  await tester.tap(finder.first);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await pumpFrames(tester);
  }
}

Future<void> pumpFrames(WidgetTester tester, [int count = 4]) async {
  for (int i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

/// 结果卡片在挂载树中的顺序（即当前排序后的结果顺序）。
List<int> cardOrder(WidgetTester tester) {
  final Finder finder = find.byWidgetPredicate((Widget widget) {
    final Key? key = widget.key;
    return key is ValueKey<String> &&
        key.value.startsWith('super-search-card-');
  });
  return tester
      .widgetList(finder)
      .map(
        (Widget widget) =>
            int.parse((widget.key! as ValueKey<String>).value.split('-').last),
      )
      .toList(growable: false);
}

bool cardExists(WidgetTester tester, int id) {
  return keyFinder('super-search-card-$id').evaluate().isNotEmpty;
}

String textOfKey(WidgetTester tester, String key) {
  final Finder finder = keyFinder(key);
  expect(finder, findsWidgets, reason: '找不到文本控件 $key');
  final Text text = tester.widget<Text>(finder.first);
  return text.data ?? text.textSpan?.toPlainText() ?? '';
}

SuperSearchState stateOf(WidgetTester tester) => readState(tester);
