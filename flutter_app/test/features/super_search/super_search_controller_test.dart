import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs_provider.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_controller.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_diagnostics.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_gateway.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_models.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_plan.dart';

import 'support.dart';

const List<SuperSearchTag> _tags = <SuperSearchTag>[
  SuperSearchTag(id: 1, name: '夜景', facetKey: 'scene'),
  SuperSearchTag(id: 2, name: '人像', facetKey: 'scene'),
  SuperSearchTag(id: 3, name: '模糊', facetKey: 'quality'),
];

const List<SuperSearchTagFacet> _facets = <SuperSearchTagFacet>[
  SuperSearchTagFacet(key: 'scene', displayName: '场景'),
  SuperSearchTagFacet(key: 'quality', displayName: '质量'),
];

/// 默认目录：1=夜景，2=人像，3=夜景+人像（视频），4=未打标。
/// 标签 3「模糊」没有任何素材，用来构造 selfEmpty 条件。
List<FakeSuperItem> _catalog() => <FakeSuperItem>[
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

FakeSuperSearchGateway _gateway({List<FakeSuperItem>? catalog}) {
  return FakeSuperSearchGateway(
    catalog: catalog ?? _catalog(),
    tags: _tags,
    tagFacets: _facets,
  );
}

class _Rig {
  _Rig({
    required this.container,
    required this.gateway,
    required this.prefs,
    required this.controller,
  });

  final ProviderContainer container;
  final FakeSuperSearchGateway gateway;
  final InMemorySuperSearchPrefsNotifier prefs;
  final SuperSearchController controller;

  SuperSearchState get state =>
      container.read(superSearchControllerProvider);
}

_Rig _createRig({
  FakeSuperSearchGateway? gateway,
  InMemorySuperSearchPrefsNotifier? prefsNotifier,
  UiPrefs? prefs,
}) {
  final FakeSuperSearchGateway gw = gateway ?? _gateway();
  final InMemorySuperSearchPrefsNotifier p =
      prefsNotifier ??
      InMemorySuperSearchPrefsNotifier(prefs ?? superSearchPrefs());
  final ProviderContainer container = ProviderContainer(
    retry: (int count, Object error) => null,
    overrides: <Override>[
      superSearchGatewayProvider.overrideWithValue(gw),
      uiPrefsProvider.overrideWith(() => p),
    ],
  );
  final SuperSearchController controller = container.read(
    superSearchControllerProvider.notifier,
  );
  final _Rig rig = _Rig(
    container: container,
    gateway: gw,
    prefs: p,
    controller: controller,
  );
  addTearDown(container.dispose);
  return rig;
}

Future<void> _waitFor(
  bool Function() predicate, {
  String reason = 'condition',
  int maxTurns = 500,
}) async {
  for (int i = 0; i < maxTurns; i++) {
    if (predicate()) return;
    await Future<void>.delayed(Duration.zero);
  }
  fail('Timed out waiting for $reason');
}

Future<void> _settle([int turns = 8]) async {
  for (int i = 0; i < turns; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

FakeSuperSearchGateway _disjointGateway() {
  return FakeSuperSearchGateway(
    catalog: <FakeSuperItem>[
      superItem(1, fileName: 'night.jpg', tags: <int>[1]),
      superItem(2, fileName: 'portrait.jpg', tags: <int>[2]),
    ],
    tags: _tags,
    tagFacets: _facets,
  );
}

/// 偏好写入必然失败的替身（模拟磁盘满 / 权限不足）。
class _ThrowingPrefsNotifier extends InMemorySuperSearchPrefsNotifier {
  _ThrowingPrefsNotifier(super.initial);

  @override
  Future<void> setSuperSearchPlan(Map<String, Object?>? plan) async {
    throw StateError('disk full');
  }
}

void main() {
  group('初始化 / 持久化（C-12 / C-16）', () {
    test('C-12 initialize 恢复已保存计划与最近字段，并加载标签与结果', () async {
      final SuperSearchPlan saved = SuperSearchPlan.initial()
          .addMust(SuperSearchLeaf.tag(tagIds: <int>[1]))
          .addExclude(SuperSearchLeaf.tag(tagIds: <int>[2]))
          .addShould(SuperSearchLeaf.tag(tagIds: <int>[2]))
          .setSort('name', 'asc');
      final _Rig rig = _createRig(
        prefs: superSearchPrefs(
          plan: saved.toJson(),
          recentFields: <String>['metadata', 'tag', 'facetNumber'],
        ),
      );
      await rig.controller.initialize();
      final SuperSearchState state = rig.state;
      expect(state.hydrated, isTrue);
      expect(state.plan, saved.normalized());
      expect(state.counts.summary, '必须 1 · 优先 1 · 排除 1');
      expect(state.recentFields, <String>['metadata', 'tag', 'facetNumber']);
      // 标签在后台异步加载，不阻塞搜索；等它落到状态后再断言。
      await _waitFor(
        () => rig.state.tagNames[1] == '夜景' && rig.state.tagFacets.length == 2,
        reason: 'tag helpers loaded',
      );
      expect(rig.state.tagNames[1], '夜景');
      expect(rig.state.tagFacets.length, 2);
      expect(rig.gateway.listTagFacetsCalls, 1);
      expect(rig.gateway.listTagsCalls, 1);
      expect(state.preferenceWarning, isNull);
      // 已保存计划直接用于查询，不写回、不走全库。
      expect(rig.gateway.listByPlanCalls.length, 1);
      expect(rig.gateway.listAllCalls, isEmpty);
      expect(rig.prefs.planWrites, 0);
      // filter=夜景 AND NOT 人像 → 只剩素材 1。
      expect(state.total, 1);
      expect(state.items.map((SuperSearchAsset a) => a.id), <int>[1]);
      expect(state.loading, isFalse);
      final Map<String, Object?> sent = rig.gateway.listByPlanCalls.single.plan;
      expect(
        sent['filter'],
        superSearchLeafExpr(SuperSearchLeaf.tag(tagIds: <int>[1])),
      );
      expect(sent['minimumShouldMatch'], 0);
    });

    test('C-12 initialize 丢弃更新版本计划并给出警告、清除已保存的旧计划', () async {
      final _Rig rig = _createRig(
        prefs: superSearchPrefs(
          plan: <String, Object?>{
            'planSchemaVersion': 99,
            'filter': superSearchLeafExpr(
              SuperSearchLeaf.tag(tagIds: <int>[1]),
            ),
          },
        ),
      );
      await rig.controller.initialize();
      final SuperSearchState state = rig.state;
      expect(state.hydrated, isTrue);
      expect(state.planEmpty, isTrue);
      expect(state.preferenceWarning, '保存的搜索条件来自更新版本，已重置。');
      expect(rig.gateway.listAllCalls.length, 1);
      expect(rig.gateway.listByPlanCalls, isEmpty);
      expect(state.total, 4);
      await _waitFor(
        () => rig.prefs.latest.superSearchPlan == null,
        reason: 'cleared saved future-version plan',
      );
      expect(rig.prefs.writtenPlans.last, isNull);
      rig.controller.dismissPreferenceWarning();
      expect(rig.state.preferenceWarning, isNull);
    });

    test('C-12 initialize 遇到无有效内容的计划回退空计划并走全库', () async {
      final _Rig rig = _createRig(
        prefs: superSearchPrefs(
          plan: <String, Object?>{
            'planSchemaVersion': 3,
            'filter': 'not-an-expr',
            'should': <Object?>[
              <String, Object?>{'cond': <String, Object?>{'type': 'tag'}},
            ],
          },
        ),
      );
      await rig.controller.initialize();
      expect(rig.state.planEmpty, isTrue);
      expect(rig.state.preferenceWarning, isNull);
      expect(rig.gateway.listAllCalls.length, 1);
      expect(rig.gateway.listByPlanCalls, isEmpty);
      expect(rig.state.total, 4);
    });

    test('C-12 最近字段恢复时清洗 excludeTag / 空串 / 重复 / 越界项', () async {
      const UiPrefs raw = UiPrefs(
        panelWidths: <String, double>{},
        superSearchPlan: null,
        superSearchRecentFields: <String>[
          'excludeTag',
          'metadata',
          'metadata',
          '',
          '  tag  ',
          'facetNumber',
          'assetType',
        ],
        manualWorkbenchRef: null,
        floatingAssistantPos: null,
      );
      final _Rig rig = _createRig(prefs: raw);
      await rig.controller.initialize();
      expect(rig.state.recentFields, <String>['metadata', 'tag', 'facetNumber']);
    });
  });

  group('计划求值与三区语义（C-01 / C-03 / C-06 / C-14 / C-15 / C-16）', () {
    test('C-16 空条件走全库浏览，不调用 listAssetsByPlan', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      final SuperSearchState state = rig.state;
      expect(rig.gateway.listAllCalls.length, 1);
      expect(rig.gateway.listAllCalls.single.offset, 0);
      expect(rig.gateway.listAllCalls.single.limit, superSearchPageSize);
      expect(rig.gateway.listByPlanCalls, isEmpty);
      expect(state.total, 4);
      expect(state.items.map((SuperSearchAsset a) => a.id), <int>[4, 3, 2, 1]);
      expect(state.softOnly, isFalse);
      expect(state.listError, isNull);
      expect(state.diagnostics, isNull);
      expect(state.counts.summary, '必须 0 · 优先 0 · 排除 0');
    });

    test('C-01 / C-06 必须条件收窄结果并持久化计划与最近字段', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(
        () => rig.state.total == 2 && !rig.state.loading,
        reason: 'must tag shrinks results',
      );
      expect(
        rig.state.items.map((SuperSearchAsset a) => a.id).toSet(),
        <int>{1, 3},
      );
      expect(rig.state.counts.summary, '必须 1 · 优先 0 · 排除 0');
      expect(rig.state.plan.mustLeaves.single.leaf.type, 'tag');
      expect(rig.gateway.listByPlanCalls.length, 1);
      expect(rig.gateway.listByPlanCalls.single.plan['filter'], isNotNull);
      expect(rig.gateway.listAllCalls.length, 1);

      await _waitFor(
        () => rig.prefs.latest.superSearchPlan != null,
        reason: 'plan persisted',
      );
      final SuperSearchPlanDecodeResult decoded = SuperSearchPlan.decode(
        rig.prefs.latest.superSearchPlan,
      );
      expect(decoded.plan, rig.state.plan);
      expect(rig.prefs.writtenPlans.last, rig.state.plan.toJson());
      await _waitFor(
        () => rig.prefs.latest.superSearchRecentFields.isNotEmpty,
        reason: 'recent field persisted',
      );
      expect(rig.state.recentFields, <String>['tag']);
      expect(rig.prefs.latest.superSearchRecentFields, <String>['tag']);
      expect(rig.prefs.writtenRecent.last, <String>['tag']);
    });

    test('C-06 移除条件后恢复全库，计数同步且清空持久化计划', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(() => rig.state.total == 2 && !rig.state.loading);
      await _waitFor(() => rig.prefs.latest.superSearchPlan != null);
      rig.controller.removeAt(SuperSearchZone.filter, <int>[0]);
      await _waitFor(
        () => rig.state.total == 4 && !rig.state.loading,
        reason: 'removing leaf restores full library',
      );
      expect(rig.state.planEmpty, isTrue);
      expect(rig.state.counts.summary, '必须 0 · 优先 0 · 排除 0');
      expect(rig.gateway.listByPlanCalls.length, 1);
      expect(rig.gateway.listAllCalls.length, 2);
      await _waitFor(
        () => rig.prefs.latest.superSearchPlan == null,
        reason: 'empty plan persisted as null',
      );
      expect(rig.prefs.writtenPlans.last, isNull);
    });

    test('C-12 持久化往返：重启后由偏好重建完整计划（含三区与排序）', () async {
      final _Rig first = _createRig();
      await first.controller.initialize();
      first.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      first.controller.addExclude(SuperSearchLeaf.tag(tagIds: <int>[2]));
      first.controller.addShould(
        SuperSearchLeaf.metadata(
          const SuperSearchMetadataFilter(key: 'width', op: 'gte', value: 1000),
        ),
        label: '高分辨率',
      );
      first.controller.setSort('name', 'asc');
      await _waitFor(
        () =>
            first.prefs.latest.superSearchPlan != null &&
            first.state.plan.sortBy == 'name' &&
            first.state.plan.sortDir == 'asc' &&
            first.state.plan.should.length == 1 &&
            first.state.plan.excludeLeaves.length == 1 &&
            !first.state.loading,
        reason: 'first session persisted full plan',
      );
      final Map<String, Object?> saved = Map<String, Object?>.of(
        first.prefs.latest.superSearchPlan!,
      );
      final SuperSearchPlan firstPlan = first.state.plan;

      // 用同一份已落盘偏好重建容器，模拟重启应用再进超级搜索。
      final _Rig restarted = _createRig(
        prefsNotifier: InMemorySuperSearchPrefsNotifier(
          superSearchPrefs(plan: saved, recentFields: <String>['metadata']),
        ),
      );
      await restarted.controller.initialize();
      expect(restarted.state.plan, firstPlan);
      expect(restarted.state.plan.sortBy, 'name');
      expect(restarted.state.plan.sortDir, 'asc');
      expect(restarted.state.counts.summary, '必须 1 · 优先 1 · 排除 1');
      // 同一语义：夜景 AND NOT 人像；优先高分辨率只调顺序。
      expect(restarted.state.total, 1);
      expect(restarted.state.items.single.id, 1);
      expect(restarted.prefs.latest.superSearchRecentFields, <String>['metadata']);
    });

    test('C-15 只加优先区：结果仍为全库并按偏好排序（优先条件不淘汰）', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      rig.controller.addShould(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(
        () => !rig.state.loading && rig.gateway.listByPlanCalls.length == 1,
        reason: 'should refresh done',
      );
      final SuperSearchState state = rig.state;
      expect(state.total, 4);
      expect(state.items.length, 4);
      // 命中优先标签的 3、1 在前（3 是视频，同分时按 created_at desc）。
      expect(state.items.map((SuperSearchAsset a) => a.id), <int>[3, 1, 4, 2]);
      expect(state.softOnly, isTrue);
      expect(state.counts.summary, '必须 0 · 优先 1 · 排除 0');
      final Map<String, Object?> sent = rig.gateway.listByPlanCalls.single.plan;
      expect(sent['filter'], isNull);
      expect(sent['mustNot'], isNull);
      expect(sent['minimumShouldMatch'], 0);
      expect((sent['should']! as List<Object?>).length, 1);
      expect(state.plan.should.single.weight, 2.0);
      expect(state.diagnostics, isNull);
    });

    test('C-03 排除区 any / all 两态结果方向不同且 AST 连接词同步', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      rig.controller.addExclude(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(
        () => rig.state.total == 2 && !rig.state.loading,
        reason: 'exclude tag1: 2 items left',
      );
      expect(
        rig.state.items.map((SuperSearchAsset a) => a.id).toSet(),
        <int>{2, 4},
      );
      rig.controller.addExclude(SuperSearchLeaf.tag(tagIds: <int>[2]));
      await _waitFor(
        () => rig.state.total == 1 && !rig.state.loading,
        reason: 'exclude any of tag1/tag2 leaves only untagged',
      );
      expect(rig.state.items.single.id, 4);
      expect(rig.state.plan.excludeMode, SuperSearchExcludeMode.any);
      expect(rig.state.plan.excludeLeaves.length, 2);
      expect(
        rig.gateway.listByPlanCalls.last.plan['mustNot']! as Map<String, Object?>,
        containsPair('op', 'or'),
      );
      final int callsBefore = rig.gateway.listByPlanCalls.length;

      rig.controller.setExcludeMode(SuperSearchExcludeMode.all);
      await _waitFor(
        () => rig.state.total == 3 && !rig.state.loading,
        reason: 'exclude all: only both-tagged item removed',
      );
      expect(
        rig.state.items.map((SuperSearchAsset a) => a.id).toSet(),
        <int>{1, 2, 4},
      );
      expect(rig.state.plan.excludeMode, SuperSearchExcludeMode.all);
      expect(rig.gateway.listByPlanCalls.length, callsBefore + 1);
      expect(
        rig.gateway.listByPlanCalls.last.plan['mustNot']! as Map<String, Object?>,
        containsPair('op', 'and'),
      );
      await _waitFor(() => rig.prefs.latest.superSearchPlan != null);
      expect(
        SuperSearchPlan.decode(rig.prefs.latest.superSearchPlan).plan!
            .excludeMode,
        SuperSearchExcludeMode.all,
      );

      // 同态切换是无效操作：不重查、不写偏好。
      final int callsAfterAll = rig.gateway.listByPlanCalls.length;
      final int writesAfterAll = rig.prefs.planWrites;
      rig.controller.setExcludeMode(SuperSearchExcludeMode.all);
      await _settle();
      expect(rig.gateway.listByPlanCalls.length, callsAfterAll);
      expect(rig.prefs.planWrites, writesAfterAll);

      rig.controller.setExcludeMode(SuperSearchExcludeMode.any);
      await _waitFor(
        () => rig.state.total == 1 && !rig.state.loading,
        reason: 'toggle back to any',
      );
      expect(rig.state.items.single.id, 4);
    });

    test('C-14 必须区×排除区同标签冲突：结果为零并产出诊断，不静默返回全库', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(() => rig.state.total == 2 && !rig.state.loading);
      rig.controller.addExclude(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(
        () =>
            rig.state.total == 0 &&
            !rig.state.loading &&
            rig.state.diagnostics != null,
        reason: 'conflict yields zero + diagnostics',
      );
      final SuperSearchState state = rig.state;
      expect(state.items, isEmpty);
      expect(state.total, 0);
      expect(state.total, isNot(4));
      expect(state.counts.summary, '必须 1 · 优先 0 · 排除 1');
      final List<SuperSearchDiagnosisItem> items = state.zeroDiagnosisItems;
      expect(items.length, 2);
      expect(
        items.map((SuperSearchDiagnosisItem item) => item.zone).toSet(),
        <SuperSearchZone>{SuperSearchZone.filter, SuperSearchZone.mustNot},
      );
      for (final SuperSearchDiagnosisItem item in items) {
        expect(item.kind, SuperSearchZeroKind.zeroing);
        expect(item.message, '这个条件把结果筛空了');
        expect(item.suggestion, contains('放宽'));
        expect(item.label, contains('夜景'));
        expect(item.delta, 2);
      }
      final SuperSearchDiagnosisItem excluded = items.firstWhere(
        (SuperSearchDiagnosisItem item) =>
            item.zone == SuperSearchZone.mustNot,
      );
      expect(excluded.suggestion, contains('排除'));
      expect(rig.gateway.diagnoseCalls.length, 1);
      final int revision = rig.gateway.diagnoseCalls.single.planRevision;
      expect(revision, state.planRevision);
      expect(
        state.diagnostics!.leaves.every(
          (LeafDiagnosticModel leaf) => leaf.planRevision == revision,
        ),
        isTrue,
      );
    });

    test('C-11 零结果诊断：selfEmpty 只归因无人标签，移除后结果恢复', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(() => rig.state.total == 2 && !rig.state.loading);
      // 标签 3「模糊」没有任何素材。
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[3]));
      await _waitFor(
        () =>
            rig.state.total == 0 &&
            !rig.state.loading &&
            rig.state.diagnostics != null,
        reason: 'selfEmpty zero diagnosis ready',
      );
      final List<SuperSearchDiagnosisItem> items =
          rig.state.zeroDiagnosisItems;
      expect(items.length, 1, reason: '有匹配的夜景叶不应被误报为肇事者');
      final SuperSearchDiagnosisItem culprit = items.single;
      expect(culprit.zone, SuperSearchZone.filter);
      expect(culprit.path, <int>[1]);
      expect(culprit.kind, SuperSearchZeroKind.selfEmpty);
      expect(culprit.message, '这个条件本身就没有匹配项');
      expect(culprit.label, contains('模糊'));
      expect(culprit.suggestion, contains('放宽'));
      expect(culprit.selfCount, 0);
      expect(culprit.delta, 2);

      // 移除肇事条件 → 结果恢复、诊断清空（归零可证伪）。
      rig.controller.removeAt(culprit.zone, culprit.path);
      await _waitFor(
        () => rig.state.total == 2 && !rig.state.loading,
        reason: 'removing selfEmpty culprit recovers results',
      );
      expect(rig.state.diagnostics, isNull);
      expect(rig.state.zeroDiagnosisItems, isEmpty);
      expect(
        rig.state.items.map((SuperSearchAsset a) => a.id).toSet(),
        <int>{1, 3},
      );
    });

    test('C-11 移除肇事条件后归零诊断清空、结果恢复（归零可证伪）', () async {
      final _Rig rig = _createRig(gateway: _disjointGateway());
      await rig.controller.initialize();
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(() => rig.state.total == 1 && !rig.state.loading);
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[2]));
      await _waitFor(
        () =>
            rig.state.total == 0 &&
            !rig.state.loading &&
            rig.state.diagnostics != null,
        reason: 'disjoint tags yield zero with diagnosis',
      );
      final List<SuperSearchDiagnosisItem> items =
          rig.state.zeroDiagnosisItems;
      expect(items.length, 2);
      for (final SuperSearchDiagnosisItem item in items) {
        expect(item.kind, SuperSearchZeroKind.zeroing);
        expect(item.delta, 1);
        expect(item.suggestion, contains('放宽'));
      }
      final SuperSearchDiagnosisItem culprit = items.first;
      rig.controller.removeAt(culprit.zone, culprit.path);
      await _waitFor(
        () => rig.state.total == 1 && !rig.state.loading,
        reason: 'removing culprit recovers one result',
      );
      expect(rig.state.items.single.id, 2);
      expect(rig.state.diagnostics, isNull);
      expect(rig.state.zeroDiagnosisItems, isEmpty);
      final Map<String, Object?> sent = rig.gateway.listByPlanCalls.last.plan;
      expect(
        sent['filter'],
        superSearchLeafExpr(SuperSearchLeaf.tag(tagIds: <int>[2])),
      );
    });

    test('C-11 过期诊断（计划代次已变化）整批丢弃，不污染当前计划', () async {
      final _Rig rig = _createRig(gateway: _disjointGateway());
      await rig.controller.initialize();
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(() => rig.state.total == 1 && !rig.state.loading);

      final Completer<PlanDiagnosticsModel> pending =
          Completer<PlanDiagnosticsModel>();
      rig.gateway.onDiagnose = (Map<String, Object?> plan, int revision) =>
          pending.future;
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[2]));
      await _waitFor(
        () => rig.gateway.diagnoseCalls.isNotEmpty,
        reason: 'diagnose request issued',
      );
      final int staleRevision = rig.gateway.diagnoseCalls.last.planRevision;

      // 诊断在途时移除第一个条件：计划代次递增，结果恢复为 1。
      rig.controller.removeAt(SuperSearchZone.filter, <int>[0]);
      await _waitFor(
        () => rig.state.total == 1 && !rig.state.loading,
        reason: 'plan changed while diagnosis in flight',
      );
      pending.complete(
        PlanDiagnosticsModel(
          leaves: <LeafDiagnosticModel>[
            LeafDiagnosticModel(
              zone: 'filter',
              path: const <int>[0],
              planRevision: staleRevision,
              label: '标签：夜景',
              selfCount: 1,
              resultCount: 0,
              countWithoutLeaf: 1,
              delta: 1,
            ),
          ],
          should: const <ShouldDiagnosticModel>[],
          warnings: const <SearchWarningModel>[],
        ),
      );
      await _settle();
      expect(rig.state.diagnostics, isNull);
      expect(rig.state.diagnosticsRevision, -1);
      expect(rig.state.zeroDiagnosisItems, isEmpty);
      expect(rig.state.total, 1);
      expect(rig.state.items.single.id, 2);
    });

    test('C-11 诊断返回的 planRevision 与请求不符时整批丢弃（不变式 9）', () async {
      final _Rig rig = _createRig(gateway: _disjointGateway());
      await rig.controller.initialize();
      rig.gateway.onDiagnose =
          (Map<String, Object?> plan, int revision) async {
            return PlanDiagnosticsModel(
              leaves: <LeafDiagnosticModel>[
                LeafDiagnosticModel(
                  zone: 'filter',
                  path: const <int>[0],
                  planRevision: revision + 99,
                  label: '标签：夜景',
                  selfCount: 1,
                  resultCount: 0,
                  countWithoutLeaf: 1,
                  delta: 1,
                ),
              ],
              should: <ShouldDiagnosticModel>[
                ShouldDiagnosticModel(
                  index: 0,
                  planRevision: revision + 99,
                  label: '标签：人像',
                  hitCount: 1,
                  totalCount: 0,
                ),
              ],
              warnings: const <SearchWarningModel>[],
            );
          };
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[2]));
      await _waitFor(
        () =>
            rig.state.total == 0 &&
            rig.gateway.diagnoseCalls.isNotEmpty &&
            !rig.state.loading,
        reason: 'stale-revision diagnosis finished',
      );
      await _settle();
      expect(rig.state.diagnostics, isNull);
      expect(rig.state.zeroDiagnosisItems, isEmpty);
      expect(rig.state.total, 0);
    });

    test('C-11 诊断失败不覆盖零结果状态、不伪装诊断成功', () async {
      final _Rig rig = _createRig(gateway: _disjointGateway());
      await rig.controller.initialize();
      rig.gateway.diagnoseError = const BridgeFailure(
        code: TeaErrorCodes.timeout,
        message: 'diagnose timeout',
      );
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[2]));
      await _waitFor(
        () =>
            rig.state.total == 0 &&
            !rig.state.loading &&
            rig.gateway.diagnoseCalls.isNotEmpty,
        reason: 'list zero with failing diagnose',
      );
      await _settle();
      expect(rig.state.total, 0);
      expect(rig.state.items, isEmpty);
      expect(rig.state.loading, isFalse);
      expect(rig.state.listError, isNull);
      expect(rig.state.diagnostics, isNull);
      expect(rig.state.zeroDiagnosisItems, isEmpty);
    });

    test('不完整条件被拒绝：不改变计划、不触发查询与偏好写入', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      final int revision = rig.state.planRevision;
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: const <int>[]));
      rig.controller.addMust(
        SuperSearchLeaf.metadata(
          const SuperSearchMetadataFilter(
            key: 'width',
            op: 'between',
            min: 100,
            max: 10,
          ),
        ),
      );
      rig.controller.addExclude(SuperSearchLeaf.tag(tagIds: const <int>[]));
      rig.controller.addShould(SuperSearchLeaf.tag(tagIds: const <int>[]));
      await _settle();
      expect(rig.state.planEmpty, isTrue);
      expect(rig.state.planRevision, revision);
      expect(rig.gateway.listByPlanCalls, isEmpty);
      expect(rig.gateway.listAllCalls.length, 1);
      expect(rig.prefs.planWrites, 0);
    });

    test('C-02 优先区 moveShould 重排并重算权重，越界移动为无效操作', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      rig.controller.addShould(SuperSearchLeaf.tag(tagIds: <int>[1]));
      rig.controller.addShould(SuperSearchLeaf.tag(tagIds: <int>[2]));
      rig.controller.addShould(SuperSearchLeaf.tag(tagIds: <int>[3]));
      await _waitFor(
        () =>
            rig.state.plan.should.length == 3 &&
            !rig.state.loading &&
            rig.gateway.listByPlanCalls.isNotEmpty,
        reason: 'three should clauses applied',
      );
      await _settle();
      expect(
        rig.state.plan.should.map((SuperSearchShouldClause c) => c.weight),
        <double>[2.0, 1.0, 0.5],
      );

      final int callsBefore = rig.gateway.listByPlanCalls.length;
      rig.controller.moveShould(1, -1);
      await _waitFor(
        () =>
            rig.gateway.listByPlanCalls.length == callsBefore + 1 &&
            !rig.state.loading,
        reason: 'moveShould refreshes',
      );
      // 顺序变为 [人像, 夜景, 模糊]；权重按新位置重算。
      expect(
        rig.state.plan.should.map(
          (SuperSearchShouldClause c) => c.leaf.tagIds.single,
        ),
        <int>[2, 1, 3],
      );
      expect(
        rig.state.plan.should.map((SuperSearchShouldClause c) => c.weight),
        <double>[2.0, 1.0, 0.5],
      );
      final List<Object?> sentShould =
          rig.gateway.listByPlanCalls.last.plan['should']! as List<Object?>;
      expect(
        ((sentShould.first! as Map<String, Object?>)['cond']!
            as Map<String, Object?>)['tagIds'],
        <int>[2],
      );
      // 排序：3 命中 人像+夜景? 命中权重 2.0+1.0=3.0；2 命中人像 2.0；
      // 1 命中夜景 1.0；4 无命中 0。
      expect(
        rig.state.items.map((SuperSearchAsset a) => a.id),
        <int>[3, 2, 1, 4],
      );
      final int revisionAfterMove = rig.state.planRevision;
      final int callsAfterMove = rig.gateway.listByPlanCalls.length;
      rig.controller.moveShould(0, -1);
      rig.controller.moveShould(2, 1);
      rig.controller.moveShould(-1, 1);
      rig.controller.moveShould(5, -1);
      await _settle();
      expect(rig.state.planRevision, revisionAfterMove);
      expect(rig.gateway.listByPlanCalls.length, callsAfterMove);
      expect(
        rig.state.plan.should.map(
          (SuperSearchShouldClause c) => c.leaf.tagIds.single,
        ),
        <int>[2, 1, 3],
      );
    });

    test('C-02 / C-06 优先区上限 12 条，超过不生效', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      for (int i = 0; i < 13; i++) {
        rig.controller.addShould(
          SuperSearchLeaf.metadata(
            SuperSearchMetadataFilter(key: 'width', op: 'eq', value: 100 + i),
          ),
        );
      }
      await _waitFor(
        () =>
            rig.state.plan.should.length == 12 &&
            !rig.state.loading &&
            rig.gateway.listByPlanCalls.length == 12,
        reason: 'should capped at 12 clauses',
      );
      await _settle();
      expect(rig.state.plan.should.length, 12);
      expect(rig.state.counts.should, 12);
      expect(rig.gateway.listByPlanCalls.length, 12);
      expect(
        (rig.state.plan.toJson()['should']! as List<Object?>).length,
        12,
      );
    });

    test('clearZone / clearAll：清空条件恢复全库、清空 AI 提示并持久化 null（C-12）', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      rig.controller.addExclude(SuperSearchLeaf.tag(tagIds: <int>[2]));
      rig.controller.addShould(SuperSearchLeaf.tag(tagIds: <int>[3]));
      await _waitFor(
        () =>
            rig.state.total == 1 &&
            !rig.state.loading &&
            rig.state.plan.should.length == 1 &&
            rig.state.plan.excludeLeaves.length == 1 &&
            rig.state.plan.mustLeaves.length == 1,
        reason: 'all three zones applied',
      );
      expect(rig.state.counts.summary, '必须 1 · 优先 1 · 排除 1');

      rig.controller.clearZone(SuperSearchZone.should);
      await _waitFor(
        () => rig.state.counts.should == 0 && !rig.state.loading,
        reason: 'should zone cleared',
      );
      expect(rig.state.total, 1);
      // again 清空空优先区是无效操作。
      final int callsBefore = rig.gateway.listByPlanCalls.length;
      rig.controller.clearZone(SuperSearchZone.should);
      await _settle();
      expect(rig.gateway.listByPlanCalls.length, callsBefore);

      rig.controller.clearZone(SuperSearchZone.mustNot);
      await _waitFor(
        () => rig.state.total == 2 && !rig.state.loading,
        reason: 'exclude zone cleared → filter tag1 only',
      );
      expect(rig.state.counts.summary, '必须 1 · 优先 0 · 排除 0');

      rig.controller.clearAll();
      // clearAll 同步清空结果与提示，再异步回落全库。
      expect(rig.state.planEmpty, isTrue);
      expect(rig.state.items, isEmpty);
      expect(rig.state.total, 0);
      await _waitFor(
        () => rig.state.total == 4 && !rig.state.loading,
        reason: 'clearAll reloads full library',
      );
      await _waitFor(
        () => rig.prefs.latest.superSearchPlan == null,
        reason: 'clearAll persists null plan',
      );
      expect(rig.state.counts.summary, '必须 0 · 优先 0 · 排除 0');
      expect(rig.state.diagnostics, isNull);
      expect(rig.state.aiParseStatus, isNull);
      expect(rig.state.aiError, isNull);
      expect(rig.state.preferenceWarning, isNull);
      expect(rig.gateway.listAllCalls.length, 2);
    });

    test('setSort 修改排序并重查；非法排序字段/方向被钳制（C-06）', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(() => rig.state.total == 2 && !rig.state.loading);
      // 默认 created_at desc → 素材 3 在 1 前。
      expect(rig.state.items.map((SuperSearchAsset a) => a.id), <int>[3, 1]);

      rig.controller.setSort('name', 'asc');
      await _waitFor(
        () =>
            rig.state.plan.sortBy == 'name' &&
            rig.gateway.listByPlanCalls.length == 2 &&
            !rig.state.loading,
        reason: 'sort by name asc refreshed',
      );
      expect(rig.state.plan.sortDir, 'asc');
      // night.jpg < night_portrait.mp4（'.' < '_'）→ 素材 1 在 3 前。
      expect(rig.state.items.map((SuperSearchAsset a) => a.id), <int>[1, 3]);
      expect(
        rig.gateway.listByPlanCalls.last.plan['ranking'],
        <String, Object?>{'type': 'field', 'key': 'name', 'dir': 'asc'},
      );
      await _waitFor(() => rig.prefs.latest.superSearchPlan != null);
      expect(
        SuperSearchPlan.decode(rig.prefs.latest.superSearchPlan).plan!.sortBy,
        'name',
      );

      rig.controller.setSort('bogus', 'weird');
      await _waitFor(
        () =>
            rig.state.plan.sortBy == 'created_at' &&
            rig.state.plan.sortDir == 'desc' &&
            rig.gateway.listByPlanCalls.length == 3 &&
            !rig.state.loading,
        reason: 'invalid sort clamped',
      );
      expect(rig.state.items.map((SuperSearchAsset a) => a.id), <int>[3, 1]);
      expect(
        rig.gateway.listByPlanCalls.last.plan['ranking'],
        <String, Object?>{'type': 'field', 'key': 'created_at', 'dir': 'desc'},
      );
    });

    test('loadMore 分页去重追加；hasMore=false 时再次加载是无效操作', () async {
      final FakeSuperSearchGateway gateway = FakeSuperSearchGateway(
        catalog: <FakeSuperItem>[
          for (int i = 1; i <= 70; i++)
            superItem(i, fileName: 'bulk$i.jpg', tags: <int>[1]),
        ],
        tags: _tags,
        tagFacets: _facets,
      );
      final _Rig rig = _createRig(gateway: gateway);
      await rig.controller.initialize();
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(
        () => rig.state.total == 70 && !rig.state.loading,
        reason: 'first page loaded',
      );
      expect(rig.state.items.length, 60);
      expect(rig.state.hasMore, isTrue);
      await rig.controller.loadMore();
      expect(rig.state.items.length, 70);
      expect(rig.state.hasMore, isFalse);
      expect(rig.state.loadingMore, isFalse);
      expect(
        rig.state.items.map((SuperSearchAsset a) => a.id).toSet().length,
        70,
      );
      expect(rig.gateway.listByPlanCalls.length, 2);
      expect(rig.gateway.listByPlanCalls.last.offset, 60);

      await rig.controller.loadMore();
      await _settle();
      expect(rig.state.items.length, 70);
      expect(rig.gateway.listByPlanCalls.length, 2);
    });

    test('loadMore 对跨页重复 id 去重，不产生重复卡片', () async {
      final FakeSuperSearchGateway gateway = _gateway();
      int call = 0;
      final List<int> offsets = <int>[];
      gateway.onListAssetsByPlan =
          (Map<String, Object?> plan, int offset, int limit) async {
            call += 1;
            offsets.add(offset);
            if (call == 1) {
              return PlanAssetPageModel(
                items: <SuperSearchAsset>[
                  buildSuperAsset(1),
                  buildSuperAsset(2),
                ],
                total: 5,
                hasMore: true,
                warnings: const <SearchWarningModel>[],
              );
            }
            if (call == 2) {
              return PlanAssetPageModel(
                items: <SuperSearchAsset>[
                  buildSuperAsset(2),
                  buildSuperAsset(3),
                ],
                total: 5,
                hasMore: true,
                warnings: const <SearchWarningModel>[],
              );
            }
            return PlanAssetPageModel(
              items: <SuperSearchAsset>[
                buildSuperAsset(4),
                buildSuperAsset(5),
              ],
              total: 5,
              hasMore: false,
              warnings: const <SearchWarningModel>[],
            );
          };
      final _Rig rig = _createRig(gateway: gateway);
      await rig.controller.initialize();
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(() => rig.state.total == 5 && !rig.state.loading);
      expect(rig.state.items.map((SuperSearchAsset a) => a.id), <int>[1, 2]);
      await rig.controller.loadMore();
      expect(rig.state.items.map((SuperSearchAsset a) => a.id), <int>[1, 2, 3]);
      // 第二页原始返回 2 条（含 1 条跨页重复）：去重后 items 为 3 条，但偏移
      // 应按已拉取的原始条数 2+2=4 推进，而不是 items.length=3。
      expect(rig.state.hasMore, isTrue);
      await rig.controller.loadMore();
      expect(
        rig.state.items.map((SuperSearchAsset a) => a.id),
        <int>[1, 2, 3, 4, 5],
      );
      expect(rig.state.hasMore, isFalse);
      expect(rig.state.total, 5);
      expect(offsets, <int>[0, 2, 4]);
    });

    test('在途旧查询迟到不覆盖新查询结果（列表顺序竞态）', () async {
      final FakeSuperSearchGateway gateway = _gateway();
      final Completer<PlanAssetPageModel> first =
          Completer<PlanAssetPageModel>();
      int call = 0;
      gateway.onListAssetsByPlan =
          (Map<String, Object?> plan, int offset, int limit) {
            call += 1;
            if (call == 1) return first.future;
            return Future<PlanAssetPageModel>.value(
              PlanAssetPageModel(
                items: <SuperSearchAsset>[buildSuperAsset(2)],
                total: 1,
                hasMore: false,
                warnings: const <SearchWarningModel>[],
              ),
            );
          };
      final _Rig rig = _createRig(gateway: gateway);
      await rig.controller.initialize();
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(() => rig.gateway.listByPlanCalls.length == 1);
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[2]));
      await _waitFor(
        () => rig.state.total == 1 && !rig.state.loading,
        reason: 'second query completes first',
      );
      expect(rig.state.items.single.id, 2);

      first.complete(
        PlanAssetPageModel(
          items: <SuperSearchAsset>[
            buildSuperAsset(1),
            buildSuperAsset(2),
            buildSuperAsset(3),
          ],
          total: 99,
          hasMore: true,
          warnings: const <SearchWarningModel>[],
        ),
      );
      await _settle();
      expect(rig.state.total, 1);
      expect(rig.state.items.map((SuperSearchAsset a) => a.id), <int>[2]);
      expect(rig.state.hasMore, isFalse);
    });

    test('列表错误保留 TeaAppError.code 并给出可行动提示，不伪装空结果', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      rig.gateway.listByPlanError = const BridgeFailure(
        code: TeaErrorCodes.planChanged,
        message: 'plan revision mismatch',
      );
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(
        () => rig.state.listError != null && !rig.state.loading,
        reason: 'list error surfaced',
      );
      expect(rig.state.listError!.code, TeaErrorCodes.planChanged);
      expect(
        superSearchListErrorHint(rig.state.listError!),
        contains('版本已变化'),
      );
      expect(rig.state.items, isEmpty);
      expect(rig.state.total, 0);
      expect(rig.state.diagnostics, isNull);
      expect(rig.gateway.diagnoseCalls, isEmpty);

      rig.gateway.listByPlanError = const BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: 'bad payload',
      );
      await rig.controller.refresh();
      await _waitFor(() => rig.state.listError != null && !rig.state.loading);
      expect(rig.state.listError!.code, TeaErrorCodes.invalidResponse);
      expect(
        superSearchListErrorHint(rig.state.listError!),
        contains('桥接暂不可用'),
      );

      rig.gateway.listByPlanError = null;
      await rig.controller.refresh();
      await _waitFor(
        () => rig.state.listError == null && rig.state.total == 2 && !rig.state.loading,
        reason: 'retry succeeds',
      );
      expect(rig.state.items.length, 2);
    });

    test('偏好写入失败不打断搜索：内存状态与查询照常更新', () async {
      final _Rig rig = _createRig(
        prefsNotifier: _ThrowingPrefsNotifier(superSearchPrefs()),
      );
      await rig.controller.initialize();
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(
        () => rig.state.total == 2 && !rig.state.loading,
        reason: 'search succeeds despite prefs write failure',
      );
      await _settle();
      expect(rig.state.plan.mustLeaves.length, 1);
      expect(rig.state.listError, isNull);
      expect(rig.prefs.planWrites, 0);
    });

    test('listAllResultIds 空计划返回已加载集合；非空计划走网关并支持截断', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      final PlanIdsResultModel emptyPlanResult =
          await rig.controller.listAllResultIds();
      expect(emptyPlanResult.ids.length, 4);
      expect(emptyPlanResult.total, 4);
      expect(emptyPlanResult.truncated, isFalse);
      expect(rig.gateway.idsPlanCalls, isEmpty);

      rig.gateway.idsCap = 1;
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(() => rig.state.total == 2 && !rig.state.loading);
      final PlanIdsResultModel capped =
          await rig.controller.listAllResultIds();
      expect(capped.ids.length, 1);
      expect(capped.total, 2);
      expect(capped.truncated, isTrue);
      expect(rig.gateway.idsPlanCalls.length, 1);
      expect(rig.gateway.idsPlanCalls.single['filter'], isNotNull);

      rig.gateway.listIdsError = const BridgeFailure(
        code: TeaErrorCodes.timeout,
        message: 'ids timeout',
      );
      await expectLater(
        rig.controller.listAllResultIds(),
        throwsA(isA<BridgeFailure>()),
      );
    });
  });

  group('AI 自然语言解析（C-17 ~ C-25）', () {
    test('C-17 full：SearchIntentV2 计划应用到条件、排序与解释并重查', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      final SuperSearchPlan incoming = SuperSearchPlan.initial(
        sortBy: 'taken_at',
        sortDir: 'asc',
      )
          .addMust(SuperSearchLeaf.tag(tagIds: <int>[1]))
          .addShould(
            SuperSearchLeaf.tag(tagIds: <int>[2]),
            label: '人像优先',
          );
      rig.gateway.aiQueue.add(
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
      await rig.controller.runAiParse('找夜景照片，优先人像');
      final SuperSearchState state = rig.state;
      expect(rig.gateway.aiCalls.length, 1);
      expect(rig.gateway.aiCalls.single.text, '找夜景照片，优先人像');
      expect(rig.gateway.aiCalls.single.requestId, startsWith('search-ai'));
      expect(state.aiLoading, isFalse);
      expect(state.aiPhase, 'completed');
      expect(state.aiParseStatus, 'full');
      expect(state.aiError, isNull);
      expect(state.aiCancelled, isFalse);
      expect(state.aiExplanation, '找夜景照片，优先人像');
      expect(state.aiRawText, '找夜景照片，优先人像');
      expect(state.resolvedTags.single.text, '夜景');
      expect(state.plan.mustLeaves.single.leaf.type, 'tag');
      expect(state.plan.mustLeaves.single.leaf.tagIds, <int>[1]);
      expect(state.plan.should.length, 1);
      expect(state.plan.should.single.leaf.tagIds, <int>[2]);
      expect(state.plan.should.single.label, '人像优先');
      expect(state.plan.sortBy, 'taken_at');
      expect(state.plan.sortDir, 'asc');
      await _waitFor(
        () =>
            rig.gateway.listByPlanCalls.length == 1 &&
            !rig.state.loading,
        reason: 'AI plan refresh done',
      );
      // filter=夜景（素材 3、1）；3 命中人像优先项 → 排在 1 前。
      expect(rig.state.total, 2);
      expect(
        rig.state.items.map((SuperSearchAsset a) => a.id),
        <int>[3, 1],
      );
      final Map<String, Object?> sent = rig.gateway.listByPlanCalls.single.plan;
      expect(sent['minimumShouldMatch'], 0);
      expect(
        sent['ranking'],
        <String, Object?>{'type': 'field', 'key': 'taken_at', 'dir': 'asc'},
      );
      await _waitFor(
        () => rig.prefs.latest.superSearchPlan != null,
        reason: 'AI plan persisted',
      );
      expect(
        SuperSearchPlan.decode(rig.prefs.latest.superSearchPlan).plan,
        state.plan,
      );
    });

    test('C-18 partial：剔除不可执行部分继续执行，并明示被忽略原因', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      final SuperSearchPlan partialPlan = SuperSearchPlan.initial()
          .addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      rig.gateway.aiQueue.add(
        aiResult(
          expr: superSearchLeafExpr(SuperSearchLeaf.tag(tagIds: <int>[1])),
          parseStatus: 'partial',
          explanation: '已识别「夜景」；其余描述无法映射',
          warnings: <String>['无法映射：显得高级', '无法映射：像电影一样'],
        ),
      );
      await rig.controller.runAiParse('夜景，显得高级，像电影一样');
      final SuperSearchState state = rig.state;
      expect(state.aiParseStatus, 'partial');
      expect(state.aiError, isNull);
      expect(state.aiWarnings, <String>['无法映射：显得高级', '无法映射：像电影一样']);
      expect(state.aiExplanation, '已识别「夜景」；其余描述无法映射');
      expect(state.aiRawText, '夜景，显得高级，像电影一样');
      expect(state.plan, partialPlan.normalized());
      await _waitFor(
        () => rig.state.total == 2 && !rig.state.loading,
        reason: 'partial executed with recognized conditions',
      );
      expect(
        rig.state.items.map((SuperSearchAsset a) => a.id).toSet(),
        <int>{1, 3},
      );
      expect(rig.gateway.listByPlanCalls.length, 1);
    });

    test('C-19 keyword：完整结束但无法结构化 → 显式关键词兜底状态与条件', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      rig.gateway.aiQueue.add(
        aiResult(
          parseStatus: 'keyword',
          explanation: '模型未能给出结构化条件，仅提取到关键词',
        ),
      );
      await rig.controller.runAiParse('night');
      final SuperSearchState state = rig.state;
      expect(state.aiParseStatus, 'keyword');
      expect(state.aiError, isNull);
      expect(state.aiRawText, 'night');
      expect(state.aiExplanation, '模型未能给出结构化条件，仅提取到关键词');
      expect(state.plan.mustLeaves.single.leaf.type, 'search');
      expect(state.plan.mustLeaves.single.leaf.cond['value'], 'night');
      await _waitFor(
        () => rig.state.total == 2 && !rig.state.loading,
        reason: 'keyword fallback executed',
      );
      expect(
        rig.state.items.map((SuperSearchAsset a) => a.id).toSet(),
        <int>{1, 3},
      );
      final Map<String, Object?> sent = rig.gateway.listByPlanCalls.single.plan;
      expect(sent['filter'], isNotNull);
    });

    test('C-20 / C-24 / C-25 AI 失败按 code 分类：保留原计划与结果，不自动关键词降级', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(() => rig.state.total == 2 && !rig.state.loading);
      await _settle();
      final SuperSearchPlan planBefore = rig.state.plan;
      final List<int> idsBefore = rig.state.items
          .map((SuperSearchAsset a) => a.id)
          .toList(growable: false);
      final int listCallsBefore = rig.gateway.listByPlanCalls.length;

      const List<(String, bool)> cases = <(String, bool)>[
        ('AI_OUTPUT_TRUNCATED', false),
        (TeaErrorCodes.unauthorized, false),
        ('AI_RATE_LIMITED', false),
        (TeaErrorCodes.timeout, false),
        (TeaErrorCodes.notFound, false),
        (TeaErrorCodes.internal, false),
        (TeaErrorCodes.conflict, false),
        (TeaErrorCodes.cancelled, true),
      ];
      for (final (String code, bool cancelled) in cases) {
        rig.gateway.aiQueue.add(
          BridgeFailure(code: code, message: 'backend says $code'),
        );
        await rig.controller.runAiParse('夜景人像');
        final SuperSearchState state = rig.state;
        expect(state.aiError, isNotNull, reason: code);
        expect(state.aiError!.code, code, reason: 'code preserved: $code');
        expect(state.aiLoading, isFalse, reason: code);
        expect(state.aiParseStatus, isNull, reason: code);
        expect(state.aiCancelled, cancelled, reason: code);
        expect(state.aiPhase, cancelled ? 'cancelled' : 'failed', reason: code);
        expect(state.aiExplanation, isEmpty, reason: code);
        expect(state.aiWarnings, isEmpty, reason: code);
        expect(state.plan, planBefore, reason: 'plan preserved on $code');
        expect(
          state.items.map((SuperSearchAsset a) => a.id).toList(),
          idsBefore,
          reason: 'results preserved on $code',
        );
        expect(
          state.plan.mustLeaves.single.leaf.type,
          'tag',
          reason: 'no automatic keyword downgrade on $code',
        );
        expect(
          rig.gateway.listByPlanCalls.length,
          listCallsBefore,
          reason: 'no refresh on $code',
        );
        expect(
          state.aiRawText,
          '夜景人像',
          reason: 'raw text kept for explicit user action on $code',
        );
      }
      expect(rig.gateway.aiCalls.length, cases.length);
      expect(rig.gateway.aiCalls.every((call) => call.text == '夜景人像'), isTrue);
    });

    test('C-19 不把请求错误/截断响应当作关键词成功：显式按原文搜索才降级', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      rig.gateway.aiQueue.add(
        const BridgeFailure(
          code: 'AI_OUTPUT_TRUNCATED',
          message: 'truncated json',
        ),
      );
      await rig.controller.runAiParse('night');
      expect(rig.state.aiError!.code, 'AI_OUTPUT_TRUNCATED');
      expect(rig.state.aiParseStatus, isNull);
      expect(rig.state.planEmpty, isTrue);
      expect(rig.gateway.listByPlanCalls, isEmpty);
      // 只有用户显式点击（调用 applyRawKeywordSearch）才降级为关键词条件。
      rig.controller.applyRawKeywordSearch('night');
      await _waitFor(
        () => rig.state.total == 2 && !rig.state.loading,
        reason: 'explicit raw keyword search',
      );
      expect(rig.state.aiError, isNull);
      expect(rig.state.aiParseStatus, isNull);
      expect(rig.state.aiExplanation, '已按原文搜索：night');
      expect(rig.state.plan.mustLeaves.single.leaf.type, 'search');
      expect(rig.state.plan.mustLeaves.single.leaf.cond['value'], 'night');
      expect(
        rig.state.items.map((SuperSearchAsset a) => a.id).toSet(),
        <int>{1, 3},
      );
      await _waitFor(() => rig.prefs.latest.superSearchPlan != null);
      expect(
        SuperSearchPlan.decode(rig.prefs.latest.superSearchPlan).plan!
            .mustLeaves
            .single
            .leaf
            .type,
        'search',
      );

      // 空文本调用是无效操作。
      final SuperSearchPlan planBefore = rig.state.plan;
      rig.controller.applyRawKeywordSearch('   ');
      await _settle();
      expect(rig.state.plan, planBefore);
      expect(rig.gateway.listByPlanCalls.length, 1);
    });

    test('AI 返回无法应用的结果（无 plan/expr 且非 keyword）→ invalidResponse，不伪装成功', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(() => rig.state.total == 2 && !rig.state.loading);
      final SuperSearchPlan planBefore = rig.state.plan;
      rig.gateway.aiQueue.add(
        aiResult(parseStatus: 'full', explanation: '空结果'),
      );
      await rig.controller.runAiParse('夜景');
      expect(rig.state.aiError, isNotNull);
      expect(rig.state.aiError!.code, TeaErrorCodes.invalidResponse);
      expect(rig.state.aiParseStatus, isNull);
      expect(rig.state.aiExplanation, isEmpty);
      expect(rig.state.plan, planBefore);
      expect(rig.state.total, 2);
    });

    test('AI 返回未来版本 plan → 不可应用错误，不改变当前条件', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      rig.gateway.aiQueue.add(
        aiResult(
          plan: <String, Object?>{
            'planSchemaVersion': 99,
            'should': <Object?>[],
          },
        ),
      );
      await rig.controller.runAiParse('夜景');
      expect(rig.state.aiError!.code, TeaErrorCodes.invalidResponse);
      expect(rig.state.aiParseStatus, isNull);
      expect(rig.state.planEmpty, isTrue);
      expect(rig.gateway.listByPlanCalls, isEmpty);
    });

    test('C-18 追加模式 append：合并三区、保留当前排序并携带合并 warnings', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(() => rig.state.total == 2 && !rig.state.loading);
      final SuperSearchPlan incoming = SuperSearchPlan.initial(
        sortBy: 'name',
        sortDir: 'asc',
      )
          .addMust(SuperSearchLeaf.tag(tagIds: <int>[1, 2], mode: 'all'))
          .addShould(SuperSearchLeaf.tag(tagIds: <int>[2]), label: '人像优先');
      // 先让 base 有相同 should，验证去重。
      rig.controller.addShould(SuperSearchLeaf.tag(tagIds: <int>[2]));
      await _waitFor(
        () => rig.state.plan.should.length == 1 && !rig.state.loading,
        reason: 'base should applied',
      );
      final SuperSearchPlan basePlan = rig.state.plan;
      rig.gateway.aiQueue.add(
        aiResult(
          plan: incoming.toJson(),
          sortBy: 'name',
          sortDir: 'asc',
          explanation: '追加人像条件',
          warnings: <String>['第 2 个概念未命中'],
        ),
      );
      await rig.controller.runAiParse('再加人像', append: true);
      final SuperSearchState state = rig.state;
      expect(state.aiAppended, isTrue);
      expect(state.aiParseStatus, 'full');
      expect(state.aiExplanation, '追加人像条件');
      expect(state.aiWarnings, contains('第 2 个概念未命中'));
      expect(
        state.aiWarnings,
        contains('AI 建议的排序方式未被采纳（追加模式保留当前排序）。'),
      );
      // 三区合并：filter = 夜景 AND 人像(all)；should 去重后仍 1 条；排序保留 base。
      expect(state.plan.mustLeaves.length, 2);
      expect(state.plan.should.length, 1);
      expect(state.plan.sortBy, basePlan.sortBy);
      expect(state.plan.sortDir, basePlan.sortDir);
      expect(state.plan.ranking, basePlan.ranking);
      await _waitFor(
        () =>
            rig.gateway.listByPlanCalls.length == 3 &&
            !rig.state.loading,
        reason: 'append merge refreshed',
      );
      // 夜景 AND 人像(all) → 只有素材 3（同时具备 1、2）。
      expect(rig.state.total, 1);
      expect(rig.state.items.single.id, 3);
      final Map<String, Object?> sent = rig.gateway.listByPlanCalls.last.plan;
      expect(
        (sent['filter']! as Map<String, Object?>)['op'],
        'and',
      );
    });

    test('C-18 追加模式按 tagId 合并 resolvedTags；替换模式覆盖，失败时保留旧标签名', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      rig.gateway.aiQueue.add(
        aiResult(
          plan: SuperSearchPlan.initial()
              .addMust(SuperSearchLeaf.tag(tagIds: <int>[1]))
              .toJson(),
          resolvedTags: const <ResolvedTagModel>[
            ResolvedTagModel(
              facetKey: 'scene',
              text: '夜景',
              tagId: 1,
              path: '/场景/夜景',
            ),
            ResolvedTagModel(
              facetKey: 'scene',
              text: '人像',
              tagId: 2,
              path: '/场景/人像',
            ),
          ],
        ),
      );
      await rig.controller.runAiParse('夜景');
      expect(
        rig.state.resolvedTags.map((ResolvedTagModel t) => t.tagId).toList(),
        <int>[1, 2],
      );
      await _waitFor(() => rig.gateway.listByPlanCalls.length == 1 && !rig.state.loading);

      rig.gateway.aiQueue.add(
        aiResult(
          plan: SuperSearchPlan.initial()
              .addMust(SuperSearchLeaf.tag(tagIds: <int>[2]))
              .toJson(),
          resolvedTags: const <ResolvedTagModel>[
            ResolvedTagModel(
              facetKey: 'scene',
              text: '人像（新）',
              tagId: 2,
              path: '/场景/人像',
            ),
            ResolvedTagModel(
              facetKey: 'scene',
              text: '模糊',
              tagId: 3,
              path: '/场景/模糊',
            ),
          ],
        ),
      );
      await rig.controller.runAiParse('再加人像', append: true);
      expect(
        rig.state.resolvedTags.map((ResolvedTagModel t) => t.tagId).toList(),
        <int>[1, 2, 3],
      );
      expect(
        rig.state.resolvedTags
            .firstWhere((ResolvedTagModel t) => t.tagId == 2)
            .text,
        '人像（新）',
      );
      await _waitFor(
        () => rig.gateway.listByPlanCalls.length == 2 && !rig.state.loading,
      );

      // 失败不丢已有标签名（旧条件与结果仍保留）。
      rig.gateway.aiQueue.add(
        const BridgeFailure(code: TeaErrorCodes.timeout, message: '模型超时'),
      );
      await rig.controller.runAiParse('再来一次');
      expect(rig.state.aiError!.code, TeaErrorCodes.timeout);
      expect(
        rig.state.resolvedTags.map((ResolvedTagModel t) => t.tagId).toList(),
        <int>[1, 2, 3],
      );

      // 替换模式：只保留本次解析返回的标签。
      rig.gateway.aiQueue.add(
        aiResult(
          plan: SuperSearchPlan.initial()
              .addMust(SuperSearchLeaf.tag(tagIds: <int>[2]))
              .toJson(),
          resolvedTags: const <ResolvedTagModel>[
            ResolvedTagModel(
              facetKey: 'scene',
              text: '人像',
              tagId: 2,
              path: '/场景/人像',
            ),
          ],
        ),
      );
      await rig.controller.runAiParse('只找人像');
      expect(
        rig.state.resolvedTags.map((ResolvedTagModel t) => t.tagId).toList(),
        <int>[2],
      );
      await _waitFor(() => !rig.state.loading);
    });

    test('C-21 空输入与超过 200 字本地拦截：不调用网关、保留原条件与结果', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(() => rig.state.total == 2 && !rig.state.loading);
      final SuperSearchPlan planBefore = rig.state.plan;
      final List<int> idsBefore = rig.state.items
          .map((SuperSearchAsset a) => a.id)
          .toList(growable: false);

      await rig.controller.runAiParse('   ');
      expect(rig.state.aiError!.code, TeaErrorCodes.invalidArg);
      expect(rig.state.aiError!.message, contains('不能为空'));
      expect(rig.state.aiLoading, isFalse);
      expect(rig.state.aiPhase, isNull);
      expect(rig.gateway.aiCalls, isEmpty);
      expect(rig.state.plan, planBefore);
      expect(rig.state.items.map((SuperSearchAsset a) => a.id), idsBefore);

      final String tooLong = '你' * 201;
      await rig.controller.runAiParse(tooLong);
      expect(rig.state.aiError!.code, TeaErrorCodes.invalidArg);
      expect(rig.state.aiError!.message, contains('不超过 200'));
      expect(rig.gateway.aiCalls, isEmpty);
      expect(rig.state.plan, planBefore);
      expect(rig.state.items.map((SuperSearchAsset a) => a.id), idsBefore);
      expect(rig.gateway.listByPlanCalls.length, 1);
    });

    test('C-17 / C-21 200 rune 边界与特殊字符原样传给网关', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      final String boundary = '${'你' * 150}${'😀' * 50}';
      expect(boundary.runes.length, 200);
      rig.gateway.aiQueue.add(aiResult(parseStatus: 'keyword'));
      await rig.controller.runAiParse(boundary);
      expect(rig.state.aiError, isNull);
      expect(rig.gateway.aiCalls.length, 1);
      expect(rig.gateway.aiCalls.single.text, boundary);
      await _waitFor(() => !rig.state.loading);

      const String special = '“夜景” (人像) 😀 & not:模糊';
      rig.gateway.aiQueue.add(aiResult(parseStatus: 'keyword'));
      await rig.controller.runAiParse(special);
      expect(rig.gateway.aiCalls.length, 2);
      expect(rig.gateway.aiCalls.last.text, special);
      expect(rig.state.aiRawText, special);
      expect(rig.state.plan.mustLeaves.single.leaf.cond['value'], special);
      await _waitFor(() => !rig.state.loading);
    });

    test('取消在途 AI：立即失效、调用 cancelAiSearch、迟到成功被忽略', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      rig.controller.addMust(SuperSearchLeaf.tag(tagIds: <int>[1]));
      await _waitFor(() => rig.state.total == 2 && !rig.state.loading);
      final SuperSearchPlan planBefore = rig.state.plan;
      final List<int> idsBefore = rig.state.items
          .map((SuperSearchAsset a) => a.id)
          .toList(growable: false);
      final Completer<AiSearchParseResultModel> pending =
          Completer<AiSearchParseResultModel>();
      rig.gateway.onAiParse = (String text, String requestId) => pending.future;

      final Future<void> run = rig.controller.runAiParse('夜景人像');
      expect(rig.state.aiLoading, isTrue);
      expect(rig.state.aiPhase, 'queued');
      final String requestId = rig.state.aiRequestId!;
      expect(requestId, isNotEmpty);
      await rig.controller.cancelAi();
      expect(rig.gateway.cancelCalls, <String>[requestId]);
      expect(rig.state.aiLoading, isFalse);
      expect(rig.state.aiCancelled, isTrue);
      expect(rig.state.aiPhase, 'cancelled');
      expect(rig.state.aiError, isNull);

      pending.complete(
        aiResult(
          plan: SuperSearchPlan.initial()
              .addMust(SuperSearchLeaf.tag(tagIds: <int>[2]))
              .toJson(),
          explanation: '迟到的结果',
        ),
      );
      await run;
      await _settle();
      expect(rig.state.plan, planBefore);
      expect(rig.state.items.map((SuperSearchAsset a) => a.id), idsBefore);
      expect(rig.state.aiParseStatus, isNull);
      expect(rig.state.aiExplanation, isEmpty);
      expect(rig.state.aiCancelled, isTrue);
      expect(rig.state.aiError, isNull);

      // 非加载态再次取消是无效操作。
      await rig.controller.cancelAi();
      expect(rig.gateway.cancelCalls.length, 1);
    });

    test('取消请求失败时本地仍保持已取消，不恢复旧加载态', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      final Completer<AiSearchParseResultModel> pending =
          Completer<AiSearchParseResultModel>();
      rig.gateway.onAiParse = (String text, String requestId) => pending.future;
      rig.gateway.cancelError = const BridgeFailure(
        code: TeaErrorCodes.timeout,
        message: 'cancel rpc timeout',
      );
      final Future<void> run = rig.controller.runAiParse('夜景');
      await rig.controller.cancelAi();
      expect(rig.state.aiLoading, isFalse);
      expect(rig.state.aiCancelled, isTrue);
      expect(rig.state.aiPhase, 'cancelled');
      expect(rig.state.aiError, isNull);
      pending.completeError(
        const BridgeFailure(code: TeaErrorCodes.cancelled, message: 'outdated'),
      );
      await run;
      await _settle();
      expect(rig.state.aiCancelled, isTrue);
      expect(rig.state.aiError, isNull);
      expect(rig.state.planEmpty, isTrue);
      expect(rig.gateway.listByPlanCalls, isEmpty);
    });

    test('super-search://progress 事件：按 requestId 匹配更新阶段/耗时，乱序与迟到事件忽略', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      final Completer<AiSearchParseResultModel> pending =
          Completer<AiSearchParseResultModel>();
      rig.gateway.onAiParse = (String text, String requestId) => pending.future;
      final Future<void> run = rig.controller.runAiParse('夜景');
      final String requestId = rig.state.aiRequestId!;

      rig.controller.handleProgressEvent(
        jsonEncode(<String, Object?>{
          'requestId': requestId,
          'phase': 'validating',
          'elapsedMs': 420,
        }),
      );
      expect(rig.state.aiPhase, 'validating');
      expect(rig.state.aiElapsedMs, 420);
      rig.controller.handleProgressEvent(
        jsonEncode(<String, Object?>{
          'requestId': requestId,
          'phase': 'requesting',
          'elapsedMs': 100,
        }),
      );
      expect(rig.state.aiPhase, 'requesting');
      expect(rig.state.aiElapsedMs, 100);
      // 不匹配的 requestId / 非 JSON / 非对象 payload 均忽略。
      rig.controller.handleProgressEvent(
        jsonEncode(<String, Object?>{
          'requestId': 'other-request',
          'phase': 'failed',
          'elapsedMs': 999,
        }),
      );
      rig.controller.handleProgressEvent('not-json');
      rig.controller.handleProgressEvent('[1,2]');
      expect(rig.state.aiPhase, 'requesting');
      expect(rig.state.aiElapsedMs, 100);

      pending.complete(aiResult(parseStatus: 'keyword'));
      await run;
      await _waitFor(() => !rig.state.loading);
      expect(rig.state.aiPhase, 'completed');
      expect(rig.state.aiElapsedMs, 100);
      // 完成后迟到事件不再改状态。
      rig.controller.handleProgressEvent(
        jsonEncode(<String, Object?>{
          'requestId': requestId,
          'phase': 'failed',
          'elapsedMs': 5000,
        }),
      );
      expect(rig.state.aiPhase, 'completed');
      expect(rig.state.aiElapsedMs, 100);
    });

    test('C-21 输入本地错误在成功解析前被清除', () async {
      final _Rig rig = _createRig();
      await rig.controller.initialize();
      await rig.controller.runAiParse('');
      expect(rig.state.aiError!.code, TeaErrorCodes.invalidArg);
      rig.gateway.aiQueue.add(
        aiResult(
          plan: SuperSearchPlan.initial()
              .addMust(SuperSearchLeaf.tag(tagIds: <int>[1]))
              .toJson(),
          explanation: '夜景',
        ),
      );
      await rig.controller.runAiParse('夜景');
      expect(rig.state.aiError, isNull);
      expect(rig.state.aiParseStatus, 'full');
      await _waitFor(() => rig.state.total == 2 && !rig.state.loading);
    });
  });
}
