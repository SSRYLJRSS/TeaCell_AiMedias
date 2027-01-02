import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_providers.dart';
import 'package:teacell_ai_media_manager/features/assistant/panel/panel.dart';
import 'package:teacell_ai_media_manager/features/plans/plans.dart';
import 'package:teacell_ai_media_manager/features/workflows/workflows.dart';

import '../chat/assistant_test_support.dart';
import '../../workflows/workflow_test_support.dart';
import 'panel_test_support.dart';

WorkflowView _simpleExportView() {
  return workflowViewOf(
    workflowRef: 'wf-a',
    name: '导出流程',
    steps: const <WorkflowStepView>[
      WorkflowStepView(
        capability: 'exports.submit',
        label: '复制导出',
        reviewKind: 'ordinary',
      ),
    ],
    parameters: const <WorkflowParameterDefinition>[],
    runtimeInputs: const <WorkflowRuntimeInput>[],
    requires: const <String>['复制导出'],
  );
}

void main() {
  testWidgets(
    'workflows tab delegates the exact reuse prompt, shows injection errors, and refreshes pending after prepare',
    (tester) async {
      final FakeAssistantGateway assistantGateway = FakeAssistantGateway();
      final FakeWorkflowGateway workflowGateway = FakeWorkflowGateway();
      final WorkflowView view = _simpleExportView();
      workflowGateway.seedWorkflow(view);
      final FakeWorkflowPromptInjector injector =
          FakeWorkflowPromptInjector();
      await pumpAssistantPanel(
        tester,
        slot: panelSlot(conversationRef: 'conv-a'),
        gateway: assistantGateway,
        extraOverrides: <Override>[
          workflowGatewayProvider.overrideWithValue(workflowGateway),
          workflowRunPollIntervalProvider.overrideWithValue(
            const Duration(milliseconds: 10),
          ),
          workflowPromptInjectionProvider.overrideWithValue(injector),
        ],
      );
      await tester.pumpAndSettle();
      await tapPanel(tester, 'panel-tab-workflows');
      expect(find.byKey(const Key('workflow-panel')), findsOneWidget);
      expect(find.byKey(const Key('workflow-item-wf-a')), findsOneWidget);
      await tapPanel(tester, 'workflow-item-wf-a');
      expect(find.byKey(const Key('workflow-detail-wf-a')), findsOneWidget);

      await tapPanel(tester, 'workflow-action-reuse');
      expect(injector.prompts, <String>[workflowReusePrompt(view)]);
      expect(
        panelText(tester, 'workflow-panel-notice'),
        '已把「这次还要填什么」放回输入框；执行前仍会重新准备计划并经你确认。',
      );

      injector.nextError = const WorkflowPromptInjectionException(
        '先在左侧选择一个对话，再把这个流程的输入清单放回输入框。',
      );
      await tapPanel(tester, 'workflow-action-reuse');
      expect(
        panelText(tester, 'workflow-panel-error'),
        '先在左侧选择一个对话，再把这个流程的输入清单放回输入框。',
      );
      expect(find.byKey(const Key('workflow-panel-notice')), findsNothing);

      final int pendingBefore = assistantGateway
          .callsOf('listPendingPlans')
          .length;
      await tapPanel(tester, 'workflow-action-run');
      expect(find.byKey(const Key('workflow-run-dialog')), findsOneWidget);
      await tapPanel(tester, 'workflow-run-prepare');
      expect(find.byKey(const Key('workflow-run-preview')), findsOneWidget);
      expect(
        panelText(tester, 'workflow-run-preview-plan-id'),
        '计划编号：plan-wf-1',
      );
      // Preparing a plan refreshes the global pending list.
      expect(
        assistantGateway.callsOf('listPendingPlans').length,
        greaterThan(pendingBefore),
      );
      // The panel confirms/executes nothing on its own.
      expect(workflowGateway.callsOf('runWorkflowInstance'), isEmpty);
      await tapPanel(tester, 'workflow-run-close');
      expect(find.byKey(const Key('workflow-run-dialog')), findsNothing);
    },
  );

  testWidgets(
    'saving a task as a workflow opens the draft form and reports generation failures (I-19/I-20)',
    (tester) async {
      final FakeAssistantGateway assistantGateway = FakeAssistantGateway();
      final FakeWorkflowGateway workflowGateway = FakeWorkflowGateway();
      final FakeWorkflowPromptInjector injector =
          FakeWorkflowPromptInjector();
      final AssistantRightPanelSlotContext slot = panelSlot(
        conversationRef: 'conv-a',
        linkedOperations: const <String, List<String>>{
          'conv-a': <String>['op-done', 'op-fail'],
        },
        operations: <String, OperationSnapshot>{
          'op-done': operationOf(
            'op-done',
            state: 'cancelled',
            canCancel: false,
            canResume: false,
          ),
          'op-fail': operationOf(
            'op-fail',
            state: 'failed',
            canCancel: false,
            canResume: false,
          ),
        },
      );
      await pumpAssistantPanel(
        tester,
        slot: slot,
        gateway: assistantGateway,
        extraOverrides: <Override>[
          workflowGatewayProvider.overrideWithValue(workflowGateway),
          workflowRunPollIntervalProvider.overrideWithValue(
            const Duration(milliseconds: 10),
          ),
          workflowPromptInjectionProvider.overrideWithValue(injector),
        ],
      );
      await tester.pumpAndSettle();
      await tapPanel(tester, 'panel-tab-tasks');
      expect(
        find.byKey(const Key('operation-save-workflow-op-done')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('operation-save-workflow-op-fail')),
        findsOneWidget,
      );

      await tapPanel(tester, 'operation-save-workflow-op-done');
      expect(
        workflowGateway.lastCallOf('draftWorkflowFromOperation')!.args,
        <String, Object?>{'operationId': 'op-done'},
      );
      expect(
        find.byKey(const Key('panel-tab-content-workflows')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('workflow-form-title')), findsOneWidget);
      expect(panelText(tester, 'workflow-form-title'), '新建常用流程');
      expect(
        panelText(tester, 'workflow-panel-notice'),
        '已根据这次任务的业务步骤生成草稿，确认后再保存。',
      );
      expect(find.text('第 1 步 · 执行打标'), findsOneWidget);
      expect(
        find.textContaining('只保存打标步骤定义，不保存素材与模型输出。'),
        findsOneWidget,
      );
      final EditableText name = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(const Key('workflow-form-name')),
          matching: find.byType(EditableText),
        ),
      );
      expect(name.controller.text, '来自任务的流程');
      expect(workflowGateway.callsOf('prepareWorkflowInstance'), isEmpty);
      expect(workflowGateway.callsOf('runWorkflowInstance'), isEmpty);

      // Generation failure switches to the workflows tab and shows the error
      // without leaving an old draft form open.
      await tapPanel(tester, 'panel-tab-tasks');
      const BridgeFailure failure = BridgeFailure(
        code: TeaErrorCodes.grantRevoked,
        message: '授权撤销',
      );
      workflowGateway.failNext('draftWorkflowFromOperation', failure);
      await tapPanel(tester, 'operation-save-workflow-op-fail');
      expect(
        find.byKey(const Key('panel-tab-content-workflows')),
        findsOneWidget,
      );
      expect(
        panelText(tester, 'workflow-panel-error'),
        '生成草稿失败：${planActionErrorText(failure)}',
      );
      expect(find.byKey(const Key('workflow-form-title')), findsNothing);
    },
  );
}
