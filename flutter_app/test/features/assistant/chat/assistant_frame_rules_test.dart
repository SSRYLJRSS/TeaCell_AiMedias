import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_providers.dart'
    show AssistantSessionState;

import 'assistant_test_support.dart';

AgentHostFrame _frame(String payload) {
  final AgentHostFrame? frame = parseAgentHostFrame(payload);
  expect(frame, isNotNull, reason: '帧应可解析: $payload');
  return frame!;
}

AgentFrameApplyResult _apply(
  ConversationRuntime runtime,
  AgentHostFrame frame, {
  String? hostInstanceId = 'host-1',
  int nowUnixMs = 1000,
}) {
  return applyAgentFrame(
    runtime: runtime,
    frame: frame,
    hostInstanceId: hostInstanceId,
    nowUnixMs: nowUnixMs,
    anomalyId: (String code, String message) => 'anomaly_$code',
  );
}

ConversationRuntime _runtimeWithAssistant({
  String text = '',
  String runId = 'run-1',
  AgentMessageStatus status = AgentMessageStatus.streaming,
  AgentRuntimeStatus runtimeStatus = AgentRuntimeStatus.streaming,
  String? activeRunId = 'run-1',
  Map<String, int> lastSequence = const <String, int>{},
  Map<String, AgentMessageStatus> finishedRuns =
      const <String, AgentMessageStatus>{},
}) {
  return ConversationRuntime.empty.copyWith(
    messages: <AgentMessage>[
      AgentMessage(
        id: 'user_$runId',
        role: AgentMessageRole.user,
        text: '提示词',
        runId: runId,
        status: AgentMessageStatus.complete,
      ),
      AgentMessage(
        id: 'assistant_$runId',
        role: AgentMessageRole.assistant,
        text: text,
        runId: runId,
        status: status,
      ),
    ],
    status: runtimeStatus,
    activeRunId: activeRunId,
    lastSequence: lastSequence,
    finishedRuns: finishedRuns,
  );
}

