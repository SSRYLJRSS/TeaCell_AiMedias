import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../workflows/workflow_models.dart'
    show WorkflowPromptInjectionException;
import '../chat/assistant_providers.dart';

/// Panel-level seam for putting a workflow's "这次还要填什么" checklist back
/// into the active conversation composer.
abstract interface class WorkflowPromptInjector {
  /// Writes [prompt] into the active conversation's assistant draft.
  /// Throws [WorkflowPromptInjectionException] with an explainable message when
  /// there is no active conversation or the save fails.
  Future<void> inject(String prompt);
}

final Provider<WorkflowPromptInjector> workflowPromptInjectionProvider =
    Provider<WorkflowPromptInjector>(
      (Ref ref) => AssistantConversationWorkflowPromptInjector(ref),
    );

class AssistantConversationWorkflowPromptInjector
    implements WorkflowPromptInjector {
  AssistantConversationWorkflowPromptInjector(this._ref);

  final Ref _ref;

  @override
  Future<void> inject(String prompt) async {
    final String? conversationRef = _ref.read(
      assistantActiveConversationRefProvider,
    );
    if (conversationRef == null || conversationRef.isEmpty) {
      throw const WorkflowPromptInjectionException(
        '先在左侧选择一个对话，再把这个流程的输入清单放回输入框。',
      );
    }
    try {
      await _ref
          .read(assistantConversationsProvider.notifier)
          .saveAssistantDraft(conversationRef, prompt);
    } catch (error) {
      throw WorkflowPromptInjectionException(
        '没能把输入清单放回输入框：$error',
      );
    }
  }
}
