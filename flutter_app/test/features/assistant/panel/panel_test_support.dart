import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart'
    show
        AiTaggingContract,
        AiTaggingSnapshot,
        ImportWorkbenchContract,
        ImportWorkbenchSnapshot;
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/ai_tagging/ai_tagging_notifier.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_providers.dart';
import 'package:teacell_ai_media_manager/features/assistant/panel/panel.dart';
import 'package:teacell_ai_media_manager/features/import/import_workbench_notifier.dart';

import '../../../helpers/pump_tea_app.dart';
import '../chat/assistant_test_support.dart';

class FakeAssistantSessionContract implements AssistantSessionContract {
  @override
  AssistantSessionState state = const AssistantSessionState();

  final List<String> hydrateCalls = <String>[];
  final List<String> approveCalls = <String>[];
  final List<String> rejectCalls = <String>[];
  final List<String> startCalls = <String>[];
  final List<String> cancelCalls = <String>[];
  final List<String> resumeCalls = <String>[];
  final List<String> dismissed = <String>[];

  Completer<void>? hydrateGate;
  Object? hydrateError;
  Completer<void>? approveGate;
  Object? approveError;
  Object? rejectError;

  @override
  Future<void> hydrate(String conversationRef) async {
    hydrateCalls.add(conversationRef);
    final Completer<void>? gate = hydrateGate;
    hydrateGate = null;
    if (gate != null) await gate.future;
    final Object? error = hydrateError;
    hydrateError = null;
    if (error != null) throw error;
  }

  @override
  Future<ApprovalResult> approvePlanCard(String planId, String reviewRef) async {
    approveCalls.add('$planId|$reviewRef');
    final Completer<void>? gate = approveGate;
    approveGate = null;
    if (gate != null) await gate.future;
    final Object? error = approveError;
    approveError = null;
    if (error != null) throw error;
    return ApprovalResult(
      schemaVersion: 1,
      planId: planId,
      reviewStatus: 'approved',
    );
  }

  @override
  Future<ApprovalResult> rejectPlanCard(String planId, String reviewRef) async {
    rejectCalls.add('$planId|$reviewRef');
    final Object? error = rejectError;
    rejectError = null;
    if (error != null) throw error;
    return ApprovalResult(
      schemaVersion: 1,
      planId: planId,
      reviewStatus: 'invalidated',
    );
  }

  OperationSnapshot _operation(String operationRef, String stateName) {
    return OperationSnapshot(
      schemaVersion: 1,
      operationId: operationRef,
      library: const PlanLibrary(libraryId: 'lib-1', libraryEpoch: 'epoch_1'),
      revision: 2,
      state: stateName,
      phase: stateName == 'cancelled' || stateName == 'failed'
          ? 'complete'
          : 'executing',
      completed: stateName == 'cancelled' ? 1 : 0,
      failed: stateName == 'failed' ? 1 : 0,
      total: 2,
      canCancel: stateName == 'running',
      canResume: false,
    );
  }

  @override
  Future<OperationSnapshot> startOperationCard(String operationRef) async {
    startCalls.add(operationRef);
    return _operation(operationRef, 'running');
  }

  @override
  Future<OperationSnapshot> cancelOperationCard(String operationRef) async {
    cancelCalls.add(operationRef);
    return _operation(operationRef, 'cancelled');
  }

  @override
  Future<OperationSnapshot> resumeOperationCard(String operationRef) async {
    resumeCalls.add(operationRef);
    return _operation(operationRef, 'running');
  }

