import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_models.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_plan.dart';

SuperSearchLeaf tagLeaf(List<int> ids, {String mode = 'any', String? term}) {
  return SuperSearchLeaf.tag(tagIds: ids, mode: mode, termQuery: term);
}

void main() {
  group('SearchPlanV3 权重与归一化', () {
    test('weightForPosition 与旧 TS 分档一致（前 2/3 两档 + 0.5）', () {
      expect(superSearchWeightForPosition(0, 0), 0.5);
      expect(<double>[
        for (int i = 0; i < 1; i++) superSearchWeightForPosition(i, 1),
      ], <double>[2.0]);
      expect(<double>[
        for (int i = 0; i < 2; i++) superSearchWeightForPosition(i, 2),
      ], <double>[2.0, 1.0]);
      expect(<double>[
        for (int i = 0; i < 3; i++) superSearchWeightForPosition(i, 3),
      ], <double>[2.0, 1.0, 0.5]);
      expect(<double>[
        for (int i = 0; i < 4; i++) superSearchWeightForPosition(i, 4),
      ], <double>[2.0, 2.0, 1.0, 0.5]);
      expect(<double>[
        for (int i = 0; i < 6; i++) superSearchWeightForPosition(i, 6),
      ], <double>[2.0, 2.0, 1.0, 1.0, 0.5, 0.5]);
    });

    test('normalized 重算权重且 minimumShouldMatch 恒 0', () {
      SuperSearchPlan plan = SuperSearchPlan.initial();
      for (int i = 0; i < 4; i++) {
        plan = plan.addShould(tagLeaf(<int>[i + 1]));
      }
      // 模拟旧权重写入后重新归一化。
      final SuperSearchPlan stale = SuperSearchPlan(
        filter: plan.filter,
        mustNot: plan.mustNot,
        should: <SuperSearchShouldClause>[
          for (final SuperSearchShouldClause c in plan.should)
            c.withWeight(9.9),
        ],
        excludeMode: plan.excludeMode,
        retrievers: plan.retrievers,
        ranking: plan.ranking,
      );
      final Map<String, Object?> json = stale.toJson();
      expect(json['minimumShouldMatch'], 0);
      final List<Object?> should = json['should']! as List<Object?>;
      expect(
        should
            .map(
              (Object? item) =>
                  (superSearchMap(item)['weight']! as num).toDouble(),
            )
            .toList(),
        <double>[2.0, 2.0, 1.0, 0.5],
      );
      expect(json['planSchemaVersion'], 3);
      expect(json['normalizationVersion'], 1);
      expect(json['compilerVersion'], 1);
    });

    test('addShould 截断到 12 条并过滤不完整叶子', () {
      SuperSearchPlan plan = SuperSearchPlan.initial();
      // 不完整叶子（无 tagIds 也无 termQuery）不得进入计划。
      plan = plan.addShould(SuperSearchLeaf.tag());
      expect(plan.should.length, 0);
      for (int i = 0; i < 20; i++) {
        plan = plan.addShould(
          SuperSearchLeaf.metadata(
            SuperSearchMetadataFilter(key: 'file_size', op: 'gte', value: i),
          ),
        );
      }
      expect(plan.should.length, SuperSearchPlanVersions.maxShouldClauses);
      expect(plan.should.length, 12);
      // 已满后继续 addShould 不再增长。
      plan = plan.addShould(tagLeaf(<int>[77]));
      expect(plan.should.length, 12);
      final Map<String, Object?> json = plan.toJson();
      expect((json['should']! as List<Object?>).length, 12);
    });

    test('addMust / addExclude 忽略不完整叶子', () {
      final SuperSearchPlan base = SuperSearchPlan.initial();
      final SuperSearchLeaf incompleteTag = SuperSearchLeaf.tag();
      expect(base.addMust(incompleteTag), base);
      expect(base.addExclude(incompleteTag), base);
      expect(base.addShould(incompleteTag), base);
    });
  });

  group('AST 构造 / 展平 / 按路径移除（归零）', () {
    test('必须区按 AND 合并并按 DFS 路径记录叶子', () {
      SuperSearchPlan plan = SuperSearchPlan.initial();
      plan = plan.addMust(tagLeaf(<int>[1]));
      plan = plan.addMust(tagLeaf(<int>[2]));
      plan = plan.addMust(tagLeaf(<int>[3]));
      expect(plan.filter!['op'], 'and');
      final List<SuperSearchExprLeaf> leaves = plan.mustLeaves;
      expect(leaves.map((SuperSearchExprLeaf l) => l.leaf.tagIds.single), <int>[
        1,
        2,
        3,
      ]);
      expect(
        leaves.map((SuperSearchExprLeaf l) => l.path).toList(),
        <List<int>>[
          <int>[0],
          <int>[1],
          <int>[2],
        ],
      );
    });

    test('removeAt 移除中间叶子后保留其余条件并单子节点上提', () {
      SuperSearchPlan plan = SuperSearchPlan.initial();
      plan = plan.addMust(tagLeaf(<int>[1]));
      plan = plan.addMust(tagLeaf(<int>[2]));
      plan = plan.addMust(tagLeaf(<int>[3]));
      final SuperSearchPlan removed = plan.removeAt(
        SuperSearchZone.filter,
        <int>[1],
      );
      expect(removed.mustLeaves.map((l) => l.leaf.tagIds.single), <int>[1, 3]);
      expect(removed.filter!['op'], 'and');
      final SuperSearchPlan one = removed.removeAt(
        SuperSearchZone.filter,
        <int>[0],
      );
      expect(one.filter!['op'], 'leaf');
      expect(one.mustLeaves.single.leaf.tagIds.single, 3);
      // 单个顶层叶子路径为 []，移除后整区清空为 null。
      final SuperSearchPlan zero = one.removeAt(
        SuperSearchZone.filter,
        <int>[],
      );
      expect(zero.filter, isNull);
      expect(zero.isEmpty, isTrue);
    });

    test('嵌套 OR 组内移除叶子：空组剪枝、单子节点上提，不拍平其它分组', () {
      final Map<String, Object?> expr = <String, Object?>{
        'op': 'and',
        'children': <Object?>[
          <String, Object?>{
            'op': 'or',
            'children': <Object?>[
              superSearchLeafExpr(tagLeaf(<int>[1])),
              superSearchLeafExpr(tagLeaf(<int>[2])),
            ],
          },
          superSearchLeafExpr(tagLeaf(<int>[3])),
        ],
      };
      final List<SuperSearchExprLeaf> leaves = superSearchFlattenExpr(expr);
      expect(leaves.map((l) => l.path).toList(), <List<int>>[
        <int>[0, 0],
        <int>[0, 1],
        <int>[1],
      ]);
      final Map<String, Object?>? afterNested = superSearchRemoveExprAtPath(
        expr,
        <int>[0, 1],
      );
      expect(afterNested!['op'], 'and');
      final List<Object?> children = afterNested['children']! as List<Object?>;
      expect(children.length, 2);
      expect(superSearchMap(children[0])['op'], 'leaf');
      expect(superSearchFlattenExpr(afterNested).length, 2);

      // 移除整个 OR 组 → 剩单子节点直接上提为顶层叶子。
      final Map<String, Object?>? afterGroup = superSearchRemoveExprAtPath(
        expr,
        <int>[0],
      );
      expect(afterGroup!['op'], 'leaf');
      expect(superSearchFlattenExpr(afterGroup).single.leaf.tagIds.single, 3);

      // 移除单子节点路径 [1] → OR 组成为顶层。
      final Map<String, Object?>? afterLast = superSearchRemoveExprAtPath(
        expr,
        <int>[1],
      );
      expect(afterLast!['op'], 'or');
      expect(superSearchFlattenExpr(afterLast).length, 2);
    });

    test('NOT 子树路径按 [0] 展开，移除时删除整条 NOT 分支', () {
      final Map<String, Object?> expr = <String, Object?>{
        'op': 'and',
        'children': <Object?>[
          superSearchLeafExpr(tagLeaf(<int>[1])),
          <String, Object?>{
            'op': 'not',
            'child': superSearchLeafExpr(tagLeaf(<int>[2])),
          },
        ],
      };
      final List<SuperSearchExprLeaf> leaves = superSearchFlattenExpr(expr);
      expect(leaves.map((l) => l.path).toList(), <List<int>>[
        <int>[0],
        <int>[1, 0],
      ]);
      expect(leaves[1].negated, isTrue);
      final Map<String, Object?>? removed = superSearchRemoveExprAtPath(
        expr,
        <int>[1, 0],
      );
      expect(removed!['op'], 'leaf');
      expect(superSearchFlattenExpr(removed).single.leaf.tagIds.single, 1);
    });

    test('mergeAnd 保留内部 OR 分组；mergeOr 对 mustNot 做 OR 合并', () {
      final Map<String, Object?> nestedOr = <String, Object?>{
        'op': 'or',
        'children': <Object?>[
          superSearchLeafExpr(tagLeaf(<int>[1])),
          superSearchLeafExpr(tagLeaf(<int>[2])),
        ],
      };
      final Map<String, Object?>? merged = superSearchMergeAndExpr(
        superSearchJoinLeaf(null, tagLeaf(<int>[3])),
        nestedOr,
      );
      expect(merged!['op'], 'and');
      final List<Object?> children = merged['children']! as List<Object?>;
      expect(children.length, 2);
      expect(superSearchMap(children[1])['op'], 'or');

      final Map<String, Object?>? mustNot = superSearchMergeOrExpr(
        superSearchLeafExpr(tagLeaf(<int>[8])),
        superSearchLeafExpr(tagLeaf(<int>[9])),
      );
      expect(mustNot!['op'], 'or');
    });
  });

  group('排除区两态（C-03）与无双重否定', () {
    test('addExclude 在 any 下为 OR，切到 all 变 AND；单条也安全', () {
      SuperSearchPlan plan = SuperSearchPlan.initial();
      plan = plan.addExclude(tagLeaf(<int>[1]));
      plan = plan.addExclude(tagLeaf(<int>[2]));
      expect(plan.excludeMode, SuperSearchExcludeMode.any);
      expect(plan.mustNot!['op'], 'or');
      expect(plan.excludeLeaves.length, 2);

      final SuperSearchPlan all = plan.setExcludeMode(
        SuperSearchExcludeMode.all,
      );
      expect(all.excludeMode, SuperSearchExcludeMode.all);
      expect(all.mustNot!['op'], 'and');
      expect(all.excludeLeaves.length, 2);

      final SuperSearchPlan back = all.setExcludeMode(
        SuperSearchExcludeMode.any,
      );
      expect(back.mustNot!['op'], 'or');
      expect(back.excludeMode, SuperSearchExcludeMode.any);

      // 单条排除：模式切换不破坏叶子的正向 AST。
      SuperSearchPlan single = SuperSearchPlan.initial().addExclude(
        tagLeaf(<int>[5]),
      );
      single = single.setExcludeMode(SuperSearchExcludeMode.all);
      expect(single.mustNot!['op'], 'leaf');
      expect(single.excludeMode, SuperSearchExcludeMode.all);
      expect(single.excludeLeaves.single.leaf.type, 'tag');
      expect(single.excludeLeaves.single.negated, isFalse);
    });

    test('排除区叶子保持正条件（type=tag），并非 excludeTag / not 双重否定', () {
      final SuperSearchPlan plan = SuperSearchPlan.initial().addExclude(
        tagLeaf(<int>[4]),
      );
      final Map<String, Object?> cond = superSearchFlattenExpr(
        plan.mustNot,
      ).single.leaf.cond;
      expect(cond['type'], 'tag');
      expect(cond['type'], isNot('excludeTag'));
      expect(plan.mustNot!['op'], 'leaf');
      expect(plan.mustNot!['op'], isNot('not'));
      expect(jsonEncode(plan.mustNot), isNot(contains('"op":"not"')));
    });

    test('decode 从 mustNot 顶层连接词恢复 excludeMode（any/all）', () {
      final SuperSearchPlan plan = SuperSearchPlan.initial()
          .addExclude(tagLeaf(<int>[1]))
          .addExclude(tagLeaf(<int>[2]))
          .setExcludeMode(SuperSearchExcludeMode.all);
      final SuperSearchPlanDecodeResult decoded = SuperSearchPlan.decode(
        plan.toJson(),
      );
      expect(decoded.warning, isNull);
      expect(decoded.plan, isNotNull);
      expect(decoded.plan!.excludeMode, SuperSearchExcludeMode.all);
      expect(decoded.plan!.mustNot!['op'], 'and');
    });
  });

  group('优先区排序（C-02）', () {
    test('moveShould 调整顺序并按新位置重算权重；越界不变', () {
      SuperSearchPlan plan = SuperSearchPlan.initial();
      plan = plan.addShould(tagLeaf(<int>[1]));
      plan = plan.addShould(tagLeaf(<int>[2]));
      plan = plan.addShould(tagLeaf(<int>[3]));
      expect(plan.should.map((c) => c.weight).toList(), <double>[2.0, 1.0, 0.5]);

      final SuperSearchPlan moved = plan.moveShould(2, -1);
      expect(
        moved.should.map((c) => c.leaf.tagIds.single).toList(),
        <int>[1, 3, 2],
      );
      expect(moved.should.map((c) => c.weight).toList(), <double>[2.0, 1.0, 0.5]);
      expect(moved.should[1].leaf.tagIds.single, 3);
      expect(moved.should[1].weight, 1.0);

      expect(plan.moveShould(0, -1), plan);
      expect(plan.moveShould(2, 1), plan);
      expect(plan.moveShould(-1, 1), plan);
      expect(plan.moveShould(9, -1), plan);

      final SuperSearchPlan up = plan.moveShould(0, 1);
      expect(
        up.should.map((c) => c.leaf.tagIds.single).toList(),
        <int>[2, 1, 3],
      );
    });

    test('removeShould 后剩余项权重重新归一化', () {
      SuperSearchPlan plan = SuperSearchPlan.initial();
      for (int i = 1; i <= 4; i++) {
        plan = plan.addShould(tagLeaf(<int>[i]));
      }
      expect(plan.should.map((c) => c.weight).toList(), <double>[
        2.0,
        2.0,
        1.0,
        0.5,
      ]);
      final SuperSearchPlan removed = plan.removeShould(0);
      expect(removed.should.length, 3);
      expect(
        removed.should.map((c) => c.leaf.tagIds.single).toList(),
        <int>[2, 3, 4],
      );
      expect(removed.should.map((c) => c.weight).toList(), <double>[
        2.0,
        1.0,
        0.5,
      ]);
    });
  });

  group('持久化解码（C-12）与版本守卫', () {
    test('toJson → decode 往返一致，含 filter/mustNot/should/排序', () {
      SuperSearchPlan plan = SuperSearchPlan.initial();
      plan = plan.addMust(
        SuperSearchLeaf.metadata(
          const SuperSearchMetadataFilter(
            key: 'file_size',
            op: 'between',
            min: 1000,
            max: 4096,
          ),
        ),
      );
      plan = plan.addExclude(tagLeaf(<int>[7]));
      plan = plan.addShould(tagLeaf(<int>[9]), label: '偏好夜景', evidence: '“夜景”');
      plan = plan.setSort('rating', 'asc');
      final SuperSearchPlanDecodeResult decoded = SuperSearchPlan.decode(
        plan.toJson(),
      );
      expect(decoded.warning, isNull);
      expect(decoded.plan, isNotNull);
      expect(decoded.plan, plan);
      expect(decoded.plan!.sortBy, 'rating');
      expect(decoded.plan!.sortDir, 'asc');
      expect(decoded.plan!.should.single.label, '偏好夜景');
      expect(decoded.plan!.should.single.evidence, '“夜景”');
    });

    test('未来版本整份丢弃并给出 warning', () {
      final Map<String, Object?> futureSchema = SuperSearchPlan.initial()
          .addMust(tagLeaf(<int>[1]))
          .toJson();
      futureSchema['planSchemaVersion'] = 4;
      final SuperSearchPlanDecodeResult schemaDecoded =
          SuperSearchPlan.decode(futureSchema);
      expect(schemaDecoded.plan, isNull);
      expect(schemaDecoded.discarded, isTrue);
      expect(schemaDecoded.warning, '保存的搜索条件来自更新版本，已重置。');

      final Map<String, Object?> futureNorm = SuperSearchPlan.initial()
          .addMust(tagLeaf(<int>[1]))
          .toJson();
      futureNorm['normalizationVersion'] = 2;
      final SuperSearchPlanDecodeResult normDecoded =
          SuperSearchPlan.decode(futureNorm);
      expect(normDecoded.plan, isNull);
      expect(normDecoded.warning, '保存的搜索条件来自更新版本，已重置。');
    });

    test('非法格式给出 warning；null / 空计划无 warning 且无计划', () {
      final SuperSearchPlanDecodeResult invalid = SuperSearchPlan.decode(
        'not-a-map',
      );
      expect(invalid.plan, isNull);
      expect(invalid.warning, '保存的搜索条件格式无效，已重置。');

      final SuperSearchPlanDecodeResult none = SuperSearchPlan.decode(null);
      expect(none.plan, isNull);
      expect(none.warning, isNull);
      expect(none.discarded, isFalse);

      final SuperSearchPlanDecodeResult empty = SuperSearchPlan.decode(
        SuperSearchPlan.initial().toJson(),
      );
      expect(empty.plan, isNull);
      expect(empty.warning, isNull);
    });

    test('decode 过滤不完整叶子并截断超过 12 条 should', () {
      final Map<String, Object?> raw = <String, Object?>{
        'planSchemaVersion': 3,
        'should': <Object?>[
          <String, Object?>{'cond': <String, Object?>{'type': 'tag'}},
          for (int i = 0; i < 15; i++)
            <String, Object?>{
              'cond': tagLeaf(<int>[i + 1]).cond,
              'weight': 1.0,
              'label': '',
            },
        ],
      };
      final SuperSearchPlanDecodeResult decoded = SuperSearchPlan.decode(raw);
      expect(decoded.plan!.should.length, 12);
    });
  });

  group('AI 追加模式合并（契约 §9）', () {
    test('filter 按 AND、mustNot 按 OR、should 去重截断，ranking/retrievers 保留 base', () {
      SuperSearchPlan base = SuperSearchPlan.initial(
        sortBy: 'name',
        sortDir: 'asc',
      );
      base = base.addMust(tagLeaf(<int>[1])).addExclude(tagLeaf(<int>[10]));
      base = base.addShould(tagLeaf(<int>[20]), label: '已有');
      base = SuperSearchPlan(
        filter: base.filter,
        mustNot: base.mustNot,
        should: base.should,
        excludeMode: base.excludeMode,
        retrievers: const <String, Object?>{'retrievers': <Object?>[], 'fusion': 'rrf'},
        ranking: base.ranking,
      );
      SuperSearchPlan incoming = SuperSearchPlan.initial(
        sortBy: 'rating',
        sortDir: 'desc',
      );
      incoming = incoming.addMust(tagLeaf(<int>[2])).addExclude(tagLeaf(<int>[11]));
      incoming = incoming.addShould(tagLeaf(<int>[20])).addShould(tagLeaf(<int>[21]));

      final SuperSearchAppendMergeResult merged = superSearchAppendPlanMerge(
        base,
        incoming,
      );
      expect(merged.plan.filter!['op'], 'and');
      expect(
        merged.plan.mustLeaves.map((l) => l.leaf.tagIds.single).toList(),
        <int>[1, 2],
      );
      expect(merged.plan.mustNot!['op'], 'or');
      expect(
        merged.plan.excludeLeaves.map((l) => l.leaf.tagIds.single).toList(),
        <int>[10, 11],
      );
      expect(
        merged.plan.should.map((c) => c.leaf.tagIds.single).toList(),
        <int>[20, 21],
      );
      expect(merged.plan.should.first.weight, 2.0);
      expect(merged.plan.should.last.weight, 1.0);
      // 追加模式保留 base 的排序与召回。
      expect(merged.plan.sortBy, 'name');
      expect(merged.plan.sortDir, 'asc');
      expect(merged.plan.retrievers['fusion'], 'rrf');
      expect(
        merged.warnings.any((String w) => w.contains('排序方式未被采纳')),
        isTrue,
      );
      expect(
        merged.warnings.any((String w) => w.contains('召回方式未被采纳')),
        isFalse,
      );
    });

    test('追加超过 12 条 should 时给出截断 warning 并只保留前 12 条', () {
      SuperSearchPlan base = SuperSearchPlan.initial();
      for (int i = 0; i < 8; i++) {
        base = base.addShould(tagLeaf(<int>[i + 1]));
      }
      SuperSearchPlan incoming = SuperSearchPlan.initial();
      for (int i = 0; i < 8; i++) {
        incoming = incoming.addShould(tagLeaf(<int>[100 + i]));
      }
      final SuperSearchAppendMergeResult merged = superSearchAppendPlanMerge(
        base,
        incoming,
      );
      expect(merged.plan.should.length, 12);
      expect(
        merged.plan.should.map((c) => c.leaf.tagIds.single).take(8).toList(),
        <int>[1, 2, 3, 4, 5, 6, 7, 8],
      );
      expect(
        merged.warnings.any((String w) => w.contains('加分项超过 12 条')),
        isTrue,
      );
    });

    test('retrievers 不同时提示未采纳', () {
      const SuperSearchPlan base = SuperSearchPlan(
        filter: null,
        mustNot: null,
        should: <SuperSearchShouldClause>[],
        excludeMode: SuperSearchExcludeMode.any,
        retrievers: <String, Object?>{'retrievers': <Object?>[], 'fusion': 'rrf'},
        ranking: <String, Object?>{'type': 'field', 'key': 'created_at', 'dir': 'desc'},
      );
      const SuperSearchPlan incoming = SuperSearchPlan(
        filter: null,
        mustNot: null,
        should: <SuperSearchShouldClause>[],
        excludeMode: SuperSearchExcludeMode.any,
        retrievers: <String, Object?>{'retrievers': <Object?>[], 'fusion': 'weighted'},
        ranking: <String, Object?>{'type': 'field', 'key': 'created_at', 'dir': 'desc'},
      );
      final SuperSearchAppendMergeResult merged = superSearchAppendPlanMerge(
        base,
        incoming,
      );
      expect(merged.plan.retrievers['fusion'], 'rrf');
      expect(
        merged.warnings.any((String w) => w.contains('召回方式未被采纳')),
        isTrue,
      );
    });

    test('追加模式保留 base 排除区的 all 态（incoming 无排除时不改写成 any）', () {
      SuperSearchPlan base = SuperSearchPlan.initial();
      base = base.addExclude(tagLeaf(<int>[10]));
      base = SuperSearchPlan(
        filter: base.filter,
        mustNot: base.mustNot,
        should: base.should,
        excludeMode: SuperSearchExcludeMode.all,
        retrievers: base.retrievers,
        ranking: base.ranking,
      );
      base = base.addExclude(tagLeaf(<int>[11]));
      expect(base.excludeMode, SuperSearchExcludeMode.all);
      expect(base.mustNot!['op'], 'and');

      final SuperSearchAppendMergeResult merged = superSearchAppendPlanMerge(
        base,
        SuperSearchPlan.initial().addMust(tagLeaf(<int>[1])),
      );
      // mustNot 未被 incoming 改动时，顶层 AND 与「全部命中才排除」语义保持。
      expect(merged.plan.excludeMode, SuperSearchExcludeMode.all);
      expect(merged.plan.mustNot!['op'], 'and');
      expect(merged.plan.excludeLeaves.length, 2);
      final SuperSearchPlanDecodeResult decoded = SuperSearchPlan.decode(
        merged.plan.toJson(),
      );
      expect(decoded.plan!.excludeMode, SuperSearchExcludeMode.all);
      expect(decoded.plan!.mustNot!['op'], 'and');
    });
  });

  group('叶子完整性 / 标签 / 排序钳制', () {
    test('isComplete 覆盖各条件类型边界', () {
      expect(SuperSearchLeaf.tag().isComplete, isFalse);
      expect(SuperSearchLeaf.tag(tagIds: <int>[1]).isComplete, isTrue);
      expect(SuperSearchLeaf.tag(termQuery: '夜景').isComplete, isTrue);
      expect(SuperSearchLeaf.excludeTag(tagIds: <int>[]).isComplete, isFalse);
      expect(SuperSearchLeaf.excludeTag(tagIds: <int>[1]).isComplete, isTrue);
      expect(SuperSearchLeaf.assetType('image').isComplete, isTrue);
      expect(SuperSearchLeaf.assetType('video').isComplete, isTrue);
      expect(SuperSearchLeaf.assetType('all').isComplete, isTrue);
      expect(SuperSearchLeaf.assetType('other').isComplete, isFalse);
      expect(SuperSearchLeaf.untagged().isComplete, isTrue);
      expect(SuperSearchLeaf.search('  ').isComplete, isFalse);
      expect(SuperSearchLeaf.search('猫').isComplete, isTrue);
      expect(SuperSearchLeaf.facetHasAny('').isComplete, isFalse);
      expect(SuperSearchLeaf.facetHasAny('mood').isComplete, isTrue);
      expect(SuperSearchLeaf.facetMissing('mood').isComplete, isTrue);
      expect(
        SuperSearchLeaf.facetNumber(
          facetKey: 'score',
          op: 'gte',
          value: 3,
        ).isComplete,
        isTrue,
      );
      expect(
        SuperSearchLeaf.facetNumber(
          facetKey: 'score',
          op: 'between',
          value: 5,
          maxValue: 3,
        ).isComplete,
        isFalse,
      );
      expect(
        SuperSearchLeaf.facetNumber(
          facetKey: '',
          op: 'eq',
          value: 1,
        ).isComplete,
        isFalse,
      );
    });

    test('元数据 filter isComplete：between 需 min<=max，in 需非空，gt 需 value', () {
      expect(
        const SuperSearchMetadataFilter(
          key: 'file_size',
          op: 'between',
          min: 100,
          max: 50,
        ).isComplete,
        isFalse,
      );
      expect(
        const SuperSearchMetadataFilter(
          key: 'file_size',
          op: 'between',
          min: 50,
          max: 100,
        ).isComplete,
        isTrue,
      );
      expect(
        const SuperSearchMetadataFilter(
          key: 'file_size',
          op: 'between',
          min: 50,
        ).isComplete,
        isFalse,
      );
      expect(
        const SuperSearchMetadataFilter(
          key: 'file_ext',
          op: 'in',
        ).isComplete,
        isFalse,
      );
      expect(
        const SuperSearchMetadataFilter(
          key: 'file_ext',
          op: 'in',
          values: <Object?>['jpg', 'png'],
        ).isComplete,
        isTrue,
      );
      expect(
        const SuperSearchMetadataFilter(
          key: 'file_size',
          op: 'gte',
          value: '',
        ).isComplete,
        isFalse,
      );
      expect(
        const SuperSearchMetadataFilter(
          key: 'file_size',
          op: 'gte',
          value: 0,
        ).isComplete,
        isTrue,
      );
      expect(
        const SuperSearchMetadataFilter(
          key: 'not_a_key',
          op: 'bogus',
          value: 1,
        ).isComplete,
        isFalse,
      );
    });

    test('label / displayLabel 使用标签名并在缺失时回退 #id', () {
      final SuperSearchLeaf tag = SuperSearchLeaf.tag(tagIds: <int>[1, 2]);
      expect(tag.label(), '标签：#1、#2');
      expect(tag.label(<int, String>{1: '夜景', 2: '人像'}), '标签：夜景、人像');
      expect(
        SuperSearchLeaf.tag(tagIds: <int>[1, 2], mode: 'all').label(<int, String>{
          1: '夜景',
          2: '人像',
        }),
        '标签：夜景、人像 · 全部命中',
      );
      expect(SuperSearchLeaf.tag(termQuery: '猫').label(), '按词查「猫」');
      expect(SuperSearchLeaf.excludeTag(tagIds: <int>[3]).label(), '排除标签：#3');
      expect(SuperSearchLeaf.assetType('video').label(), '素材类型：视频');
      expect(SuperSearchLeaf.untagged().label(), '未打标');
      expect(SuperSearchLeaf.search('夕阳').label(), '关键词「夕阳」');
      expect(SuperSearchLeaf.facetHasAny('mood').label(), '分面「mood」有任意标签');
      expect(SuperSearchLeaf.facetMissing('mood').label(), '分面「mood」没有标签');
      expect(
        SuperSearchLeaf.metadata(
          const SuperSearchMetadataFilter(key: 'file_size', op: 'gte', value: 100),
        ).label(),
        '元数据：file_size 大于等于 100',
      );
      final SuperSearchShouldClause clause = SuperSearchShouldClause(
        leaf: tag,
        weight: 2,
        label: '',
        evidence: '原话',
      );
      expect(
        clause.displayLabel(<int, String>{1: '夜景', 2: '人像'}),
        '标签：夜景、人像（依据：原话）',
      );
      expect(
        clause.withWeight(1).displayLabel(<int, String>{1: '夜景', 2: '人像'}),
        '标签：夜景、人像（依据：原话）',
      );
    });

    test('setSort 钳制非法 key / dir', () {
      final SuperSearchPlan plan = SuperSearchPlan.initial().setSort(
        'bogus',
        'sideways',
      );
      expect(plan.sortBy, 'created_at');
      expect(plan.sortDir, 'desc');
      final SuperSearchPlan ok = plan.setSort('rating', 'asc');
      expect(ok.sortBy, 'rating');
      expect(ok.sortDir, 'asc');
    });
  });
}
