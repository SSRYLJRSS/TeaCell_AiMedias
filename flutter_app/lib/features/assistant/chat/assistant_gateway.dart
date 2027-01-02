import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart'
    show BridgeClient, BridgeFailure;
import 'package:teacell_ai_media_manager/core/state/bridge_client_adapter.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_api.dart'
    show BridgeClientApi;
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

import 'assistant_models.dart';

/// Feature-level seam over the existing core bridge domain adapters.
///
/// Production resolves [BridgeClientAdapter] from Riverpod and calls only the
/// `conversations`, `agent` and `plans_ops` adapters. Tests override
/// [assistantGatewayProvider] with a zero-FFI fake gateway.
abstract interface class AssistantGateway {
  Future<List<ConversationSummary>> listConversations({
    bool includeArchived = false,
    String? query,
    int limit = 50,
    int offset = 0,
  });

  Future<ConversationSummary> createConversation(String title);

  Future<ConversationView> getConversation(String conversationRef);

  Future<ConversationSummary> renameConversation(
    String conversationRef,
    String title,
  );

  Future<void> deleteConversation(String conversationRef);

  Future<ConversationSummary> setConversationArchived(
    String conversationRef,
    bool archived,
  );

  Future<ConversationSummary> setConversationPinned(
    String conversationRef,
    bool pinned,
  );

  Future<void> touchConversationActivity(String conversationRef);

  Future<void> saveConversationDraft(
    String conversationRef,
    String kind,
    Map<String, Object?> payload,
  );

  Future<ConversationWork> getConversationWork(String conversationRef);

  Future<AgentHostStatus> agentHostStart({bool recoverStrandedHost = false});

  Future<AgentConversationOpenResult> openAgentConversation(
    String conversationRef,
    AgentOpenMode mode,
    AgentPermission permission,
  );

  Future<AgentRunDispatch> sendAgentMessage(
    String conversationRef,
    String text, {
    String? thinkingLevel,
  });

  Future<void> cancelAgentRun(String conversationRef, String runId);

  Future<void> closeAgentConversation(String conversationRef);

  Future<List<AgentHistoryMessage>> agentHostConversationHistory(
    String conversationRef,
  );

  Future<ApprovalResult> approvePlan(String planId, String reviewRef);

  Future<ApprovalResult> rejectPlan(String planId, String reviewRef);

  Future<List<PlanPreview>> listPendingPlans();

  Future<OperationSnapshot> getOperation(String operationRef);

  Future<OperationSnapshot> cancelOperation(String operationRef);

  Future<OperationSnapshot> resumeOperation(String operationRef);

  Future<OperationSnapshot> startOperation(String operationRef);
}

/// Production gateway backed by the existing bridge domain adapters. Never
/// imports `frb_generated.dart` and never touches platform names.
class BridgeAssistantGateway implements AssistantGateway {
  const BridgeAssistantGateway(this._client);

  final BridgeClient _client;

  @override
  Future<List<ConversationSummary>> listConversations({
    bool includeArchived = false,
    String? query,
    int limit = 50,
    int offset = 0,
  }) async {
    final Object? raw = await _client.conversationsBridge.listConversations(
      <String, Object?>{
        'includeArchived': includeArchived,
        'query': query,
        'limit': limit,
        'offset': offset,
      },
    );
    return parseConversationList(raw);
  }

  @override
  Future<ConversationSummary> createConversation(String title) async {
    final Object? raw = await _client.conversationsBridge.createConversation(
      <String, Object?>{'title': title},
    );
    return ConversationSummary.fromJson(raw);
  }

  @override
  Future<ConversationView> getConversation(String conversationRef) async {
    final Object? raw = await _client.conversationsBridge.getConversation(
      <String, Object?>{'conversationRef': conversationRef},
    );
    return ConversationView.fromJson(raw);
  }

  @override
  Future<ConversationSummary> renameConversation(
    String conversationRef,
    String title,
  ) async {
    final Object? raw = await _client.conversationsBridge.renameConversation(
      <String, Object?>{'conversationRef': conversationRef, 'title': title},
    );
    return ConversationSummary.fromJson(raw);
  }

  @override
  Future<void> deleteConversation(String conversationRef) async {
    await _client.conversationsBridge.deleteConversation(
      <String, Object?>{'conversationRef': conversationRef},
    );
  }

