import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart'
    show bridgeClientProvider;
import 'package:teacell_ai_media_manager/core/state/platform_capabilities_provider.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_providers.dart';

import '../../../helpers/fake_bridge_client.dart';
import 'assistant_test_support.dart';

void main() {
  group('ensureHost', () {
    test('并发调用单飞复用同一启动请求', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      final Completer<void> gate = h.gateway.holdNext('agentHostStart');
      final Future<AgentHostStatus> first = h.session.ensureHost();
      final Future<AgentHostStatus> second = h.session.ensureHost();
      expect(h.gateway.callsOf('agentHostStart').length, 1);
      expect(h.sessionState.host.state, AgentHostState.starting);
      gate.complete();
      final List<AgentHostStatus> results = await Future.wait(
        <Future<AgentHostStatus>>[first, second],
      );
      expect(results[0].hostInstanceId, 'host-1');
      expect(results[1].hostInstanceId, 'host-1');
      expect(h.gateway.callsOf('agentHostStart').length, 1);
      expect(h.sessionState.host.state, AgentHostState.ready);
      expect(h.sessionState.host.instanceId, 'host-1');
      expect(
        h.gateway
            .callsOf('agentHostStart')
            .single
            .args['recoverStrandedHost'],
        isFalse,
      );
    });

    test('AGENT_HOST_STARTING 自动重试 20 次后成功', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      for (int i = 0; i < 20; i++) {
        h.gateway.failNext(
          'agentHostStart',
          const BridgeFailure(code: 'AGENT_HOST_STARTING', message: '正在启动'),
        );
      }
      final AgentHostStatus status = await h.session.ensureHost();
      expect(status.hostInstanceId, 'host-1');
      expect(h.gateway.callsOf('agentHostStart').length, 21);
      expect(h.sessionState.host.state, AgentHostState.ready);
    });

    test('AGENT_HOST_STARTING 重试耗尽后抛出并进入 error', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      for (int i = 0; i < 21; i++) {
        h.gateway.failNext(
          'agentHostStart',
          const BridgeFailure(code: 'AGENT_HOST_STARTING', message: '正在启动'),
        );
      }
      await expectLater(
        h.session.ensureHost(),
        throwsA(
          isA<TeaAppError>().having(
            (TeaAppError e) => e.code,
            'code',
            'AGENT_HOST_STARTING',
          ),
        ),
      );
      expect(h.gateway.callsOf('agentHostStart').length, 21);
      expect(h.sessionState.host.state, AgentHostState.error);
      expect(h.sessionState.host.error, isNotEmpty);
    });

    test('AGENT_HOST_INTERRUPTED → interrupted、AGENT_HOST_UNAVAILABLE → unavailable、其他 → error', () async {
      final AssistantHarness interrupted = await createAssistantHarness();
      interrupted.listen();
      interrupted.gateway.failNext(
        'agentHostStart',
        const BridgeFailure(code: 'AGENT_HOST_INTERRUPTED', message: '中断'),
      );
      await expectLater(
        interrupted.session.ensureHost(),
        throwsA(isA<TeaAppError>()),
      );
      expect(interrupted.sessionState.host.state, AgentHostState.interrupted);
      expect(
        interrupted.sessionState.host.error,
        contains('恢复 Agent 服务'),
      );

      final AssistantHarness unavailable = await createAssistantHarness();
      unavailable.listen();
      unavailable.gateway.failNext(
        'agentHostStart',
        const BridgeFailure(code: 'AGENT_HOST_UNAVAILABLE', message: '不可用'),
      );
      await expectLater(
        unavailable.session.ensureHost(),
        throwsA(isA<TeaAppError>()),
      );
      expect(unavailable.sessionState.host.state, AgentHostState.unavailable);
      expect(unavailable.sessionState.host.error, isNotEmpty);

      final AssistantHarness failed = await createAssistantHarness();
      failed.listen();
      failed.gateway.failNext(
        'agentHostStart',
        const BridgeFailure(code: 'INTERNAL', message: '炸了'),
      );
      await expectLater(failed.session.ensureHost(), throwsA(isA<TeaAppError>()));
      expect(failed.sessionState.host.state, AgentHostState.error);
      expect(failed.sessionState.host.error, isNotEmpty);
    });
  });

  group('open / ensureOpen', () {
    test('open 默认 resume 并 hydrate 出会话绑定、计划与任务', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.add(summaryOf('c1'));
      h.gateway.views['c1'] = viewOf(
        'c1',
        links: const <ConversationLink>[
          ConversationLink(kind: 'operation', reference: 'op-1'),
          ConversationLink(kind: 'selection', reference: 'sel-1'),
        ],
      );
      h.gateway.works['c1'] = const ConversationWork(
        plans: <PlanPreview>[
          PlanPreview(
            schemaVersion: 1,
            planId: 'p1',
            capability: 'exports.prepare',
            library: PlanLibrary(libraryId: 'lib-1', libraryEpoch: 'epoch_1'),
            reviewStatus: 'pending',
            reviewKind: 'ordinary',
            originKind: 'pi',
            itemCount: 1,
            summary: '导出',
            reviewRef: 'r1',
            expiresAtUnixSeconds: 9999999999,
            scope: PlanScope(scopeRef: 's1'),
            budget: PlanBudget(
              maxRequests: 1,
              maxTokens: 1,
              maxSeconds: 1,
              maxItems: 1,
            ),
          ),
        ],
        operations: <OperationSnapshot>[],
      );
      await h.session.ensureHost();
      await h.session.open('c1');
      final AssistantCall openCall = h.gateway.lastCallOf('openAgentConversation')!;
      expect(openCall.args['mode'], 'resume');
      expect(openCall.args['permission'], 'standard');
      final ConversationRuntime runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.status, AgentRuntimeStatus.ready);
      expect(runtime.openedOn, 'host-1');
      expect(runtime.openedPermission, AgentPermission.standard);
      expect(runtime.openMode, AgentOpenMode.resume);
      expect(h.sessionState.linkedPlanIdsOf('c1'), <String>['p1']);
      expect(h.sessionState.plansForConversation('c1').single.planId, 'p1');
      expect(h.sessionState.linkedOperationIdsOf('c1'), <String>['op-1']);
      expect(
        h.sessionState.operationsForConversation('c1').single.operationId,
        'op-1',
      );
      expect(h.sessionState.linkedSelectionRefsOf('c1'), <String>['sel-1']);
      expect(h.gateway.callsOf('getOperation').single.args['operationRef'], 'op-1');
    });

    test('仅 AGENT_SESSION_NOT_FOUND 以 fresh(new) 重建一次；其他打开错误不重试', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.add(summaryOf('c1'));
      h.gateway.views['c1'] = viewOf('c1');
      await h.session.ensureHost();
      h.gateway.failNext(
        'openAgentConversation',
        const BridgeFailure(code: 'AGENT_SESSION_NOT_FOUND', message: '会话不存在'),
      );
      await h.session.open('c1');
      final List<AssistantCall> opens = h.gateway.callsOf('openAgentConversation');
      expect(opens.length, 2);
      expect(opens[0].args['mode'], 'resume');
      expect(opens[1].args['mode'], 'new');
      final ConversationRuntime runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.openMode, AgentOpenMode.fresh);
      expect(runtime.status, AgentRuntimeStatus.ready);
      expect(runtime.openedOn, 'host-1');

      h.gateway.calls.clear();
      h.gateway.views['c2'] = viewOf('c2');
      h.gateway.failNext(
        'openAgentConversation',
        const BridgeFailure(code: 'AGENT_SERVICE_UNBOUND', message: '未绑定'),
      );
      await expectLater(
        h.session.open('c2'),
        throwsA(
          isA<TeaAppError>().having(
            (TeaAppError e) => e.code,
            'code',
            'AGENT_SERVICE_UNBOUND',
          ),
        ),
      );
      expect(h.gateway.callsOf('openAgentConversation').length, 1);
      final ConversationRuntime failed = h.sessionState.runtimeOf('c2');
      expect(failed.status, AgentRuntimeStatus.idle);
      expect(failed.openedOn, isNull);
      expect(failed.error, contains('设置 → AI 服务'));

      h.gateway.calls.clear();
      h.gateway.failNext(
        'openAgentConversation',
        const BridgeFailure(code: 'AGENT_SESSION_NOT_FOUND', message: '会话不存在'),
      );
      await expectLater(
        h.session.open('c2', mode: AgentOpenMode.fresh),
        throwsA(isA<TeaAppError>()),
      );
      expect(h.gateway.callsOf('openAgentConversation').length, 1);
    });

    test('ensureOpen 在实例未变且权限一致时跳过；Host 换实例后重新打开', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.add(summaryOf('c1'));
      h.gateway.views['c1'] = viewOf('c1');
      await h.session.ensureHost();
      await h.session.open('c1');
      h.gateway.calls.clear();
      await h.session.ensureOpen('c1');
      expect(h.gateway.callsOf('openAgentConversation'), isEmpty);

      h.gateway.hostStatus = const AgentHostStatus(
        hostInstanceId: 'host-2',
        protocolVersion: 1,
        sdkVersion: 'test',
        recoveredStrandedHost: false,
        modelNetworkEnabled: true,
      );
      await h.session.ensureHost(recover: true);
      expect(h.sessionState.host.instanceId, 'host-2');
      expect(h.sessionState.runtimeOf('c1').openedOn, isNull);
      await h.session.ensureOpen('c1');
      expect(h.gateway.callsOf('openAgentConversation').length, 1);
      expect(
        h.gateway.lastCallOf('openAgentConversation')!.args['mode'],
        'resume',
      );
      expect(h.sessionState.runtimeOf('c1').openedOn, 'host-2');
    });
  });

  group('发送门与精确停止', () {
    Future<AssistantHarness> withOpenConversation({
      String ref = 'c1',
      FakeBridgeClient? bridge,
    }) async {
      final AssistantHarness h = await createAssistantHarness(bridge: bridge);
      h.listen();
      h.gateway.conversations.add(summaryOf(ref));
      h.gateway.views[ref] = viewOf(ref);
      await h.session.ensureHost();
      await h.session.open(ref);
      h.gateway.calls.clear();
      return h;
    }

    test('发送单飞：在途期间第二次发送被拒绝且不调用网关 send', () async {
      final AssistantHarness h = await withOpenConversation();
      h.gateway.views['c2'] = viewOf('c2');
      final Completer<void> gate = h.gateway.holdNext('sendAgentMessage');
      final Future<void> first = h.session.send('c1', '第一轮');
      expect(h.sessionState.hostSendInFlight?.conversationRef, 'c1');
      expect(h.sessionState.hostRunBusy, isTrue);
      final Future<void> second = h.session.send('c2', '第二轮');
      await expectLater(
        second,
        throwsA(
          isA<TeaAppError>()
              .having((TeaAppError e) => e.code, 'code', TeaErrorCodes.conflict)
              .having((TeaAppError e) => e.message, 'message', agentBusyMessage),
        ),
      );
      await flushAssistantEvents(4);
      expect(h.gateway.callsOf('sendAgentMessage').length, 1);
      expect(h.gateway.callsOf('sendAgentMessage').single.args['text'], '第一轮');
      gate.complete();
      await first;
      expect(h.sessionState.hostSendInFlight, isNull);
      final ConversationRuntime runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.status, AgentRuntimeStatus.streaming);
      expect(runtime.activeRunId, 'run-1');
      expect(runtime.messages.length, 2);
      expect(runtime.messages[0].text, '第一轮');
      expect(runtime.messages[1].status, AgentMessageStatus.streaming);
      expect(h.sessionState.runtimeOf('c2').error, agentBusyMessage);
    });

    test('ensureOpen 失败释放发送门、保留可读错误且未调用 send', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.add(summaryOf('c1'));
      h.gateway.views['c1'] = viewOf('c1');
      await h.session.ensureHost();
      h.gateway.calls.clear();
      h.gateway.failNext(
        'openAgentConversation',
        const BridgeFailure(code: 'AGENT_SERVICE_UNBOUND', message: '未绑定'),
      );
      await expectLater(
        h.session.send('c1', '你好'),
        throwsA(
          isA<TeaAppError>().having(
            (TeaAppError e) => e.code,
            'code',
            'AGENT_SERVICE_UNBOUND',
          ),
        ),
      );
      expect(h.sessionState.hostSendInFlight, isNull);
      expect(h.sessionState.hostRunBusy, isFalse);
      expect(h.gateway.callsOf('sendAgentMessage'), isEmpty);
      expect(h.gateway.callsOf('openAgentConversation').length, 1);
      final ConversationRuntime runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.error, contains('设置 → AI 服务'));
      expect(runtime.status, AgentRuntimeStatus.idle);
      expect(runtime.messages, isEmpty);
    });

    test('send 网关失败：释放门、runtime.error 为可读文案、不追加占位消息', () async {
      final AssistantHarness h = await withOpenConversation();
      h.gateway.failNext(
        'sendAgentMessage',
        const BridgeFailure(code: 'SERVICE_UNAVAILABLE', message: '服务挂了'),
      );
      await expectLater(
        h.session.send('c1', '你好'),
        throwsA(
          isA<TeaAppError>()
              .having((TeaAppError e) => e.code, 'code', 'SERVICE_UNAVAILABLE')
              .having(
                (TeaAppError e) => e.message,
                'message',
                agentErrorMessages['SERVICE_UNAVAILABLE'],
              ),
        ),
      );
      expect(h.sessionState.hostSendInFlight, isNull);
      final ConversationRuntime runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.error, agentErrorMessages['SERVICE_UNAVAILABLE']);
      expect(runtime.activeRunId, isNull);
      expect(runtime.status, AgentRuntimeStatus.ready);
      expect(runtime.messages, isEmpty);
    });

    test('OUTCOME_UNKNOWN 保留 runId/unknown、record anomaly、禁止新发并用精确 cancel 释放', () async {
      final AssistantHarness h = await withOpenConversation();
      h.gateway.dispatchQueue.add(
        const AgentRunDispatch(runId: 'run-u', state: AgentRunDispatchState.outcomeUnknown),
      );
      await h.session.send('c1', '核对这批素材');
      expect(h.sessionState.hostSendInFlight, isNull);
      ConversationRuntime runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.status, AgentRuntimeStatus.unknown);
      expect(runtime.activeRunId, 'run-u');
      expect(runtime.messages.length, 1);
      expect(runtime.messages.single.text, '核对这批素材');
      expect(runtime.messages.single.isUser, isTrue);
      final List<AgentAnomaly> anomalies = h.sessionState
          .anomaliesForConversation('c1');
      expect(anomalies.length, 1);
      expect(anomalies.single.code, 'OUTCOME_UNKNOWN');
      expect(anomalies.single.message, agentOutcomeUnknownAnomalyMessage);
      expect(h.sessionState.hostRunBusy, isTrue);

      await expectLater(
        h.session.send('c1', '重放会危险'),
        throwsA(
          isA<TeaAppError>().having(
            (TeaAppError e) => e.message,
            'message',
            agentBusyMessage,
          ),
        ),
      );
      expect(h.gateway.callsOf('sendAgentMessage').length, 1);
      expect(h.gateway.callsOf('openAgentConversation'), isEmpty);

      final Future<void> stopping = h.session.stop('c1');
      expect(h.sessionState.runtimeOf('c1').stoppingRunId, 'run-u');
      await stopping;
      expect(h.gateway.callsOf('cancelAgentRun').single.args['runId'], 'run-u');
      expect(
        h.gateway
            .methods()
            .where((String m) => m.contains('Operation'))
            .toList(),
        isEmpty,
      );
      runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.activeRunId, isNull);
      expect(runtime.stoppingRunId, isNull);
      expect(runtime.status, AgentRuntimeStatus.ready);
      expect(runtime.finishedRuns['run-u'], AgentMessageStatus.aborted);
      expect(h.sessionState.hostRunBusy, isFalse);

      h.gateway.calls.clear();
      await h.session.send('c1', '核对后可重发');
      runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.status, AgentRuntimeStatus.streaming);
      expect(runtime.activeRunId, 'run-2');
      expect(h.gateway.callsOf('sendAgentMessage').length, 1);
    });

    test('cancel 返回其他错误时保留活动 run 与不抛错的重试路径', () async {
      final AssistantHarness h = await withOpenConversation();
      await h.session.send('c1', '开始');
      h.gateway.calls.clear();
      h.gateway.failNext(
        'cancelAgentRun',
        const BridgeFailure(code: 'AGENT_CONVERSATION_NOT_OPEN', message: '取消不了'),
      );
      await expectLater(
        h.session.stop('c1'),
        throwsA(
          isA<TeaAppError>().having(
            (TeaAppError e) => e.code,
            'code',
            'AGENT_CONVERSATION_NOT_OPEN',
          ),
        ),
      );
      ConversationRuntime runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.activeRunId, 'run-1');
      expect(runtime.status, AgentRuntimeStatus.streaming);
      expect(runtime.stoppingRunId, isNull);
      expect(runtime.error, '取消不了');
      expect(h.sessionState.hostRunBusy, isTrue);

      await h.session.stop('c1');
      runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.activeRunId, isNull);
      expect(runtime.status, AgentRuntimeStatus.ready);
      expect(runtime.finishedRuns['run-1'], AgentMessageStatus.aborted);
      expect(h.gateway.callsOf('cancelAgentRun').length, 2);
      expect(h.gateway.callsOf('cancelAgentRun').last.args['runId'], 'run-1');
    });

    test('run 已消失（RUN_MISMATCH / CONFLICT 特定文案）也释放本地门', () async {
      final AssistantHarness h = await withOpenConversation();
      await h.session.send('c1', '第一');
      h.gateway.failNext(
        'cancelAgentRun',
        const BridgeFailure(code: 'RUN_MISMATCH', message: '运行已结束'),
      );
      await h.session.stop('c1');
      ConversationRuntime runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.activeRunId, isNull);
      expect(runtime.status, AgentRuntimeStatus.ready);
      expect(runtime.finishedRuns['run-1'], AgentMessageStatus.aborted);
      expect(h.sessionState.hostRunBusy, isFalse);

      await h.session.send('c1', '第二');
      h.gateway.failNext(
        'cancelAgentRun',
        const BridgeFailure(code: 'CONFLICT', message: '运行已结束或引用不匹配'),
      );
      await h.session.stop('c1');
      runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.activeRunId, isNull);
      expect(runtime.finishedRuns['run-2'], AgentMessageStatus.aborted);
      expect(runtime.status, AgentRuntimeStatus.ready);
    });

    test('ACK 在途时 forget 不重建 runtime、清掉该会话发送门', () async {
      final AssistantHarness h = await withOpenConversation();
      final Completer<void> gate = h.gateway.holdNext('sendAgentMessage');
      final Future<void> sending = h.session.send('c1', '在途');
      await flushAssistantEvents(4);
      expect(h.sessionState.hostSendInFlight, isNotNull);
      h.session.forget('c1');
      expect(h.sessionState.runtimes.containsKey('c1'), isFalse);
      expect(h.sessionState.hostSendInFlight, isNull);
      gate.complete();
      await sending;
      expect(h.sessionState.runtimes.containsKey('c1'), isFalse);
      expect(h.sessionState.hostSendInFlight, isNull);
    });

    test('setPermission：忙时拒绝；空闲时写内存并 close→open(resume) 且保留消息/序号/终态', () async {
      final AssistantHarness h = await withOpenConversation();
      await h.session.send('c1', '先问一句');
      h.emitDelta(conversationId: 'c1', sequence: 1, text: '回答');
      await flushAssistantEvents();
      await expectLater(
        h.session.setPermission('c1', AgentPermission.full),
        throwsA(
          isA<TeaAppError>()
              .having((TeaAppError e) => e.code, 'code', TeaErrorCodes.conflict)
              .having(
                (TeaAppError e) => e.message,
                'message',
                agentPermissionBusyMessage,
              ),
        ),
      );
      expect(h.sessionState.permissionOf('c1'), AgentPermission.standard);
      expect(h.gateway.callsOf('closeAgentConversation'), isEmpty);

      await h.session.stop('c1');
      h.gateway.calls.clear();
      final ConversationRuntime before = h.sessionState.runtimeOf('c1');
      await h.session.setPermission('c1', AgentPermission.full);
      expect(h.sessionState.permissionOf('c1'), AgentPermission.full);
      final ConversationRuntime after = h.sessionState.runtimeOf('c1');
      expect(after.openedPermission, AgentPermission.full);
      expect(after.openedOn, 'host-1');
      expect(h.gateway.callsOf('closeAgentConversation').length, 1);
      final List<AssistantCall> opens = h.gateway.callsOf('openAgentConversation');
      expect(opens.length, 1);
      expect(opens.single.args['mode'], 'resume');
      expect(opens.single.args['permission'], 'full');
      expect(after.messages.length, before.messages.length);
      expect(after.lastSequence['host-1|run-1'], 1);
      expect(after.finishedRuns['run-1'], AgentMessageStatus.aborted);
    });

    test('setPermission：未打开的会话只改内存不发 Host 命令；同档位 no-op', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      await h.session.ensureHost();
      h.gateway.calls.clear();
      await h.session.setPermission('c1', AgentPermission.read);
      expect(h.sessionState.permissionOf('c1'), AgentPermission.read);
      expect(h.gateway.calls, isEmpty);
      await h.session.setPermission('c1', AgentPermission.read);
      expect(h.gateway.calls, isEmpty);
    });
  });

  group('hydrate', () {
    test('外层失败记录 hydrateError 且保留已有计划/任务绑定；重试成功清除', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.add(summaryOf('c1'));
      h.gateway.views['c1'] = viewOf(
        'c1',
        links: const <ConversationLink>[
          ConversationLink(kind: 'operation', reference: 'op-1'),
          ConversationLink(kind: 'selection', reference: 'sel-1'),
        ],
      );
      h.gateway.works['c1'] = ConversationWork(
        plans: <PlanPreview>[planOf('p1')],
        operations: <OperationSnapshot>[operationOf('op-1')],
      );
      await h.session.ensureHost();
      await h.session.open('c1');
      expect(h.sessionState.plans.containsKey('p1'), isTrue);
      expect(h.sessionState.operations.containsKey('op-1'), isTrue);
      expect(h.sessionState.linkedSelectionRefsOf('c1'), <String>['sel-1']);

      h.gateway.failNext(
        'getConversation',
        const BridgeFailure(code: 'INTERNAL', message: '视图读取失败'),
      );
      await h.session.hydrate('c1'); // 不抛出
      ConversationRuntime runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.hydrateError, contains('视图读取失败'));
      expect(h.sessionState.plans.containsKey('p1'), isTrue);
      expect(h.sessionState.operations.containsKey('op-1'), isTrue);
      expect(h.sessionState.linkedPlanIdsOf('c1'), <String>['p1']);
      expect(h.sessionState.linkedOperationIdsOf('c1'), <String>['op-1']);
      expect(h.sessionState.linkedSelectionRefsOf('c1'), <String>['sel-1']);

      await h.session.hydrate('c1');
      runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.hydrateError, isNull);
      expect(h.sessionState.plans.containsKey('p1'), isTrue);
    });

    test('GET operation 失败保留已加载卡片并记 hydrateError，重试成功清除', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.add(summaryOf('c1'));
      h.gateway.views['c1'] = viewOf(
        'c1',
        links: const <ConversationLink>[
          ConversationLink(kind: 'operation', reference: 'op-2'),
        ],
      );
      h.gateway.works['c1'] = ConversationWork(
        plans: <PlanPreview>[planOf('p1')],
        operations: <OperationSnapshot>[operationOf('op-1')],
      );
      await h.session.ensureHost();
      h.gateway.failNext(
        'getOperation',
        const BridgeFailure(code: 'NOT_FOUND', message: '取任务失败'),
      );
      await h.session.open('c1');
      ConversationRuntime runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.hydrateError, contains('读取任务 op-2 失败：取任务失败'));
      expect(h.sessionState.operations.containsKey('op-1'), isTrue);
      expect(h.sessionState.operations.containsKey('op-2'), isFalse);
      expect(h.sessionState.plans.containsKey('p1'), isTrue);
      expect(
        h.sessionState.linkedOperationIdsOf('c1'),
        <String>['op-1', 'op-2'],
      );

      h.gateway.operations['op-2'] = operationOf('op-2');
      await h.session.hydrate('c1');
      runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.hydrateError, isNull);
      expect(h.sessionState.operations.containsKey('op-2'), isTrue);
      expect(h.sessionState.operations.containsKey('op-1'), isTrue);
    });

    test('历史投影：流式/有活动 run 不覆盖，空历史不清空，非流式非空才覆盖', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.add(summaryOf('c1'));
      h.gateway.views['c1'] = viewOf('c1');
      h.gateway.histories['c1'] = const <AgentHistoryMessage>[
        AgentHistoryMessage(
          id: 'h1',
          role: AgentMessageRole.user,
          text: '历史问题',
        ),
        AgentHistoryMessage(
          id: 'h2',
          role: AgentMessageRole.assistant,
          text: '历史回答',
          stopReason: 'stop',
        ),
      ];
      await h.session.ensureHost();
      await h.session.open('c1');
      ConversationRuntime runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.messages.map((AgentMessage m) => m.id).toList(), <String>['h1', 'h2']);
      expect(runtime.messages[1].runId, 'history');
      expect(runtime.messages[1].status, AgentMessageStatus.complete);
      expect(runtime.messages[1].stopReason, 'stop');

      await h.session.send('c1', '当前轮');
      runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.status, AgentRuntimeStatus.streaming);
      final int streamingCount = runtime.messages.length;
      h.gateway.histories['c1'] = const <AgentHistoryMessage>[
        AgentHistoryMessage(id: 'other', role: AgentMessageRole.user, text: '别的历史'),
      ];
      await h.session.hydrate('c1');
      runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.messages.length, streamingCount);
      expect(
        runtime.messages.any((AgentMessage m) => m.id == 'other'),
        isFalse,
      );

      h.gateway.histories['c1'] = const <AgentHistoryMessage>[];
      h.emitDelta(conversationId: 'c1', sequence: 1, text: '当前回答');
      h.emitSettled(conversationId: 'c1', sequence: 2);
      await flushAssistantEvents(12);
      runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.status, AgentRuntimeStatus.ready);
      expect(runtime.messages.length, streamingCount);
      expect(
        runtime.messages
            .where((AgentMessage m) => m.runId == 'run-1')
            .map((AgentMessage m) => m.text)
            .toList(),
        contains('当前回答'),
      );

      h.gateway.histories['c1'] = const <AgentHistoryMessage>[
        AgentHistoryMessage(
          id: 'final',
          role: AgentMessageRole.assistant,
          text: '最终历史',
        ),
      ];
      await h.session.hydrate('c1');
      runtime = h.sessionState.runtimeOf('c1');
      expect(runtime.messages.length, 1);
      expect(runtime.messages.single.id, 'final');
    });

    test('历史 SESSION_NOT_FOUND 视为空；其他历史错误记入 hydrateError 不清卡片', () async {
      final AssistantHarness notFound = await createAssistantHarness();
      notFound.listen();
      notFound.gateway.conversations.add(summaryOf('c1'));
      notFound.gateway.views['c1'] = viewOf('c1');
      notFound.gateway.failNext(
        'agentHostConversationHistory',
        const BridgeFailure(code: 'AGENT_SESSION_NOT_FOUND', message: '无历史'),
      );
      await notFound.session.ensureHost();
      await notFound.session.open('c1');
      expect(notFound.sessionState.runtimeOf('c1').hydrateError, isNull);

      final AssistantHarness broken = await createAssistantHarness();
      broken.listen();
      broken.gateway.conversations.add(summaryOf('c1'));
      broken.gateway.views['c1'] = viewOf('c1');
      broken.gateway.works['c1'] = ConversationWork(
        plans: <PlanPreview>[planOf('p1')],
        operations: <OperationSnapshot>[operationOf('op-1')],
      );
      broken.gateway.failNext(
        'agentHostConversationHistory',
        const BridgeFailure(code: 'INTERNAL', message: '历史坏了'),
      );
      await broken.session.ensureHost();
      await broken.session.open('c1');
      final ConversationRuntime runtime = broken.sessionState.runtimeOf('c1');
      expect(runtime.hydrateError, contains('回读会话历史失败：历史坏了'));
      expect(broken.sessionState.plans.containsKey('p1'), isTrue);
      expect(broken.sessionState.operations.containsKey('op-1'), isTrue);
    });
  });

  group('计划与任务动作', () {
    Future<AssistantHarness> hydrated({
      String reviewStatus = 'pending',
      String operationState = 'running',
    }) async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.add(summaryOf('c1'));
      h.gateway.views['c1'] = viewOf(
        'c1',
        links: const <ConversationLink>[
          ConversationLink(kind: 'selection', reference: 'sel-1'),
        ],
      );
      h.gateway.works['c1'] = ConversationWork(
        plans: <PlanPreview>[planOf('p1', reviewStatus: reviewStatus)],
        operations: <OperationSnapshot>[
          operationOf(
            'op-1',
            state: operationState,
            canCancel: operationState == 'running',
            canResume: operationState == 'outcome_unknown',
          ),
        ],
      );
      await h.session.ensureHost();
      await h.session.open('c1');
      h.gateway.calls.clear();
      return h;
    }

    test('会话绑定列出 plans/operations/selections', () async {
      final AssistantHarness h = await hydrated();
      expect(h.sessionState.linkedPlanIdsOf('c1'), <String>['p1']);
      expect(h.sessionState.linkedOperationIdsOf('c1'), <String>['op-1']);
      expect(h.sessionState.linkedSelectionRefsOf('c1'), <String>['sel-1']);
      expect(h.sessionState.plansForConversation('c1').single.planId, 'p1');
      expect(
        h.sessionState.operationsForConversation('c1').single.operationId,
        'op-1',
      );
      expect(h.sessionState.linkedPlanIdsOf('missing'), isEmpty);
      expect(h.sessionState.anomaliesForConversation('c1'), isEmpty);
    });

    test('approve/reject 非乐观：失败保留原状态且不 hydrate，成功按 linkedPlans 触发 hydrate', () async {
      final AssistantHarness h = await hydrated();
      h.gateway.failNext(
        'approvePlan',
        const BridgeFailure(code: 'PLAN_CHANGED', message: '计划范围已改变'),
      );
      await expectLater(
        h.session.approvePlanCard('p1', 'review-1'),
        throwsA(
          isA<TeaAppError>()
              .having((TeaAppError e) => e.code, 'code', 'PLAN_CHANGED')
              .having((TeaAppError e) => e.message, 'message', '计划范围已改变'),
        ),
      );
      expect(h.sessionState.plans['p1']!.reviewStatus, 'pending');
      expect(h.gateway.callsOf('getConversation'), isEmpty);

      h.gateway.works['c1'] = ConversationWork(
        plans: <PlanPreview>[planOf('p1', reviewStatus: 'approved')],
        operations: <OperationSnapshot>[operationOf('op-1')],
      );
      final ApprovalResult approved = await h.session.approvePlanCard(
        'p1',
        'review-1',
      );
      expect(approved.reviewStatus, 'approved');
      expect(h.gateway.callsOf('approvePlan').last.args['planId'], 'p1');
      expect(h.gateway.callsOf('approvePlan').last.args['reviewRef'], 'review-1');
      expect(h.gateway.callsOf('getConversation').length, 1);
      expect(h.sessionState.plans['p1']!.reviewStatus, 'approved');

      h.gateway.calls.clear();
      h.gateway.works['c1'] = ConversationWork(
        plans: <PlanPreview>[planOf('p1', reviewStatus: 'invalidated')],
        operations: <OperationSnapshot>[operationOf('op-1')],
      );
      final ApprovalResult rejected = await h.session.rejectPlanCard(
        'p1',
        'review-1',
      );
      expect(rejected.reviewStatus, 'invalidated');
      expect(h.gateway.callsOf('rejectPlan').single.args['planId'], 'p1');
      expect(h.gateway.callsOf('getConversation').length, 1);
      expect(h.sessionState.plans['p1']!.reviewStatus, 'invalidated');
    });

    test('cancel/start 委托网关并写回快照；失败保留旧快照', () async {
      final AssistantHarness h = await hydrated();
      h.gateway.operationResults['cancelOperation:op-1'] = operationOf(
        'op-1',
        state: 'cancelled',
        canCancel: false,
      );
      await h.session.cancelOperationCard('op-1');
      expect(h.gateway.callsOf('cancelOperation').single.args['operationRef'], 'op-1');
      expect(h.sessionState.operations['op-1']!.state, 'cancelled');
      expect(h.sessionState.operations['op-1']!.canCancel, isFalse);

      h.gateway.failNext(
        'cancelOperation',
        const BridgeFailure(code: 'INTERNAL', message: '取消失败'),
      );
      await expectLater(
        h.session.cancelOperationCard('op-1'),
        throwsA(isA<TeaAppError>()),
      );
      expect(h.sessionState.operations['op-1']!.state, 'cancelled');

      h.gateway.operationResults['startOperation:op-1'] = operationOf(
        'op-1',
        state: 'queued',
        canCancel: true,
      );
      await h.session.startOperationCard('op-1');
      expect(h.gateway.callsOf('startOperation').single.args['operationRef'], 'op-1');
      expect(h.sessionState.operations['op-1']!.state, 'queued');
    });

    test('resume outcome_unknown 只调 resumeOperation，不本地重放也不调 start/send/open', () async {
      final AssistantHarness h = await hydrated(
        operationState: 'outcome_unknown',
      );
      expect(h.sessionState.operations['op-1']!.isOutcomeUnknown, isTrue);
      h.gateway.operationResults['resumeOperation:op-1'] = operationOf(
        'op-1',
        state: 'running',
        canResume: false,
      );
      final int hydrateCallsBefore = h.gateway.callsOf('getConversation').length;
      final int messagesBefore = h.sessionState.runtimeOf('c1').messages.length;
      await h.session.resumeOperationCard('op-1');
      expect(h.gateway.callsOf('resumeOperation').single.args['operationRef'], 'op-1');
      expect(h.gateway.callsOf('startOperation'), isEmpty);
      expect(h.gateway.callsOf('sendAgentMessage'), isEmpty);
      expect(h.gateway.callsOf('openAgentConversation'), isEmpty);
      expect(h.gateway.callsOf('agentHostStart'), isEmpty);
      expect(h.gateway.callsOf('getConversation').length, hydrateCallsBefore);
      expect(h.sessionState.operations['op-1']!.state, 'running');
      expect(h.sessionState.runtimeOf('c1').messages.length, messagesBefore);
    });
  });

  group('非 Windows 与订阅生命周期', () {
    test('agentHost=false 时 ensureHost/open/send/stop 全部显式拒绝且无 Host 网关调用', () async {
      final AssistantHarness h = await createAssistantHarness(
        bridge: unsupportedHostBridge(),
      );
      h.listen();
      h.gateway.views['c1'] = viewOf('c1');

      await expectLater(
        h.session.ensureHost(),
        throwsA(
          isA<TeaAppError>()
              .having((TeaAppError e) => e.code, 'code', 'AGENT_HOST_UNAVAILABLE')
              .having(
                (TeaAppError e) => e.message,
                'message',
                agentHostUnsupportedMessage,
              ),
        ),
      );
      expect(h.sessionState.host.state, AgentHostState.unavailable);
      expect(h.sessionState.host.error, agentHostUnsupportedMessage);

      await expectLater(
        h.session.open('c1'),
        throwsA(
          isA<TeaAppError>().having(
            (TeaAppError e) => e.code,
            'code',
            'AGENT_HOST_UNAVAILABLE',
          ),
        ),
      );
      expect(h.sessionState.runtimeOf('c1').error, agentHostUnsupportedMessage);
      expect(h.sessionState.runtimeOf('c1').status, AgentRuntimeStatus.idle);

      await expectLater(
        h.session.send('c1', '不该发出去'),
        throwsA(
          isA<TeaAppError>().having(
            (TeaAppError e) => e.code,
            'code',
            'AGENT_HOST_UNAVAILABLE',
          ),
        ),
      );
      await expectLater(
        h.session.stop('c1'),
        throwsA(
          isA<TeaAppError>().having(
            (TeaAppError e) => e.code,
            'code',
            'AGENT_HOST_UNAVAILABLE',
          ),
        ),
      );
      await h.session.hydrate('c1');
      await h.session.close('c1');
      expect(h.gateway.methods(), isEmpty);
    });

    test('事件订阅只建立一次，dispose 后取消桥接订阅', () async {
      final FakeBridgeClient bridge = FakeBridgeClient();
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      final ProviderContainer container = ProviderContainer(
        retry: (_, _) => null,
        overrides: <Override>[
          bridgeClientProvider.overrideWithValue(bridge),
          assistantGatewayProvider.overrideWithValue(gateway),
          assistantRetryDelayProvider.overrideWithValue(Duration.zero),
        ],
      );
      addTearDown(bridge.disposeEventStreams);
      await container.read(platformCapabilitiesProvider.future);
      final AssistantSessionNotifier first = container.read(
        assistantSessionProvider.notifier,
      );
      final AssistantSessionNotifier second = container.read(
        assistantSessionProvider.notifier,
      );
      expect(identical(first, second), isTrue);
      expect(bridge.watchEventsCalls, 1);
      container.dispose();
      await flushAssistantEvents();
      expect(bridge.eventSubscriptionCancelCalls, greaterThanOrEqualTo(1));
    });
  });
}
