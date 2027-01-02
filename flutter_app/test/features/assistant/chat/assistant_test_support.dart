import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart'
    show bridgeClientProvider;
import 'package:teacell_ai_media_manager/core/state/platform_capabilities_provider.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_providers.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/markdown/markdown_blocks.dart';

import '../../../helpers/fake_bridge_client.dart';

/// 记一次假网关调用（方法名 + 规范化参数）。
class AssistantCall {
  const AssistantCall(this.method, [this.args = const <String, Object?>{}]);

  final String method;
  final Map<String, Object?> args;

  @override
  String toString() => 'AssistantCall($method, $args)';
}

/// 零 FFI 的 [AssistantGateway] 测试替身：记录调用、按方法排队注入失败/挂起，
/// 默认响应覆盖页面自动引导（list → hostStart → open → hydrate）的全部调用。
class FakeAssistantGateway implements AssistantGateway {
  final List<AssistantCall> calls = <AssistantCall>[];
  final Map<String, List<Object>> _failures = <String, List<Object>>{};
  final Map<String, List<Completer<void>>> _gates =
      <String, List<Completer<void>>>{};

  /// `listConversations` 读取的列表（默认按 includeArchived/query 过滤并分页）。
  final List<ConversationSummary> conversations = <ConversationSummary>[];
  Future<List<ConversationSummary>> Function({
    required bool includeArchived,
    required String? query,
    required int limit,
    required int offset,
  })?
  listHandler;
  final Map<String, ConversationSummary> _summaries =
      <String, ConversationSummary>{};
  final Map<String, ConversationView> views = <String, ConversationView>{};
  final Map<String, ConversationWork> works = <String, ConversationWork>{};
  final Map<String, List<AgentHistoryMessage>> histories =
      <String, List<AgentHistoryMessage>>{};
  final Map<String, OperationSnapshot> operations =
      <String, OperationSnapshot>{};

  /// `key` 形如 `method:ref`；优先于 [operations] 用于校验动作返回的新快照。
  final Map<String, OperationSnapshot> operationResults =
      <String, OperationSnapshot>{};
  final List<PlanPreview> pendingPlans = <PlanPreview>[];
  final List<AgentRunDispatch> dispatchQueue = <AgentRunDispatch>[];
  final List<AgentHostStatus> hostStatusQueue = <AgentHostStatus>[];
  final List<AgentConversationOpenResult> openQueue =
      <AgentConversationOpenResult>[];
  final List<ConversationSummary> createQueue = <ConversationSummary>[];

  AgentHostStatus hostStatus = const AgentHostStatus(
    hostInstanceId: 'host-1',
    protocolVersion: 1,
    sdkVersion: 'test',
    recoveredStrandedHost: false,
    modelNetworkEnabled: true,
  );

  int _sendCounter = 0;
  int _createCounter = 0;
  String? nextCreatedRef;

  void failNext(String method, Object error) {
    _failures.putIfAbsent(method, () => <Object>[]).add(error);
  }

  /// 让下一次 [method] 调用挂起，返回的 Completer 完成后才继续。
  Completer<void> holdNext(String method) {
    final Completer<void> gate = Completer<void>();
    _gates.putIfAbsent(method, () => <Completer<void>>[]).add(gate);
    return gate;
  }

  List<AssistantCall> callsOf(String method) {
    return calls.where((AssistantCall call) => call.method == method).toList();
  }

  AssistantCall? lastCallOf(String method) {
    for (int i = calls.length - 1; i >= 0; i--) {
      if (calls[i].method == method) return calls[i];
    }
    return null;
  }

  List<String> methods() {
    return calls.map((AssistantCall call) => call.method).toList();
  }

  Future<void> _enter(String method, [Map<String, Object?>? args]) async {
    calls.add(AssistantCall(method, args ?? const <String, Object?>{}));
    final List<Completer<void>>? gates = _gates[method];
    if (gates != null && gates.isNotEmpty) {
      final Completer<void> gate = gates.removeAt(0);
      await gate.future;
    }
    final List<Object>? failures = _failures[method];
    if (failures != null && failures.isNotEmpty) {
      throw failures.removeAt(0);
    }
  }

