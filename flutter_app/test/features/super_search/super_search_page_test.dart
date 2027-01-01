import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart'
    show BridgeFailure;
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_controller.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_gateway.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_models.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_plan.dart';
import 'package:teacell_ai_media_manager/features/viewer/viewer.dart'
    show viewerLauncherProvider;

import '../../helpers/fake_bridge_client.dart';
import '../../helpers/pump_tea_app.dart' show TeaTestViewport;
import 'page_support.dart';
import 'support.dart';

class _RecordingLauncher implements ViewerLauncher {
  final List<({int assetId, List<int> orderedAssetIds, int? startIndex})>
  opens = <({int assetId, List<int> orderedAssetIds, int? startIndex})>[];
  int closeCalls = 0;

  @override
  bool get isOpen => opens.isNotEmpty;

  @override
  Stream<bool> get openChanges => const Stream<bool>.empty();

  @override
  Future<void> open({
    required int assetId,
    List<int> orderedAssetIds = const <int>[],
    int? startIndex,
  }) async {
    opens.add((
      assetId: assetId,
      orderedAssetIds: List<int>.of(orderedAssetIds),
      startIndex: startIndex,
    ));
  }

  @override
  Future<void> close() async {
    closeCalls += 1;
  }
}

void main() {
  group('三区条件、对话框与诊断（C-01 ~ C-16）', () {
    testWidgets('C-01 / C-06 三区条件通过对话框添加：汇总、计数与结果同步', (
      WidgetTester tester,
    ) async {
      final InMemorySuperSearchPrefsNotifier prefs =
          InMemorySuperSearchPrefsNotifier(superSearchPrefs());
      final FakeSuperSearchGateway gateway = uiGateway();
      await pumpSuperSearchPage(
        tester,
        gateway: gateway,
        prefsNotifier: prefs,
      );
      await pumpFrames(tester);

      expect(
        textOfKey(tester, 'super-search-zone-summary'),
        '必须 0 · 优先 0 · 排除 0',
      );
      expect(textOfKey(tester, 'super-search-result-count'), '结果 4 项');
      expect(textOfKey(tester, 'super-search-zone-count-filter'), '0 条');
      expect(textOfKey(tester, 'super-search-zone-count-should'), '0 条');
      expect(textOfKey(tester, 'super-search-zone-count-mustNot'), '0 条');
      expect(keyFinder('super-search-empty-zone-filter'), findsOneWidget);
      expect(cardOrder(tester), <int>[4, 3, 2, 1]);

      // 必须区：标签：夜景 → 素材 3、1。
      await addTagCondition(tester, zone: 'filter', tagIds: <int>[1]);
      await pumpFrames(tester);
      expect(
        textOfKey(tester, 'super-search-zone-summary'),
        '必须 1 · 优先 0 · 排除 0',
      );
      expect(textOfKey(tester, 'super-search-zone-count-filter'), '1 条');
      expect(textOfKey(tester, 'super-search-result-count'), '结果 2 项');
      expect(cardOrder(tester).toSet(), <int>{1, 3});
      expect(keyFinder('super-search-empty-zone-filter'), findsNothing);
      expect(
        find.descendant(
          of: keyFinder('super-search-condition-filter-0'),
          matching: find.textContaining('标签：夜景'),
        ),
        findsOneWidget,
      );

      // 优先区：标签：人像 → 只调顺序，总数不变；3 命中优先项排前。
      await addTagCondition(tester, zone: 'should', tagIds: <int>[2]);
      await pumpFrames(tester);
      expect(
        textOfKey(tester, 'super-search-zone-summary'),
        '必须 1 · 优先 1 · 排除 0',
      );
      expect(textOfKey(tester, 'super-search-zone-count-should'), '1 条');
      expect(textOfKey(tester, 'super-search-result-count'), '结果 2 项');
      expect(cardOrder(tester), <int>[3, 1]);
      expect(
        find.descendant(
          of: keyFinder('super-search-condition-should-0'),
          matching: find.textContaining('标签：人像'),
        ),
        findsOneWidget,
      );
      // R-24 / 契约 §14.1：优先区只按顺序表达优先级，UI 不展示权重。
      expect(find.textContaining('权重'), findsNothing);

      // 排除区：标签：人像 → 3 被排除，只剩 1。
      await addTagCondition(tester, zone: 'mustNot', tagIds: <int>[2]);
      await pumpFrames(tester);
      expect(
        textOfKey(tester, 'super-search-zone-summary'),
        '必须 1 · 优先 1 · 排除 1',
      );
      expect(textOfKey(tester, 'super-search-zone-count-mustNot'), '1 条');
      expect(textOfKey(tester, 'super-search-result-count'), '结果 1 项');
      expect(cardOrder(tester), <int>[1]);
      expect(
        find.descendant(
          of: keyFinder('super-search-condition-mustNot-0'),
          matching: find.textContaining('排除 标签：人像'),
        ),
        findsOneWidget,
      );
      expect(keyFinder('super-search-recent-fields'), findsOneWidget);
      expect(
        textOfKey(tester, 'super-search-recent-fields'),
        contains('最近使用字段：标签'),
      );

      await pumpFrames(tester, 8);
      expect(prefs.latest.superSearchPlan, isNotNull);
      final SuperSearchPlan saved = SuperSearchPlan.decode(
        prefs.latest.superSearchPlan,
      ).plan!;
      expect(saved.counts.summary, '必须 1 · 优先 1 · 排除 1');
      expect(gateway.listByPlanCalls, isNotEmpty);
    });

    testWidgets('C-01 标签条件支持全部命中（AND）与按词查', (
      WidgetTester tester,
    ) async {
      await pumpSuperSearchPage(tester, gateway: uiGateway());
      await pumpFrames(tester);

      await addTagCondition(
        tester,
        zone: 'filter',
        tagIds: <int>[1, 2],
        mode: 'all',
      );
      await pumpFrames(tester);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 1 项');
      expect(cardOrder(tester), <int>[3]);
      final SuperSearchLeaf allLeaf =
          stateOf(tester).plan.mustLeaves.single.leaf;
      expect(allLeaf.type, 'tag');
      expect(allLeaf.cond['mode'], 'all');
      expect(allLeaf.tagIds, <int>[1, 2]);

      await tapKeyVisible(tester, 'super-search-remove-filter-root');
      await pumpFrames(tester);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 4 项');

      await addTagCondition(
        tester,
        zone: 'filter',
        tagIds: const <int>[],
        term: '夜景',
      );
      await pumpFrames(tester);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 2 项');
      expect(cardOrder(tester).toSet(), <int>{1, 3});
      final SuperSearchLeaf termLeaf =
          stateOf(tester).plan.mustLeaves.single.leaf;
      expect(termLeaf.type, 'tag');
      expect(termLeaf.tagIds, isEmpty);
      expect(termLeaf.termQuery, '夜景');
    });

    testWidgets('C-10 数值元数据 gte / eq / between 进入计划并按边界过滤', (
      WidgetTester tester,
    ) async {
      final FakeSuperSearchGateway gateway = FakeSuperSearchGateway(
        catalog: <FakeSuperItem>[
          superItem(1, fileName: 'a1000.jpg', width: 1000, fileSize: 1000),
          superItem(2, fileName: 'b1920.jpg', width: 1920, fileSize: 1900),
          superItem(3, fileName: 'c3000.jpg', width: 3000, fileSize: 2500),
          superItem(4, fileName: 'd4000.jpg', width: 4000, fileSize: 4000),
        ],
        tags: uiTags,
        tagFacets: uiFacets,
      );
      await pumpSuperSearchPage(tester, gateway: gateway);
      await pumpFrames(tester);

      await addMetadataCondition(
        tester,
        zone: 'filter',
        key: 'width',
        op: 'gte',
        value: '1920',
      );
      await pumpFrames(tester);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 3 项');
      expect(cardOrder(tester).toSet(), <int>{2, 3, 4});
      final SuperSearchMetadataFilter gte =
          stateOf(tester).plan.mustLeaves.single.leaf.metadataFilter!;
      expect(gte.key, 'width');
      expect(gte.op, 'gte');
      expect(gte.value, 1920);

      await tapKeyVisible(tester, 'super-search-remove-filter-root');
      await pumpFrames(tester);
      await addMetadataCondition(
        tester,
        zone: 'filter',
        key: 'width',
        op: 'eq',
        value: '3000',
      );
      await pumpFrames(tester);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 1 项');
      expect(cardOrder(tester), <int>[3]);
      final SuperSearchMetadataFilter eq =
          stateOf(tester).plan.mustLeaves.single.leaf.metadataFilter!;
      expect(eq.op, 'eq');
      expect(eq.value, 3000);

      await tapKeyVisible(tester, 'super-search-remove-filter-root');
      await pumpFrames(tester);
      await addMetadataCondition(
        tester,
        zone: 'filter',
        key: 'width',
        op: 'between',
        min: '1920',
        max: '3000',
      );
      await pumpFrames(tester);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 2 项');
      expect(cardOrder(tester).toSet(), <int>{2, 3});
      final SuperSearchMetadataFilter between =
          stateOf(tester).plan.mustLeaves.single.leaf.metadataFilter!;
      expect(between.op, 'between');
      expect(between.min, 1920);
      expect(between.max, 3000);
      expect(between.isComplete, isTrue);

      // 数值元数据边界：between 上下限倒置 / 非数字在对话框内被拒绝。
      await tapKeyVisible(tester, 'super-search-remove-filter-root');
      await pumpFrames(tester);
      await openAddConditionDialog(tester, 'filter');
      await chooseConditionType(tester, '元数据');
      await chooseDropdownByLabel(
        tester,
        'super-search-metadata-key',
        'width',
      );
      await chooseDropdownByLabel(
        tester,
        'super-search-metadata-op',
        '介于（between）',
      );
      await tester.enterText(
        keyFinder('super-search-metadata-min'),
        '3000',
      );
      await tester.enterText(
        keyFinder('super-search-metadata-max'),
        '1920',
      );
      await tester.pump();
      await confirmAddCondition(tester);
      expect(keyFinder('super-search-add-dialog'), findsOneWidget);
      expect(
        textOfKey(tester, 'super-search-add-error'),
        contains('下限不能大于上限'),
      );
      expect(stateOf(tester).planEmpty, isTrue);
      await cancelAddCondition(tester);
      expect(keyFinder('super-search-add-dialog'), findsNothing);

      await openAddConditionDialog(tester, 'filter');
      await chooseConditionType(tester, '元数据');
      await chooseDropdownByLabel(
        tester,
        'super-search-metadata-key',
        'width',
      );
      await chooseDropdownByLabel(
        tester,
        'super-search-metadata-op',
        '等于（eq）',
      );
      await tester.enterText(keyFinder('super-search-metadata-value'), 'abc');
      await tester.pump();
      await confirmAddCondition(tester);
      expect(keyFinder('super-search-add-dialog'), findsOneWidget);
      expect(
        textOfKey(tester, 'super-search-add-error'),
        contains('需要输入数字'),
      );
      expect(stateOf(tester).planEmpty, isTrue);
      await cancelAddCondition(tester);
    });

    testWidgets('C-10 数值分面 between 校验与合法提交进入计划', (
      WidgetTester tester,
    ) async {
      await pumpSuperSearchPage(tester, gateway: uiGateway());
      await pumpFrames(tester);

      await openAddConditionDialog(tester, 'filter');
      await chooseConditionType(tester, '数值分面');
      await tester.enterText(
        keyFinder('super-search-facet-number-key'),
        'score',
      );
      await chooseDropdownByLabel(
        tester,
        'super-search-facet-number-op',
        '介于（between）',
      );
      await tester.enterText(
        keyFinder('super-search-facet-number-value'),
        '10',
      );
      await tester.enterText(
        keyFinder('super-search-facet-number-max'),
        '5',
      );
      await tester.pump();
      await confirmAddCondition(tester);
      expect(keyFinder('super-search-add-dialog'), findsOneWidget);
      expect(
        textOfKey(tester, 'super-search-add-error'),
        contains('下限不能大于上限'),
      );
      expect(stateOf(tester).planEmpty, isTrue);

      await tester.enterText(
        keyFinder('super-search-facet-number-max'),
        '20',
      );
      await tester.pump();
      await confirmAddCondition(tester);
      expect(keyFinder('super-search-add-dialog'), findsNothing);
      await pumpFrames(tester);
      final SuperSearchLeaf leaf =
          stateOf(tester).plan.mustLeaves.single.leaf;
      expect(leaf.type, 'facetNumber');
      expect(leaf.facetKey, 'score');
      expect(leaf.cond['op'], 'between');
      expect(leaf.numericValue, 10);
      expect(leaf.cond['maxValue'], 20);
      // 目录里没有 facet:score 元数据 → 零结果并进入诊断（不静默全库）。
      expect(textOfKey(tester, 'super-search-result-count'), '结果 0 项');
      expect(keyFinder('super-search-zero-diagnosis'), findsOneWidget);
    });

    testWidgets('C-08 / C-09 分面有任意标签与分面无标签：按分面命中过滤', (
      WidgetTester tester,
    ) async {
      await pumpSuperSearchPage(tester, gateway: uiGateway());
      await pumpFrames(tester);

      // C-08 facetHasAny：不触碰下拉，直接提交对话框默认展示的首个分面「场景」。
      // 目录里 1、2、3 带 scene 分面，4 不带。
      await openAddConditionDialog(tester, 'filter');
      await chooseConditionType(tester, '分面：有任意标签');
      expect(
        tester
            .widget<DropdownButton<String>>(
              keyFinder('super-search-facet-key'),
            )
            .value,
        'scene',
      );
      await confirmAddCondition(tester);
      await pumpFrames(tester, 8);
      expect(keyFinder('super-search-add-dialog'), findsNothing);
      final SuperSearchLeaf anyLeaf =
          stateOf(tester).plan.mustLeaves.single.leaf;
      expect(anyLeaf.type, 'facetHasAny');
      expect(anyLeaf.facetKey, 'scene');
      expect(textOfKey(tester, 'super-search-result-count'), '结果 3 项');
      expect(cardExists(tester, 1), isTrue);
      expect(cardExists(tester, 3), isTrue);
      expect(cardExists(tester, 4), isFalse);

      await tapKeyVisible(tester, 'super-search-remove-filter-root');
      await pumpFrames(tester, 8);

      // C-09 facetMissing：同样不重选，直接提交默认展示的首个分面「场景」，
      // 只命中无该分面任何标签的素材 4。
      await openAddConditionDialog(tester, 'filter');
      await chooseConditionType(tester, '分面：无标签');
      await confirmAddCondition(tester);
      await pumpFrames(tester, 8);
      expect(keyFinder('super-search-add-dialog'), findsNothing);
      final SuperSearchLeaf missingLeaf =
          stateOf(tester).plan.mustLeaves.single.leaf;
      expect(missingLeaf.type, 'facetMissing');
      expect(missingLeaf.facetKey, 'scene');
      expect(textOfKey(tester, 'super-search-result-count'), '结果 1 项');
      expect(cardExists(tester, 4), isTrue);
      expect(cardExists(tester, 1), isFalse);
      expect(keyFinder('super-search-zero-diagnosis'), findsNothing);

      // 多分面切换仍走显式重选：选「质量」后提交 quality，缺失质量分面的
      // 素材 1、2、4 命中。
      await tapKeyVisible(tester, 'super-search-remove-filter-root');
      await pumpFrames(tester, 8);
      await openAddConditionDialog(tester, 'filter');
      await chooseConditionType(tester, '分面：无标签');
      await chooseDropdownByLabel(tester, 'super-search-facet-key', '质量');
      await confirmAddCondition(tester);
      await pumpFrames(tester, 8);
      final SuperSearchLeaf qualityLeaf =
          stateOf(tester).plan.mustLeaves.single.leaf;
      expect(qualityLeaf.type, 'facetMissing');
      expect(qualityLeaf.facetKey, 'quality');
      expect(textOfKey(tester, 'super-search-result-count'), '结果 3 项');
    });

    testWidgets('C-08 / C-09 无可用分面：提示明确且「添加」禁用，不产生误导报错', (
      WidgetTester tester,
    ) async {
      final FakeSuperSearchGateway gateway = FakeSuperSearchGateway(
        catalog: uiCatalog(),
        tags: uiTags,
        tagFacets: const <SuperSearchTagFacet>[],
      );
      await pumpSuperSearchPage(tester, gateway: gateway);
      await pumpFrames(tester);

      await openAddConditionDialog(tester, 'filter');
      await chooseConditionType(tester, '分面：有任意标签');
      expect(find.text('没有可用分面（标签数据未加载）。'), findsOneWidget);
      expect(keyFinder('super-search-facet-key'), findsNothing);
      expect(
        tester
            .widget<TeaButton>(keyFinder('super-search-add-confirm'))
            .onPressed,
        isNull,
      );
      expect(keyFinder('super-search-add-error'), findsNothing);

      await chooseConditionType(tester, '分面：无标签');
      expect(
        tester
            .widget<TeaButton>(keyFinder('super-search-add-confirm'))
            .onPressed,
        isNull,
      );

      // 切到其它条件类型后恢复可提交。
      await chooseConditionType(tester, '未打标');
      expect(
        tester
            .widget<TeaButton>(keyFinder('super-search-add-confirm'))
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('C-02 优先区上移/下移重排并重算权重，边界按钮禁用', (
      WidgetTester tester,
    ) async {
      await pumpSuperSearchPage(tester, gateway: uiGateway());
      await pumpFrames(tester);
      await addTagCondition(tester, zone: 'should', tagIds: <int>[1]);
      await addTagCondition(tester, zone: 'should', tagIds: <int>[2]);
      await addTagCondition(tester, zone: 'should', tagIds: <int>[3]);
      await pumpFrames(tester);

      List<int> shouldTags() => stateOf(tester)
          .plan
          .should
          .map((SuperSearchShouldClause c) => c.leaf.tagIds.single)
          .toList(growable: false);
      List<double> shouldWeights() => stateOf(tester)
          .plan
          .should
          .map((SuperSearchShouldClause c) => c.weight)
          .toList(growable: false);

      expect(shouldTags(), <int>[1, 2, 3]);
      expect(shouldWeights(), <double>[2.0, 1.0, 0.5]);
      expect(textOfKey(tester, 'super-search-should-index-0'), '1');
      expect(textOfKey(tester, 'super-search-should-index-1'), '2');
      expect(textOfKey(tester, 'super-search-should-index-2'), '3');
      // R-24 / 契约 §14.1：UI 不展示、也不提供编辑权重入口；权重仅内部生效。
      expect(find.textContaining('权重'), findsNothing);
      expect(find.textContaining('weight'), findsNothing);
      expect(
        find.byWidgetPredicate((Widget widget) {
          final Key? key = widget.key;
          return key is ValueKey<String> &&
              key.value.toLowerCase().contains('weight');
        }),
        findsNothing,
      );
      expect(
        tester.widget<TeaButton>(keyFinder('super-search-should-up-0')).onPressed,
        isNull,
      );
      expect(
        tester
            .widget<TeaButton>(keyFinder('super-search-should-down-2'))
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<TeaButton>(keyFinder('super-search-should-down-0'))
            .onPressed,
        isNotNull,
      );

      // 下移第 1 条：[夜景, 人像, 模糊] → [人像, 夜景, 模糊]。
      await tapKeyVisible(tester, 'super-search-should-down-0');
      await pumpFrames(tester);
      expect(shouldTags(), <int>[2, 1, 3]);
      expect(shouldWeights(), <double>[2.0, 1.0, 0.5]);
      expect(
        find.descendant(
          of: keyFinder('super-search-condition-should-0'),
          matching: find.textContaining('标签：人像'),
        ),
        findsOneWidget,
      );

      // 上移第 2 条 → 回到 [夜景, 人像, 模糊]；3 命中两条权重 3.0 排最前。
      await tapKeyVisible(tester, 'super-search-should-up-1');
      await pumpFrames(tester);
      expect(shouldTags(), <int>[1, 2, 3]);
      expect(cardOrder(tester), <int>[3, 1, 2, 4]);

      // 移除中间项 → [夜景, 模糊]，权重按新长度重算 [2.0, 1.0]。
      await tapKeyVisible(tester, 'super-search-remove-should-1');
      await pumpFrames(tester);
      expect(shouldTags(), <int>[1, 3]);
      expect(shouldWeights(), <double>[2.0, 1.0]);
      expect(textOfKey(tester, 'super-search-zone-count-should'), '2 条');
      expect(textOfKey(tester, 'super-search-result-count'), '结果 4 项');
    });

    testWidgets('C-03 排除区两态切换：结果方向、连接词与提示文案同步变化', (
      WidgetTester tester,
    ) async {
      await pumpSuperSearchPage(tester, gateway: uiGateway());
      await pumpFrames(tester);
      await addTagCondition(tester, zone: 'mustNot', tagIds: <int>[1]);
      await addTagCondition(tester, zone: 'mustNot', tagIds: <int>[2]);
      await pumpFrames(tester);

      // 任一命中即排除：1、2、3 都被排除，只剩未打标 4。
      expect(textOfKey(tester, 'super-search-result-count'), '结果 1 项');
      expect(cardOrder(tester), <int>[4]);
      expect(
        textOfKey(tester, 'super-search-exclude-mode-label'),
        '命中任一即排除',
      );
      expect(stateOf(tester).plan.excludeMode, SuperSearchExcludeMode.any);
      expect(stateOf(tester).plan.mustNot!['op'], 'or');

      await tapKeyVisible(tester, 'super-search-exclude-all-toggle');
      await pumpFrames(tester);
      // 全部命中才排除：只有同时有夜景+人像的 3 被排除。
      expect(textOfKey(tester, 'super-search-result-count'), '结果 3 项');
      expect(cardOrder(tester).toSet(), <int>{1, 2, 4});
      expect(
        textOfKey(tester, 'super-search-exclude-mode-label'),
        '全部命中才排除',
      );
      expect(stateOf(tester).plan.excludeMode, SuperSearchExcludeMode.all);
      expect(stateOf(tester).plan.mustNot!['op'], 'and');

      await tapKeyVisible(tester, 'super-search-exclude-all-toggle');
      await pumpFrames(tester);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 1 项');
      expect(cardOrder(tester), <int>[4]);
      expect(stateOf(tester).plan.excludeMode, SuperSearchExcludeMode.any);
    });

    testWidgets('C-15 只加优先区（无硬条件）：全库结果按偏好排序，不出现空结果', (
      WidgetTester tester,
    ) async {
      final FakeSuperSearchGateway gateway = uiGateway();
      await pumpSuperSearchPage(tester, gateway: gateway);
      await pumpFrames(tester);
      final int listAllBefore = gateway.listAllCalls.length;
      final int listByPlanBefore = gateway.listByPlanCalls.length;

      // 只往优先区加人像条件，必须区 / 排除区保持为空。
      await addTagCondition(tester, zone: 'should', tagIds: <int>[2]);
      await pumpFrames(tester, 8);

      final SuperSearchState state = stateOf(tester);
      expect(state.plan.filter, isNull);
      expect(state.plan.mustNot, isNull);
      expect(state.plan.mustLeaves, isEmpty);
      expect(state.plan.should.length, 1);
      expect(state.softOnly, isTrue);
      expect(state.total, 4);
      expect(textOfKey(tester, 'super-search-zone-summary'), '必须 0 · 优先 1 · 排除 0');
      expect(textOfKey(tester, 'super-search-result-count'), '结果 4 项');
      expect(
        textOfKey(tester, 'super-search-soft-only-note'),
        '显示全部 4 项，仅调整顺序',
      );
      // 命中优先项的人像素材（3、2）排前，其余按默认排序（4、1）。
      expect(cardOrder(tester), <int>[3, 2, 4, 1]);
      expect(keyFinder('super-search-zero-diagnosis'), findsNothing);
      expect(keyFinder('super-search-empty-library'), findsNothing);
      expect(gateway.listByPlanCalls.length, greaterThan(listByPlanBefore));
      expect(gateway.listAllCalls.length, listAllBefore);
    });

    testWidgets('C-16 空条件执行：等价全库浏览而非报错；空素材库给出明确空态', (
      WidgetTester tester,
    ) async {
      final FakeSuperSearchGateway gateway = uiGateway();
      await pumpSuperSearchPage(tester, gateway: gateway);
      await pumpFrames(tester);

      expect(stateOf(tester).planEmpty, isTrue);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 4 项');
      expect(cardOrder(tester), <int>[4, 3, 2, 1]);
      expect(keyFinder('super-search-zone-summary'), findsOneWidget);
      expect(textOfKey(tester, 'super-search-zone-summary'), '必须 0 · 优先 0 · 排除 0');
      expect(keyFinder('super-search-zero-diagnosis'), findsNothing);
      expect(keyFinder('super-search-empty-library'), findsNothing);
      expect(keyFinder('super-search-list-error'), findsNothing);
      expect(gateway.listAllCalls, isNotEmpty);
      expect(gateway.listByPlanCalls, isEmpty);

      // 空素材库且空条件：明确展示空库文案，不误报为零结果诊断。
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      final FakeSuperSearchGateway emptyGateway = uiGateway(
        catalog: <FakeSuperItem>[],
      );
      await pumpSuperSearchPage(tester, gateway: emptyGateway);
      await pumpFrames(tester);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 0 项');
      expect(keyFinder('super-search-empty-library'), findsOneWidget);
      expect(
        find.descendant(
          of: keyFinder('super-search-empty-library'),
          matching: find.textContaining('素材库里还没有可浏览的素材'),
        ),
        findsOneWidget,
      );
      expect(keyFinder('super-search-zero-diagnosis'), findsNothing);
      expect(keyFinder('super-search-list-error'), findsNothing);
    });

    testWidgets('C-06 移除条件与清除全部：汇总、计数、结果与持久化一致', (
      WidgetTester tester,
    ) async {
      final InMemorySuperSearchPrefsNotifier prefs =
          InMemorySuperSearchPrefsNotifier(superSearchPrefs());
      await pumpSuperSearchPage(
        tester,
        gateway: uiGateway(),
        prefsNotifier: prefs,
      );
      await pumpFrames(tester);
      await addTagCondition(tester, zone: 'filter', tagIds: <int>[1]);
      await addTagCondition(tester, zone: 'should', tagIds: <int>[2]);
      await addTagCondition(tester, zone: 'mustNot', tagIds: <int>[1]);
      await pumpFrames(tester);
      // 必须夜景 × 排除夜景冲突 → 0 结果 + 诊断。
      expect(
        textOfKey(tester, 'super-search-zone-summary'),
        '必须 1 · 优先 1 · 排除 1',
      );
      expect(textOfKey(tester, 'super-search-result-count'), '结果 0 项');
      expect(keyFinder('super-search-zero-diagnosis'), findsOneWidget);
      await pumpFrames(tester, 8);
      expect(prefs.latest.superSearchPlan, isNotNull);

      await tapKeyVisible(tester, 'super-search-clear-all');
      await pumpFrames(tester, 8);
      expect(
        textOfKey(tester, 'super-search-zone-summary'),
        '必须 0 · 优先 0 · 排除 0',
      );
      expect(textOfKey(tester, 'super-search-result-count'), '结果 4 项');
      expect(keyFinder('super-search-zero-diagnosis'), findsNothing);
      expect(cardOrder(tester), <int>[4, 3, 2, 1]);
      expect(prefs.latest.superSearchPlan, isNull);
      expect(prefs.writtenPlans.last, isNull);

      // 单条移除与汇总一致。
      await addTagCondition(tester, zone: 'filter', tagIds: <int>[1]);
      await pumpFrames(tester);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 2 项');
      await tapKeyVisible(tester, 'super-search-remove-filter-root');
      await pumpFrames(tester, 8);
      expect(
        textOfKey(tester, 'super-search-zone-summary'),
        '必须 0 · 优先 0 · 排除 0',
      );
      expect(textOfKey(tester, 'super-search-result-count'), '结果 4 项');
      expect(prefs.latest.superSearchPlan, isNull);
    });

    testWidgets('C-11 零结果诊断：指出 selfEmpty 肇事条件、给出放宽建议，移除后恢复', (
      WidgetTester tester,
    ) async {
      await pumpSuperSearchPage(tester, gateway: uiGateway());
      await pumpFrames(tester);
      await addTagCondition(tester, zone: 'filter', tagIds: <int>[1]);
      await pumpFrames(tester);
      // 标签 3「模糊」无任何素材 → selfEmpty。
      await addTagCondition(tester, zone: 'filter', tagIds: <int>[3]);
      await pumpFrames(tester);

      expect(textOfKey(tester, 'super-search-result-count'), '结果 0 项');
      expect(keyFinder('super-search-zero-diagnosis'), findsOneWidget);
      expect(keyFinder('super-search-diagnosis-item-filter-1'), findsOneWidget);
      expect(
        textOfKey(tester, 'super-search-diagnosis-label-filter-1'),
        contains('必须区 · 标签：模糊'),
      );
      expect(
        textOfKey(tester, 'super-search-diagnosis-advice-filter-1'),
        contains('这个条件本身就没有匹配项'),
      );
      expect(
        textOfKey(tester, 'super-search-diagnosis-advice-filter-1'),
        contains('放宽'),
      );
      // 正常匹配的夜景叶不应出现在诊断里（不误报）。
      expect(keyFinder('super-search-diagnosis-item-filter-0'), findsNothing);
      expect(
        textOfKey(tester, 'super-search-diag-note-filter-1'),
        contains('⚠'),
      );
      expect(
        textOfKey(tester, 'super-search-diag-note-filter-1'),
        contains('放宽'),
      );

      await tapKeyVisible(tester, 'super-search-diagnosis-remove-filter-1');
      await pumpFrames(tester);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 2 项');
      expect(cardOrder(tester).toSet(), <int>{1, 3});
      expect(keyFinder('super-search-zero-diagnosis'), findsNothing);
      expect(stateOf(tester).plan.mustLeaves.length, 1);
      expect(stateOf(tester).diagnostics, isNull);
    });

    testWidgets('C-11 / C-14 排除区把结果排空：肇事者为排除条件，建议放宽排除范围', (
      WidgetTester tester,
    ) async {
      await pumpSuperSearchPage(tester, gateway: uiGateway());
      await pumpFrames(tester);
      await addTagCondition(tester, zone: 'filter', tagIds: <int>[1]);
      await pumpFrames(tester);
      // 同一标签同时加入必须区与排除区：结果定义为零，不崩溃、不返回全库。
      await addTagCondition(tester, zone: 'mustNot', tagIds: <int>[1]);
      await pumpFrames(tester);

      expect(textOfKey(tester, 'super-search-result-count'), '结果 0 项');
      expect(stateOf(tester).total, 0);
      expect(keyFinder('super-search-zero-diagnosis'), findsOneWidget);
      expect(
        keyFinder('super-search-diagnosis-item-filter-root'),
        findsOneWidget,
      );
      expect(
        keyFinder('super-search-diagnosis-item-mustNot-root'),
        findsOneWidget,
      );
      expect(
        textOfKey(tester, 'super-search-diagnosis-label-mustNot-root'),
        contains('排除区 · 标签：夜景'),
      );
      expect(
        textOfKey(tester, 'super-search-diagnosis-advice-mustNot-root'),
        contains('放宽排除范围'),
      );
      expect(
        textOfKey(tester, 'super-search-diagnosis-advice-filter-root'),
        contains('放宽'),
      );

      await tapKeyVisible(
        tester,
        'super-search-diagnosis-remove-mustNot-root',
      );
      await pumpFrames(tester);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 2 项');
      expect(cardOrder(tester).toSet(), <int>{1, 3});
      expect(keyFinder('super-search-zero-diagnosis'), findsNothing);
    });

    testWidgets('C-11 诊断不可用 / 无肇事条件时给出可行动提示，而非一片空白', (
      WidgetTester tester,
    ) async {
      final FakeSuperSearchGateway gateway = disjointUiGateway();
      gateway.diagnoseError = const BridgeFailure(
        code: TeaErrorCodes.timeout,
        message: 'diagnose timeout',
      );
      await pumpSuperSearchPage(tester, gateway: gateway);
      await pumpFrames(tester);
      await addTagCondition(tester, zone: 'filter', tagIds: <int>[1]);
      await pumpFrames(tester);
      await addTagCondition(tester, zone: 'filter', tagIds: <int>[2]);
      await pumpFrames(tester);
      await pumpFrames(tester, 8);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 0 项');
      expect(keyFinder('super-search-zero-diagnosis'), findsOneWidget);
      expect(
        textOfKey(tester, 'super-search-diagnosis-unavailable'),
        contains('暂未获取到诊断信息'),
      );
      expect(keyFinder('super-search-diagnosis-empty'), findsNothing);

      // 诊断恢复但没有任何可归因叶子（delta 均为 0）→ 提示无法定位单个肇事条件。
      gateway.diagnoseError = null;
      gateway.onDiagnose =
          (Map<String, Object?> plan, int planRevision) async =>
              const PlanDiagnosticsModel(
                leaves: <LeafDiagnosticModel>[],
                should: <ShouldDiagnosticModel>[],
                warnings: <SearchWarningModel>[],
              );
      await tapKeyVisible(tester, 'super-search-remove-filter-0');
      await pumpFrames(tester);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 1 项');
      await addTagCondition(tester, zone: 'filter', tagIds: <int>[1]);
      await pumpFrames(tester);
      await pumpFrames(tester, 8);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 0 项');
      expect(
        textOfKey(tester, 'super-search-diagnosis-empty'),
        contains('未能定位单个肇事条件'),
      );
    });

    testWidgets('C-12 条件持久化：重启恢复计划与最近字段，清除全部后偏好为 null', (
      WidgetTester tester,
    ) async {
      final InMemorySuperSearchPrefsNotifier prefs =
          InMemorySuperSearchPrefsNotifier(superSearchPrefs());
      await pumpSuperSearchPage(
        tester,
        gateway: uiGateway(),
        prefsNotifier: prefs,
      );
      await pumpFrames(tester);
      await addTagCondition(tester, zone: 'filter', tagIds: <int>[1]);
      await addTagCondition(tester, zone: 'should', tagIds: <int>[2]);
      await pumpFrames(tester, 8);
      expect(prefs.latest.superSearchPlan, isNotNull);
      final Map<String, Object?> saved = Map<String, Object?>.of(
        prefs.latest.superSearchPlan!,
      );
      final List<String> savedRecent = List<String>.of(
        prefs.latest.superSearchRecentFields,
      );
      expect(savedRecent, contains('tag'));

      // 重建页面（模拟重启）只提供已落盘偏好。
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      final InMemorySuperSearchPrefsNotifier restarted =
          InMemorySuperSearchPrefsNotifier(
            superSearchPrefs(plan: saved, recentFields: savedRecent),
          );
      await pumpSuperSearchPage(
        tester,
        gateway: uiGateway(),
        prefsNotifier: restarted,
      );
      await pumpFrames(tester);
      expect(
        textOfKey(tester, 'super-search-zone-summary'),
        '必须 1 · 优先 1 · 排除 0',
      );
      expect(textOfKey(tester, 'super-search-result-count'), '结果 2 项');
      expect(cardOrder(tester), <int>[3, 1]);
      expect(keyFinder('super-search-condition-filter-0'), findsOneWidget);
      expect(keyFinder('super-search-condition-should-0'), findsOneWidget);
      expect(
        textOfKey(tester, 'super-search-recent-fields'),
        contains('最近使用字段：标签'),
      );
      expect(stateOf(tester).plan.mustLeaves.length, 1);
      expect(stateOf(tester).plan.should.length, 1);

      await tapKeyVisible(tester, 'super-search-clear-all');
      await pumpFrames(tester, 8);
      expect(
        textOfKey(tester, 'super-search-zone-summary'),
        '必须 0 · 优先 0 · 排除 0',
      );
      expect(textOfKey(tester, 'super-search-result-count'), '结果 4 项');
      expect(restarted.latest.superSearchPlan, isNull);
      expect(restarted.writtenPlans.last, isNull);
    });

    testWidgets('C-12 未来版本计划：顶部提示已重置并回退全库，不崩溃', (
      WidgetTester tester,
    ) async {
      await pumpSuperSearchPage(
        tester,
        gateway: uiGateway(),
        prefs: superSearchPrefs(
          plan: <String, Object?>{
            'planSchemaVersion': 99,
            'filter': superSearchLeafExpr(
              SuperSearchLeaf.tag(tagIds: <int>[1]),
            ),
          },
        ),
      );
      await pumpFrames(tester, 8);
      expect(keyFinder('super-search-preference-warning'), findsOneWidget);
      expect(
        find.descendant(
          of: keyFinder('super-search-preference-warning'),
          matching: find.textContaining('来自更新版本'),
        ),
        findsOneWidget,
      );
      expect(stateOf(tester).planEmpty, isTrue);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 4 项');
      expect(textOfKey(tester, 'super-search-zone-summary'), '必须 0 · 优先 0 · 排除 0');
    });
  });

  group('AI 自然语言解析（C-17 ~ C-25）', () {
    testWidgets('C-17 精确解析：显示解释、识别标签与转换后的条件及结果', (
      WidgetTester tester,
    ) async {
      final FakeSuperSearchGateway gateway = uiGateway();
      await pumpSuperSearchPage(tester, gateway: gateway);
      await pumpFrames(tester);
      final SuperSearchPlan incoming = SuperSearchPlan.initial(
        sortBy: 'taken_at',
        sortDir: 'asc',
      )
          .addMust(SuperSearchLeaf.tag(tagIds: <int>[1]))
          .addShould(
            SuperSearchLeaf.tag(tagIds: <int>[2]),
            label: '人像优先',
          );
      gateway.aiQueue.add(
        aiResult(
          plan: incoming.toJson(),
          sortBy: 'taken_at',
          sortDir: 'asc',
          explanation: '找夜景照片，优先人像',
          resolvedTags: const <ResolvedTagModel>[
            ResolvedTagModel(
              facetKey: 'scene',
              text: '夜景',
              tagId: 1,
              path: '/场景/夜景',
            ),
          ],
        ),
      );
      await submitAi(tester, '找夜景照片，优先人像');
      await tester.pumpAndSettle();
      await pumpFrames(tester);

      expect(gateway.aiCalls.length, 1);
      expect(gateway.aiCalls.single.text, '找夜景照片，优先人像');
      expect(
        textOfKey(tester, 'super-search-ai-summary-title'),
        'AI 已转换为下方条件',
      );
      expect(
        textOfKey(tester, 'super-search-ai-explanation'),
        '找夜景照片，优先人像',
      );
      expect(
        textOfKey(tester, 'super-search-resolved-tags'),
        '已识别标签：夜景',
      );
      expect(
        textOfKey(tester, 'super-search-zone-summary'),
        '必须 1 · 优先 1 · 排除 0',
      );
      expect(textOfKey(tester, 'super-search-result-count'), '结果 2 项');
      expect(cardOrder(tester), <int>[3, 1]);
      expect(keyFinder('super-search-ai-error'), findsNothing);
      expect(keyFinder('super-search-ai-keyword-text'), findsNothing);
      expect(stateOf(tester).aiParseStatus, 'full');
      expect(stateOf(tester).plan.sortBy, 'taken_at');
      expect(stateOf(tester).plan.sortDir, 'asc');
    });

    testWidgets('C-18 部分剔除：明示被忽略项及原因，保留可识别部分继续执行', (
      WidgetTester tester,
    ) async {
      final FakeSuperSearchGateway gateway = uiGateway();
      await pumpSuperSearchPage(tester, gateway: gateway);
      await pumpFrames(tester);
      gateway.aiQueue.add(
        aiResult(
          expr: superSearchLeafExpr(SuperSearchLeaf.tag(tagIds: <int>[1])),
          parseStatus: 'partial',
          explanation: '已识别「夜景」；其余描述无法映射',
          warnings: <String>['无法映射：显得高级', '无法映射：像电影一样'],
        ),
      );
      await submitAi(tester, '夜景，显得高级，像电影一样');
      await tester.pumpAndSettle();
      await pumpFrames(tester);

      expect(
        textOfKey(tester, 'super-search-ai-summary-title'),
        '部分条件未能准确理解，已按能识别的部分搜索',
      );
      expect(
        textOfKey(tester, 'super-search-ai-explanation'),
        '已识别「夜景」；其余描述无法映射',
      );
      expect(keyFinder('super-search-ai-warning-0'), findsOneWidget);
      expect(keyFinder('super-search-ai-warning-1'), findsOneWidget);
      expect(
        find.descendant(
          of: keyFinder('super-search-ai-warning-0'),
          matching: find.text('无法映射：显得高级'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: keyFinder('super-search-ai-warning-1'),
          matching: find.text('无法映射：像电影一样'),
        ),
        findsOneWidget,
      );
      expect(keyFinder('super-search-ai-error'), findsNothing);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 2 项');
      expect(cardOrder(tester).toSet(), <int>{1, 3});
      expect(stateOf(tester).aiParseStatus, 'partial');
      expect(stateOf(tester).aiWarnings.length, 2);
    });

    testWidgets('C-19 关键词兜底：明确显示降级状态与关键词，不伪装精确解析', (
      WidgetTester tester,
    ) async {
      final FakeSuperSearchGateway gateway = uiGateway();
      await pumpSuperSearchPage(tester, gateway: gateway);
      await pumpFrames(tester);
      gateway.aiQueue.add(
        aiResult(
          parseStatus: 'keyword',
          explanation: '仅提取到关键词',
        ),
      );
      await submitAi(tester, 'night');
      await tester.pumpAndSettle();
      await pumpFrames(tester);

      expect(keyFinder('super-search-ai-summary-title'), findsNothing);
      expect(keyFinder('super-search-ai-status'), findsOneWidget);
      expect(
        find.descendant(
          of: keyFinder('super-search-ai-status'),
          matching: find.text('未能理解搜索条件，已按关键词搜索'),
        ),
        findsOneWidget,
      );
      expect(
        textOfKey(tester, 'super-search-ai-keyword-text'),
        '已按关键词搜索：night（仅提取到关键词）',
      );
      expect(keyFinder('super-search-ai-error'), findsNothing);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 2 项');
      expect(cardOrder(tester).toSet(), <int>{1, 3});
      expect(stateOf(tester).aiParseStatus, 'keyword');
      expect(stateOf(tester).plan.mustLeaves.single.leaf.type, 'search');
      expect(stateOf(tester).plan.mustLeaves.single.leaf.cond['value'], 'night');
    });

    testWidgets('C-23 AI 颜色软偏好：绿色素材排序靠前，非绿色仍在结果中，硬排除仍生效', (
      WidgetTester tester,
    ) async {
      const List<SuperSearchTag> tags = <SuperSearchTag>[
        SuperSearchTag(id: 10, name: '女性', facetKey: 'subject'),
        SuperSearchTag(id: 11, name: '男性', facetKey: 'subject'),
      ];
      const List<SuperSearchTagFacet> facets = <SuperSearchTagFacet>[
        SuperSearchTagFacet(key: 'subject', displayName: '主体'),
      ];
      // 5 张素材：1/5 绿色女性，2 非绿色女性，3 绿色但含男性（应被排除），
      // 4 仅有男性（不满足必须条件）。
      final FakeSuperSearchGateway gateway = FakeSuperSearchGateway(
        catalog: <FakeSuperItem>[
          superItem(
            1,
            fileName: 'woman_green.jpg',
            tags: <int>[10],
            meta: <String, Object?>{'dominant_hue': 120},
          ),
          superItem(
            2,
            fileName: 'woman_warm.jpg',
            tags: <int>[10],
            meta: <String, Object?>{'dominant_hue': 30},
          ),
          superItem(
            3,
            fileName: 'woman_green_man.jpg',
            tags: <int>[10, 11],
            meta: <String, Object?>{'dominant_hue': 120},
          ),
          superItem(
            4,
            fileName: 'man_green.jpg',
            tags: <int>[11],
            meta: <String, Object?>{'dominant_hue': 120},
          ),
          superItem(
            5,
            fileName: 'woman_grass.jpg',
            tags: <int>[10],
            meta: <String, Object?>{'dominant_hue': 100},
          ),
        ],
        tags: tags,
        tagFacets: facets,
      );
      await pumpSuperSearchPage(tester, gateway: gateway);
      await pumpFrames(tester);

      // SearchIntentV2 → SearchPlanV3：女性为必须、男性为排除，
      // 「最好主要是绿色」编译为 should 里的 dominant_hue 软条件（不缩小结果集）。
      final SuperSearchPlan aiPlan = SuperSearchPlan.initial()
          .addMust(SuperSearchLeaf.tag(tagIds: <int>[10]))
          .addExclude(SuperSearchLeaf.tag(tagIds: <int>[11]))
          .addShould(
            SuperSearchLeaf.metadata(
              const SuperSearchMetadataFilter(
                key: 'dominant_hue',
                op: 'between',
                min: 90,
                max: 150,
              ),
            ),
            label: '画面偏绿色',
            evidence: '最好主要是绿色',
          );
      gateway.aiQueue.add(
        aiResult(
          plan: aiPlan.toJson(),
          explanation: '女性单人、排除男性，优先绿色画面',
        ),
      );
      await submitAi(tester, '单人女性，背景有路灯，不要男性，最好主要是绿色');
      await tester.pumpAndSettle();
      await pumpFrames(tester, 8);

      expect(keyFinder('super-search-ai-error'), findsNothing);
      expect(
        textOfKey(tester, 'super-search-zone-summary'),
        '必须 1 · 优先 1 · 排除 1',
      );
      expect(textOfKey(tester, 'super-search-result-count'), '结果 3 项');
      // 绿色软偏好只加权排序：1、5 命中绿色排前，非绿色女性 2 仍保留在结果中。
      expect(cardOrder(tester), <int>[5, 1, 2]);
      // 男性排除与女性必须条件均正常生效：3、4 不出现。
      expect(cardExists(tester, 3), isFalse);
      expect(cardExists(tester, 4), isFalse);
      final SuperSearchPlan applied = stateOf(tester).plan;
      expect(applied.should.length, 1);
      expect(applied.should.single.label, '画面偏绿色');
      expect(applied.should.single.evidence, '最好主要是绿色');
      expect(
        find.descendant(
          of: keyFinder('super-search-condition-should-0'),
          matching: find.textContaining('画面偏绿色'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: keyFinder('super-search-condition-should-0'),
          matching: find.textContaining('依据：最好主要是绿色'),
        ),
        findsOneWidget,
      );
      expect(keyFinder('super-search-zero-diagnosis'), findsNothing);
    });

    testWidgets('C-20 / C-24 / C-25 服务失败按类别呈现、保留原计划与结果，不伪装关键词成功', (
      WidgetTester tester,
    ) async {
      final FakeSuperSearchGateway gateway = uiGateway();
      bool settingsOpened = false;
      await pumpSuperSearchPage(
        tester,
        gateway: gateway,
        onOpenSettings: () => settingsOpened = true,
      );
      await pumpFrames(tester);
      await addTagCondition(tester, zone: 'filter', tagIds: <int>[1]);
      await pumpFrames(tester);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 2 项');
      final SuperSearchPlan planBefore = stateOf(tester).plan;

      const List<({String code, String title, String detailBit, bool settings})>
      cases = <({String code, String title, String detailBit, bool settings})>[
        (
          code: 'AI_OUTPUT_TRUNCATED',
          title: 'AI 输出被截断',
          detailBit: '缩短查询',
          settings: false,
        ),
        (
          code: TeaErrorCodes.unauthorized,
          title: 'AI 服务认证失败',
          detailBit: '凭据',
          settings: false,
        ),
        (
          code: 'AI_RATE_LIMITED',
          title: 'AI 服务请求受限（429）',
          detailBit: '稍后再试',
          settings: false,
        ),
        (
          code: TeaErrorCodes.timeout,
          title: 'AI 服务请求超时',
          detailBit: '稍后重试',
          settings: false,
        ),
        (
          code: TeaErrorCodes.internal,
          title: 'AI 服务请求失败',
          detailBit: TeaErrorCodes.internal,
          settings: false,
        ),
        (
          code: TeaErrorCodes.notFound,
          title: '尚未配置可用的 AI 服务',
          detailBit: '绑定',
          settings: true,
        ),
      ];
      for (final ({
        String code,
        String title,
        String detailBit,
        bool settings,
      })
      item in cases) {
        gateway.aiQueue.add(
          BridgeFailure(code: item.code, message: 'backend message'),
        );
        await submitAi(tester, '夜景人像');
        await tester.pumpAndSettle();
        await pumpFrames(tester);
        expect(keyFinder('super-search-ai-error'), findsOneWidget, reason: item.code);
        expect(
          find.descendant(
            of: keyFinder('super-search-ai-error'),
            matching: find.text(item.title),
          ),
          findsOneWidget,
          reason: item.code,
        );
        final String detail = textOfKey(tester, 'super-search-ai-error-detail');
        expect(detail, contains(item.detailBit), reason: item.code);
        expect(detail, contains('当前条件与结果保持不变'), reason: item.code);
        expect(keyFinder('super-search-ai-keyword-text'), findsNothing, reason: item.code);
        expect(keyFinder('super-search-ai-summary-title'), findsNothing, reason: item.code);
        expect(
          keyFinder('super-search-ai-raw-search'),
          findsOneWidget,
          reason: '${item.code} 仅在显式点击时提供按原文搜索',
        );
        expect(
          keyFinder('super-search-ai-open-settings'),
          item.settings ? findsOneWidget : findsNothing,
          reason: item.code,
        );
        expect(stateOf(tester).aiError!.code, item.code, reason: item.code);
        expect(stateOf(tester).plan, planBefore, reason: item.code);
        expect(textOfKey(tester, 'super-search-result-count'), '结果 2 项', reason: item.code);
        expect(cardOrder(tester).toSet(), <int>{1, 3}, reason: item.code);
      }

      // 未配置 AI 的「前往设置」落到回调（不产生死按钮）。
      await tapKeyVisible(tester, 'super-search-ai-open-settings');
      expect(settingsOpened, isTrue);

      // 后端返回 CANCELLED：按取消呈现，不给「按原文搜索」也不显示错误卡。
      gateway.aiQueue.add(
        const BridgeFailure(code: TeaErrorCodes.cancelled, message: 'cancelled'),
      );
      await submitAi(tester, '夜景人像');
      await tester.pumpAndSettle();
      await pumpFrames(tester);
      expect(keyFinder('super-search-ai-error'), findsNothing);
      expect(
        textOfKey(tester, 'super-search-ai-status'),
        '已取消，本次解析结果未应用。',
      );
      expect(keyFinder('super-search-ai-raw-search'), findsNothing);
      expect(stateOf(tester).aiCancelled, isTrue);
      expect(stateOf(tester).aiPhase, 'cancelled');
      expect(stateOf(tester).plan, planBefore);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 2 项');
    });

    testWidgets('C-19 显式「按原文搜索」仅在点击后触发，并清除失败状态', (
      WidgetTester tester,
    ) async {
      final FakeSuperSearchGateway gateway = uiGateway();
      await pumpSuperSearchPage(tester, gateway: gateway);
      await pumpFrames(tester);
      await addTagCondition(tester, zone: 'filter', tagIds: <int>[1]);
      await pumpFrames(tester);
      gateway.aiQueue.add(
        const BridgeFailure(
          code: 'AI_OUTPUT_TRUNCATED',
          message: 'truncated json',
        ),
      );
      await submitAi(tester, 'night');
      await tester.pumpAndSettle();
      await pumpFrames(tester);

      // 截断失败：不自动降级，原计划与结果保留。
      expect(keyFinder('super-search-ai-error'), findsOneWidget);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 2 项');
      expect(stateOf(tester).plan.mustLeaves.single.leaf.type, 'tag');
      expect(stateOf(tester).plan.mustLeaves.single.leaf.cond['value'], isNull);

      await tapKeyVisible(tester, 'super-search-ai-raw-search');
      await pumpFrames(tester);
      expect(stateOf(tester).plan.mustLeaves.single.leaf.type, 'search');
      expect(stateOf(tester).plan.mustLeaves.single.leaf.cond['value'], 'night');
      expect(stateOf(tester).aiError, isNull);
      expect(stateOf(tester).aiExplanation, '已按原文搜索：night');
      expect(keyFinder('super-search-ai-error'), findsNothing);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 2 项');
      expect(cardOrder(tester).toSet(), <int>{1, 3});
    });

    testWidgets('C-21 输入校验：空输入不可提交；超 200 字本地报错且不调用网关；200 rune 通过', (
      WidgetTester tester,
    ) async {
      final FakeSuperSearchGateway gateway = uiGateway();
      await pumpSuperSearchPage(tester, gateway: gateway);
      await pumpFrames(tester);
      expect(
        tester.widget<TeaButton>(keyFinder('super-search-ai-submit')).onPressed,
        isNull,
      );
      await tester.enterText(keyFinder('super-search-ai-input'), '   ');
      await tester.pump();
      expect(
        tester.widget<TeaButton>(keyFinder('super-search-ai-submit')).onPressed,
        isNull,
      );

      final String tooLong = '你' * 201;
      await tester.enterText(keyFinder('super-search-ai-input'), tooLong);
      await tester.pump();
      expect(
        tester.widget<TeaButton>(keyFinder('super-search-ai-submit')).onPressed,
        isNotNull,
      );
      await tester.tap(keyFinder('super-search-ai-submit'));
      await tester.pumpAndSettle();
      await pumpFrames(tester);
      expect(keyFinder('super-search-ai-input-error'), findsOneWidget);
      expect(
        textOfKey(tester, 'super-search-ai-input-error'),
        contains('不超过 200'),
      );
      expect(
        textOfKey(tester, 'super-search-ai-input-error'),
        contains('201'),
      );
      expect(gateway.aiCalls, isEmpty);
      expect(stateOf(tester).planEmpty, isTrue);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 4 项');

      // 200 rune 边界（含 emoji）原样传网关，本地错误被清除。
      final String boundary = '${'你' * 150}${'😀' * 50}';
      expect(boundary.runes.length, 200);
      gateway.aiQueue.add(aiResult(parseStatus: 'keyword'));
      await submitAi(tester, boundary);
      await tester.pumpAndSettle();
      await pumpFrames(tester);
      expect(gateway.aiCalls.length, 1);
      expect(gateway.aiCalls.single.text, boundary);
      expect(keyFinder('super-search-ai-input-error'), findsNothing);
      expect(stateOf(tester).aiError, isNull);
      expect(stateOf(tester).aiParseStatus, 'keyword');
    });

    testWidgets('C-17 / C-21 特殊字符与 emoji 原样提交；追加模式合并条件并给出 warnings', (
      WidgetTester tester,
    ) async {
      final FakeSuperSearchGateway gateway = uiGateway();
      await pumpSuperSearchPage(tester, gateway: gateway);
      await pumpFrames(tester);
      final SuperSearchPlan firstPlan = SuperSearchPlan.initial().addMust(
        SuperSearchLeaf.tag(tagIds: <int>[1]),
      );
      gateway.aiQueue.add(
        aiResult(plan: firstPlan.toJson(), explanation: '夜景'),
      );
      const String special = '“夜景” (人像) 😀 & not:模糊';
      await submitAi(tester, special);
      await tester.pumpAndSettle();
      await pumpFrames(tester);
      expect(gateway.aiCalls.single.text, special);
      expect(stateOf(tester).aiRawText, special);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 2 项');

      // 打开「追加到当前条件」开关。
      await tapKeyVisible(tester, 'super-search-ai-append');
      final SuperSearchPlan secondPlan = SuperSearchPlan.initial(
        sortBy: 'name',
        sortDir: 'asc',
      ).addMust(SuperSearchLeaf.tag(tagIds: <int>[2]));
      gateway.aiQueue.add(
        aiResult(
          plan: secondPlan.toJson(),
          sortBy: 'name',
          sortDir: 'asc',
          explanation: '再加人像',
          warnings: <String>['第 2 个概念未命中'],
        ),
      );
      await submitAi(tester, '再加人像');
      await tester.pumpAndSettle();
      await pumpFrames(tester);

      expect(gateway.aiCalls.length, 2);
      expect(stateOf(tester).aiAppended, isTrue);
      expect(
        textOfKey(tester, 'super-search-ai-summary-title'),
        '已把 AI 解析的条件追加到当前条件',
      );
      expect(keyFinder('super-search-ai-warning-0'), findsOneWidget);
      expect(keyFinder('super-search-ai-warning-1'), findsOneWidget);
      expect(
        find.descendant(
          of: keyFinder('super-search-ai-warning-0'),
          matching: find.text('第 2 个概念未命中'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: keyFinder('super-search-ai-warning-1'),
          matching: find.textContaining('排序方式未被采纳'),
        ),
        findsOneWidget,
      );
      expect(
        textOfKey(tester, 'super-search-zone-summary'),
        '必须 2 · 优先 0 · 排除 0',
      );
      expect(textOfKey(tester, 'super-search-result-count'), '结果 1 项');
      expect(cardOrder(tester), <int>[3]);
      expect(stateOf(tester).plan.mustLeaves.length, 2);
    });

    testWidgets('AI 解析在途：super-search://progress 更新阶段/耗时；取消后迟到结果被忽略', (
      WidgetTester tester,
    ) async {
      final FakeBridgeClient bridge = FakeBridgeClient();
      final FakeSuperSearchGateway gateway = uiGateway();
      final Completer<AiSearchParseResultModel> pending =
          Completer<AiSearchParseResultModel>();
      gateway.onAiParse = (String text, String requestId) => pending.future;
      await pumpSuperSearchPage(
        tester,
        gateway: gateway,
        bridge: bridge,
      );
      await pumpFrames(tester);

      await tester.enterText(keyFinder('super-search-ai-input'), '夜景人像');
      await tester.pump();
      await tester.tap(keyFinder('super-search-ai-submit'));
      await tester.pump();
      await tester.pump();
      expect(keyFinder('super-search-ai-progress'), findsOneWidget);
      expect(textOfKey(tester, 'super-search-ai-progress'), contains('排队中'));
      final String requestId = stateOf(tester).aiRequestId!;

      bridge.emitEvent(
        EventChannels.superSearchProgress,
        jsonEncode(<String, Object?>{
          'requestId': requestId,
          'phase': 'validating',
          'elapsedMs': 420,
        }),
      );
      await tester.pump();
      await tester.pump();
      expect(
        textOfKey(tester, 'super-search-ai-progress'),
        'AI 校验返回条件 · 已用时 420 毫秒',
      );

      // 不匹配 requestId 的迟到事件被忽略。
      bridge.emitEvent(
        EventChannels.superSearchProgress,
        jsonEncode(<String, Object?>{
          'requestId': 'other-request',
          'phase': 'failed',
          'elapsedMs': 9999,
        }),
      );
      await tester.pump();
      expect(
        textOfKey(tester, 'super-search-ai-progress'),
        'AI 校验返回条件 · 已用时 420 毫秒',
      );

      await tapKeyVisible(
        tester,
        'super-search-ai-cancel',
        settle: false,
      );
      expect(gateway.cancelCalls, <String>[requestId]);
      expect(stateOf(tester).aiLoading, isFalse);
      expect(stateOf(tester).aiCancelled, isTrue);
      expect(keyFinder('super-search-ai-progress'), findsNothing);
      expect(
        textOfKey(tester, 'super-search-ai-status'),
        '已取消，本次解析结果未应用。',
      );

      // 取消后迟到的成功结果不应用：计划与全库结果保持原样。
      pending.complete(
        aiResult(
          plan: SuperSearchPlan.initial()
              .addMust(SuperSearchLeaf.tag(tagIds: <int>[2]))
              .toJson(),
          explanation: '迟到的结果',
        ),
      );
      await tester.pumpAndSettle();
      await pumpFrames(tester);
      expect(stateOf(tester).planEmpty, isTrue);
      expect(stateOf(tester).aiParseStatus, isNull);
      expect(stateOf(tester).aiError, isNull);
      expect(textOfKey(tester, 'super-search-result-count'), '结果 4 项');
      expect(keyFinder('super-search-ai-error'), findsNothing);
      expect(
        textOfKey(tester, 'super-search-ai-status'),
        '已取消，本次解析结果未应用。',
      );
    });
  });

  group('查看器入口、布局与可达性', () {
    testWidgets('C-17 结果卡片双击 / Enter / Space 打开查看器：有序 id 与起始下标正确', (
      WidgetTester tester,
    ) async {
      final _RecordingLauncher launcher = _RecordingLauncher();
      final handle = tester.ensureSemantics();
      await pumpSuperSearchPage(
        tester,
        gateway: uiGateway(),
        overrides: <Override>[
          viewerLauncherProvider.overrideWithValue(launcher),
        ],
      );
      await pumpFrames(tester);
      await addTagCondition(tester, zone: 'filter', tagIds: <int>[1]);
      await pumpFrames(tester);
      expect(cardOrder(tester), <int>[3, 1]);
      expect(
        find.bySemanticsLabel(RegExp('night_portrait.mp4.*双击或按 Enter 打开查看器')),
        findsOneWidget,
      );

      // 双击打开素材 3（列表第 0 位）。
      final Finder card3 = keyFinder('super-search-card-3');
      await tester.ensureVisible(card3);
      await tester.pumpAndSettle();
      await tester.tap(card3);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(card3);
      await tester.pumpAndSettle();
      expect(launcher.opens.length, 1);
      expect(launcher.opens.single.assetId, 3);
      expect(launcher.opens.single.orderedAssetIds, <int>[3, 1]);
      expect(launcher.opens.single.startIndex, 0);

      // 键盘 Enter / Space 在卡片 1（列表第 1 位）上同样打开查看器。
      final Finder card1 = keyFinder('super-search-card-1');
      await tester.ensureVisible(card1);
      await tester.pumpAndSettle();
      final Finder cardMaterial = find.descendant(
        of: card1,
        matching: find.byType(Material),
      );
      final FocusNode node = Focus.of(tester.element(cardMaterial.first));
      node.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(launcher.opens.length, 2);
      expect(launcher.opens.last.assetId, 1);
      expect(launcher.opens.last.orderedAssetIds, <int>[3, 1]);
      expect(launcher.opens.last.startIndex, 1);

      node.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(launcher.opens.length, 3);
      expect(launcher.opens.last.assetId, 1);
      expect(launcher.opens.last.startIndex, 1);
      handle.dispose();
    });

    testWidgets('头部：标题仅一次、返回回调与 Windows/macOS 快捷键文案', (
      WidgetTester tester,
    ) async {
      int backs = 0;
      await pumpSuperSearchPage(
        tester,
        gateway: uiGateway(),
        capabilities: superSearchCaps(),
        onBack: () => backs += 1,
      );
      await pumpFrames(tester);
      expect(find.text('超级搜索'), findsOneWidget);
      expect(find.text('Ctrl+Shift+F'), findsOneWidget);
      expect(find.textContaining('⌘'), findsNothing);
      await tester.tap(keyFinder('super-search-back'));
      await tester.pumpAndSettle();
      expect(backs, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await pumpSuperSearchPage(
        tester,
        gateway: uiGateway(),
        capabilities: superSearchCaps(mac: true),
        onBack: () => backs += 1,
      );
      await pumpFrames(tester);
      expect(find.text('超级搜索'), findsOneWidget);
      expect(find.text('⌘+Shift+F'), findsOneWidget);
      expect(find.textContaining('Ctrl+'), findsNothing);
    });

    testWidgets('布局与浅深色：960×640 / 1366×768 / 1920×1080 满内容无溢出', (
      WidgetTester tester,
    ) async {
      final Map<ThemeMode, Color?> summaryColors = <ThemeMode, Color?>{};
      for (final (String name, Size size) in <(String, Size)>[
        ('compact', TeaTestViewport.compact),
        ('laptop', TeaTestViewport.laptop),
        ('fullHd', TeaTestViewport.fullHd),
      ]) {
        for (final ThemeMode mode in <ThemeMode>[
          ThemeMode.light,
          ThemeMode.dark,
        ]) {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
          final FakeSuperSearchGateway gateway = uiGateway();
          final InMemorySuperSearchPrefsNotifier prefs =
              InMemorySuperSearchPrefsNotifier(superSearchPrefs());
          await pumpSuperSearchPage(
            tester,
            gateway: gateway,
            prefsNotifier: prefs,
            size: size,
            themeMode: mode,
          );
          await pumpFrames(tester);

          await addTagCondition(tester, zone: 'filter', tagIds: <int>[1]);
          await addTagCondition(tester, zone: 'filter', tagIds: <int>[3]);
          await addTagCondition(tester, zone: 'should', tagIds: <int>[2]);
          await addTagCondition(tester, zone: 'mustNot', tagIds: <int>[2]);
          await pumpFrames(tester);
          gateway.aiQueue.add(
            const BridgeFailure(
              code: TeaErrorCodes.internal,
              message: 'server down with a long diagnostic message for layout',
            ),
          );
          await submitAi(
            tester,
            '夜景 人像 一个比较长的查询描述，用于验证窄窗口下错误卡片与条件区不会溢出',
          );
          await tester.pumpAndSettle();
          await pumpFrames(tester);

          expect(
            tester.takeException(),
            isNull,
            reason: '$name / $mode 不应出现布局溢出或未捕获异常',
          );
          expect(find.text('超级搜索'), findsOneWidget);
          expect(keyFinder('super-search-zone-summary'), findsOneWidget);
          expect(keyFinder('super-search-zone-filter'), findsOneWidget);
          expect(keyFinder('super-search-zone-should'), findsOneWidget);
          expect(keyFinder('super-search-zone-mustNot'), findsOneWidget);
          expect(keyFinder('super-search-zero-diagnosis'), findsOneWidget);
          expect(keyFinder('super-search-ai-error'), findsOneWidget);
          expect(
            stateOf(tester).counts.summary,
            '必须 2 · 优先 1 · 排除 1',
          );
          final Color? color = tester
              .widget<Text>(keyFinder('super-search-zone-summary'))
              .style
              ?.color;
          final TeaThemeExtension tea = Theme.of(
            tester.element(keyFinder('super-search-zone-summary')),
          ).extension<TeaThemeExtension>()!;
          expect(color, tea.text, reason: '$name / $mode 应使用主题 token');
          if (name == 'compact') {
            summaryColors[mode] = color;
          }
        }
      }
      expect(summaryColors[ThemeMode.light], isNot(summaryColors[ThemeMode.dark]));
    });
  });
}