  @override
  Future<ConversationSummary> setConversationArchived(
    String conversationRef,
    bool archived,
  ) async {
    final Object? raw = await _client.conversationsBridge
        .setConversationArchived(<String, Object?>{
          'conversationRef': conversationRef,
          'archived': archived,
        });
    return ConversationSummary.fromJson(raw);
  }

  @override
  Future<ConversationSummary> setConversationPinned(
    String conversationRef,
    bool pinned,
  ) async {
    final Object? raw = await _client.conversationsBridge.setConversationPinned(
      <String, Object?>{'conversationRef': conversationRef, 'pinned': pinned},
    );
    return ConversationSummary.fromJson(raw);
  }

  @override
  Future<void> touchConversationActivity(String conversationRef) async {
    await _client.conversationsBridge.touchConversationActivity(
      <String, Object?>{'conversationRef': conversationRef},
    );
  }

  @override
  Future<void> saveConversationDraft(
    String conversationRef,
    String kind,
    Map<String, Object?> payload,
  ) async {
    await _client.conversationsBridge.saveConversationDraft(
      <String, Object?>{
        'conversationRef': conversationRef,
        'kind': kind,
        'payload': payload,
      },
    );
  }

  @override
  Future<ConversationWork> getConversationWork(String conversationRef) async {
    final Object? raw = await _client.conversationsBridge.getConversationWork(
      <String, Object?>{'conversationRef': conversationRef},
    );
    return ConversationWork.fromJson(raw);
  }

  @override
  Future<AgentHostStatus> agentHostStart({
    bool recoverStrandedHost = false,
  }) async {
    final Object? raw = await _client.agentBridge.agentHostStart(
      <String, Object?>{'recoverStrandedHost': recoverStrandedHost},
    );
    return AgentHostStatus.fromJson(raw);
  }

  @override
  Future<AgentConversationOpenResult> openAgentConversation(
    String conversationRef,
    AgentOpenMode mode,
    AgentPermission permission,
  ) async {
    final Object? raw = await _client.agentBridge.agentHostOpenConversation(
      <String, Object?>{
        'conversationRef': conversationRef,
        'mode': mode.wireValue,
        'permission': agentPermissionWire(permission),
      },
    );
    return AgentConversationOpenResult.fromJson(raw);
  }

  @override
  Future<AgentRunDispatch> sendAgentMessage(
    String conversationRef,
    String text, {
    String? thinkingLevel,
  }) async {
    final Object? raw = await _client.agentBridge.agentHostSend(
      <String, Object?>{
        'conversationRef': conversationRef,
        'text': text,
        if (thinkingLevel != null && thinkingLevel.isNotEmpty)
          'thinkingLevel': thinkingLevel,
      },
    );
    return AgentRunDispatch.fromJson(raw);
  }

  @override
  Future<void> cancelAgentRun(String conversationRef, String runId) async {
    await _client.agentBridge.agentHostCancelRun(<String, Object?>{
      'conversationRef': conversationRef,
      'runId': runId,
    });
  }

  @override
  Future<void> closeAgentConversation(String conversationRef) async {
    await _client.agentBridge.agentHostCloseConversation(
      <String, Object?>{'conversationRef': conversationRef},
    );
  }

  @override
  Future<List<AgentHistoryMessage>> agentHostConversationHistory(
    String conversationRef,
  ) async {
    final Object? raw = await _client.agentBridge.agentHostConversationHistory(
      <String, Object?>{'conversationRef': conversationRef},
    );
    return parseAgentHistoryMessages(raw);
  }

  @override
  Future<ApprovalResult> approvePlan(String planId, String reviewRef) async {
    final Object? raw = await _client.plansOpsBridge.approvePlan(
      <String, Object?>{'planRef': planId, 'reviewRef': reviewRef},
    );
    return ApprovalResult.fromJson(raw);
  }

  @override
  Future<ApprovalResult> rejectPlan(String planId, String reviewRef) async {
    final Object? raw = await _client.plansOpsBridge.rejectPlan(
      <String, Object?>{'planRef': planId, 'reviewRef': reviewRef},
    );
    return ApprovalResult.fromJson(raw);
  }

  @override
  Future<List<PlanPreview>> listPendingPlans() async {
    final Object? raw = await _client.plansOpsBridge.listPendingPlans();
    return <PlanPreview>[
      for (final Object? item in assistantJsonList(raw))
        PlanPreview.fromJson(item),
    ];
  }

  @override
  Future<OperationSnapshot> getOperation(String operationRef) async {
    final Object? raw = await _client.plansOpsBridge.getOperation(
      <String, Object?>{'operationRef': operationRef},
    );
    return OperationSnapshot.fromJson(raw);
  }