  ConversationSummary _findSummary(String conversationRef) {
    for (final ConversationSummary item in conversations) {
      if (item.conversationRef == conversationRef) return item;
    }
    return _summaries[conversationRef] ?? _unknownSummary(conversationRef);
  }

  ConversationSummary _unknownSummary(String conversationRef) {
    return ConversationSummary(
      conversationRef: conversationRef,
      title: '会话 $conversationRef',
      status: 'active',
      createdAtUnixSeconds: 1,
      updatedAtUnixSeconds: 1,
      pinned: false,
    );
  }

  void _replaceSummary(ConversationSummary updated) {
    _summaries[updated.conversationRef] = updated;
    for (int i = 0; i < conversations.length; i++) {
      if (conversations[i].conversationRef == updated.conversationRef) {
        conversations[i] = updated;
        break;
      }
    }
  }

  @override
  Future<List<ConversationSummary>> listConversations({
    bool includeArchived = false,
    String? query,
    int limit = 50,
    int offset = 0,
  }) async {
    await _enter('listConversations', <String, Object?>{
      'includeArchived': includeArchived,
      'query': query,
      'limit': limit,
      'offset': offset,
    });
    final handler = listHandler;
    if (handler != null) {
      return handler(
        includeArchived: includeArchived,
        query: query,
        limit: limit,
        offset: offset,
      );
    }
    Iterable<ConversationSummary> rows = conversations;
    if (!includeArchived) {
      rows = rows.where((ConversationSummary item) => !item.isArchived);
    }
    if (query != null && query.isNotEmpty) {
      final String needle = query.toLowerCase();
      rows = rows.where(
        (ConversationSummary item) => item.title.toLowerCase().contains(needle),
      );
    }
    return rows.skip(offset).take(limit).toList();
  }

  @override
  Future<ConversationSummary> createConversation(String title) async {
    await _enter('createConversation', <String, Object?>{'title': title});
    if (createQueue.isNotEmpty) {
      final ConversationSummary queued = createQueue.removeAt(0);
      _summaries[queued.conversationRef] = queued;
      return queued;
    }
    _createCounter += 1;
    final String ref = nextCreatedRef ?? 'conv-created-$_createCounter';
    final ConversationSummary created = ConversationSummary(
      conversationRef: ref,
      title: title,
      status: 'active',
      createdAtUnixSeconds: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      updatedAtUnixSeconds: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      pinned: false,
    );
    _summaries[ref] = created;
    return created;
  }

  @override
  Future<ConversationView> getConversation(String conversationRef) async {
    await _enter('getConversation', <String, Object?>{
      'conversationRef': conversationRef,
    });
    final ConversationView? configured = views[conversationRef];
    if (configured != null) return configured;
    final ConversationSummary summary = _findSummary(conversationRef);
    return ConversationView(
      conversationRef: conversationRef,
      title: summary.title,
      status: summary.status,
      createdAtUnixSeconds: summary.createdAtUnixSeconds,
      updatedAtUnixSeconds: summary.updatedAtUnixSeconds,
      drafts: const <ConversationDraft>[],
      attachments: const <ConversationAttachment>[],
      links: const <ConversationLink>[],
    );
  }

  @override
  Future<ConversationSummary> renameConversation(
    String conversationRef,
    String title,
  ) async {
    await _enter('renameConversation', <String, Object?>{
      'conversationRef': conversationRef,
      'title': title,
    });
    final ConversationSummary base = _findSummary(conversationRef);
    final ConversationSummary updated = ConversationSummary(
      conversationRef: base.conversationRef,
      title: title,
      status: base.status,
      createdAtUnixSeconds: base.createdAtUnixSeconds,
      updatedAtUnixSeconds: base.updatedAtUnixSeconds,
      archivedAtUnixSeconds: base.archivedAtUnixSeconds,
      pinned: base.pinned,
      pinnedAtUnixSeconds: base.pinnedAtUnixSeconds,
      lastMessageAtUnixSeconds: base.lastMessageAtUnixSeconds,
    );
    _replaceSummary(updated);
    return updated;
  }

