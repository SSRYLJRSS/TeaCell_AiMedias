import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/contracts/platform_capabilities.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart'
    show bridgeClientProvider;
import 'package:teacell_ai_media_manager/core/state/platform_capabilities_provider.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_conversations_notifier.dart'
    show conversationActionErrorText;
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_gateway.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_providers.dart';

import '../../../helpers/fake_bridge_client.dart';
import 'assistant_test_support.dart';

class _CustomCapsNotifier extends PlatformCapabilitiesNotifier {
  _CustomCapsNotifier(this.result);

  final Future<PlatformCapabilities> result;

  @override
  Future<PlatformCapabilities> build() => result;
}

Future<void> _flush() async {
  for (int i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  group('assistantGatewayProvider 与可用性', () {
    test('未注入 BridgeClientAdapter 时返回 Unavailable，调用抛清晰 UNSUPPORTED', () async {
      final ProviderContainer container = ProviderContainer(
        retry: (_, _) => null,
        overrides: <Override>[
          bridgeClientProvider.overrideWithValue(FakeBridgeClient()),
        ],
      );
      addTearDown(container.dispose);
      final AssistantGateway gateway = container.read(assistantGatewayProvider);
      expect(gateway, isA<UnavailableAssistantGateway>());
      await expectLater(
        gateway.listConversations(),
        throwsA(
          isA<BridgeFailure>()
              .having((BridgeFailure e) => e.code, 'code', TeaErrorCodes.unsupported)
              .having(
                (BridgeFailure e) => e.message,
                'message',
                contains('未提供助手桥接'),
              ),
        ),
      );
      await expectLater(
        gateway.sendAgentMessage('c1', 'hi'),
        throwsA(isA<BridgeFailure>()),
      );
      await expectLater(
        gateway.approvePlan('p1', 'r1'),
        throwsA(isA<BridgeFailure>()),
      );
    });

    test('平台能力决定可用性：Windows 可用、Linux 显式不支持', () async {
      final ProviderContainer windows = ProviderContainer(
        retry: (_, _) => null,
        overrides: <Override>[
          bridgeClientProvider.overrideWithValue(FakeBridgeClient()),
        ],
      );
      addTearDown(windows.dispose);
      await windows.read(platformCapabilitiesProvider.future);
      expect(
        windows.read(agentHostAvailabilityProvider),
        AgentHostAvailability.available,
      );

      final ProviderContainer linux = ProviderContainer(
        retry: (_, _) => null,
        overrides: <Override>[
          bridgeClientProvider.overrideWithValue(unsupportedHostBridge()),
        ],
      );
      addTearDown(linux.dispose);
      await linux.read(platformCapabilitiesProvider.future);
      expect(
        linux.read(agentHostAvailabilityProvider),
        AgentHostAvailability.unsupported,
      );
    });

    test('能力加载中为 loading，失败按不支持处理且绝不假装可用', () async {
      final Completer<PlatformCapabilities> pending =
          Completer<PlatformCapabilities>();
      final ProviderContainer loading = ProviderContainer(
        retry: (_, _) => null,
        overrides: <Override>[
          bridgeClientProvider.overrideWithValue(FakeBridgeClient()),
          platformCapabilitiesProvider.overrideWith(
            () => _CustomCapsNotifier(pending.future),
          ),
        ],
      );
      addTearDown(loading.dispose);
      loading.listen<AgentHostAvailability>(
        agentHostAvailabilityProvider,
        (_, _) {},
      );
      expect(
        loading.read(agentHostAvailabilityProvider),
        AgentHostAvailability.loading,
      );
      pending.complete(
        PlatformCapabilities.fromBridgeJson(
          Map<String, dynamic>.from(
            FakeBridgeClient.defaultPlatformCapabilities(),
          ),
        ),
      );
      await _flush();
      expect(
        loading.read(agentHostAvailabilityProvider),
        AgentHostAvailability.available,
      );

      final ProviderContainer failing = ProviderContainer(
        retry: (_, _) => null,
        overrides: <Override>[
          bridgeClientProvider.overrideWithValue(FakeBridgeClient()),
          platformCapabilitiesProvider.overrideWith(
            () => _CustomCapsNotifier(
              Future<PlatformCapabilities>.error(
                assistantError('UNSUPPORTED', '能力未知'),
              ),
            ),
          ),
        ],
      );
      addTearDown(failing.dispose);
      failing.listen<AgentHostAvailability>(
        agentHostAvailabilityProvider,
        (_, _) {},
      );
      await _flush();
      expect(
        failing.read(agentHostAvailabilityProvider),
        AgentHostAvailability.unsupported,
      );
    });
  });

  group('网关语义与参数形状（经假网关记录）', () {
    test('open 传 mode wire 与 permission wire；send 传 trim 后文本并记录 cancel runId', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.add(summaryOf('conv-1'));
      h.gateway.views['conv-1'] = viewOf('conv-1');
      await h.session.ensureHost();
      expect(
        h.gateway.lastCallOf('agentHostStart')!.args['recoverStrandedHost'],
        isFalse,
      );
      await h.session.open('conv-1', mode: AgentOpenMode.fresh);
      final AssistantCall open = h.gateway.lastCallOf('openAgentConversation')!;
      expect(open.args['conversationRef'], 'conv-1');
      expect(open.args['mode'], 'new');
      expect(open.args['permission'], 'standard');

      await h.session.open('conv-1');
      expect(h.gateway.lastCallOf('openAgentConversation')!.args['mode'], 'resume');

      await h.session.send('conv-1', '  你好，导出素材  ');
      final AssistantCall send = h.gateway.lastCallOf('sendAgentMessage')!;
      expect(send.args['conversationRef'], 'conv-1');
      expect(send.args['text'], '你好，导出素材');
      expect(send.args['thinkingLevel'], isNull);

      await h.session.stop('conv-1');
      final AssistantCall cancel = h.gateway.lastCallOf('cancelAgentRun')!;
      expect(cancel.args['conversationRef'], 'conv-1');
      expect(cancel.args['runId'], 'run-1');
      expect(
        h.gateway
            .methods()
            .where((String m) => m.contains('Operation'))
            .toList(),
        isEmpty,
      );
    });

    test('recoverHost 显式传 recoverStrandedHost=true；普通启动为 false', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      await h.session.ensureHost();
      expect(
        h.gateway.callsOf('agentHostStart').single.args['recoverStrandedHost'],
        isFalse,
      );
      await h.session.recoverHost();
      final List<AssistantCall> starts = h.gateway.callsOf('agentHostStart');
      expect(starts.length, 2);
      expect(starts.last.args['recoverStrandedHost'], isTrue);
    });

    test('计划批准/拒绝直接传 planId 与 reviewRef，不在本地乐观改状态', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      final ApprovalResult approved = await h.session.approvePlanCard(
        'plan-1',
        'review-1',
      );
      expect(approved.reviewStatus, 'approved');
      final AssistantCall approveCall = h.gateway
          .callsOf('approvePlan')
          .single;
      expect(approveCall.args['planId'], 'plan-1');
      expect(approveCall.args['reviewRef'], 'review-1');

      final ApprovalResult rejected = await h.session.rejectPlanCard(
        'plan-2',
        'review-2',
      );
      expect(rejected.reviewStatus, 'invalidated');
      final AssistantCall rejectCall = h.gateway.callsOf('rejectPlan').single;
      expect(rejectCall.args['planId'], 'plan-2');
      expect(rejectCall.args['reviewRef'], 'review-2');
      expect(h.sessionState.plans, isEmpty);
    });

    test('listPendingPlans / getOperation 通过网关读取后交给调用方', () async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.pendingPlans.add(planOf('plan-pending'));
      gateway.operations['op-1'] = operationOf('op-1', state: 'outcome_unknown');
      final List<PlanPreview> pending = await gateway.listPendingPlans();
      expect(pending.single.planId, 'plan-pending');
      final OperationSnapshot snapshot = await gateway.getOperation('op-1');
      expect(snapshot.isOutcomeUnknown, isTrue);
      expect(gateway.callsOf('listPendingPlans').single.method, 'listPendingPlans');
      expect(gateway.callsOf('getOperation').single.args['operationRef'], 'op-1');
    });
  });

  test('conversationActionErrorText 只按 RESOURCE_CONFLICT 给固定中文', () {
    expect(
      conversationActionErrorText(assistantError('RESOURCE_CONFLICT', '原文')),
      agentDeleteConflictMessage,
    );
    expect(
      conversationActionErrorText(assistantError('CONFLICT', '别的冲突')),
      '别的冲突',
    );
    expect(
      conversationActionErrorText(assistantError('INTERNAL', '内部错误')),
      '内部错误',
    );
    expect(conversationActionErrorText(StateError('boom')), contains('boom'));
  });
}
