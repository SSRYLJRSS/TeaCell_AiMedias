import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_diagnostics.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_gateway.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_models.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_plan.dart';

import 'support.dart';

TeaAppError appError(String code, {String message = 'backend message'}) {
  return TeaAppError(
    code: code,
    message: message,
    requestId: 'req-test',
    durationMs: 12,
  );
}

void main() {
  group('C-11 零结果诊断：肇事条件 + 放宽建议', () {
    late FakeSuperSearchGateway gateway;

    setUp(() {
      gateway = FakeSuperSearchGateway(
        catalog: <FakeSuperItem>[
          superItem(1, tags: <int>[1]),
          superItem(2, tags: <int>[2]),
        ],
        tags: const <SuperSearchTag>[
          SuperSearchTag(id: 1, name: '夜景', facetKey: 'mood'),
          SuperSearchTag(id: 2, name: '人像', facetKey: 'subject'),
        ],
      );
    });

    test('两个必须标签同时生效导致 0 结果：两片叶子都被标为 zeroing 并给出放宽建议', () async {
      final SuperSearchPlan plan = SuperSearchPlan.initial()
          .addMust(SuperSearchLeaf.tag(tagIds: <int>[1]))
          .addMust(SuperSearchLeaf.tag(tagIds: <int>[2]));
      final PlanDiagnosticsModel diag = await gateway.diagnoseSearchPlan(
        plan.toJson(),
        7,
      );
      expect(diag.leaves.length, 2);
      for (final LeafDiagnosticModel leaf in diag.leaves) {
        expect(leaf.planRevision, 7);
        expect(leaf.zone, 'filter');
        expect(leaf.resultCount, 0);
        expect(leaf.selfCount, 1);
        expect(leaf.countWithoutLeaf, 1);
        expect(leaf.delta, 1);
        expect(leaf.isZeroing, isTrue);
      }
      final List<SuperSearchDiagnosisItem> items = superSearchDiagnoseZero(
        diag,
        plan,
        tagNames: gateway.tagNames,
      );
      expect(items.length, 2);
      for (final SuperSearchDiagnosisItem item in items) {
        expect(item.kind, SuperSearchZeroKind.zeroing);
        expect(item.message, '这个条件把结果筛空了');
        expect(item.suggestion, contains('放宽'));
        expect(item.label, contains('标签：'));
      }
      // 按 delta 降序稳定排序（同 delta 时保留原顺序）。
      expect(items.first.zone, SuperSearchZone.filter);
    });

    test('条件本身无任何匹配 → selfEmpty；其它条件不被误报为肇事者', () async {
      final SuperSearchPlan plan = SuperSearchPlan.initial()
          .addMust(SuperSearchLeaf.tag(tagIds: <int>[1]))
          .addMust(SuperSearchLeaf.tag(tagIds: <int>[99]));
      final PlanDiagnosticsModel diag = await gateway.diagnoseSearchPlan(
        plan.toJson(),
        3,
      );
      final Map<String, LeafDiagnosticModel> byPath =
          <String, LeafDiagnosticModel>{
            for (final LeafDiagnosticModel leaf in diag.leaves)
              leaf.path.join('.'): leaf,
          };
      // 标签 99 自身无匹配：selfCount == 0。
      expect(byPath['1']!.selfCount, 0);
      // 移除无人标签 99 后只剩标签 1 → 1 项，它才是唯一能恢复结果的肇事者。
      expect(byPath['1']!.countWithoutLeaf, 1);
      expect(byPath['1']!.delta, 1);
      // 标签 1 有 1 项，但移除它后仍被标签 99 筛空：delta == 0，不报。
      expect(byPath['0']!.selfCount, 1);
      expect(byPath['0']!.countWithoutLeaf, 0);
      expect(byPath['0']!.delta, 0);

      final List<SuperSearchDiagnosisItem> items = superSearchDiagnoseZero(
        diag,
        plan,
        tagNames: gateway.tagNames,
      );
      expect(items.length, 1);
      expect(items.single.path, <int>[1]);
      expect(items.single.kind, SuperSearchZeroKind.selfEmpty);
      expect(items.single.message, '这个条件本身就没有匹配项');
      expect(items.single.suggestion, contains('放宽'));
      expect(items.single.label, contains('#99'));
    });

    test('排除区把结果全部排掉：肇事者是排除条件，建议放宽排除范围', () async {
      final SuperSearchPlan plan = SuperSearchPlan.initial()
          .addMust(SuperSearchLeaf.tag(tagIds: <int>[1]))
          .addExclude(SuperSearchLeaf.tag(tagIds: <int>[1]));
      final PlanDiagnosticsModel diag = await gateway.diagnoseSearchPlan(
        plan.toJson(),
        5,
      );
      final List<SuperSearchDiagnosisItem> items = superSearchDiagnoseZero(
        diag,
        plan,
        tagNames: gateway.tagNames,
      );
      // 必须区与排除区两片叶子各自移除都能恢复结果（delta 均为 1）。
      expect(items.length, 2);
      final SuperSearchDiagnosisItem excluded = items.firstWhere(
        (SuperSearchDiagnosisItem item) =>
            item.zone == SuperSearchZone.mustNot,
      );
      expect(excluded.kind, SuperSearchZeroKind.zeroing);
      expect(excluded.delta, 1);
      expect(excluded.message, '这个条件把结果筛空了');
      expect(excluded.suggestion, contains('放宽'));
      expect(excluded.suggestion, contains('排除'));
      expect(items.first.zone, SuperSearchZone.filter);
    });

    test('移除肇事条件后结果恢复（归零可证伪）', () async {
      final SuperSearchPlan plan = SuperSearchPlan.initial()
          .addMust(SuperSearchLeaf.tag(tagIds: <int>[1]))
          .addMust(SuperSearchLeaf.tag(tagIds: <int>[2]));
      expect(gateway.matching(plan), isEmpty);
      final PlanDiagnosticsModel diag = await gateway.diagnoseSearchPlan(
        plan.toJson(),
        1,
      );
      final List<SuperSearchDiagnosisItem> items = superSearchDiagnoseZero(
        diag,
        plan,
        tagNames: gateway.tagNames,
      );
      final SuperSearchDiagnosisItem culprit = items.first;
      final SuperSearchPlan relaxed = plan.removeAt(culprit.zone, culprit.path);
      expect(relaxed.mustLeaves.length, 1);
      final List<FakeSuperItem> recovered = gateway.matching(relaxed);
      expect(recovered.length, 1);
      // 移除标签 1（夜景）后剩标签 2（人像）→ 素材 2。
      expect(recovered.single.asset.id, 2);
      expect(culprit.delta, recovered.length);
    });

    test('非零结果不产出零结果诊断条目', () async {
      final SuperSearchPlan plan = SuperSearchPlan.initial().addMust(
        SuperSearchLeaf.tag(tagIds: <int>[1]),
      );
      final PlanDiagnosticsModel diag = await gateway.diagnoseSearchPlan(
        plan.toJson(),
        2,
      );
      expect(diag.leaves.single.resultCount, 1);
      expect(superSearchDiagnoseZero(diag, plan), isEmpty);
    });

    test('优先区未命中任何结果只作为辅助信息（不影响结果总数）', () async {
      final SuperSearchPlan plan = SuperSearchPlan.initial()
          .addMust(SuperSearchLeaf.tag(tagIds: <int>[1]))
          .addShould(SuperSearchLeaf.tag(tagIds: <int>[2]));
      final PlanDiagnosticsModel diag = await gateway.diagnoseSearchPlan(
        plan.toJson(),
        2,
      );
      expect(diag.should.single.hitCount, 0);
      expect(diag.should.single.totalCount, 1);
      expect(diag.should.single.label, '标签：人像');
      final List<ShouldDiagnosticModel> emptyHits =
          superSearchEmptyShouldHits(diag);
      expect(emptyHits.length, 1);
      expect(emptyHits.single.index, 0);
      // 优先区没有让总数变成 0。
      expect(gateway.matching(plan).single.asset.id, 1);
      // 非零结果时不会进入零结果诊断。
      expect(superSearchDiagnoseZero(diag, plan), isEmpty);
    });

    test('无诊断条目（无肇事条件）时不产生建议', () async {
      const PlanDiagnosticsModel diag = PlanDiagnosticsModel(
        leaves: <LeafDiagnosticModel>[
          LeafDiagnosticModel(
            zone: 'filter',
            path: <int>[0],
            planRevision: 1,
            label: '',
            selfCount: 0,
            resultCount: 0,
            countWithoutLeaf: 0,
            delta: 0,
          ),
        ],
        should: <ShouldDiagnosticModel>[],
        warnings: <SearchWarningModel>[],
      );
      expect(
        superSearchDiagnoseZero(
          diag,
          SuperSearchPlan.initial().addMust(SuperSearchLeaf.tag(tagIds: <int>[1])),
        ),
        isEmpty,
      );
    });

    test('各叶类型建议文案都包含「放宽」并可读', () {
      final SuperSearchPlan plan = SuperSearchPlan.initial()
          .addMust(
            SuperSearchLeaf.metadata(
              const SuperSearchMetadataFilter(
                key: 'file_size',
                op: 'gte',
                value: 9999999,
              ),
            ),
          );
      final List<SuperSearchDiagnosisItem> items = superSearchDiagnoseZero(
        const PlanDiagnosticsModel(
          leaves: <LeafDiagnosticModel>[
            LeafDiagnosticModel(
              zone: 'filter',
              path: <int>[],
              planRevision: 1,
              label: '',
              selfCount: 1,
              resultCount: 0,
              countWithoutLeaf: 5,
              delta: 5,
            ),
          ],
          should: <ShouldDiagnosticModel>[],
          warnings: <SearchWarningModel>[],
        ),
        plan,
      );
      expect(items.single.kind, SuperSearchZeroKind.zeroing);
      expect(items.single.message, '这个条件把结果筛空了');
      expect(items.single.suggestion, contains('放宽数值范围'));
    });
  });

  group('AI 失败语义分类（按 TeaAppError.code，而非 message）', () {
    test('AI_OUTPUT_TRUNCATED → truncated，明确建议缩短查询且不伪装关键词成功', () {
      final SuperSearchAiFailure f = classifySuperSearchAiFailure(
        appError('AI_OUTPUT_TRUNCATED', message: '模型输出不完整'),
      );
      expect(f.kind, SuperSearchAiFailureKind.truncated);
      expect(f.title, contains('截断'));
      expect(f.detail, contains('未应用'));
      expect(f.detail, contains('缩短查询'));
      expect(f.detail, isNot(contains('已按关键词搜索')));
      expect(f.canOfferRawSearch, isTrue);
    });

    test('UNAUTHORIZED / AI_RATE_LIMITED / TIMEOUT / INTERNAL 各自归类且保留原 code', () {
      final SuperSearchAiFailure unauthorized = classifySuperSearchAiFailure(
        appError(TeaErrorCodes.unauthorized),
      );
      expect(unauthorized.kind, SuperSearchAiFailureKind.unauthorized);
      expect(unauthorized.code, TeaErrorCodes.unauthorized);
      expect(unauthorized.title, contains('认证失败'));
      expect(unauthorized.detail, contains('凭据'));

      final SuperSearchAiFailure rateLimited = classifySuperSearchAiFailure(
        appError('AI_RATE_LIMITED'),
      );
      expect(rateLimited.kind, SuperSearchAiFailureKind.rateLimited);
      expect(rateLimited.title, contains('429'));
      expect(rateLimited.detail, contains('稍后再试'));

      final SuperSearchAiFailure timeout = classifySuperSearchAiFailure(
        appError(TeaErrorCodes.timeout),
      );
      expect(timeout.kind, SuperSearchAiFailureKind.timeout);
      expect(timeout.title, contains('超时'));

      final SuperSearchAiFailure internal = classifySuperSearchAiFailure(
        appError(TeaErrorCodes.internal),
      );
      expect(internal.kind, SuperSearchAiFailureKind.service);
      expect(internal.title, 'AI 服务请求失败');
      expect(internal.detail, contains(TeaErrorCodes.internal));
      expect(internal.detail, contains('本次解析未应用'));
      expect(internal.detail, contains('当前条件与结果保持不变'));
    });

    test('NOT_FOUND → notConfigured（配置/绑定提示），不是关键词成功', () {
      final SuperSearchAiFailure f = classifySuperSearchAiFailure(
        appError(TeaErrorCodes.notFound),
      );
      expect(f.kind, SuperSearchAiFailureKind.notConfigured);
      expect(f.title, contains('尚未配置'));
      expect(f.detail, contains('设置'));
      expect(f.detail, contains('绑定'));
      expect(f.detail, isNot(contains('已按关键词搜索')));
    });

    test('CANCELLED → cancelled，不提供按原文搜索动作', () {
      final SuperSearchAiFailure f = classifySuperSearchAiFailure(
        appError(TeaErrorCodes.cancelled),
      );
      expect(f.kind, SuperSearchAiFailureKind.cancelled);
      expect(f.isCancelled, isTrue);
      expect(f.canOfferRawSearch, isFalse);
      expect(f.detail, contains('未应用'));
    });

    test('未知 / 空 code 归为 service 且不伪装成功', () {
      final SuperSearchAiFailure unknown = classifySuperSearchAiFailure(
        appError('SOMETHING_NEW'),
      );
      expect(unknown.kind, SuperSearchAiFailureKind.service);
      expect(unknown.title, 'AI 服务请求失败');
      expect(unknown.detail, contains('SOMETHING_NEW'));
      expect(unknown.detail, contains('未应用'));

      final SuperSearchAiFailure empty = classifySuperSearchAiFailure(
        appError(''),
      );
      expect(empty.kind, SuperSearchAiFailureKind.service);
      expect(empty.detail, contains('未知错误'));
    });
  });

  group('偏好/字段辅助函数', () {
    test('pushRecentField：最多 3 个、最新在前、去重并排除 excludeTag/空串', () {
      expect(superSearchPushRecentField(<String>[], 'metadata'), <String>['metadata']);
      expect(
        superSearchPushRecentField(<String>['metadata'], 'tag'),
        <String>['tag', 'metadata'],
      );
      expect(
        superSearchPushRecentField(<String>['tag', 'metadata'], 'tag'),
        <String>['tag', 'metadata'],
      );
      expect(
        superSearchPushRecentField(
          <String>['a', 'b', 'c'],
          'facetNumber',
        ),
        <String>['facetNumber', 'a', 'b'],
      );
      expect(
        superSearchPushRecentField(<String>['tag'], 'excludeTag'),
        <String>['tag'],
      );
      expect(superSearchPushRecentField(<String>['tag'], '  '), <String>['tag']);
      expect(
        superSearchPushRecentField(
          <String>['excludeTag', 'tag'],
          'assetType',
        ),
        <String>['assetType', 'tag'],
      );
    });

    test('字段中文名与进度阶段文案', () {
      expect(superSearchFieldLabel('metadata'), '元数据');
      expect(superSearchFieldLabel('facetNumber'), '数值分面');
      expect(superSearchFieldLabel('tag'), '标签');
      expect(superSearchFieldLabel('facetHasAny'), '分面有标签');
      expect(superSearchFieldLabel('facetMissing'), '分面无标签');
      expect(superSearchFieldLabel('assetType'), '素材类型');
      expect(superSearchFieldLabel('untagged'), '未打标');
      expect(superSearchFieldLabel('search'), '关键词');
      expect(superSearchFieldLabel('future'), 'future');

      expect(superSearchPhaseLabel('queued'), '排队中');
      expect(superSearchPhaseLabel('requesting'), '请求 AI 服务');
      expect(superSearchPhaseLabel('validating'), '校验返回条件');
      expect(superSearchPhaseLabel('cancelling'), '正在取消');
      expect(superSearchPhaseLabel('cancelled'), '已取消');
      expect(superSearchPhaseLabel('completed'), '已完成');
      expect(superSearchPhaseLabel('failed'), '失败');
      expect(superSearchPhaseLabel(null), '准备中');
    });

    test('非零叶子辅助列表只包含 resultCount != 0 的项', () async {
      final FakeSuperSearchGateway gateway = FakeSuperSearchGateway(
        catalog: <FakeSuperItem>[
          superItem(1, tags: <int>[1]),
        ],
      );
      final SuperSearchPlan plan = SuperSearchPlan.initial().addMust(
        SuperSearchLeaf.tag(tagIds: <int>[1]),
      );
      final PlanDiagnosticsModel diag = await gateway.diagnoseSearchPlan(
        plan.toJson(),
        1,
      );
      expect(superSearchNonZeroLeaves(diag).length, 1);
    });
  });
}
