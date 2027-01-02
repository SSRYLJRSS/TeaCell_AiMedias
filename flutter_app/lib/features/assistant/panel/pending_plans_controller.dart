import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart'
    show ConversationSummary, ConversationView, PlanPreview;
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_providers.dart';

import '../../plans/plan_card.dart' show planActionErrorText;

@immutable
class PanelPendingPlansState {
  const PanelPendingPlansState({
    this.plans = const <PlanPreview>[],
    this.loading = false,
    this.error,
    this.revision = 0,
  });

  final List<PlanPreview> plans;
  final bool loading;
  final String? error;
  final int revision;
}

/// Right-panel global pending list, read through the assistant gateway (not
/// `slot.allPlans`, which only holds plans cached by open conversations).
final NotifierProvider<PanelPendingPlansController, PanelPendingPlansState>
panelPendingPlansProvider =
    NotifierProvider<PanelPendingPlansController, PanelPendingPlansState>(
      PanelPendingPlansController.new,
    );

class PanelPendingPlansController extends Notifier<PanelPendingPlansState> {
  bool _alive = true;
  int _loadToken = 0;

  @override
  PanelPendingPlansState build() {
    _alive = true;
    ref.onDispose(() {
      _alive = false;
    });
    return const PanelPendingPlansState();
  }

  Future<void> refresh() async {
    final int token = ++_loadToken;
    final PanelPendingPlansState before = state;
    state = PanelPendingPlansState(
      plans: before.plans,
      loading: true,
      error: before.error,
      revision: before.revision,
    );
    try {
      final List<PlanPreview> plans = await ref
          .read(assistantGatewayProvider)
          .listPendingPlans();
      if (!_alive || token != _loadToken) return;
      state = PanelPendingPlansState(
        plans: List<PlanPreview>.unmodifiable(plans),
        loading: false,
        error: null,
        revision: state.revision + 1,
      );
    } catch (error) {
      if (!_alive || token != _loadToken) return;
      state = PanelPendingPlansState(
        plans: const <PlanPreview>[],
        loading: false,
        error: planActionErrorText(error),
        revision: state.revision + 1,
      );
    }
  }
}

@immutable
class PanelPendingPlanEntry {
  const PanelPendingPlanEntry({
    required this.plan,
    required this.ownershipLabel,
    required this.ownerConversationRef,
    required this.rank,
  });

  final PlanPreview plan;

  /// Display-only label, e.g. `本对话` / `其他对话：标题` / `全局待审（无对话归属）`.
  final String ownershipLabel;

  /// Null for plans not linked to any cached conversation.
  final String? ownerConversationRef;

  /// 0 = current conversation, 1 = another conversation, 2 = global unowned.
  final int rank;

  bool get isCurrent => rank == 0;

  bool get isGlobal => rank == 2;
}

String panelConversationTitle(
  AssistantRightPanelSlotContext slot,
  String conversationRef,
) {
  for (final ConversationSummary summary in slot.conversations.conversations) {
    if (summary.conversationRef == conversationRef) {
      final String title = summary.title.trim();
      return title.isNotEmpty ? title : conversationRef;
    }
  }
  final ConversationView? active = slot.activeConversation;
  if (active != null && active.conversationRef == conversationRef) {
    final String title = active.title.trim();
    return title.isNotEmpty ? title : conversationRef;
  }
  return conversationRef;
}

String panelOwnershipLabel({
  required AssistantRightPanelSlotContext slot,
  required String? ownerConversationRef,
}) {
  if (ownerConversationRef == null || ownerConversationRef.isEmpty) {
    return '全局待审（无对话归属）';
  }
  if (ownerConversationRef == slot.conversationRef) {
    return '本对话';
  }
  return '其他对话：${panelConversationTitle(slot, ownerConversationRef)}';
}

class _Candidate {
  const _Candidate({
    required this.plan,
    required this.owner,
    required this.rank,
  });

  final PlanPreview plan;
  final String? owner;
  final int rank;
}

/// Merges the current conversation's linked pending plans with the gateway's
/// global pending list (never rooted in `slot.allPlans`).
///
/// - Dedupes by planId, preferring the global list payload.
/// - Ownership is resolved only from explicit links (`slot.pendingPlans` and
///   `session.linkedPlans`); a plan cached only for another conversation is not
///   shown as current.
/// - Order: current conversation, other conversations, global unowned, then
///   planId for determinism.
List<PanelPendingPlanEntry> mergePanelPendingPlans({
  required AssistantRightPanelSlotContext slot,
  required List<PlanPreview> globalPending,
}) {
  final String? currentRef = slot.conversationRef;
  final Map<String, _Candidate> byId = <String, _Candidate>{};

  // Current conversation's linked pending plans always belong to it.
  for (final PlanPreview plan in slot.pendingPlans) {
    byId[plan.planId] = _Candidate(plan: plan, owner: currentRef, rank: 0);
  }

  for (final PlanPreview plan in globalPending) {
    String? owner;
    if (currentRef != null &&
        (slot.session.linkedPlans[currentRef]?.contains(plan.planId) ?? false)) {
      owner = currentRef;
    } else {
      for (final MapEntry<String, List<String>> entry
          in slot.session.linkedPlans.entries) {
        if (entry.value.contains(plan.planId)) {
          owner = entry.key;
          break;
        }
      }
    }
    final int resolvedRank;
    if (owner != null && currentRef != null && owner == currentRef) {
      resolvedRank = 0;
    } else if (owner != null && owner.isNotEmpty) {
      resolvedRank = 1;
    } else {
      owner = null;
      resolvedRank = 2;
    }
    final _Candidate? existing = byId[plan.planId];
    if (existing != null) {
      final String? finalOwner = existing.owner ?? owner;
      final int finalRank = existing.rank <= resolvedRank
          ? existing.rank
          : resolvedRank;
      byId[plan.planId] = _Candidate(
        plan: plan,
        owner: finalOwner,
        rank: finalRank,
      );
    } else {
      byId[plan.planId] = _Candidate(
        plan: plan,
        owner: owner,
        rank: resolvedRank,
      );
    }
  }

  final List<PanelPendingPlanEntry> entries = <PanelPendingPlanEntry>[
    for (final _Candidate candidate in byId.values)
      PanelPendingPlanEntry(
        plan: candidate.plan,
        ownershipLabel: panelOwnershipLabel(
          slot: slot,
          ownerConversationRef: candidate.owner,
        ),
        ownerConversationRef: candidate.owner,
        rank: candidate.rank,
      ),
  ];
  entries.sort((PanelPendingPlanEntry a, PanelPendingPlanEntry b) {
    final int rankCompare = a.rank.compareTo(b.rank);
    if (rankCompare != 0) return rankCompare;
    return a.plan.planId.compareTo(b.plan.planId);
  });
  return List<PanelPendingPlanEntry>.unmodifiable(entries);
}