  @override
  Future<OperationSnapshot> cancelOperation(String operationRef) async {
    final Object? raw = await _client.plansOpsBridge.cancelOperation(
      <String, Object?>{'operationRef': operationRef},
    );
    return OperationSnapshot.fromJson(raw);
  }

  @override
  Future<OperationSnapshot> resumeOperation(String operationRef) async {
    final Object? raw = await _client.plansOpsBridge.resumeOperation(
      <String, Object?>{'operationRef': operationRef},
    );
    return OperationSnapshot.fromJson(raw);
  }

  @override
  Future<OperationSnapshot> startOperation(String operationRef) async {
    final Object? raw = await _client.plansOpsBridge.startOperation(
      <String, Object?>{'operationRef': operationRef},
    );
    return OperationSnapshot.fromJson(raw);
  }
}

/// Zero-FFI fallback when the injected bridge is not the production adapter
/// (for example test fakes). Calling any command fails explicitly.
class UnavailableAssistantGateway implements AssistantGateway {
  const UnavailableAssistantGateway();

  Future<T> _unsupported<T>() {
    return Future<T>.error(
      const BridgeFailure(
        code: TeaErrorCodes.unsupported,
        message: '当前运行环境未提供助手桥接（未注入 BridgeClientAdapter）。',
      ),
    );
  }

  @override
  Future<List<ConversationSummary>> listConversations({
    bool includeArchived = false,
    String? query,
    int limit = 50,
    int offset = 0,
  }) => _unsupported();

  @override
  Future<ConversationSummary> createConversation(String title) => _unsupported();

  @override
  Future<ConversationView> getConversation(String conversationRef) =>
      _unsupported();

  @override
  Future<ConversationSummary> renameConversation(
    String conversationRef,
    String title,
  ) => _unsupported();

  @override
  Future<void> deleteConversation(String conversationRef) => _unsupported();

  @override
  Future<ConversationSummary> setConversationArchived(
    String conversationRef,
    bool archived,
  ) => _unsupported();

  @override
  Future<ConversationSummary> setConversationPinned(
    String conversationRef,
    bool pinned,
  ) => _unsupported();

  @override
  Future<void> touchConversationActivity(String conversationRef) =>
      _unsupported();

  @override
  Future<void> saveConversationDraft(
    String conversationRef,
    String kind,
    Map<String, Object?> payload,
  ) => _unsupported();

  @override
  Future<ConversationWork> getConversationWork(String conversationRef) =>
      _unsupported();

  @override
  Future<AgentHostStatus> agentHostStart({
    bool recoverStrandedHost = false,
  }) => _unsupported();

  @override
  Future<AgentConversationOpenResult> openAgentConversation(
    String conversationRef,
    AgentOpenMode mode,
    AgentPermission permission,
  ) => _unsupported();

  @override
  Future<AgentRunDispatch> sendAgentMessage(
    String conversationRef,
    String text, {
    String? thinkingLevel,
  }) => _unsupported();

  @override
  Future<void> cancelAgentRun(String conversationRef, String runId) =>
      _unsupported();

  @override
  Future<void> closeAgentConversation(String conversationRef) => _unsupported();

  @override
  Future<List<AgentHistoryMessage>> agentHostConversationHistory(
    String conversationRef,
  ) => _unsupported();

  @override
  Future<ApprovalResult> approvePlan(String planId, String reviewRef) =>
      _unsupported();

  @override
  Future<ApprovalResult> rejectPlan(String planId, String reviewRef) =>
      _unsupported();

  @override
  Future<List<PlanPreview>> listPendingPlans() => _unsupported();

  @override
  Future<OperationSnapshot> getOperation(String operationRef) => _unsupported();

  @override
  Future<OperationSnapshot> cancelOperation(String operationRef) =>
      _unsupported();

  @override
  Future<OperationSnapshot> resumeOperation(String operationRef) =>
      _unsupported();

  @override
  Future<OperationSnapshot> startOperation(String operationRef) =>
      _unsupported();
}

final Provider<AssistantGateway> assistantGatewayProvider =
    Provider<AssistantGateway>((Ref ref) {
      final BridgeClientApi api = ref.watch(bridgeClientProvider);
      if (api is BridgeClientAdapter) {
        return BridgeAssistantGateway(api.client);
      }
      return const UnavailableAssistantGateway();
    });
