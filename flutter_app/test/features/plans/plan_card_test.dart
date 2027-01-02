import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';
import 'package:teacell_ai_media_manager/features/plans/plans.dart';

import '../../helpers/pump_tea_app.dart';

PlanPreview _plan({
  String planId = 'plan-1',
  String capability = 'exports.prepare',
  String reviewStatus = 'pending',
  String reviewKind = 'ordinary',
  String originKind = 'pi',
  String? originLabel,
  int itemCount = 2,
  int expiresAtUnixSeconds = 9999999999,
  String summary = '导出 2 项素材',
  PlanScope scope = const PlanScope(scopeRef: 'scope-1'),
  PlanBudget budget = const PlanBudget(
    maxRequests: 5,
    maxTokens: 1000,
    maxSeconds: 60,
    maxItems: 10,
  ),
}) {
  return PlanPreview(
    schemaVersion: 1,
    planId: planId,
    capability: capability,
    library: const PlanLibrary(libraryId: 'lib-1', libraryEpoch: 'epoch_1'),
    reviewStatus: reviewStatus,
    reviewKind: reviewKind,
    originKind: originKind,
    originLabel: originLabel,
    itemCount: itemCount,
    summary: summary,
    reviewRef: 'review-1',
    expiresAtUnixSeconds: expiresAtUnixSeconds,
    scope: scope,
    budget: budget,
  );
}

Widget _page(Widget child) {
  return Scaffold(body: SingleChildScrollView(child: child));
}