  @override
  void dismissAnomaly(String id) {
    dismissed.add(id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('unused contract call: ${invocation.memberName}');
}

class FakeImportWorkbenchContract implements ImportWorkbenchContract {
  final List<String> calls = <String>[];
  Object? nextError;

  @override
  Future<void> initialize() async {
    calls.add('initialize');
    final Object? error = nextError;
    nextError = null;
    if (error != null) throw error;
  }

  @override
  Future<void> switchConversation(String? conversationRef) async {
    calls.add('switch:${conversationRef ?? 'null'}');
    final Object? error = nextError;
    nextError = null;
    if (error != null) throw error;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('unused workbench call: ${invocation.memberName}');
}

class FakeAiTaggingContract implements AiTaggingContract {
  final List<String> calls = <String>[];
  Object? nextError;

  void _record(String call) {
    calls.add(call);
    final Object? error = nextError;
    nextError = null;
    if (error != null) throw error;
  }

  @override
  Future<void> initialize() async => _record('initialize');

  @override
  Future<void> confirmSuggestion(int suggestionId) async =>
      _record('confirm:$suggestionId');

  @override
  Future<void> rejectSuggestion(int suggestionId) async =>
      _record('reject:$suggestionId');

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('unused tagging call: ${invocation.memberName}');
}

class FakeAiTaggingNotifier extends AiTaggingNotifier {
  FakeAiTaggingNotifier(this.initial);

  final AiTaggingState initial;

  @override
  AiTaggingState build() => initial;
}

class FakeWorkflowPromptInjector implements WorkflowPromptInjector {
  final List<String> prompts = <String>[];
  Object? nextError;

  @override
  Future<void> inject(String prompt) async {
    prompts.add(prompt);
    final Object? error = nextError;
    nextError = null;
    if (error != null) throw error;
  }
}

AssistantRightPanelSlotContext panelSlot({
  String? conversationRef = 'conv-a',
  List<ConversationSummary> conversations = const <ConversationSummary>[],
  Map<String, List<String>> linkedPlans = const <String, List<String>>{},
  Map<String, List<String>> linkedOperations = const <String, List<String>>{},
  Map<String, List<String>> linkedSelections =
      const <String, List<String>>{},
  Map<String, PlanPreview> plans = const <String, PlanPreview>{},
  Map<String, OperationSnapshot> operations =
      const <String, OperationSnapshot>{},
  List<AgentAnomaly> anomalies = const <AgentAnomaly>[],
  AssistantSessionContract? contract,
}) {
  final List<ConversationSummary> conversationRows =
      conversations.isNotEmpty
      ? conversations
      : (conversationRef == null
            ? const <ConversationSummary>[]
            : <ConversationSummary>[
                summaryOf(conversationRef, title: '对话 $conversationRef'),
              ]);
  return AssistantRightPanelSlotContext(
    conversationRef: conversationRef,
    conversations: AssistantConversationsState(
      conversations: conversationRows,
      activeRef: conversationRef,
      active: conversationRef == null
          ? null
          : viewOf(
              conversationRef,
              title: conversationRows
                  .firstWhere(
                    (ConversationSummary c) => c.conversationRef == conversationRef,
                    orElse: () => summaryOf(conversationRef),
                  )
                  .title,
            ),
    ),
    session: AssistantSessionState(
      linkedPlans: linkedPlans,
      linkedOperations: linkedOperations,
      linkedSelections: linkedSelections,
      plans: plans,
      operations: operations,
      anomalies: anomalies,
    ),
    contract: contract ?? FakeAssistantSessionContract(),
  );
}

Future<void> pumpAssistantPanel(
  WidgetTester tester, {
  required AssistantRightPanelSlotContext slot,
  required FakeAssistantGateway gateway,
  List<Override> extraOverrides = const <Override>[],
  Future<void> Function(String selectionRef)? onOpenSelectionResult,
  Size size = TeaTestViewport.compact,
  bool settle = true,
}) async {
  await pumpTeaPage(
    tester,
    page: Scaffold(
      body: AssistantPanel(
        slot: slot,
        onOpenSelectionResult: onOpenSelectionResult,
      ),
    ),
    size: size,
    overrides: <Override>[
      assistantGatewayProvider.overrideWithValue(gateway),
      ...extraOverrides,
    ],
    settle: settle,
  );
}

List<Override> workbenchOverrides({
  ImportWorkbenchSnapshot importSnapshot = const ImportWorkbenchSnapshot(),
  AiTaggingSnapshot taggingSnapshot = const AiTaggingSnapshot(),
  AiTaggingState taggingState = const AiTaggingState(),
  FakeImportWorkbenchContract? importContract,
  FakeAiTaggingContract? taggingContract,
}) {
  return <Override>[
    importWorkbenchSnapshotProvider.overrideWithValue(importSnapshot),
    importWorkbenchContractProvider.overrideWithValue(
      importContract ?? FakeImportWorkbenchContract(),
    ),
    aiTaggingSnapshotProvider.overrideWithValue(taggingSnapshot),
    aiTaggingContractProvider.overrideWithValue(
      taggingContract ?? FakeAiTaggingContract(),
    ),
    aiTaggingProvider.overrideWith(
      () => FakeAiTaggingNotifier(taggingState),
    ),
  ];
}

Future<void> tapPanel(WidgetTester tester, String key) async {
  // Some tab keys equal the body KeyedSubtree's ValueKey, so use the first
  // (outermost) match.
  final Finder finder = find.byKey(Key(key)).first;
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> tapPanelNoSettle(WidgetTester tester, String key) async {
  final Finder finder = find.byKey(Key(key)).first;
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pump();
}

String panelText(WidgetTester tester, String key) {
  final Finder finder = find.byKey(Key(key));
  final Widget widget = tester.widget(finder);
  if (widget is Text) return widget.data ?? '';
  return tester
      .widget<Text>(
        find.descendant(of: finder, matching: find.byType(Text)).first,
      )
      .data ??
      '';
}

bool panelButtonEnabled(WidgetTester tester, String key) {
  return tester.widget<TeaButton>(find.byKey(Key(key))).onPressed != null;
}