  @override
  Future<void> deleteConversation(String conversationRef) async {
    await _enter('deleteConversation', <String, Object?>{
      'conversationRef': conversationRef,
    });
    conversations.removeWhere(
      (ConversationSummary item) => item.conversationRef == conversationRef,
    );
    _summaries.remove(conversationRef);
    views.remove(conversationRef);
    works.remove(conversationRef);
    histories.remove(conversationRef);
  }

  @override
  Future<ConversationSummary> setConversationArchived(
    String conversationRef,
    bool archived,
  ) async {
    await _enter('setConversationArchived', <String, Object?>{
      'conversationRef': conversationRef,
      'archived': archived,
    });
    final ConversationSummary base = _findSummary(conversationRef);
    final ConversationSummary updated = ConversationSummary(
      conversationRef: base.conversationRef,
      title: base.title,
      status: archived ? 'archived' : 'active',
      createdAtUnixSeconds: base.createdAtUnixSeconds,
      updatedAtUnixSeconds: base.updatedAtUnixSeconds,
      archivedAtUnixSeconds: archived
          ? DateTime.now().millisecondsSinceEpoch ~/ 1000
          : null,
      pinned: base.pinned,
      pinnedAtUnixSeconds: base.pinnedAtUnixSeconds,
      lastMessageAtUnixSeconds: base.lastMessageAtUnixSeconds,
    );
    _replaceSummary(updated);
    return updated;
  }

  @override
  Future<ConversationSummary> setConversationPinned(
    String conversationRef,
    bool pinned,
  ) async {
    await _enter('setConversationPinned', <String, Object?>{
      'conversationRef': conversationRef,
      'pinned': pinned,
    });
    final ConversationSummary base = _findSummary(conversationRef);
    final ConversationSummary updated = ConversationSummary(
      conversationRef: base.conversationRef,
      title: base.title,
      status: base.status,
      createdAtUnixSeconds: base.createdAtUnixSeconds,
      updatedAtUnixSeconds: base.updatedAtUnixSeconds,
      archivedAtUnixSeconds: base.archivedAtUnixSeconds,
      pinned: pinned,
      pinnedAtUnixSeconds: pinned
          ? DateTime.now().millisecondsSinceEpoch ~/ 1000
          : null,
      lastMessageAtUnixSeconds: base.lastMessageAtUnixSeconds,
    );
    _replaceSummary(updated);
    return updated;
  }

  @override
  Future<void> touchConversationActivity(String conversationRef) async {
    await _enter('touchConversationActivity', <String, Object?>{
      'conversationRef': conversationRef,
    });
  }

  @override
  Future<void> saveConversationDraft(
    String conversationRef,
    String kind,
    Map<String, Object?> payload,
  ) async {
    await _enter('saveConversationDraft', <String, Object?>{
      'conversationRef': conversationRef,
      'kind': kind,
      'payload': payload,
    });
  }

  @override
  Future<ConversationWork> getConversationWork(String conversationRef) async {
    await _enter('getConversationWork', <String, Object?>{
      'conversationRef': conversationRef,
    });
    return works[conversationRef] ?? ConversationWork.empty;
  }

  @override
  Future<AgentHostStatus> agentHostStart({bool recoverStrandedHost = false}) async {
    await _enter('agentHostStart', <String, Object?>{
      'recoverStrandedHost': recoverStrandedHost,
    });
    if (hostStatusQueue.isNotEmpty) return hostStatusQueue.removeAt(0);
    return hostStatus;
  }

  @override
  Future<AgentConversationOpenResult> openAgentConversation(
    String conversationRef,
    AgentOpenMode mode,
    AgentPermission permission,
  ) async {
    await _enter('openAgentConversation', <String, Object?>{
      'conversationRef': conversationRef,
      'mode': mode.wireValue,
      'permission': agentPermissionWire(permission),
    });
    if (openQueue.isNotEmpty) return openQueue.removeAt(0);
    return AgentConversationOpenResult(
      hostInstanceId: hostStatus.hostInstanceId,
      conversationRef: conversationRef,
      sessionId: 'session-$conversationRef',
    );
  }

