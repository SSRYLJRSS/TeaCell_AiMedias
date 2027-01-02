import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'assistant_conversations_notifier.dart';
import 'assistant_models.dart';
import 'assistant_right_panel_contract.dart';
import 'assistant_session_contract.dart';
import 'assistant_session_notifier.dart';

export 'assistant_availability.dart';
export 'assistant_conversations_notifier.dart'
    show
        AssistantConversationsState,
        AssistantConversationsNotifier,
        assistantConversationsProvider;
export 'assistant_gateway.dart'
    show AssistantGateway, assistantGatewayProvider;
export 'assistant_right_panel_contract.dart';
export 'assistant_session_contract.dart';
export 'assistant_session_notifier.dart'
    show AssistantSessionNotifier, AssistantSessionState;

/// 助手会话（Agent Host 生命周期、运行时投影、权限、计划/任务动作）。
final NotifierProvider<AssistantSessionNotifier, AssistantSessionState>
assistantSessionProvider =
    NotifierProvider<AssistantSessionNotifier, AssistantSessionState>(
      AssistantSessionNotifier.new,
    );

/// W3-B 共享的操作契约入口；与 [assistantSessionProvider] 是同一 Notifier 实例。
final Provider<AssistantSessionContract> assistantSessionContractProvider =
    Provider<AssistantSessionContract>(
      (Ref ref) => ref.watch(assistantSessionProvider.notifier),
    );

/// 当前活动会话引用；无选中会话时为 null。
final Provider<String?> assistantActiveConversationRefProvider =
    Provider<String?>(
      (Ref ref) => ref.watch(
        assistantConversationsProvider.select(
          (AssistantConversationsState state) => state.activeRef,
        ),
      ),
    );

/// 当前活动会话视图（含草稿、附件、links）。
final Provider<ConversationView?> assistantActiveConversationProvider =
    Provider<ConversationView?>(
      (Ref ref) => ref.watch(
        assistantConversationsProvider.select(
          (AssistantConversationsState state) => state.active,
        ),
      ),
    );

/// 组装右栏 slot 上下文；W3-B 面板可直接 watch 此 Provider。
final Provider<AssistantRightPanelSlotContext>
assistantRightPanelSlotContextProvider =
    Provider<AssistantRightPanelSlotContext>((Ref ref) {
      return AssistantRightPanelSlotContext(
        conversationRef: ref.watch(assistantActiveConversationRefProvider),
        conversations: ref.watch(assistantConversationsProvider),
        session: ref.watch(assistantSessionProvider),
        contract: ref.watch(assistantSessionContractProvider),
      );
    });
