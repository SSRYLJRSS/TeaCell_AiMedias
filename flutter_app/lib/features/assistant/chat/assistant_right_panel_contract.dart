import 'package:flutter/widgets.dart';

import 'assistant_conversations_notifier.dart';
import 'assistant_models.dart';
import 'assistant_session_contract.dart';
import 'assistant_session_notifier.dart';

/// 传给右栏 slot 的上下文：W3-B 的计划/任务/工作台面板按此读取活动会话与
/// 共享领域状态，不需要复制 W3-A 的会话或运行时状态。
@immutable
class AssistantRightPanelSlotContext {
  const AssistantRightPanelSlotContext({
    required this.conversationRef,
    required this.conversations,
    required this.session,
    required this.contract,
  });

  /// 当前活动会话；无选中会话时为 null（全局待审面板仍可使用）。
  final String? conversationRef;
  final AssistantConversationsState conversations;
  final AssistantSessionState session;
  final AssistantSessionContract contract;

  ConversationView? get activeConversation => conversations.active;

  bool get hasConversation =>
      conversationRef != null && conversationRef!.isNotEmpty;

  List<String> get linkedPlanIds => hasConversation
      ? session.linkedPlanIdsOf(conversationRef!)
      : const <String>[];

  List<String> get linkedOperationIds => hasConversation
      ? session.linkedOperationIdsOf(conversationRef!)
      : const <String>[];

  List<String> get linkedSelectionRefs => hasConversation
      ? session.linkedSelectionRefsOf(conversationRef!)
      : const <String>[];

  List<PlanPreview> get linkedPlans => <PlanPreview>[
    for (final String planId in linkedPlanIds)
      if (session.plans[planId] != null) session.plans[planId]!,
  ];

  List<OperationSnapshot> get linkedOperations => <OperationSnapshot>[
    for (final String operationId in linkedOperationIds)
      if (session.operations[operationId] != null)
        session.operations[operationId]!,
  ];

  List<PlanPreview> get pendingPlans => <PlanPreview>[
    for (final PlanPreview plan in linkedPlans)
      if (plan.isPending) plan,
  ];

  List<AgentAnomaly> get anomalies => hasConversation
      ? session.anomaliesForConversation(conversationRef!)
      : session.anomalies;

  /// 所有已缓存计划（含未与当前会话关联的全局待审项，供右栏全局视图使用）。
  List<PlanPreview> get allPlans => session.plans.values.toList(growable: false);

  List<OperationSnapshot> get allOperations =>
      session.operations.values.toList(growable: false);
}

/// 右栏 slot 构建器：W3-A 只预留接口与空态，W3-B 注入实际面板。
typedef AssistantRightPanelBuilder =
    Widget Function(BuildContext context, AssistantRightPanelSlotContext slot);