  @override
  Future<AgentRunDispatch> sendAgentMessage(
    String conversationRef,
    String text, {
    String? thinkingLevel,
  }) async {
    await _enter('sendAgentMessage', <String, Object?>{
      'conversationRef': conversationRef,
      'text': text,
      if (thinkingLevel != null) 'thinkingLevel': thinkingLevel,
    });
      _sendCounter += 1;
      if (dispatchQueue.isNotEmpty) return dispatchQueue.removeAt(0);
      return AgentRunDispatch(
      runId: 'run-$_sendCounter',
      state: AgentRunDispatchState.accepted,
    );
  }

  @override
  Future<void> cancelAgentRun(String conversationRef, String runId) async {
    await _enter('cancelAgentRun', <String, Object?>{
      'conversationRef': conversationRef,
      'runId': runId,
    });
  }

  @override
  Future<void> closeAgentConversation(String conversationRef) async {
    await _enter('closeAgentConversation', <String, Object?>{
      'conversationRef': conversationRef,
    });
  }

  @override
  Future<List<AgentHistoryMessage>> agentHostConversationHistory(
    String conversationRef,
  ) async {
    await _enter('agentHostConversationHistory', <String, Object?>{
      'conversationRef': conversationRef,
    });
    return histories[conversationRef] ?? const <AgentHistoryMessage>[];
  }

  @override
  Future<ApprovalResult> approvePlan(String planId, String reviewRef) async {
    await _enter('approvePlan', <String, Object?>{
      'planId': planId,
      'reviewRef': reviewRef,
    });
    return ApprovalResult(
      schemaVersion: 1,
      planId: planId,
      reviewStatus: 'approved',
    );
  }

  @override
  Future<ApprovalResult> rejectPlan(String planId, String reviewRef) async {
    await _enter('rejectPlan', <String, Object?>{
      'planId': planId,
      'reviewRef': reviewRef,
    });
    return ApprovalResult(
      schemaVersion: 1,
      planId: planId,
      reviewStatus: 'invalidated',
    );
  }

  @override
  Future<List<PlanPreview>> listPendingPlans() async {
    await _enter('listPendingPlans');
    return List<PlanPreview>.of(pendingPlans);
  }

  @override
  Future<OperationSnapshot> getOperation(String operationRef) async {
    await _enter('getOperation', <String, Object?>{
      'operationRef': operationRef,
    });
    return operations[operationRef] ?? operationOf(operationRef);
  }

  OperationSnapshot _operationResult(String method, String operationRef) {
    return operationResults['$method:$operationRef'] ??
        operations[operationRef] ??
        operationOf(operationRef);
  }

  @override
  Future<OperationSnapshot> cancelOperation(String operationRef) async {
    await _enter('cancelOperation', <String, Object?>{
      'operationRef': operationRef,
    });
    return _operationResult('cancelOperation', operationRef);
  }

  @override
  Future<OperationSnapshot> resumeOperation(String operationRef) async {
    await _enter('resumeOperation', <String, Object?>{
      'operationRef': operationRef,
    });
    return _operationResult('resumeOperation', operationRef);
  }

  @override
  Future<OperationSnapshot> startOperation(String operationRef) async {
    await _enter('startOperation', <String, Object?>{
      'operationRef': operationRef,
    });
    return _operationResult('startOperation', operationRef);
  }
}

// ---------------------------------------------------------------------------
// Model builders
// ---------------------------------------------------------------------------

ConversationSummary summaryOf(
  String conversationRef, {
  String? title,
  bool pinned = false,
  bool archived = false,
  int updatedAtUnixSeconds = 100,
  int? lastMessageAtUnixSeconds,
}) {
  return ConversationSummary(
    conversationRef: conversationRef,
    title: title ?? conversationRef,
    status: archived ? 'archived' : 'active',
    createdAtUnixSeconds: updatedAtUnixSeconds,
    updatedAtUnixSeconds: updatedAtUnixSeconds,
    archivedAtUnixSeconds: archived ? updatedAtUnixSeconds : null,
    pinned: pinned,
    pinnedAtUnixSeconds: pinned ? updatedAtUnixSeconds : null,
    lastMessageAtUnixSeconds: lastMessageAtUnixSeconds,
  );
}

