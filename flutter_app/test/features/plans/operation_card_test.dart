import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';
import 'package:teacell_ai_media_manager/features/plans/plans.dart';

import '../../helpers/pump_tea_app.dart';

OperationSnapshot _op(
  String id, {
  String state = 'queued',
  String phase = 'ready',
  int completed = 0,
  int failed = 0,
  int? total,
  String? resultSelectionRef,
  String? errorCode,
  bool canCancel = false,
  bool canResume = false,
  int revision = 1,
}) {
  return OperationSnapshot(
    schemaVersion: 1,
    operationId: id,
    library: const PlanLibrary(libraryId: 'lib-1', libraryEpoch: 'epoch_1'),
    revision: revision,
    state: state,
    phase: phase,
    completed: completed,
    failed: failed,
    total: total,
    resultSelectionRef: resultSelectionRef,
    errorCode: errorCode,
    canCancel: canCancel,
    canResume: canResume,
  );
}

Widget _page(Widget child) {
  return Scaffold(body: SingleChildScrollView(child: child));
}

void main() {
  group('operation helpers', () {
    test('terminal states and phase labels', () {
      expect(operationIsTerminal(_op('a', state: 'queued')), isFalse);
      expect(operationIsTerminal(_op('a', state: 'running')), isFalse);
      expect(operationIsTerminal(_op('a', state: 'succeeded')), isTrue);
      expect(operationIsTerminal(_op('a', state: 'partially_succeeded')), isTrue);
      expect(operationIsTerminal(_op('a', state: 'failed')), isTrue);
      expect(operationIsTerminal(_op('a', state: 'cancelled')), isTrue);
      expect(operationIsTerminal(_op('a', state: 'interrupted')), isTrue);
      expect(operationIsTerminal(_op('a', state: 'outcome_unknown')), isTrue);
      expect(operationPhaseLabel('ready'), '准备执行');
      expect(operationPhaseLabel('executing'), '执行中');
      expect(operationPhaseLabel('waiting_review'), '等待审核');
      expect(operationPhaseLabel('waiting_tags'), '等待打标');
      expect(operationPhaseLabel('cancelling'), '取消中');
      expect(operationPhaseLabel('reconciling'), '核对中');
      expect(operationPhaseLabel('complete'), '已结束');
      expect(operationPhaseLabel('custom'), 'custom');
      expect(operationReplayNotice, '这次是重新查看同一份计划，没有新建任务');
      expect(operationOutcomeUnknownNotice, contains('不要重复提交同一任务'));
    });
  });

  group('OperationCard', () {
    testWidgets('queued task only offers start, and only the returned snapshot replaces state', (
      tester,
    ) async {
      final Completer<OperationSnapshot> gate = Completer<OperationSnapshot>();
      final List<String> calls = <String>[];
      await pumpTeaPage(
        tester,
        page: _page(
          OperationCard(
            operation: _op('op-1', state: 'queued', canCancel: false),
            ownershipLabel: '本对话',
            onStart: (String ref) {
              calls.add('start:$ref');
              return gate.future;
            },
            onCancel: (String ref) async {
              calls.add('cancel:$ref');
              return _op('op-1', state: 'cancelled', revision: 2);
            },
            onResume: (String ref) async {
              calls.add('resume:$ref');
              return _op('op-1', state: 'running', revision: 2);
            },
          ),
        ),
      );
      expect(find.byKey(const Key('operation-start-op-1')), findsOneWidget);
      expect(find.byKey(const Key('operation-cancel-op-1')), findsNothing);
      expect(find.byKey(const Key('operation-resume-op-1')), findsNothing);
      expect(find.text('任务 · 排队中'), findsOneWidget);
      expect(find.text('归属：本对话'), findsOneWidget);
      expect(find.textContaining('等待你开始执行'), findsOneWidget);

      await tester.tap(find.byKey(const Key('operation-start-op-1')));
      await tester.pump();
      expect(calls, <String>['start:op-1']);
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('operation-start-op-1')))
            .label,
        '正在执行…',
      );
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('operation-start-op-1')))
            .onPressed,
        isNull,
      );

      gate.complete(
        _op(
          'op-1',
          state: 'running',
          phase: 'executing',
          canCancel: true,
          completed: 1,
          total: 3,
          revision: 2,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('任务 · 执行中'), findsOneWidget);
      expect(find.text('已完成 1 / 3'), findsOneWidget);
      expect(find.text('执行中'), findsOneWidget);
      expect(find.byKey(const Key('operation-start-op-1')), findsNothing);
      expect(find.byKey(const Key('operation-cancel-op-1')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('operation-id-op-1'))).data,
        '任务 ID：op-1',
      );
    });

    testWidgets(
      'cancel while running keeps items; done shows end and save-as-workflow',
      (tester) async {
        final Completer<void> gate = Completer<void>();
        final List<String> calls = <String>[];
        await pumpTeaPage(
          tester,
          page: _page(
            OperationCard(
              operation: _op(
                'op-2',
                state: 'running',
                phase: 'executing',
                canCancel: true,
                completed: 2,
                total: 5,
                revision: 3,
              ),
              onCancel: (String ref) async {
                calls.add('cancel:$ref');
                await gate.future;
                return _op(
                  'op-2',
                  state: 'cancelled',
                  phase: 'complete',
                  canCancel: false,
                  completed: 2,
                  total: 5,
                  revision: 4,
                );
              },
              onSaveAsWorkflow: (String operationId) async {
                calls.add('save:$operationId');
              },
            ),
          ),
        );
        expect(find.byKey(const Key('operation-cancel-op-2')), findsOneWidget);
        expect(find.byKey(const Key('operation-save-workflow-op-2')), findsNothing);
        await tester.tap(find.byKey(const Key('operation-cancel-op-2')));
        await tester.pump();
        expect(
          tester
              .widget<TeaButton>(find.byKey(const Key('operation-cancel-op-2')))
              .label,
          '正在取消…',
        );
        gate.complete();
        await tester.pumpAndSettle();
        expect(calls, <String>['cancel:op-2']);
        expect(find.text('任务 · 已取消'), findsOneWidget);
        // Completed items are kept (not reset to zero).
        expect(find.text('已完成 2 / 5'), findsOneWidget);
        expect(find.byKey(const Key('operation-cancel-op-2')), findsNothing);
        expect(find.text('任务已结束'), findsOneWidget);
        expect(
          find.byKey(const Key('operation-save-workflow-op-2')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const Key('operation-save-workflow-op-2')),
        );
        await tester.pumpAndSettle();
        expect(calls, <String>['cancel:op-2', 'save:op-2']);
      },
    );

    testWidgets(
      'outcome_unknown shows only resume, reconciles to done, replay and receipt wording',
      (tester) async {
        final List<String> calls = <String>[];
        await pumpTeaPage(
          tester,
          page: _page(
            OperationCard(
              operation: _op(
                'op-3',
                state: 'outcome_unknown',
                phase: 'reconciling',
                canCancel: false,
                canResume: true,
                completed: 1,
                total: 2,
                resultSelectionRef: 'sel-receipt-1',
                errorCode: 'PLAN_CHANGED',
                revision: 5,
              ),
              replayed: true,
              onStart: (String ref) async {
                calls.add('start:$ref');
                return _op(ref, state: 'running', revision: 6);
              },
              onResume: (String ref) async {
                calls.add('resume:$ref');
                return _op(
                  'op-3',
                  state: 'succeeded',
                  phase: 'complete',
                  resultSelectionRef: 'sel-receipt-1',
                  revision: 6,
                );
              },
            ),
          ),
        );
        expect(find.text('任务 · 结果待核实'), findsOneWidget);
        expect(
          find.byKey(const Key('operation-outcome-unknown-op-3')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('operation-outcome-unknown-op-3')),
              )
              .data,
          contains('不要重复提交同一任务'),
        );
        expect(find.byKey(const Key('operation-replay-op-3')), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const Key('operation-replay-op-3'))).data,
          '这次是重新查看同一份计划，没有新建任务',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('operation-error-op-3')))
              .data,
          '计划内容已变化，请重新准备。',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('operation-receipt-op-3'))).data,
          contains('结果收据：sel-receipt-1'),
        );
        expect(
          find.textContaining('不会重放写入'),
          findsOneWidget,
        );
        // outcome_unknown must not offer start or cancel; only resume.
        expect(find.byKey(const Key('operation-start-op-3')), findsNothing);
        expect(find.byKey(const Key('operation-cancel-op-3')), findsNothing);
        expect(find.byKey(const Key('operation-resume-op-3')), findsOneWidget);
        expect(find.text('任务已结束'), findsNothing);

        await tester.tap(find.byKey(const Key('operation-resume-op-3')));
        await tester.pumpAndSettle();
        expect(calls, <String>['resume:op-3']);
        expect(find.text('任务 · 已完成'), findsOneWidget);
        expect(
          find.byKey(const Key('operation-outcome-unknown-op-3')),
          findsNothing,
        );
        expect(find.byKey(const Key('operation-resume-op-3')), findsNothing);
        expect(find.text('任务已结束'), findsOneWidget);
        // Receipt remains readable after reconcile.
        expect(find.byKey(const Key('operation-receipt-op-3')), findsOneWidget);
      },
    );

    testWidgets(
      'action failure keeps the snapshot and maps the error without faking success',
      (tester) async {
        await pumpTeaPage(
          tester,
          page: _page(
            OperationCard(
              operation: _op(
                'op-4',
                state: 'running',
                phase: 'executing',
                canCancel: true,
                completed: 1,
                total: 4,
              ),
              onCancel: (String ref) async {
                throw const BridgeFailure(
                  code: TeaErrorCodes.grantRevoked,
                  message: 'revoked',
                );
              },
            ),
          ),
        );
        await tester.tap(find.byKey(const Key('operation-cancel-op-4')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(find.byKey(const Key('operation-error-message-op-4')))
              .data,
          contains('目录授权已被撤销'),
        );
        expect(find.text('任务 · 执行中'), findsOneWidget);
        expect(find.text('已完成 1 / 4'), findsOneWidget);
        expect(find.byKey(const Key('operation-cancel-op-4')), findsOneWidget);
      },
    );

    testWidgets(
      'an older widget snapshot never overwrites a newer action snapshot',
      (tester) async {
        await pumpTeaPage(
          tester,
          page: _page(
            OperationCard(
              operation: _op(
                'op-5',
                state: 'running',
                phase: 'executing',
                canCancel: true,
                completed: 2,
                total: 4,
                revision: 7,
              ),
            ),
          ),
        );
        // Parent rebuilds with a stale snapshots list (revision 2).
        await pumpTeaPage(
          tester,
          page: _page(
            OperationCard(
              operation: _op(
                'op-5',
                state: 'queued',
                phase: 'ready',
                completed: 0,
                total: 4,
                revision: 2,
              ),
            ),
          ),
        );
        expect(find.text('任务 · 执行中'), findsOneWidget);
        expect(find.text('已完成 2 / 4'), findsOneWidget);
        // Same-or-newer revision updates normally.
        await pumpTeaPage(
          tester,
          page: _page(
            OperationCard(
              operation: _op(
                'op-5',
                state: 'succeeded',
                phase: 'complete',
                completed: 4,
                total: 4,
                revision: 8,
              ),
            ),
          ),
        );
        expect(find.text('任务 · 已完成'), findsOneWidget);
        expect(find.text('已完成 4 / 4'), findsOneWidget);
      },
    );

    testWidgets('unknown errorCode falls back to the raw code', (tester) async {
      await pumpTeaPage(
        tester,
        page: _page(
          OperationCard(
            operation: _op(
              'op-6',
              state: 'failed',
              phase: 'complete',
              errorCode: 'SOMETHING_NEW',
            ),
          ),
        ),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('operation-error-op-6'))).data,
        'SOMETHING_NEW',
      );
      expect(find.text('任务已结束'), findsOneWidget);
    });
  });
}