void main() {
  group('plan card helpers', () {
    test('capability labels keep "复制导出" wording and target lines', () {
      expect(planCardCapabilityLabel('exports.prepare'), '准备复制导出');
      expect(planCardCapabilityLabel('exports.submit'), '复制导出');
      expect(planCardCapabilityLabel('imports.submit'), '执行导入');
      expect(planCardCapabilityLabel('tagging.submit'), '执行打标');
      expect(planCardCapabilityLabel('assets.move.submit'), '执行移动');
      expect(planTargetDisplayLabel('exports.submit'), '复制到：已授权目录');
      expect(planTargetDisplayLabel('imports.prepare'), '入库到：目标分库');
      expect(planTargetDisplayLabel('assets.move.submit'), '移动到：库内目标位置');
      expect(planTargetDisplayLabel('tagging.prepare'), '目标：已授权范围');
    });

    test('origin display labels (QA I-33/I-35)', () {
      expect(
        planOriginDisplayLabel(
          _plan(originKind: 'mcp', originLabel: '配对客户端 A'),
        ),
        '外部客户端：配对客户端 A',
      );
      expect(
        planOriginDisplayLabel(_plan(originKind: 'mcp')),
        '外部客户端（已不在配对列表中）',
      );
      expect(
        planOriginDisplayLabel(_plan(originKind: 'mcp', originLabel: '  ')),
        '外部客户端（已不在配对列表中）',
      );
      expect(planOriginDisplayLabel(_plan(originKind: 'pi')), '内置助手');
      expect(
        planOriginDisplayLabel(_plan(originKind: 'pi', originLabel: '小助手')),
        '小助手',
      );
      expect(planOriginDisplayLabel(_plan(originKind: 'gui')), '本机界面');
      // Unknown kinds never invent a name.
      expect(planOriginDisplayLabel(_plan(originKind: 'cli')), 'cli');
    });

    test('expiry, money and error copy helpers', () {
      final PlanPreview plan = _plan(expiresAtUnixSeconds: 1000);
      expect(planIsExpired(plan, nowUnixSeconds: 999), isFalse);
      expect(planIsExpired(plan, nowUnixSeconds: 1000), isTrue);
      expect(planExpiryText(1000, nowUnixSeconds: 999), '1 分钟后过期');
      expect(planExpiryText(1090, nowUnixSeconds: 1000), '2 分钟后过期');
      expect(planExpiryText(1000 + 3600, nowUnixSeconds: 1000), '1 小时后过期');
      expect(planExpiryText(999, nowUnixSeconds: 1000), '已过期');
      expect(
        planMoneyLimitText(
          const MoneyLimit(currency: 'CNY', amountMicrounits: 1500000),
        ),
        '1.50 CNY',
      );
      expect(
        planErrorCodeText('PLAN_CHANGED'),
        '计划内容已变化，请重新准备。',
      );
      expect(
        planErrorCodeText('PLAN_CHANGED', workflow: true),
        '流程内容已变化，请重新准备。',
      );
      expect(
        planActionErrorText(
          const BridgeFailure(code: TeaErrorCodes.grantRevoked, message: 'raw'),
        ),
        contains('目录授权已被撤销'),
      );
      expect(
        workflowActionErrorText(
          const BridgeFailure(code: TeaErrorCodes.planChanged, message: 'raw'),
        ),
        '流程内容已变化，请重新准备。',
      );
      expect(
        planActionErrorText(
          const BridgeFailure(code: 'PLAN_EXPIRED', message: 'raw'),
        ),
        '计划已过期，请重新准备。',
      );
      expect(
        planActionErrorText(
          const BridgeFailure(code: 'WORKFLOW_ARCHIVED', message: 'raw'),
        ),
        contains('已停用'),
      );
    });
  });

  group('PlanCard', () {
    testWidgets('first line names the origin and shows ownership (I-35)', (
      tester,
    ) async {
      await pumpTeaPage(
        tester,
        page: _page(
          PlanCard(
            plan: _plan(originKind: 'mcp', originLabel: '配对客户端 A'),
            ownershipLabel: '本对话',
          ),
        ),
      );
      expect(
        find.byKey(const Key('plan-origin-plan-1')),
        findsOneWidget,
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('plan-origin-plan-1'))).data,
        '发起方：外部客户端：配对客户端 A',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('plan-ownership-plan-1'))).data,
        '归属：本对话',
      );
      // Origin is the first line, above the title row.
      final double originTop = tester
          .getTopLeft(find.byKey(const Key('plan-origin-plan-1')))
          .dy;
      final double titleTop = tester
          .getTopLeft(find.text('准备复制导出 · 2 项'))
          .dy;
      expect(originTop, lessThan(titleTop));
    });

    testWidgets(
      'frozen scope, target and budget including money limit (I-43)',
      (tester) async {
        final PlanPreview plan = _plan(
          itemCount: 3,
          scope: const PlanScope(
            scopeRef: 'scope-1',
            selectionRef: 'sel-1',
            sourceRef: 'grant-1',
            targetRef: 'target-1',
            model: 'vision-1',
          ),
          budget: const PlanBudget(
            maxRequests: 7,
            maxTokens: 1234,
            maxSeconds: 90,
            maxItems: 10,
            monetaryLimit: MoneyLimit(
              currency: 'CNY',
              amountMicrounits: 2500000,
            ),
          ),
        );
        await pumpTeaPage(
          tester,
          page: _page(
            PlanCard(
              plan: plan,
              onApprove: (String planId, String reviewRef) async =>
                  const ApprovalResult(
                    schemaVersion: 1,
                    planId: 'plan-1',
                    reviewStatus: 'approved',
                  ),
              onReject: (String planId, String reviewRef) async =>
                  const ApprovalResult(
                    schemaVersion: 1,
                    planId: 'plan-1',
                    reviewStatus: 'invalidated',
                  ),
            ),
          ),
        );
        expect(find.text('准备复制导出 · 3 项'), findsOneWidget);
        expect(find.text('范围：已选素材集合（已冻结）'), findsOneWidget);
        expect(find.text('来源：已授权目录'), findsOneWidget);
        // exports capability -> 复制到 line, never "移动到".
        expect(find.text('复制到：已授权目录'), findsOneWidget);
        expect(find.text('模型：vision-1'), findsOneWidget);
        expect(
          find.text('冻结范围：3 项（批准后新导入的素材不在本计划内）'),
          findsOneWidget,
        );
        expect(find.text('预算上限：10 项'), findsOneWidget);
        expect(find.text('请求上限：7'), findsOneWidget);
        expect(find.text('Token 上限：1234'), findsOneWidget);
        expect(find.text('时长上限：90 秒'), findsOneWidget);
        expect(find.text('费用上限：2.50 CNY'), findsOneWidget);
        expect(find.text('仅确认范围，不代替执行'), findsOneWidget);
      },
    );

    testWidgets('imports and move targets use their own wording', (
      tester,
    ) async {
      await pumpTeaPage(
        tester,
        page: _page(
          Column(
            children: <Widget>[
              PlanCard(
                plan: _plan(
                  planId: 'p-import',
                  capability: 'imports.submit',
                  scope: const PlanScope(
                    scopeRef: 's',
                    targetRef: 'collection:1',
                  ),
                ),
              ),
              PlanCard(
                plan: _plan(
                  planId: 'p-move',
                  capability: 'assets.move.submit',
                  scope: const PlanScope(scopeRef: 's', targetRef: 'move:1'),
                ),
              ),
            ],
          ),
        ),
      );
      expect(find.text('入库到：目标分库'), findsOneWidget);
      expect(find.text('移动到：库内目标位置'), findsOneWidget);
    });

    testWidgets(
      'permanent trash plan is read-only with no approve/reject actions',
      (tester) async {
        final List<String> calls = <String>[];
        await pumpTeaPage(
          tester,
          page: _page(
            PlanCard(
              plan: _plan(reviewKind: 'permanent_trash', capability: 'trash.empty.submit'),
              onApprove: (String planId, String reviewRef) async {
                calls.add('approve:$planId:$reviewRef');
                return const ApprovalResult(
                  schemaVersion: 1,
                  planId: 'plan-1',
                  reviewStatus: 'approved',
                );
              },
              onReject: (String planId, String reviewRef) async {
                calls.add('reject:$planId:$reviewRef');
                return const ApprovalResult(
                  schemaVersion: 1,
                  planId: 'plan-1',
                  reviewStatus: 'invalidated',
                );
              },
            ),
          ),
        );
        expect(
          find.byKey(const Key('plan-permanent-readonly-plan-1')),
          findsOneWidget,
        );
        expect(find.textContaining('回收站界面单独确认'), findsWidgets);
        expect(find.byKey(const Key('plan-approve-plan-1')), findsNothing);
        expect(find.byKey(const Key('plan-reject-plan-1')), findsNothing);
        expect(find.text('仅确认范围，不代替执行'), findsNothing);
        expect(calls, isEmpty);
      },
    );

    testWidgets(
      'approval is not optimistic: failure keeps pending and shows mapped error',
      (tester) async {
        final Completer<ApprovalResult> gate = Completer<ApprovalResult>();
        int calls = 0;
        await pumpTeaPage(
          tester,
          page: _page(
            PlanCard(
              plan: _plan(capability: 'tagging.submit'),
              onApprove: (String planId, String reviewRef) {
                calls += 1;
                return gate.future;
              },
              onReject: (String planId, String reviewRef) async =>
                  const ApprovalResult(
                    schemaVersion: 1,
                    planId: 'plan-1',
                    reviewStatus: 'invalidated',
                  ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('plan-approve-plan-1')));
        await tester.pump();
        // While the callback is in flight both actions are busy/disabled and
        // the plan has not been marked approved yet.
        expect(
          tester
              .widget<TeaButton>(find.byKey(const Key('plan-approve-plan-1')))
              .label,
          '正在确认…',
        );
        expect(
          tester
              .widget<TeaButton>(find.byKey(const Key('plan-approve-plan-1')))
              .onPressed,
          isNull,
        );
        expect(
          tester
              .widget<TeaButton>(find.byKey(const Key('plan-reject-plan-1')))
              .onPressed,
          isNull,
        );
        expect(find.byKey(const Key('plan-decision-plan-1')), findsNothing);
        expect(find.text('已批准。执行仍需在任务卡中由你明确开始。'), findsNothing);

        gate.completeError(
          const BridgeFailure(code: TeaErrorCodes.planChanged, message: 'stale'),
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<Text>(find.byKey(const Key('plan-error-plan-1'))).data,
          '计划内容已变化，请重新准备。',
        );
        // Still pending: approve button is back and no decision was rendered.
        expect(find.byKey(const Key('plan-approve-plan-1')), findsOneWidget);
        expect(find.byKey(const Key('plan-reject-plan-1')), findsOneWidget);
        expect(find.byKey(const Key('plan-decision-plan-1')), findsNothing);
        expect(calls, 1);
      },
    );

    testWidgets(
      'approve success hides actions and shows the decision; GRANT_REVOKED maps',
      (tester) async {
        final List<String> calls = <String>[];
        await pumpTeaPage(
          tester,
          page: _page(
            PlanCard(
              plan: _plan(capability: 'assets.move.submit'),
              onApprove: (String planId, String reviewRef) async {
                calls.add('approve:$planId:$reviewRef');
                return const ApprovalResult(
                  schemaVersion: 1,
                  planId: 'plan-1',
                  reviewStatus: 'approved',
                );
              },
              onReject: (String planId, String reviewRef) async =>
                  const ApprovalResult(
                    schemaVersion: 1,
                    planId: 'plan-1',
                    reviewStatus: 'invalidated',
                  ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('plan-approve-plan-1')));
        await tester.pumpAndSettle();
        expect(calls, <String>['approve:plan-1:review-1']);
        expect(find.byKey(const Key('plan-approve-plan-1')), findsNothing);
        expect(find.byKey(const Key('plan-reject-plan-1')), findsNothing);
        expect(
          tester.widget<Text>(find.byKey(const Key('plan-decision-plan-1'))).data,
          '已批准。执行仍需在任务卡中由你明确开始。',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('plan-status-plan-1'))).data,
          '已批准',
        );

        // Second card: reject success text.
        await pumpTeaPage(
          tester,
          page: _page(
            PlanCard(
              plan: _plan(planId: 'plan-2'),
              onApprove: (String planId, String reviewRef) async =>
                  const ApprovalResult(
                    schemaVersion: 1,
                    planId: 'plan-2',
                    reviewStatus: 'approved',
                  ),
              onReject: (String planId, String reviewRef) async =>
                  const ApprovalResult(
                    schemaVersion: 1,
                    planId: 'plan-2',
                    reviewStatus: 'invalidated',
                  ),
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('plan-reject-plan-2')));
        await tester.pumpAndSettle();
        expect(
          tester.widget<Text>(find.byKey(const Key('plan-decision-plan-2'))).data,
          '已拒绝；该计划已失效，没有创建任何任务。',
        );
        expect(find.byKey(const Key('plan-approve-plan-2')), findsNothing);
        expect(find.byKey(const Key('plan-reject-plan-2')), findsNothing);

        // Third card: grant revoked error wording.
        await pumpTeaPage(
          tester,
          page: _page(
            PlanCard(
              plan: _plan(planId: 'plan-3', capability: 'exports.submit'),
              onApprove: (String planId, String reviewRef) async {
                throw const BridgeFailure(
                  code: TeaErrorCodes.grantRevoked,
                  message: 'revoked',
                );
              },
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('plan-approve-plan-3')));
        await tester.pumpAndSettle();
        expect(
          tester.widget<Text>(find.byKey(const Key('plan-error-plan-3'))).data,
          contains('目录授权已被撤销'),
        );
        expect(find.byKey(const Key('plan-approve-plan-3')), findsOneWidget);
        expect(find.byKey(const Key('plan-decision-plan-3')), findsNothing);
      },
    );

    testWidgets('expired plan disables both actions and says so', (
      tester,
    ) async {
      await pumpTeaPage(
        tester,
        page: _page(
          PlanCard(
            plan: _plan(expiresAtUnixSeconds: 1000),
            nowUnixSeconds: () => 2000,
            onApprove: (String planId, String reviewRef) async =>
                const ApprovalResult(
                  schemaVersion: 1,
                  planId: 'plan-1',
                  reviewStatus: 'approved',
                ),
            onReject: (String planId, String reviewRef) async =>
                const ApprovalResult(
                  schemaVersion: 1,
                  planId: 'plan-1',
                  reviewStatus: 'invalidated',
                ),
          ),
        ),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('plan-status-plan-1'))).data,
        '已过期',
      );
      final TeaButton approve = tester.widget<TeaButton>(
        find.byKey(const Key('plan-approve-plan-1')),
      );
      expect(approve.label, '计划已过期');
      expect(approve.onPressed, isNull);
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('plan-reject-plan-1')))
            .onPressed,
        isNull,
      );
    });

    testWidgets('approved plan never shows actions again', (tester) async {
      await pumpTeaPage(
        tester,
        page: _page(
          PlanCard(
            plan: _plan(reviewStatus: 'approved'),
            onApprove: (String planId, String reviewRef) async =>
                const ApprovalResult(
                  schemaVersion: 1,
                  planId: 'plan-1',
                  reviewStatus: 'approved',
                ),
            onReject: (String planId, String reviewRef) async =>
                const ApprovalResult(
                  schemaVersion: 1,
                  planId: 'plan-1',
                  reviewStatus: 'invalidated',
                ),
          ),
        ),
      );
      expect(find.byKey(const Key('plan-approve-plan-1')), findsNothing);
      expect(find.byKey(const Key('plan-reject-plan-1')), findsNothing);
      expect(find.text('已批准。执行仍需在任务卡中由你明确开始。'), findsOneWidget);
      expect(find.byKey(const Key('plan-decision-plan-1')), findsNothing);
    });
  });
}
