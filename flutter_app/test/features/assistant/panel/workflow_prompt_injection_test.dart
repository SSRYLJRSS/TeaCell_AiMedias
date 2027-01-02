import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_providers.dart';
import 'package:teacell_ai_media_manager/features/assistant/panel/panel.dart';
import 'package:teacell_ai_media_manager/features/workflows/workflows.dart';

import '../chat/assistant_test_support.dart';
import '../../workflows/workflow_test_support.dart' show workflowViewOf;

Future<void> _selectConversation(
  AssistantHarness harness,
  String ref, {
  String title = '对话',
}) async {
  harness.gateway.conversations.add(summaryOf(ref, title: title));
  harness.gateway.views[ref] = viewOf(ref, title: title);
  harness.listen();
  await harness.conversations.refresh();
  await harness.conversations.select(ref);
  expect(
    harness.container.read(assistantActiveConversationRefProvider),
    ref,
  );
}

void main() {
  test('injecting without an active conversation throws an explainable error and saves nothing', () async {
    final AssistantHarness harness = await createAssistantHarness();
    harness.listen();
    final WorkflowPromptInjector injector = harness.container.read(
      workflowPromptInjectionProvider,
    );
    await expectLater(
      injector.inject('请按常用流程准备一次新的计划。'),
      throwsA(
        isA<WorkflowPromptInjectionException>()
            .having(
              (WorkflowPromptInjectionException e) => e.message,
              'message',
              '先在左侧选择一个对话，再把这个流程的输入清单放回输入框。',
            ),
      ),
    );
    expect(harness.gateway.callsOf('saveConversationDraft'), isEmpty);
  });

  test('injecting into the active conversation writes the assistant draft', () async {
    final AssistantHarness harness = await createAssistantHarness();
    await _selectConversation(harness, 'conv-1', title: '素材整理');
    final String prompt = workflowReusePrompt(
      workflowViewOf(workflowRef: 'wf-a'),
    );
    final WorkflowPromptInjector injector = harness.container.read(
      workflowPromptInjectionProvider,
    );
    await injector.inject(prompt);
    final AssistantCall save = harness.gateway.lastCallOf(
      'saveConversationDraft',
    )!;
    expect(save.args, <String, Object?>{
      'conversationRef': 'conv-1',
      'kind': 'assistant',
      'payload': <String, Object?>{'text': prompt},
    });
    expect(
      harness.conversationsState.assistantDraftText('conv-1'),
      prompt,
    );
    expect(harness.gateway.callsOf('saveConversationDraft'), hasLength(1));
  });

  test('injection failures are wrapped with the composer wording', () async {
    final AssistantHarness harness = await createAssistantHarness();
    await _selectConversation(harness, 'conv-1');
    harness.gateway.failNext(
      'saveConversationDraft',
      const BridgeFailure(code: TeaErrorCodes.internal, message: '写入失败'),
    );
    final WorkflowPromptInjector injector = harness.container.read(
      workflowPromptInjectionProvider,
    );
    await expectLater(
      injector.inject('清单'),
      throwsA(
        isA<WorkflowPromptInjectionException>().having(
          (WorkflowPromptInjectionException e) => e.message,
          'message',
          startsWith('没能把输入清单放回输入框：'),
        ),
      ),
    );
    expect(
      harness.conversationsState.assistantDraftText('conv-1'),
      isEmpty,
    );
  });
}