void main() {
  group('applyAgentFrame 纯规则', () {
    test('重复与旧 sequence 不追加文本也不产生异常', () {
      final ConversationRuntime runtime = _runtimeWithAssistant(
        text: 'ab',
        lastSequence: const <String, int>{'host-1|run-1': 3},
      );
      final AgentFrameApplyResult same = _apply(
        runtime,
        _frame(
          agentFrameJson(sequence: 3, text: 'x'),
        ),
      );
      expect(identical(same.runtime, runtime), isTrue);
      expect(same.anomaly, isNull);
      final AgentFrameApplyResult older = _apply(
        runtime,
        _frame(
          agentFrameJson(sequence: 2, text: 'x'),
        ),
      );
      expect(identical(older.runtime, runtime), isTrue);
      expect(older.anomaly, isNull);
    });

    test('同一 run 的 delta 合并进同一条助手消息并保持 streaming', () {
      final ConversationRuntime runtime = _runtimeWithAssistant(text: '你');
      final AgentFrameApplyResult second = _apply(
        runtime,
        _frame(
          agentFrameJson(sequence: 4, text: '好'),
        ),
      );
      expect(second.anomaly, isNull);
      expect(second.runtime.messages.length, 2);
      final AgentMessage assistant = second.runtime.messages[1];
      expect(assistant.text, '你好');
      expect(assistant.status, AgentMessageStatus.streaming);
      expect(second.runtime.status, AgentRuntimeStatus.streaming);
      expect(second.runtime.activeRunId, 'run-1');
      expect(second.runtime.lastSequence['host-1|run-1'], 4);
    });

    test('首条 delta 在 runtime 为空时补建助手消息', () {
      final AgentFrameApplyResult added = _apply(
        ConversationRuntime.empty,
        _frame(
          agentFrameJson(
            sequence: 1,
            conversationId: 'c1',
            runId: 'run-9',
            text: '首字',
          ),
        ),
      );
      expect(added.runtime.messages.length, 1);
      expect(added.runtime.messages.single.id, 'assistant_run-9');
      expect(added.runtime.messages.single.role, AgentMessageRole.assistant);
      expect(added.runtime.messages.single.status, AgentMessageStatus.streaming);
      expect(added.runtime.status, AgentRuntimeStatus.streaming);
      expect(added.runtime.activeRunId, 'run-9');
    });

    test('settled 标 complete、记录 finishedRuns 并清活动 run', () {
      final ConversationRuntime runtime = _runtimeWithAssistant(
        text: '完成',
        lastSequence: const <String, int>{'host-1|run-1': 5},
      );
      final AgentFrameApplyResult result = _apply(
        runtime,
        _frame(
          agentFrameJson(sequence: 6, type: 'settled'),
        ),
      );
      expect(result.anomaly, isNull);
      expect(result.runtime.messages[1].status, AgentMessageStatus.complete);
      expect(result.runtime.finishedRuns['run-1'], AgentMessageStatus.complete);
      expect(result.runtime.status, AgentRuntimeStatus.ready);
      expect(result.runtime.activeRunId, isNull);
    });

    test('settled 的 aborted=true 标 aborted', () {
      final ConversationRuntime runtime = _runtimeWithAssistant(text: '半截');
      final AgentFrameApplyResult result = _apply(
        runtime,
        _frame(
          agentFrameJson(
            sequence: 2,
            type: 'settled',
            aborted: true,
          ),
        ),
      );
      expect(result.runtime.messages[1].status, AgentMessageStatus.aborted);
      expect(result.runtime.finishedRuns['run-1'], AgentMessageStatus.aborted);
      expect(result.runtime.status, AgentRuntimeStatus.ready);
      expect(result.runtime.activeRunId, isNull);
    });

    test('settled 后到达的旧 delta 不把终态退回 streaming', () {
      final ConversationRuntime runtime = _runtimeWithAssistant(text: '答');
      final AgentFrameApplyResult settled = _apply(
        runtime,
        _frame(
          agentFrameJson(sequence: 5, type: 'settled'),
        ),
      );
      final AgentFrameApplyResult late = _apply(
        settled.runtime,
        _frame(
          agentFrameJson(sequence: 6, text: '案'),
        ),
      );
      expect(late.runtime.messages[1].text, '答案');
      expect(late.runtime.messages[1].status, AgentMessageStatus.complete);
      expect(late.runtime.status, AgentRuntimeStatus.ready);
      expect(late.runtime.activeRunId, isNull);
    });

    test('settled 先到、首条 delta 后到时补建消息但沿用终态', () {
      final AgentFrameApplyResult settled = _apply(
        ConversationRuntime.empty,
        _frame(
          agentFrameJson(sequence: 1, type: 'settled'),
        ),
      );
      expect(settled.runtime.messages, isEmpty);
      expect(settled.runtime.finishedRuns['run-1'], AgentMessageStatus.complete);
      expect(settled.runtime.status, AgentRuntimeStatus.ready);
      final AgentFrameApplyResult late = _apply(
        settled.runtime,
        _frame(
          agentFrameJson(sequence: 2, text: '迟到正文'),
        ),
      );
      final AgentMessage message = late.runtime.messages.single;
      expect(message.text, '迟到正文');
      expect(message.status, AgentMessageStatus.complete);
      expect(late.runtime.status, AgentRuntimeStatus.ready);
      expect(late.runtime.activeRunId, isNull);
    });

    test('error 帧写失败文案、finishedRuns=failed、停用活动 run 并生成异常', () {
      final ConversationRuntime runtime = _runtimeWithAssistant(text: '半截');
      final AgentFrameApplyResult result = _apply(
        runtime,
        _frame(
          agentFrameJson(
            sequence: 2,
            type: 'error',
            code: 'RUN_FAILED',
            gatewayCode: 'UPSTREAM_HTTP',
          ),
        ),
      );
      final String expected = gatewayFailureText['UPSTREAM_HTTP']!;
      expect(result.runtime.messages[1].status, AgentMessageStatus.failed);
      expect(result.runtime.messages[1].errorCode, 'RUN_FAILED');
      expect(result.runtime.finishedRuns['run-1'], AgentMessageStatus.failed);
      expect(result.runtime.status, AgentRuntimeStatus.idle);
      expect(result.runtime.activeRunId, isNull);
      expect(result.runtime.error, expected);
      expect(result.anomaly, isNotNull);
      expect(result.anomaly!.code, 'RUN_FAILED');
      expect(result.anomaly!.message, expected);
      expect(result.anomaly!.conversationRef, 'conv-1');
      expect(result.anomaly!.runId, 'run-1');
      expect(result.anomaly!.id, 'anomaly_RUN_FAILED');
    });

    test('error 帧未知协议码回落到通用失败文案', () {
      final AgentFrameApplyResult result = _apply(
        _runtimeWithAssistant(),
        _frame(
          agentFrameJson(sequence: 2, type: 'error', code: null),
        ),
      );
      expect(result.runtime.error, contains('查看诊断'));
      expect(result.runtime.finishedRuns['run-1'], AgentMessageStatus.failed);
      expect(result.anomaly!.code, 'INTERNAL');
    });

    test('旧 Host 实例的帧不改状态；流式中给 STALE 异常，否则完全忽略', () {
      final ConversationRuntime streaming = _runtimeWithAssistant(text: '流');
      final AgentFrameApplyResult stale = _apply(
        streaming,
        _frame(agentFrameJson(instance: 'old-host', sequence: 9, text: '不该进')),
        hostInstanceId: 'host-1',
      );
      expect(identical(stale.runtime, streaming), isTrue);
      expect(stale.anomaly, isNotNull);
      expect(stale.anomaly!.code, 'STALE_HOST_INSTANCE');
      expect(stale.anomaly!.message, agentStaleHostAnomalyMessage);

      final ConversationRuntime ready = _runtimeWithAssistant(
        text: '完',
        status: AgentMessageStatus.complete,
        runtimeStatus: AgentRuntimeStatus.ready,
        activeRunId: null,
      );
      final AgentFrameApplyResult ignored = _apply(
        ready,
        _frame(agentFrameJson(instance: 'old-host', sequence: 9, type: 'settled')),
        hostInstanceId: 'host-1',
      );
      expect(identical(ignored.runtime, ready), isTrue);
      expect(ignored.anomaly, isNull);
    });

    test('host.status 帧把流式消息标 aborted、释放 run 并给中断异常', () {
      final ConversationRuntime runtime = _runtimeWithAssistant(
        text: '已收到',
        lastSequence: const <String, int>{'host-1|run-1': 4},
        finishedRuns: const <String, AgentMessageStatus>{
          'run-0': AgentMessageStatus.complete,
        },
      );
      final AgentFrameApplyResult result = _apply(
        runtime,
        _frame(
          agentFrameJson(
            type: 'host.status',
            state: 'interrupted',
            conversationId: 'conv-1',
            includeConversationId: true,
          ),
        ),
      );
      expect(result.runtime.messages[1].status, AgentMessageStatus.aborted);
      expect(result.runtime.finishedRuns['run-1'], AgentMessageStatus.aborted);
      expect(result.runtime.finishedRuns['run-0'], AgentMessageStatus.complete);
      expect(result.runtime.status, AgentRuntimeStatus.idle);
      expect(result.runtime.activeRunId, isNull);
      expect(result.runtime.stoppingRunId, isNull);
      expect(result.runtime.error, agentHostStatusRuntimeError);
      expect(result.anomaly, isNotNull);
      expect(result.anomaly!.code, 'HOST_INTERRUPTED');
      expect(result.anomaly!.message, agentHostStatusFrameAnomalyMessage);
      expect(result.anomaly!.conversationRef, 'conv-1');
    });
  });

  group('会话 notifier 帧流', () {
    Future<AssistantHarness> openConversation() async {
      final AssistantHarness harness = await createAssistantHarness();
      harness.listen();
      harness.gateway.conversations.add(summaryOf('conv-1', title: '导出'));
      harness.gateway.views['conv-1'] = viewOf('conv-1', title: '导出');
      await harness.session.ensureHost();
      await harness.session.open('conv-1');
      return harness;
    }

    test('delta 合并到流式消息，未知会话帧被忽略，settled 触发 hydrate', () async {
      final AssistantHarness h = await openConversation();
      await h.session.send('conv-1', '导出两张图');
      await flushAssistantEvents();
      expect(h.sessionState.runtimeOf('conv-1').status, AgentRuntimeStatus.streaming);
      expect(h.sessionState.runtimeOf('conv-1').activeRunId, 'run-1');
      final int hydrateBefore = h.gateway.callsOf('getConversation').length;

      h.emitDelta(sequence: 1, text: '好的，');
      h.emitDelta(sequence: 2, text: '先准备计划。');
      await flushAssistantEvents();
      final AgentMessage assistant = h.sessionState
          .runtimeOf('conv-1')
          .messages
          .firstWhere((AgentMessage m) => m.isAssistant);
      expect(assistant.text, '好的，先准备计划。');
      expect(assistant.status, AgentMessageStatus.streaming);

      h.emitDelta(conversationId: 'conv-unknown', sequence: 3, text: 'x');
      await flushAssistantEvents();
      expect(h.sessionState.runtimes.containsKey('conv-unknown'), isFalse);

      h.emitSettled(sequence: 4);
      await flushAssistantEvents();
      final ConversationRuntime runtime = h.sessionState.runtimeOf('conv-1');
      expect(runtime.status, AgentRuntimeStatus.ready);
      expect(runtime.activeRunId, isNull);
      expect(runtime.messages.last.status, AgentMessageStatus.complete);
      expect(runtime.finishedRuns['run-1'], AgentMessageStatus.complete);
      expect(
        h.gateway.callsOf('getConversation').length,
        greaterThan(hydrateBefore),
      );
    });

    test('旧实例 delta 只记一次 STALE 异常且不改正文', () async {
      final AssistantHarness h = await openConversation();
      await h.session.send('conv-1', '开始');
      await flushAssistantEvents();
      h.emitDelta(sequence: 1, text: '正文');
      h.emitDelta(instance: 'old-host', sequence: 2, text: '旧实例');
      await flushAssistantEvents();
      h.emitDelta(instance: 'old-host', sequence: 3, text: '旧实例2');
      await flushAssistantEvents();
      final ConversationRuntime runtime = h.sessionState.runtimeOf('conv-1');
      final AgentMessage assistant = runtime.messages.firstWhere(
        (AgentMessage m) => m.isAssistant,
      );
      expect(assistant.text, '正文');
      final List<AgentAnomaly> anomalies = h.sessionState
          .anomaliesForConversation('conv-1')
          .where((AgentAnomaly a) => a.code == 'STALE_HOST_INSTANCE')
          .toList();
      expect(anomalies.length, 1);
      expect(anomalies.single.message, agentStaleHostAnomalyMessage);
    });

    test('ACK 在途时 Host 中断：清发送门，迟到 ACK 不回 streaming 也不重放', () async {
      final AssistantHarness h = await openConversation();
      final Completer<void> gate = h.gateway.holdNext('sendAgentMessage');
      final Future<void> sendFuture = h.session.send('conv-1', '在途提示词');
      await flushAssistantEvents();
      expect(h.sessionState.hostSendInFlight, isNotNull);
      expect(h.sessionState.host.state, AgentHostState.ready);

      h.emitHostStatus(instance: 'host-1', state: 'interrupted');
      await flushAssistantEvents();
      expect(h.sessionState.host.state, AgentHostState.interrupted);
      expect(h.sessionState.hostSendInFlight, isNull);
      expect(
        h.sessionState.runtimeOf('conv-1').openedOn,
        isNull,
      );

      gate.complete();
      await sendFuture;
      await flushAssistantEvents();
      final ConversationRuntime runtime = h.sessionState.runtimeOf('conv-1');
      expect(runtime.status, isNot(AgentRuntimeStatus.streaming));
      expect(runtime.activeRunId, isNull);
      expect(runtime.finishedRuns['run-1'], AgentMessageStatus.aborted);
      expect(runtime.messages, isEmpty);
    });

    test('迟到 ACK（Host 处于 starting）：归一化 streaming runtime、清活动 run 并写 stale 文案', () async {
      final AssistantHarness h = await openConversation();
      final Completer<void> sendGate = h.gateway.holdNext('sendAgentMessage');
      final Future<void> sendFuture = h.session.send('conv-1', '在途提示词');
      await flushAssistantEvents();
      expect(h.sessionState.hostSendInFlight, isNotNull);

      h.emitDelta(sequence: 1, text: '半截');
      await flushAssistantEvents();
      final ConversationRuntime before = h.sessionState.runtimeOf('conv-1');
      expect(before.status, AgentRuntimeStatus.streaming);
      expect(before.activeRunId, 'run-1');

      final Completer<void> hostGate = h.gateway.holdNext('agentHostStart');
      final Future<AgentHostStatus> recovering = h.session.recoverHost();
      expect(h.sessionState.host.state, AgentHostState.starting);
      expect(h.sessionState.hostSendInFlight, isNotNull);

      sendGate.complete();
      await sendFuture;
      await flushAssistantEvents();
      final ConversationRuntime runtime = h.sessionState.runtimeOf('conv-1');
      expect(runtime.status, AgentRuntimeStatus.ready);
      expect(runtime.activeRunId, isNull);
      expect(runtime.stoppingRunId, isNull);
      expect(runtime.finishedRuns['run-1'], AgentMessageStatus.aborted);
      expect(runtime.error, agentStaleAckErrorMessage);
      expect(h.sessionState.hostSendInFlight, isNull);
      expect(h.sessionState.hostRunBusy, isFalse);
      expect(runtime.messages.where((AgentMessage m) => m.isUser), isEmpty);
      expect(h.gateway.callsOf('sendAgentMessage').length, 1);

      hostGate.complete();
      await recovering;
      await flushAssistantEvents();
      expect(h.sessionState.host.state, AgentHostState.ready);
    });

    test('迟到 ACK 保留 settled 先到的已收敛终态，不覆盖成 aborted', () async {
      final AssistantHarness h = await openConversation();
      final Completer<void> sendGate = h.gateway.holdNext('sendAgentMessage');
      final Future<void> sendFuture = h.session.send('conv-1', '在途提示词');
      await flushAssistantEvents();

      h.emitDelta(sequence: 1, text: '完整回答');
      h.emitSettled(sequence: 2);
      await flushAssistantEvents();
      final ConversationRuntime settled = h.sessionState.runtimeOf('conv-1');
      expect(settled.status, AgentRuntimeStatus.ready);
      expect(settled.activeRunId, isNull);
      expect(settled.finishedRuns['run-1'], AgentMessageStatus.complete);

      h.emitHostStatus(instance: 'host-1', state: 'interrupted');
      await flushAssistantEvents();
      expect(h.sessionState.hostSendInFlight, isNull);
      sendGate.complete();
      await sendFuture;
      await flushAssistantEvents();
      final ConversationRuntime runtime = h.sessionState.runtimeOf('conv-1');
      expect(runtime.finishedRuns['run-1'], AgentMessageStatus.complete);
      expect(runtime.status, AgentRuntimeStatus.ready);
      expect(runtime.activeRunId, isNull);
      expect(runtime.stoppingRunId, isNull);
      expect(runtime.error, agentStaleAckErrorMessage);
      final AgentMessage assistant = runtime.messages.firstWhere(
        (AgentMessage m) => m.isAssistant,
      );
      expect(assistant.status, AgentMessageStatus.complete);
      expect(assistant.text, '完整回答');
    });

    test('活动会话收到当前实例 host.status：中断、标 aborted、记异常并作废 openedOn', () async {
      final AssistantHarness h = await openConversation();
      await h.session.send('conv-1', '开始');
      await flushAssistantEvents();
      h.emitDelta(sequence: 1, text: '部分回答');
      await flushAssistantEvents();

      h.emitHostStatus(instance: 'host-1', state: 'interrupted');
      await flushAssistantEvents();
      final ConversationRuntime runtime = h.sessionState.runtimeOf('conv-1');
      expect(h.sessionState.host.state, AgentHostState.interrupted);
      expect(h.sessionState.host.error, agentHostInterruptedMessage);
      expect(runtime.openedOn, isNull);
      expect(runtime.status, AgentRuntimeStatus.idle);
      expect(runtime.activeRunId, isNull);
      expect(runtime.error, agentHostStatusRuntimeError);
      final AgentMessage assistant = runtime.messages.firstWhere(
        (AgentMessage m) => m.isAssistant,
      );
      expect(assistant.status, AgentMessageStatus.aborted);
      expect(assistant.text, '部分回答');
      expect(runtime.finishedRuns['run-1'], AgentMessageStatus.aborted);
      final List<AgentAnomaly> anomalies = h.sessionState
          .anomaliesForConversation('conv-1')
          .where((AgentAnomaly a) => a.code == 'HOST_INTERRUPTED')
          .toList();
      expect(anomalies.length, 1);
      expect(anomalies.single.message, agentHostStatusFrameAnomalyMessage);
    });

    test('Host 已就绪时旧实例 host.status 按帧 ref 记一次 STALE 异常且不打断当前会话', () async {
      final AssistantHarness h = await openConversation();
      h.emitHostStatus(
        instance: 'old-host',
        state: 'interrupted',
        conversationId: 'conv-1',
        includeConversationId: true,
      );
      await flushAssistantEvents();
      expect(h.sessionState.host.state, AgentHostState.ready);
      expect(h.sessionState.anomalies.length, 1);
      expect(h.sessionState.anomalies.single.code, 'STALE_HOST_INSTANCE');
      expect(h.sessionState.anomalies.single.conversationRef, 'conv-1');

      await h.session.send('conv-1', '开始');
      await flushAssistantEvents();
      h.emitHostStatus(
        instance: 'old-host',
        state: 'interrupted',
        conversationId: 'conv-1',
        includeConversationId: true,
      );
      await flushAssistantEvents();
      h.emitHostStatus(
        instance: 'old-host',
        state: 'interrupted',
        conversationId: 'conv-1',
        includeConversationId: true,
      );
      await flushAssistantEvents();
      expect(h.sessionState.host.state, AgentHostState.ready);
      final List<AgentAnomaly> stale = h.sessionState.anomalies
          .where((AgentAnomaly a) => a.code == 'STALE_HOST_INSTANCE')
          .toList();
      expect(stale.length, 1);
      expect(h.sessionState.runtimeOf('conv-1').status, AgentRuntimeStatus.streaming);
      expect(h.sessionState.runtimeOf('conv-1').activeRunId, 'run-1');
    });

    test('坏帧与未知帧被忽略且不改变状态', () async {
      final AssistantHarness h = await openConversation();
      final AssistantSessionState before = h.sessionState;
      h.emit('not json');
      h.emit('{"type":"delta","instance":"host-1"}');
      h.emit('{"type":"mystery","instance":"host-1","conversationId":"conv-1"}');
      await flushAssistantEvents();
      final AssistantSessionState after = h.sessionState;
      expect(identical(before.host, after.host), isTrue);
      expect(identical(before.runtimes, after.runtimes), isTrue);
      expect(after.anomalies, isEmpty);
    });
  });
}