ConversationView viewOf(
  String conversationRef, {
  String? title,
  String status = 'active',
  List<ConversationDraft> drafts = const <ConversationDraft>[],
  List<ConversationLink> links = const <ConversationLink>[],
}) {
  return ConversationView(
    conversationRef: conversationRef,
    title: title ?? conversationRef,
    status: status,
    createdAtUnixSeconds: 100,
    updatedAtUnixSeconds: 100,
    drafts: drafts,
    attachments: const <ConversationAttachment>[],
    links: links,
  );
}

ConversationDraft assistantDraftOf(String text, {int revision = 1}) {
  return ConversationDraft(
    kind: assistantDraftKind,
    payload: <String, Object?>{'text': text},
    revision: revision,
    updatedAtUnixSeconds: 100,
  );
}

PlanPreview planOf(
  String planId, {
  String reviewStatus = 'pending',
  String reviewKind = 'ordinary',
  String capability = 'exports.prepare',
  String originKind = 'pi',
  String? originLabel,
  String summary = '导出 2 项素材',
  String reviewRef = 'review-1',
}) {
  return PlanPreview(
    schemaVersion: 1,
    planId: planId,
    capability: capability,
    library: const PlanLibrary(libraryId: 'lib-1', libraryEpoch: 'epoch_1'),
    reviewStatus: reviewStatus,
    reviewKind: reviewKind,
    originKind: originKind,
    originLabel: originLabel,
    itemCount: 2,
    summary: summary,
    reviewRef: reviewRef,
    expiresAtUnixSeconds: 9999999999,
    scope: const PlanScope(scopeRef: 'scope-1'),
    budget: const PlanBudget(
      maxRequests: 5,
      maxTokens: 1000,
      maxSeconds: 60,
      maxItems: 10,
    ),
  );
}

OperationSnapshot operationOf(
  String operationId, {
  String state = 'running',
  String phase = 'executing',
  bool canCancel = true,
  bool canResume = false,
  String? errorCode,
}) {
  return OperationSnapshot(
    schemaVersion: 1,
    operationId: operationId,
    library: const PlanLibrary(libraryId: 'lib-1', libraryEpoch: 'epoch_1'),
    revision: 1,
    state: state,
    phase: phase,
    completed: 0,
    failed: 0,
    total: null,
    resultSelectionRef: null,
    errorCode: errorCode,
    canCancel: canCancel,
    canResume: canResume,
  );
}

// ---------------------------------------------------------------------------
// Frame payload helpers
// ---------------------------------------------------------------------------

String agentFrameJson({
  String type = 'delta',
  String instance = 'host-1',
  int? protocol = 1,
  int? sequence,
  String? conversationId = 'conv-1',
  String? runId = 'run-1',
  String? text,
  bool? aborted,
  String? code,
  String? gatewayCode,
  int? gatewayStatus,
  String? state,
  String? reason,
  bool includeConversationId = true,
}) {
  final Map<String, Object?> payload = <String, Object?>{
    'type': type,
    'instance': instance,
  };
  if (type == 'host.status') {
    if (state != null) payload['state'] = state;
    if (reason != null) payload['reason'] = reason;
    if (includeConversationId && conversationId != null) {
      payload['conversationId'] = conversationId;
    }
  } else {
    payload['protocol'] = protocol;
    if (sequence != null) payload['sequence'] = sequence;
    if (conversationId != null) payload['conversationId'] = conversationId;
    if (runId != null) payload['runId'] = runId;
    if (text != null) payload['text'] = text;
    if (aborted != null) payload['aborted'] = aborted;
    if (code != null) payload['code'] = code;
    if (gatewayCode != null) {
      payload['gatewayError'] = <String, Object?>{
        'code': gatewayCode,
        if (gatewayStatus != null) 'status': gatewayStatus,
      };
    }
  }
  return jsonEncode(payload);
}

// ---------------------------------------------------------------------------
// ProviderContainer harness
// ---------------------------------------------------------------------------

class AssistantHarness {
  AssistantHarness(this.container, this.bridge, this.gateway);

  final ProviderContainer container;
  final FakeBridgeClient bridge;
  final FakeAssistantGateway gateway;

