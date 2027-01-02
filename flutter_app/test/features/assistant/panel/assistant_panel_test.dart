import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart'
    show
        AiTaggingPhase,
        AiTaggingSnapshot,
        ImportWorkbenchPhase,
        ImportWorkbenchSnapshot;
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/ai_tagging/ai_tagging_models.dart'
    show AiSuggestion;
import 'package:teacell_ai_media_manager/features/ai_tagging/ai_tagging_notifier.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_providers.dart';
import 'package:teacell_ai_media_manager/features/assistant/panel/panel.dart';
import 'package:teacell_ai_media_manager/features/plans/plans.dart';

import '../chat/assistant_test_support.dart';
import '../../../helpers/pump_tea_app.dart';
import 'panel_test_support.dart';

void main() {
  testWidgets(
    'compact layout renders the 46px header, tabs with badges, one tab body, and the global pending merge',
    (tester) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.pendingPlans.addAll(<PlanPreview>[
        planOf('p-cur', summary: '全局较新'),
        planOf('p-global', summary: '全局无归属'),
      ]);
      final FakeAssistantSessionContract contract =
          FakeAssistantSessionContract();
      final FakeImportWorkbenchContract importContract =
          FakeImportWorkbenchContract();
      final FakeAiTaggingContract taggingContract = FakeAiTaggingContract();
      final AssistantRightPanelSlotContext slot = panelSlot(
        conversationRef: 'conv-a',
        conversations: <ConversationSummary>[
          summaryOf('conv-a', title: '对话 A'),
          summaryOf('conv-b', title: '对话 B'),
        ],
        linkedPlans: const <String, List<String>>{
          'conv-a': <String>['p-cur'],
        },
        linkedOperations: const <String, List<String>>{
          'conv-a': <String>['op-1'],
        },
        linkedSelections: const <String, List<String>>{
          'conv-a': <String>['sel-1'],
        },
        plans: <String, PlanPreview>{
          'p-cur': planOf('p-cur', summary: '旧缓存'),
          'p-cached-only': planOf('p-cached-only', summary: '未链接缓存'),
        },
        operations: <String, OperationSnapshot>{
          'op-1': operationOf('op-1', state: 'running', canCancel: true),
        },
        anomalies: const <AgentAnomaly>[
          AgentAnomaly(
            id: 'a1',
            conversationRef: 'conv-a',
            code: 'AGENT_CRASH',
            message: '宿主异常退出',
            atUnixMs: 1,
          ),
          AgentAnomaly(
            id: 'a2',
            conversationRef: 'conv-b',
            code: 'OTHER',
            message: '别处异常',
            atUnixMs: 2,
          ),
        ],
        contract: contract,
      );
      await pumpAssistantPanel(
        tester,
        slot: slot,
        gateway: gateway,
        extraOverrides: workbenchOverrides(
          importContract: importContract,
          taggingContract: taggingContract,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assistant-panel')), findsOneWidget);
      expect(
        tester
            .getSize(find.byKey(const Key('assistant-panel-header')))
            .height,
        46,
      );
      expect(find.byKey(const Key('panel-tab-plans')), findsWidgets);
      expect(
        find.descendant(
          of: find.byKey(const Key('panel-tab-plans')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('panel-tab-tasks')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('panel-tab-anomalies')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('panel-tab-content-plans')), findsOneWidget);
      expect(find.byKey(const Key('panel-tab-content-tasks')), findsNothing);
      expect(panelText(tester, 'panel-pending-heading'), '待审计划 · 2');
      expect(find.byKey(const Key('plan-card-p-cur')), findsOneWidget);
      expect(find.byKey(const Key('plan-card-p-global')), findsOneWidget);
      // slot.allPlans cached entries that are neither linked nor global are
      // never rendered as pending.
      expect(find.byKey(const Key('plan-card-p-cached-only')), findsNothing);
      expect(
        panelText(tester, 'plan-ownership-p-cur'),
        '归属：本对话',
      );
      expect(
        panelText(tester, 'plan-ownership-p-global'),
        '归属：全局待审（无对话归属）',
      );
      // Deduped current plan uses the global payload.
      expect(find.text('全局较新'), findsOneWidget);
      expect(find.text('旧缓存'), findsNothing);

      await tapPanel(tester, 'panel-tab-tasks');
      expect(find.byKey(const Key('panel-tab-content-tasks')), findsOneWidget);
      expect(find.byKey(const Key('panel-tab-content-plans')), findsNothing);
      expect(panelText(tester, 'panel-tasks-heading'), '本对话任务 · 1');
      expect(find.byKey(const Key('operation-card-op-1')), findsOneWidget);
      expect(find.text('归属：本对话'), findsOneWidget);
      expect(panelButtonEnabled(tester, 'panel-tasks-hydrate'), isTrue);

      await tapPanel(tester, 'panel-tab-selections');
      expect(
        find.byKey(const Key('panel-tab-content-selections')),
        findsOneWidget,
      );
      expect(
        panelText(tester, 'panel-selections-heading'),
        '本对话交接的选择 · 1',
      );
      expect(find.byKey(const Key('selection-card-sel-1')), findsOneWidget);
      expect(
        find.byKey(const Key('selection-readonly-note-sel-1')),
        findsOneWidget,
      );
      // No result-opening delegate is wired here, so only the read-only note
      // is rendered.
      expect(
        find.byKey(const Key('selection-open-result-sel-1')),
        findsNothing,
      );

      await tapPanel(tester, 'panel-tab-workflows');
      expect(
        find.byKey(const Key('panel-tab-content-workflows')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('workflow-panel')), findsOneWidget);
      expect(find.byKey(const Key('workflow-empty')), findsOneWidget);

      await tapPanel(tester, 'panel-tab-workbench');
      expect(
        find.byKey(const Key('panel-tab-content-workbench')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('workbench-tab')), findsOneWidget);
      expect(
        panelText(tester, 'workbench-import-phase'),
        '阶段：未开始',
      );
      expect(panelText(tester, 'workbench-import-scope'), '作用域：独立工作台');
      expect(panelText(tester, 'workbench-import-pending'), '待确认计划：0 份');
      expect(panelText(tester, 'workbench-tagging-phase'), '阶段：空闲');
      expect(panelText(tester, 'workbench-tagging-progress'), '已处理 0 / 0');
      expect(find.byKey(const Key('workbench-tagging-empty')), findsOneWidget);
      // Entering the workbench never auto-initializes shared workbench state.
      expect(importContract.calls, isEmpty);
      expect(taggingContract.calls, isEmpty);

      await tapPanel(tester, 'panel-tab-anomalies');
      expect(
        find.byKey(const Key('panel-tab-content-anomalies')),
        findsOneWidget,
      );
      expect(panelText(tester, 'panel-anomalies-heading'), '异常 · 1');
      expect(find.byKey(const Key('panel-anomaly-a1')), findsOneWidget);
      expect(find.byKey(const Key('panel-anomaly-a2')), findsNothing);
      expect(
        panelText(tester, 'panel-anomaly-message-a1'),
        '宿主异常退出',
      );
      expect(find.text('代码：AGENT_CRASH'), findsOneWidget);
      await tapPanel(tester, 'panel-anomaly-dismiss-a1');
      expect(contract.dismissed, <String>['a1']);
    },
  );

  testWidgets(
    'plan cards approve/reject through the session contract and refresh pending afterwards',
    (tester) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.pendingPlans.addAll(<PlanPreview>[
        planOf('p-cur'),
        planOf('p-global'),
        planOf('p-shared'),
      ]);
      final FakeAssistantSessionContract contract =
          FakeAssistantSessionContract();
      final AssistantRightPanelSlotContext slot = panelSlot(
        linkedPlans: const <String, List<String>>{
          'conv-a': <String>['p-cur', 'p-shared'],
        },
        plans: <String, PlanPreview>{
          'p-cur': planOf('p-cur'),
          'p-shared': planOf('p-shared'),
        },
        contract: contract,
      );
      await pumpAssistantPanel(tester, slot: slot, gateway: gateway);
      await tester.pumpAndSettle();
      final int initialRefreshes = gateway
          .callsOf('listPendingPlans')
          .length;

      // Approve is non-optimistic: busy until the contract future resolves.
      final Completer<void> approveGate = Completer<void>();
      contract.approveGate = approveGate;
      await tapPanelNoSettle(tester, 'plan-approve-p-cur');
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('plan-approve-p-cur')))
            .label,
        '正在确认…',
      );
      expect(panelButtonEnabled(tester, 'plan-approve-p-cur'), isFalse);
      expect(find.byKey(const Key('plan-decision-p-cur')), findsNothing);
      approveGate.complete();
      await tester.pumpAndSettle();
      expect(contract.approveCalls, <String>['p-cur|review-1']);
      expect(
        panelText(tester, 'plan-decision-p-cur'),
        '已批准。执行仍需在任务卡中由你明确开始。',
      );
      expect(
        gateway.callsOf('listPendingPlans').length,
        greaterThan(initialRefreshes),
      );

      final int refreshesAfterApprove = gateway
          .callsOf('listPendingPlans')
          .length;
      await tapPanel(tester, 'plan-reject-p-global');
      expect(contract.rejectCalls, <String>['p-global|review-1']);
      expect(
        panelText(tester, 'plan-decision-p-global'),
        '已拒绝；该计划已失效，没有创建任何任务。',
      );
      expect(
        gateway.callsOf('listPendingPlans').length,
        greaterThan(refreshesAfterApprove),
      );

      // Failure leaves the card pending/unapproved, shows the mapped error,
      // and still refreshes pending in finally.
      const BridgeFailure failure = BridgeFailure(
        code: TeaErrorCodes.grantRevoked,
        message: '授权撤销',
      );
      contract.approveError = failure;
      final int refreshesBeforeFailure = gateway
          .callsOf('listPendingPlans')
          .length;
      await tapPanel(tester, 'plan-approve-p-shared');
      expect(
        panelText(tester, 'plan-error-p-shared'),
        planActionErrorText(failure),
      );
      expect(find.byKey(const Key('plan-decision-p-shared')), findsNothing);
      expect(panelButtonEnabled(tester, 'plan-approve-p-shared'), isTrue);
      expect(
        gateway.callsOf('listPendingPlans').length,
        greaterThan(refreshesBeforeFailure),
      );
    },
  );

  testWidgets(
    'pending error/loading states render, refresh recovers, and stale load is guarded',
    (tester) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      const BridgeFailure failure = BridgeFailure(
        code: TeaErrorCodes.internal,
        message: '读取失败',
      );
      gateway.failNext('listPendingPlans', failure);
      await pumpAssistantPanel(tester, slot: panelSlot(), gateway: gateway);
      await tester.pumpAndSettle();
      expect(
        panelText(tester, 'panel-pending-error'),
        '读取待审失败：${planActionErrorText(failure)}',
      );
      expect(find.byKey(const Key('panel-pending-empty')), findsNothing);
      expect(panelText(tester, 'panel-pending-heading'), '待审计划 · 0');

      gateway.pendingPlans.add(planOf('p-refresh'));
      await tapPanel(tester, 'panel-pending-refresh');
      expect(find.byKey(const Key('panel-pending-error')), findsNothing);
      expect(find.byKey(const Key('plan-card-p-refresh')), findsOneWidget);
      expect(panelText(tester, 'panel-pending-heading'), '待审计划 · 1');
    },
  );

  testWidgets('pending loading state shows while the list is in flight', (
    tester,
  ) async {
      // Loading state: button shows 刷新中… and is disabled while the request
      // is in flight; the loading text shows when no entries are displayed.
      final FakeAssistantGateway loadingGateway = FakeAssistantGateway();
      final Completer<void> gate = loadingGateway.holdNext(
        'listPendingPlans',
      );
      await pumpAssistantPanel(
        tester,
        slot: panelSlot(),
        gateway: loadingGateway,
      );
      await tester.pump();
      expect(find.byKey(const Key('panel-pending-loading')), findsOneWidget);
      expect(
        tester
            .widget<TeaButton>(
              find.byKey(const Key('panel-pending-refresh')),
            )
            .label,
        '刷新中…',
      );
      expect(panelButtonEnabled(tester, 'panel-pending-refresh'), isFalse);
      loadingGateway.pendingPlans.add(planOf('p-after-gate'));
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('panel-pending-loading')), findsNothing);
      expect(
        find.byKey(const Key('plan-card-p-after-gate')),
        findsOneWidget,
      );
  });

  testWidgets(
    'task cards delegate start/cancel/resume, hydrate errors map, and conversation switches reset transient state',
    (tester) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      final FakeAssistantSessionContract contract =
          FakeAssistantSessionContract();
      final AssistantRightPanelSlotContext slotA = panelSlot(
        conversationRef: 'conv-a',
        conversations: <ConversationSummary>[
          summaryOf('conv-a', title: '对话 A'),
          summaryOf('conv-b', title: '对话 B'),
        ],
        linkedOperations: const <String, List<String>>{
          'conv-a': <String>['op-1', 'op-2', 'op-3'],
        },
        operations: <String, OperationSnapshot>{
          'op-1': operationOf('op-1', state: 'running', canCancel: true),
          'op-2': operationOf(
            'op-2',
            state: 'outcome_unknown',
            canCancel: false,
            canResume: true,
          ),
          'op-3': operationOf('op-3', state: 'queued', canCancel: false),
        },
        contract: contract,
      );
      await pumpAssistantPanel(tester, slot: slotA, gateway: gateway);
      await tester.pumpAndSettle();
      await tapPanel(tester, 'panel-tab-tasks');
      expect(panelText(tester, 'panel-tasks-heading'), '本对话任务 · 3');
      expect(find.byKey(const Key('operation-card-op-1')), findsOneWidget);
      expect(find.byKey(const Key('operation-card-op-2')), findsOneWidget);
      expect(find.byKey(const Key('operation-card-op-3')), findsOneWidget);
      expect(find.byKey(const Key('operation-cancel-op-1')), findsOneWidget);
      expect(find.byKey(const Key('operation-start-op-1')), findsNothing);
      expect(find.byKey(const Key('operation-save-workflow-op-1')), findsNothing);
      // outcome_unknown only offers resume, never cancel/retry.
      expect(find.byKey(const Key('operation-resume-op-2')), findsOneWidget);
      expect(find.byKey(const Key('operation-cancel-op-2')), findsNothing);
      expect(
        find.byKey(const Key('operation-outcome-unknown-op-2')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('operation-start-op-3')), findsOneWidget);
      expect(find.byKey(const Key('operation-cancel-op-3')), findsNothing);

      await tapPanel(tester, 'operation-cancel-op-1');
      expect(contract.cancelCalls, <String>['op-1']);
      expect(
        find.byKey(const Key('operation-save-workflow-op-1')),
        findsOneWidget,
      );
      await tapPanel(tester, 'operation-resume-op-2');
      expect(contract.resumeCalls, <String>['op-2']);
      expect(find.byKey(const Key('operation-resume-op-2')), findsNothing);
      expect(find.byKey(const Key('operation-cancel-op-2')), findsOneWidget);
      await tapPanel(tester, 'operation-start-op-3');
      expect(contract.startCalls, <String>['op-3']);
      expect(find.byKey(const Key('operation-start-op-3')), findsNothing);
      expect(find.byKey(const Key('operation-cancel-op-3')), findsOneWidget);

      // Hydrate success.
      await tapPanel(tester, 'panel-tasks-hydrate');
      expect(contract.hydrateCalls, <String>['conv-a']);
      expect(panelButtonEnabled(tester, 'panel-tasks-hydrate'), isTrue);
      expect(find.byKey(const Key('panel-tasks-error')), findsNothing);

      // Hydrate failure maps and re-enables the button.
      const BridgeFailure hydrateFailure = BridgeFailure(
        code: TeaErrorCodes.grantRevoked,
        message: '授权撤销',
      );
      contract.hydrateError = hydrateFailure;
      await tapPanel(tester, 'panel-tasks-hydrate');
      expect(
        panelText(tester, 'panel-tasks-error'),
        '回读任务失败：${planActionErrorText(hydrateFailure)}',
      );
      expect(panelButtonEnabled(tester, 'panel-tasks-hydrate'), isTrue);

      // Hydrate pending, then switch conversation: transient hydrating/error
      // state resets and the new conversation's tasks render with no stale
      // op-1/cards or error.
      final Completer<void> hydrateGate = Completer<void>();
      contract.hydrateGate = hydrateGate;
      await tapPanelNoSettle(tester, 'panel-tasks-hydrate');
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('panel-tasks-hydrate')))
            .label,
        '正在回读…',
      );
      expect(panelButtonEnabled(tester, 'panel-tasks-hydrate'), isFalse);
      final AssistantRightPanelSlotContext slotB = panelSlot(
        conversationRef: 'conv-b',
        conversations: <ConversationSummary>[
          summaryOf('conv-a', title: '对话 A'),
          summaryOf('conv-b', title: '对话 B'),
        ],
        linkedOperations: const <String, List<String>>{
          'conv-b': <String>['op-b'],
        },
        operations: <String, OperationSnapshot>{
          'op-b': operationOf('op-b', state: 'queued', canCancel: false),
        },
        contract: contract,
      );
      await pumpAssistantPanel(tester, slot: slotB, gateway: gateway);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('panel-tab-content-tasks')), findsOneWidget);
      expect(panelText(tester, 'panel-tasks-heading'), '本对话任务 · 1');
      expect(find.byKey(const Key('operation-card-op-b')), findsOneWidget);
      expect(find.byKey(const Key('operation-card-op-1')), findsNothing);
      expect(find.byKey(const Key('panel-tasks-error')), findsNothing);
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('panel-tasks-hydrate')))
            .label,
        '回读该对话任务',
      );
      expect(panelButtonEnabled(tester, 'panel-tasks-hydrate'), isTrue);
      expect(
        find.descendant(
          of: find.byKey(const Key('panel-tab-tasks')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      final int hydrateCallsBeforeGate = contract.hydrateCalls.length;
      expect(contract.hydrateCalls.where((String r) => r == 'conv-b'), isEmpty);
      hydrateGate.complete();
      await tester.pumpAndSettle();
      expect(contract.hydrateCalls.length, hydrateCallsBeforeGate);
      expect(find.byKey(const Key('panel-tasks-error')), findsNothing);
      expect(find.byKey(const Key('operation-card-op-b')), findsOneWidget);
    },
  );

  testWidgets('selection result opening delegates the exact selection ref', (
    tester,
  ) async {
    final FakeAssistantGateway gateway = FakeAssistantGateway();
    final List<String> opened = <String>[];
    final FakeAssistantSessionContract contract =
        FakeAssistantSessionContract();
    final AssistantRightPanelSlotContext slot = panelSlot(
      linkedSelections: const <String, List<String>>{
        'conv-a': <String>['sel-1', 'sel-2'],
      },
      contract: contract,
    );
    await pumpAssistantPanel(
      tester,
      slot: slot,
      gateway: gateway,
      onOpenSelectionResult: (String selectionRef) async =>
          opened.add(selectionRef),
    );
    await tester.pumpAndSettle();
    await tapPanel(tester, 'panel-tab-selections');
    expect(find.byKey(const Key('selection-card-sel-1')), findsOneWidget);
    expect(find.byKey(const Key('selection-card-sel-2')), findsOneWidget);
    expect(
      panelText(tester, 'panel-selections-heading'),
      '本对话交接的选择 · 2',
    );
    expect(find.byKey(const Key('selection-open-result-sel-1')), findsOneWidget);
    await tapPanel(tester, 'selection-open-result-sel-1');
    expect(opened, <String>['sel-1']);
    expect(contract.startCalls, isEmpty);
    expect(contract.hydrateCalls, isEmpty);
  });

  testWidgets(
    'workbench tab reuses shared state and contract actions without auto-initializing',
    (tester) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      final FakeImportWorkbenchContract importContract =
          FakeImportWorkbenchContract();
      final FakeAiTaggingContract taggingContract = FakeAiTaggingContract();
      const ImportWorkbenchSnapshot importSnapshot = ImportWorkbenchSnapshot(
        phase: ImportWorkbenchPhase.ready,
        conversationRef: 'conv-a',
        pendingPlanRefs: <String>[
          'plan-i-1',
          'plan-i-2',
          'plan-i-3',
          'plan-i-4',
        ],
        activeOperationRef: 'op-i-1',
        errorMessage: '入库错误提示',
      );
      const AiTaggingSnapshot taggingSnapshot = AiTaggingSnapshot(
        phase: AiTaggingPhase.running,
        processed: 3,
        total: 10,
        errorMessage: '打标错误提示',
      );
      const AiTaggingState taggingState = AiTaggingState(
        phase: AiTaggingPhase.running,
        suggestions: <AiSuggestion>[
          AiSuggestion(
            id: 1,
            batchId: 1,
            assetId: 101,
            assetPath: '/a.jpg',
            suggestedTags: <String, List<String>>{
              'scene': <String>['海边', '日落'],
            },
            status: 'pending',
          ),
          AiSuggestion(
            id: 2,
            batchId: 1,
            assetId: 102,
            assetPath: '/b.jpg',
            suggestedTags: <String, List<String>>{
              'scene': <String>['已拒绝'],
            },
            status: 'rejected',
          ),
          AiSuggestion(
            id: 3,
            batchId: 1,
            assetId: 103,
            assetPath: '/c.jpg',
            status: 'pending',
          ),
        ],
        busySuggestions: <int>{3},
      );
      await pumpAssistantPanel(
        tester,
        slot: panelSlot(conversationRef: 'conv-a'),
        gateway: gateway,
        extraOverrides: workbenchOverrides(
          importSnapshot: importSnapshot,
          taggingSnapshot: taggingSnapshot,
          taggingState: taggingState,
          importContract: importContract,
          taggingContract: taggingContract,
        ),
      );
      await tester.pumpAndSettle();
      await tapPanel(tester, 'panel-tab-workbench');
      expect(panelText(tester, 'workbench-import-phase'), '阶段：计划待确认');
      expect(panelText(tester, 'workbench-import-scope'), '作用域：本对话');
      expect(panelText(tester, 'workbench-import-pending'), '待确认计划：4 份');
      expect(find.text('- plan-i-1'), findsOneWidget);
      expect(find.text('- plan-i-2'), findsOneWidget);
      expect(find.text('- plan-i-3'), findsOneWidget);
      expect(find.text('- plan-i-4'), findsNothing);
      expect(
        panelText(tester, 'workbench-import-operation'),
        '进行中的任务：op-i-1',
      );
      expect(find.byKey(const Key('workbench-import-error')), findsOneWidget);
      expect(find.text('入库错误提示'), findsOneWidget);
      expect(panelText(tester, 'workbench-tagging-phase'), '阶段：正在打标');
      expect(panelText(tester, 'workbench-tagging-progress'), '已处理 3 / 10');
      expect(find.text('打标错误提示'), findsOneWidget);
      expect(panelText(tester, 'workbench-tagging-pending'), '待确认建议：2 条');
      expect(find.byKey(const Key('workbench-tagging-empty')), findsNothing);
      expect(
        panelText(tester, 'workbench-tagging-suggestion-1'),
        '素材 #101 · 建议：海边、日落',
      );
      expect(
        panelText(tester, 'workbench-tagging-suggestion-3'),
        '素材 #103 · 建议：（没有建议标签）',
      );
      expect(
        find.byKey(const Key('workbench-tagging-suggestion-2')),
        findsNothing,
      );
      expect(
        panelButtonEnabled(tester, 'workbench-tagging-confirm-3'),
        isFalse,
      );
      expect(
        panelButtonEnabled(tester, 'workbench-tagging-confirm-1'),
        isTrue,
      );
      // No auto-initialization before user action.
      expect(importContract.calls, isEmpty);
      expect(taggingContract.calls, isEmpty);

      await tapPanel(tester, 'workbench-tagging-confirm-1');
      await tapPanel(tester, 'workbench-tagging-reject-1');
      await tapPanel(tester, 'workbench-tagging-initialize');
      await tapPanel(tester, 'workbench-import-initialize');
      await tapPanel(tester, 'workbench-import-switch');
      await tapPanel(tester, 'workbench-import-independent');
      expect(taggingContract.calls, <String>[
        'confirm:1',
        'reject:1',
        'initialize',
      ]);
      expect(importContract.calls, <String>[
        'initialize',
        'switch:conv-a',
        'switch:null',
      ]);

      const BridgeFailure failure = BridgeFailure(
        code: TeaErrorCodes.grantRevoked,
        message: '授权撤销',
      );
      taggingContract.nextError = failure;
      await tapPanel(tester, 'workbench-tagging-confirm-1');
      expect(
        panelText(tester, 'workbench-action-error'),
        planActionErrorText(failure),
      );
      expect(
        panelButtonEnabled(tester, 'workbench-tagging-confirm-1'),
        isTrue,
      );
    },
  );

  testWidgets(
    'workbench scope label names other conversations and switch respects missing conversation',
    (tester) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      final FakeImportWorkbenchContract importContract =
          FakeImportWorkbenchContract();
      const ImportWorkbenchSnapshot snapshot = ImportWorkbenchSnapshot(
        phase: ImportWorkbenchPhase.idle,
        conversationRef: 'conv-a',
      );
      await pumpAssistantPanel(
        tester,
        slot: panelSlot(conversationRef: 'conv-b'),
        gateway: gateway,
        extraOverrides: workbenchOverrides(
          importSnapshot: snapshot,
          importContract: importContract,
        ),
      );
      await tester.pumpAndSettle();
      await tapPanel(tester, 'panel-tab-workbench');
      expect(
        panelText(tester, 'workbench-import-scope'),
        '作用域：其他对话：conv-a',
      );
      expect(panelButtonEnabled(tester, 'workbench-import-switch'), isTrue);
      await tapPanel(tester, 'workbench-import-switch');
      expect(importContract.calls, <String>['switch:conv-b']);

      await pumpAssistantPanel(
        tester,
        slot: panelSlot(conversationRef: null),
        gateway: gateway,
        extraOverrides: workbenchOverrides(
          importSnapshot: snapshot,
          importContract: importContract,
        ),
      );
      await tester.pumpAndSettle();
      await tapPanel(tester, 'panel-tab-workbench');
      // No active conversation keeps the previous conversation label and
      // disables switching to "this conversation".
      expect(
        panelText(tester, 'workbench-import-scope'),
        '作用域：其他对话：conv-a',
      );
      expect(panelButtonEnabled(tester, 'workbench-import-switch'), isFalse);
    },
  );

  testWidgets('buildAssistantRightPanel builds the panel for a slot', (
    tester,
  ) async {
    final FakeAssistantGateway gateway = FakeAssistantGateway();
    final AssistantRightPanelSlotContext slot = panelSlot();
    await pumpTeaPage(
      tester,
      page: Builder(
        builder: (BuildContext context) =>
            buildAssistantRightPanel(context, slot),
      ),
      overrides: <Override>[
        assistantGatewayProvider.overrideWithValue(gateway),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('assistant-panel')), findsOneWidget);
    expect(find.byKey(const Key('panel-tab-plans')), findsWidgets);
  });

  testWidgets(
    'buildAssistantRightPanel forwards onOpenSelectionResult to the panel',
    (tester) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      final List<String> opened = <String>[];
      final AssistantRightPanelSlotContext slot = panelSlot(
        linkedSelections: const <String, List<String>>{
          'conv-a': <String>['sel-builder'],
        },
      );
      await pumpTeaPage(
        tester,
        page: Builder(
          builder: (BuildContext context) => buildAssistantRightPanel(
            context,
            slot,
            onOpenSelectionResult: (String selectionRef) async =>
                opened.add(selectionRef),
          ),
        ),
        overrides: <Override>[
          assistantGatewayProvider.overrideWithValue(gateway),
        ],
      );
      await tester.pumpAndSettle();
      await tapPanel(tester, 'panel-tab-selections');
      expect(find.byKey(const Key('selection-card-sel-builder')), findsOneWidget);
      expect(
        find.byKey(const Key('selection-open-result-sel-builder')),
        findsOneWidget,
      );
      expect(opened, isEmpty);
      await tapPanel(tester, 'selection-open-result-sel-builder');
      expect(opened, <String>['sel-builder']);
    },
  );
}
