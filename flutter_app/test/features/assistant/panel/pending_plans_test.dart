import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_providers.dart';
import 'package:teacell_ai_media_manager/features/assistant/panel/pending_plans_controller.dart';
import 'package:teacell_ai_media_manager/features/plans/plans.dart';

import '../chat/assistant_test_support.dart';

class _NoopSessionContract implements AssistantSessionContract {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('unused in merge tests');
}

AssistantRightPanelSlotContext _slot({
  String? active = 'conv-a',
  List<ConversationSummary> conversations = const <ConversationSummary>[],
  Map<String, List<String>> linkedPlans = const <String, List<String>>{},
  Map<String, PlanPreview> plans = const <String, PlanPreview>{},
  ConversationView? activeView,
  Map<String, List<String>> linkedSelections = const <String, List<String>>{},
}) {
  return AssistantRightPanelSlotContext(
    conversationRef: active,
    conversations: AssistantConversationsState(
      conversations: conversations,
      activeRef: active,
      active: activeView,
    ),
    session: AssistantSessionState(
      linkedPlans: linkedPlans,
      linkedSelections: linkedSelections,
      plans: plans,
    ),
    contract: _NoopSessionContract(),
  );
}

void main() {
  test('ownership labels resolve current, other conversation and global', () {
    final AssistantRightPanelSlotContext slot = _slot(
      active: 'conv-a',
      conversations: <ConversationSummary>[
        summaryOf('conv-a', title: '对话 A'),
        summaryOf('conv-b', title: '对话 B'),
        summaryOf('conv-c', title: ''),
      ],
      activeView: viewOf('conv-a', title: '对话 A'),
    );
    expect(
      panelOwnershipLabel(slot: slot, ownerConversationRef: 'conv-a'),
      '本对话',
    );
    expect(
      panelOwnershipLabel(slot: slot, ownerConversationRef: 'conv-b'),
      '其他对话：对话 B',
    );
    // Missing or blank title falls back to the conversation ref.
    expect(
      panelOwnershipLabel(slot: slot, ownerConversationRef: 'conv-c'),
      '其他对话：conv-c',
    );
    expect(
      panelOwnershipLabel(slot: slot, ownerConversationRef: 'conv-missing'),
      '其他对话：conv-missing',
    );
    expect(
      panelOwnershipLabel(slot: slot, ownerConversationRef: null),
      '全局待审（无对话归属）',
    );
    expect(
      panelOwnershipLabel(slot: slot, ownerConversationRef: ''),
      '全局待审（无对话归属）',
    );
    expect(panelConversationTitle(slot, 'conv-b'), '对话 B');
    expect(panelConversationTitle(slot, 'conv-c'), 'conv-c');

    // Active conversation view is used when the summary list lacks the ref.
    final AssistantRightPanelSlotContext activeOnly = _slot(
      active: 'conv-active',
      activeView: viewOf('conv-active', title: '活动标题'),
    );
    expect(panelConversationTitle(activeOnly, 'conv-active'), '活动标题');
    final AssistantRightPanelSlotContext blankActive = _slot(
      active: 'conv-active',
      activeView: viewOf('conv-active', title: ''),
    );
    expect(panelConversationTitle(blankActive, 'conv-active'), 'conv-active');
  });

  test(
    'merge uses only current pending + global list, prefers global payload, and ranks deterministically',
    () {
      final PlanPreview cachedCurrent = planOf('p-cur', summary: '旧缓存');
      final PlanPreview cachedShared = planOf('p-shared', summary: '共享旧缓存');
      final PlanPreview cachedOther = planOf('p-other', summary: '别的对话旧缓存');
      final PlanPreview cachedThird = planOf('p-c', summary: '第三对话旧缓存');
      final PlanPreview cachedOnly = planOf('p-cached-only', summary: '未链接缓存');
      final AssistantRightPanelSlotContext slot = _slot(
        active: 'conv-a',
        conversations: <ConversationSummary>[
          summaryOf('conv-a', title: '对话 A'),
          summaryOf('conv-b', title: '对话 B'),
          summaryOf('conv-c', title: '对话 C'),
        ],
        linkedPlans: <String, List<String>>{
          'conv-a': <String>['p-cur', 'p-shared'],
          'conv-b': <String>['p-other'],
          'conv-c': <String>['p-c'],
        },
        plans: <String, PlanPreview>{
          'p-cur': cachedCurrent,
          'p-shared': cachedShared,
          'p-other': cachedOther,
          'p-c': cachedThird,
          // Cached only in session.plans (slot.allPlans) but nowhere linked.
          'p-cached-only': cachedOnly,
        },
      );
      final List<PlanPreview> globalPending = <PlanPreview>[
        planOf('p-global', summary: '全局无归属'),
        planOf('p-other', summary: '全局另一对话'),
        planOf('p-cur', summary: '全局较新'),
        planOf('p-c', summary: '全局第三对话'),
        planOf('p-shared', summary: '全局共享'),
      ];
      final List<PanelPendingPlanEntry> entries = mergePanelPendingPlans(
        slot: slot,
        globalPending: globalPending,
      );
      expect(
        entries.map((PanelPendingPlanEntry e) => e.plan.planId).toList(),
        <String>['p-cur', 'p-shared', 'p-c', 'p-other', 'p-global'],
      );
      expect(
        entries.map((PanelPendingPlanEntry e) => e.rank).toList(),
        <int>[0, 0, 1, 1, 2],
      );
      // Deduped entries carry the global payload, not the stale cached one.
      for (final PanelPendingPlanEntry entry in entries) {
        if (entry.plan.planId != 'p-cached-only') {
          final String expectedSummary =
              globalPending
                  .firstWhere(
                    (PlanPreview p) => p.planId == entry.plan.planId,
                    orElse: () => entry.plan,
                  )
                  .summary;
          expect(entry.plan.summary, expectedSummary);
        }
      }
      expect(entries[0].plan.summary, '全局较新');
      expect(entries[0].ownershipLabel, '本对话');
      expect(entries[0].isCurrent, isTrue);
      expect(entries[1].plan.summary, '全局共享');
      expect(entries[1].ownershipLabel, '本对话');
      expect(entries[2].plan.summary, '全局第三对话');
      expect(entries[2].ownershipLabel, '其他对话：对话 C');
      expect(entries[3].plan.summary, '全局另一对话');
      expect(entries[3].ownershipLabel, '其他对话：对话 B');
      expect(entries[4].plan.summary, '全局无归属');
      expect(entries[4].ownershipLabel, '全局待审（无对话归属）');
      expect(entries[4].isGlobal, isTrue);
      // The unlinked cached plan is never treated as global pending.
      expect(
        entries.any((PanelPendingPlanEntry e) => e.plan.planId == 'p-cached-only'),
        isFalse,
      );
      expect(
        entries.any((PanelPendingPlanEntry e) => e.plan.planId == 'p-cur' && e.plan.summary == '旧缓存'),
        isFalse,
      );
    },
  );

  test('merge without an active conversation keeps other-conversation and global items', () {
    final AssistantRightPanelSlotContext slot = _slot(
      active: null,
      conversations: <ConversationSummary>[
        summaryOf('conv-b', title: '对话 B'),
      ],
      linkedPlans: <String, List<String>>{
        'conv-b': <String>['p-other'],
      },
      plans: <String, PlanPreview>{
        'p-other': planOf('p-other'),
        'p-cached-only': planOf('p-cached-only'),
      },
    );
    final List<PanelPendingPlanEntry> entries = mergePanelPendingPlans(
      slot: slot,
      globalPending: <PlanPreview>[
        planOf('p-global'),
        planOf('p-other'),
      ],
    );
    expect(
      entries.map((PanelPendingPlanEntry e) => e.plan.planId).toList(),
      <String>['p-other', 'p-global'],
    );
    expect(entries[0].ownershipLabel, '其他对话：对话 B');
    expect(entries[1].ownershipLabel, '全局待审（无对话归属）');
    expect(slot.pendingPlans, isEmpty);
  });

  test('provider refresh loads, maps failures, and ignores stale responses', () async {
    final FakeAssistantGateway gateway = FakeAssistantGateway();
    final ProviderContainer container = ProviderContainer(
      retry: (_, _) => null,
      overrides: <Override>[
        assistantGatewayProvider.overrideWithValue(gateway),
      ],
    );
    addTearDown(container.dispose);
    final List<PanelPendingPlansState> states = <PanelPendingPlansState>[];
    final ProviderSubscription<PanelPendingPlansState> sub = container.listen(
      panelPendingPlansProvider,
      (_, PanelPendingPlansState next) => states.add(next),
    );
    addTearDown(sub.close);
    final PanelPendingPlansController notifier = container.read(
      panelPendingPlansProvider.notifier,
    );

    gateway.pendingPlans.add(planOf('p1'));
    final Future<void> first = notifier.refresh();
    expect(
      container.read(panelPendingPlansProvider).loading,
      isTrue,
    );
    await first;
    PanelPendingPlansState state = container.read(panelPendingPlansProvider);
    expect(state.loading, isFalse);
    expect(state.error, isNull);
    expect(state.plans.map((PlanPreview p) => p.planId), <String>['p1']);
    expect(state.revision, 1);

    const BridgeFailure failure = BridgeFailure(
      code: TeaErrorCodes.grantRevoked,
      message: '授权撤销',
    );
    gateway.failNext('listPendingPlans', failure);
    await notifier.refresh();
    state = container.read(panelPendingPlansProvider);
    expect(state.plans, isEmpty);
    expect(state.error, planActionErrorText(failure));
    expect(state.revision, 2);

    // A stale in-flight response (even a failure) must not overwrite a newer
    // successful refresh.
    gateway.pendingPlans
      ..clear()
      ..add(planOf('p2'));
    final Completer<void> gate = gateway.holdNext('listPendingPlans');
    final Future<void> stale = notifier.refresh();
    expect(states.last.loading, isTrue);
    final Future<void> fresh = notifier.refresh();
    await fresh;
    state = container.read(panelPendingPlansProvider);
    expect(state.plans.map((PlanPreview p) => p.planId), <String>['p2']);
    expect(state.revision, 3);
    gateway.failNext(
      'listPendingPlans',
      const BridgeFailure(code: TeaErrorCodes.internal, message: '迟到的失败'),
    );
    gate.complete();
    await stale;
    state = container.read(panelPendingPlansProvider);
    expect(state.plans.map((PlanPreview p) => p.planId), <String>['p2']);
    expect(state.error, isNull);
    expect(state.loading, isFalse);
    expect(state.revision, 3);
    expect(states.last.loading, isFalse);
  });
}