  AssistantSessionNotifier get session =>
      container.read(assistantSessionProvider.notifier);
  AssistantSessionState get sessionState =>
      container.read(assistantSessionProvider);
  AssistantConversationsNotifier get conversations =>
      container.read(assistantConversationsProvider.notifier);
  AssistantConversationsState get conversationsState =>
      container.read(assistantConversationsProvider);

  /// 保持 provider 监听并确保事件总线已订阅（build 中已同步 watchEvents）。
  void listen() {
    container.listen<AssistantSessionState>(
      assistantSessionProvider,
      (_, _) {},
    );
    container.listen<AssistantConversationsState>(
      assistantConversationsProvider,
      (_, _) {},
    );
  }

  void emit(String payload) {
    bridge.emitEvent(EventChannels.agentHostEvent, payload);
  }

  void emitDelta({
    String instance = 'host-1',
    int? sequence,
    String conversationId = 'conv-1',
    String runId = 'run-1',
    String text = '',
  }) {
    emit(
      agentFrameJson(
        type: 'delta',
        instance: instance,
        sequence: sequence,
        conversationId: conversationId,
        runId: runId,
        text: text,
      ),
    );
  }

  void emitSettled({
    String instance = 'host-1',
    int? sequence,
    String conversationId = 'conv-1',
    String runId = 'run-1',
    bool aborted = false,
  }) {
    emit(
      agentFrameJson(
        type: 'settled',
        instance: instance,
        sequence: sequence,
        conversationId: conversationId,
        runId: runId,
        aborted: aborted,
      ),
    );
  }

  void emitError({
    String instance = 'host-1',
    int? sequence,
    String conversationId = 'conv-1',
    String runId = 'run-1',
    String? code,
    String? gatewayCode,
  }) {
    emit(
      agentFrameJson(
        type: 'error',
        instance: instance,
        sequence: sequence,
        conversationId: conversationId,
        runId: runId,
        code: code,
        gatewayCode: gatewayCode,
      ),
    );
  }

  void emitHostStatus({
    String instance = 'host-1',
    String state = 'interrupted',
    String? reason,
    String? conversationId,
    bool includeConversationId = false,
  }) {
    emit(
      agentFrameJson(
        type: 'host.status',
        instance: instance,
        state: state,
        reason: reason,
        conversationId: conversationId,
        includeConversationId: includeConversationId,
      ),
    );
  }
}

/// 构造带假网关/假桥/零重试延迟的 [ProviderContainer] 测试夹具，并自动清理。
Future<AssistantHarness> createAssistantHarness({
  FakeBridgeClient? bridge,
  FakeAssistantGateway? gateway,
}) async {
  final FakeBridgeClient resolvedBridge = bridge ?? FakeBridgeClient();
  final FakeAssistantGateway resolvedGateway =
      gateway ?? FakeAssistantGateway();
  final ProviderContainer container = ProviderContainer(
    retry: (_, _) => null,
    overrides: <Override>[
      bridgeClientProvider.overrideWithValue(resolvedBridge),
      assistantGatewayProvider.overrideWithValue(resolvedGateway),
      assistantRetryDelayProvider.overrideWithValue(Duration.zero),
    ],
  );
  addTearDown(resolvedBridge.disposeEventStreams);
  addTearDown(container.dispose);
  await container.read(platformCapabilitiesProvider.future);
  return AssistantHarness(container, resolvedBridge, resolvedGateway);
}

/// 等待事件总线/微任务链推进若干拍（纯 Dart 测试用）。
Future<void> flushAssistantEvents([int turns = 8]) async {
  for (int i = 0; i < turns; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// 分割 Markdown 块并在测试中复用缓存对象的便捷入口。
List<String> markdownSources(String text) {
  return splitMarkdownBlocks(text);
}

/// 默认非 Windows 能力（Agent Host 不可用）。
FakeBridgeClient unsupportedHostBridge() {
  return FakeBridgeClient(
    platformCapabilities: FakeBridgeClient.defaultPlatformCapabilities(
      os: 'linux',
      arch: 'x86_64',
      agentHost: false,
    ),
  );
}
