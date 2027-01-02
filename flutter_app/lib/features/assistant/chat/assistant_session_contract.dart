import 'assistant_models.dart';
import 'assistant_session_notifier.dart';

/// 助手会话状态的共享操作契约。
///
/// W3-B（右栏计划/任务/全局面板）与页面壳层都通过这个接口调用会话动作，
/// 不直接依赖 `AssistantSessionNotifier` 的具体实现，测试可整体替换。
abstract interface class AssistantSessionContract {
  AssistantSessionState get state;

  Future<AgentHostStatus> ensureHost({bool recover = false});

  Future<AgentHostStatus> recoverHost();

  Future<void> ensureOpen(String conversationRef);

  Future<void> open(String conversationRef, {AgentOpenMode? mode});

  Future<void> close(String conversationRef);

  void forget(String conversationRef);

  Future<void> send(String conversationRef, String text);

  Future<void> stop(String conversationRef);

  Future<void> hydrate(String conversationRef);

  Future<void> setPermission(
    String conversationRef,
    AgentPermission permission,
  );

  Future<ApprovalResult> approvePlanCard(String planId, String reviewRef);

  Future<ApprovalResult> rejectPlanCard(String planId, String reviewRef);

  Future<OperationSnapshot> cancelOperationCard(String operationRef);

  Future<OperationSnapshot> resumeOperationCard(String operationRef);

  Future<OperationSnapshot> startOperationCard(String operationRef);

  void dismissAnomaly(String id);
}
