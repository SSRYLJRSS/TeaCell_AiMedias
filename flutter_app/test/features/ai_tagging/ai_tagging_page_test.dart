import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_button.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_switch.dart';
import 'package:teacell_ai_media_manager/features/ai_tagging/ai_tagging_gateway.dart';
import 'package:teacell_ai_media_manager/features/ai_tagging/ai_tagging_models.dart';
import 'package:teacell_ai_media_manager/features/ai_tagging/ai_tagging_page.dart';

import '../../helpers/fake_bridge_client.dart';
import '../../helpers/pump_tea_app.dart';
import 'ai_tagging_test_support.dart';

class _PageHarness {
  _PageHarness(this.gateway, this.bridge);

  final FakeAiTaggingGateway gateway;
  final FakeBridgeClient bridge;
}

Future<_PageHarness> _pumpPage(
  WidgetTester tester, {
  FakeAiTaggingGateway? gateway,
  FakeBridgeClient? bridge,
  ThemeMode themeMode = ThemeMode.light,
  Size size = TeaTestViewport.standard,
  VoidCallback? onOpenSettings,
  VoidCallback? onOpenLibrary,
  EventBusConfig? busConfig,
  bool settle = true,
}) async {
  final FakeAiTaggingGateway resolvedGateway = gateway ?? sampleGateway();
  final FakeBridgeClient resolvedBridge = bridge ?? FakeBridgeClient();
  await pumpTeaPage(
    tester,
    page: AiTaggingPage(
      onOpenSettings: onOpenSettings,
      onOpenLibrary: onOpenLibrary,
    ),
    bridge: resolvedBridge,
    themeMode: themeMode,
    size: size,
    settle: settle,
    overrides: <Override>[
      aiTaggingGatewayProvider.overrideWithValue(resolvedGateway),
      if (busConfig != null)
        eventBusConfigProvider.overrideWithValue(busConfig),
    ],
  );
  return _PageHarness(resolvedGateway, resolvedBridge);
}

void _emitProgress(
  FakeBridgeClient bridge, {
  required int batchId,
  required int processed,
  required int total,
  int? currentAssetId,
}) {
  bridge.emitEvent(
    EventChannels.aiProgress,
    jsonEncode(<String, Object?>{
      'batchId': batchId,
      'processed': processed,
      'total': total,
      if (currentAssetId != null) 'currentAssetId': currentAssetId,
    }),
  );
}

Future<void> _prepareAndApprove(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('ai-tagging-prepare')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('ai-tagging-approve-plan')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('ai-tagging-approval-confirm')));
  await tester.pumpAndSettle();
}

void main() {
  group('提示与平台能力', () {
    testWidgets('未配置 AI 服务时展示服务设置提示，跳转回调生效且禁止准备计划', (WidgetTester tester) async {
      final gateway = sampleGateway()
        ..connections = <AiConnection>[]
        ..bindings = const AiUsageBindings();
      int openedSettings = 0;
      await _pumpPage(
        tester,
        gateway: gateway,
        onOpenSettings: () => openedSettings += 1,
      );
      expect(find.byKey(const Key('ai-tagging-no-service')), findsOneWidget);
      expect(find.textContaining('尚未配置 AI 服务'), findsOneWidget);
      final TeaButton prepare = tester.widget<TeaButton>(
        find.byKey(const Key('ai-tagging-prepare')),
      );
      expect(prepare.onPressed, isNull);
      await tester.tap(
        find.byKey(const Key('ai-tagging-open-settings-primary')),
      );
      await tester.pump();
      expect(openedSettings, 1);
      expect(gateway.count('prepareBatch'), 0);
      expect(
        find.byKey(const Key('ai-tagging-platform-note')),
        findsOneWidget,
      );
      expect(find.textContaining('托管本机 Ollama'), findsOneWidget);
    });

    testWidgets('已有连接但未绑定打标用途：提示不可用并可选择就绪连接完成绑定', (WidgetTester tester) async {
      final gateway = sampleGateway()
        ..connections = <AiConnection>[
          sampleConnection(id: 'conn-1', name: '服务一'),
          sampleConnection(id: 'conn-2', name: '服务二'),
        ]
        ..bindings = const AiUsageBindings();
      await _pumpPage(tester, gateway: gateway);
      expect(find.byKey(const Key('ai-tagging-no-service')), findsOneWidget);
      expect(find.textContaining('尚未为打标用途绑定'), findsOneWidget);
      expect(
        find.byKey(const Key('ai-tagging-connection-conn-2')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('ai-tagging-connection-conn-2')));
      await tester.pumpAndSettle();
      expect(gateway.callsOf('setUsageBinding').single.args, <String, Object?>{
        'usage': 'tagging',
        'connectionId': 'conn-2',
      });
      expect(find.byKey(const Key('ai-tagging-no-service')), findsNothing);
      expect(find.textContaining('服务二 · 在线 · 已就绪'), findsOneWidget);
    });

    testWidgets('已绑定连接凭据缺失时提示不可用原因与恢复入口', (WidgetTester tester) async {
      final gateway = sampleGateway()
        ..connections = <AiConnection>[
          sampleConnection(
            id: 'conn-1',
            credentialStatus: 'missing',
            credentialMessage: 'API Key 未配置',
          ),
        ];
      await _pumpPage(tester, gateway: gateway);
      expect(find.byKey(const Key('ai-tagging-no-service')), findsOneWidget);
      expect(find.textContaining('当前不可用'), findsOneWidget);
      expect(find.textContaining('API Key 未配置'), findsOneWidget);
      final TeaButton prepare = tester.widget<TeaButton>(
        find.byKey(const Key('ai-tagging-prepare')),
      );
      expect(prepare.onPressed, isNull);
    });

    testWidgets('没有可 AI 打标分类时展示无分类提示；分类全部停用展示启用提醒', (WidgetTester tester) async {
      final emptyGateway = sampleGateway()..facets = <TagFacet>[];
      await _pumpPage(tester, gateway: emptyGateway);
      expect(find.byKey(const Key('ai-tagging-no-facets')), findsOneWidget);
      expect(find.textContaining('没有可用于 AI 打标的分类'), findsOneWidget);
      final TeaButton prepare = tester.widget<TeaButton>(
        find.byKey(const Key('ai-tagging-prepare')),
      );
      expect(prepare.onPressed, isNull);

      final inactiveGateway = sampleGateway()
        ..facets = <TagFacet>[
          sampleFacet(key: 'mood', displayName: '氛围', status: 'inactive'),
        ];
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      await _pumpPage(tester, gateway: inactiveGateway);
      expect(
        find.byKey(const Key('ai-tagging-facet-switch-mood')),
        findsOneWidget,
      );
      expect(find.textContaining('尚未启用任何 AI 分类'), findsOneWidget);
      final TeaButton prepareInactive = tester.widget<TeaButton>(
        find.byKey(const Key('ai-tagging-prepare')),
      );
      expect(prepareInactive.onPressed, isNull);
    });

    testWidgets('分类开关成功翻转状态；失败保持开关原值并展示可恢复错误横幅', (WidgetTester tester) async {
      final gateway = sampleGateway();
      await _pumpPage(tester, gateway: gateway);
      await tester.tap(find.byKey(const Key('ai-tagging-facet-switch-mood')));
      await tester.pumpAndSettle();
      expect(gateway.callsOf('setFacetActive').single.args, <String, Object?>{
        'key': 'mood',
        'active': false,
      });
      expect(
        tester
            .widget<TeaSwitch>(
              find.byKey(const Key('ai-tagging-facet-switch-mood')),
            )
            .value,
        isFalse,
      );
    });

    testWidgets('分类开关失败：开关保持原值、错误横幅按码给恢复动作并可刷新清除', (WidgetTester tester) async {
      final gateway = sampleGateway();
      gateway.failOn(
        'setFacetActive',
        const BridgeFailure(
          code: 'CONFLICT',
          message: '分类正在被其他任务使用',
        ),
      );
      await _pumpPage(tester, gateway: gateway);
      await tester.tap(find.byKey(const Key('ai-tagging-facet-switch-mood')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TeaSwitch>(
              find.byKey(const Key('ai-tagging-facet-switch-mood')),
            )
            .value,
        isTrue,
      );
      expect(find.byKey(const Key('ai-tagging-error-banner')), findsOneWidget);
      expect(find.text('操作未完成'), findsOneWidget);
      expect(find.textContaining('冲突'), findsWidgets);
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('ai-tagging-error-action')))
            .label,
        '刷新批次',
      );
      final int batchesBefore = gateway.count('listBatches');
      await tester.tap(find.byKey(const Key('ai-tagging-error-action')));
      await tester.pumpAndSettle();
      expect(gateway.count('listBatches'), batchesBefore + 1);
      expect(find.byKey(const Key('ai-tagging-error-banner')), findsNothing);
      expect(
        tester
            .widget<TeaSwitch>(
              find.byKey(const Key('ai-tagging-facet-switch-mood')),
            )
            .value,
        isTrue,
      );
    });

    testWidgets('无批次时展示素材库提示，前往素材库回调生效，空建议有引导文案', (WidgetTester tester) async {
      final gateway = sampleGateway()..batches = <AiTaggingBatch>[];
      int openedLibrary = 0;
      await _pumpPage(
        tester,
        gateway: gateway,
        onOpenLibrary: () => openedLibrary += 1,
      );
      expect(find.byKey(const Key('ai-tagging-empty-batches')), findsOneWidget);
      expect(find.textContaining('还没有打标批次'), findsOneWidget);
      expect(find.byKey(const Key('ai-tagging-plan-card')), findsNothing);
      expect(
        find.byKey(const Key('ai-tagging-empty-suggestions')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('ai-tagging-open-library')));
      await tester.pump();
      expect(openedLibrary, 1);
    });

    testWidgets('平台能力备注由 managedOllama 驱动：macOS 不托管本机 Ollama', (WidgetTester tester) async {
      final FakeBridgeClient macBridge = FakeBridgeClient(
        platformCapabilities: FakeBridgeClient.defaultPlatformCapabilities(
          os: 'macos',
          managedOllama: false,
        ),
      );
      await _pumpPage(tester, bridge: macBridge);
      expect(
        find.byKey(const Key('ai-tagging-platform-note')),
        findsOneWidget,
      );
      expect(find.textContaining('未托管本机 Ollama'), findsOneWidget);
      expect(find.textContaining('托管本机 Ollama，可在服务设置'), findsNothing);
    });

    testWidgets('QA E-12：页面展示分类固定语义结构约束说明', (WidgetTester tester) async {
      await _pumpPage(tester);
      final Finder note = find.byKey(const Key('ai-tagging-structure-note'));
      expect(note, findsOneWidget);
      expect(find.textContaining('固定标签结构'), findsOneWidget);
      expect(find.textContaining('同一语义'), findsOneWidget);
    });
  });

  group('审批、启动与进度', () {
    testWidgets('准备->审批弹窗取消不发请求；确认只审批提交，不自动启动；再单独开始并完成', (WidgetTester tester) async {
      final gateway = sampleGateway();
      final Completer<AiTaggingBatch> completer = Completer<AiTaggingBatch>();
      gateway.startCompleter = completer;
      await _pumpPage(tester, gateway: gateway);

      await tester.tap(find.byKey(const Key('ai-tagging-prepare')));
      await tester.pumpAndSettle();
      expect(gateway.callsOf('prepareBatch').single.args, <String, Object?>{
        'batchId': 1,
        'limit': 5,
      });
      expect(find.byKey(const Key('ai-tagging-plan-card')), findsOneWidget);
      expect(find.textContaining('前 5 张'), findsWidgets);
      expect(find.byKey(const Key('ai-tagging-approve-plan')), findsOneWidget);
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('ai-tagging-start-plan')))
            .onPressed,
        isNull,
      );
      expect(gateway.count('approvePlan'), 0);
      expect(gateway.count('submitTaggingPlan'), 0);
      expect(gateway.count('startTagging'), 0);

      // 弹窗取消：不调用审批。
      await tester.tap(find.byKey(const Key('ai-tagging-approve-plan')));
      await tester.pumpAndSettle();
      expect(find.text('确认审批打标计划'), findsOneWidget);
      expect(find.textContaining('不会自动启动打标'), findsWidgets);
      await tester.tap(find.byKey(const Key('ai-tagging-approval-cancel')));
      await tester.pumpAndSettle();
      expect(gateway.count('approvePlan'), 0);
      expect(gateway.count('submitTaggingPlan'), 0);
      expect(gateway.count('startTagging'), 0);

      // 弹窗确认：仅审批 + 提交计划，不启动。
      await tester.tap(find.byKey(const Key('ai-tagging-approve-plan')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai-tagging-approval-confirm')));
      await tester.pumpAndSettle();
      expect(gateway.count('approvePlan'), 1);
      expect(gateway.count('submitTaggingPlan'), 1);
      expect(gateway.count('startTagging'), 0);
      expect(find.textContaining('计划已批准，可单独点击'), findsOneWidget);
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('ai-tagging-start-plan')))
            .onPressed,
        isNotNull,
      );

      // 单独点击开始：进入 starting，0/N 与累计分开显示。
      await tester.tap(find.byKey(const Key('ai-tagging-start-plan')));
      await tester.pump();
      expect(gateway.callsOf('startTagging').single.args, <String, Object?>{
        'operationId': 'op-1',
        'stepId': 'step-1',
      });
      expect(find.byKey(const Key('ai-tagging-run-progress')), findsOneWidget);
      expect(find.textContaining('本轮进度 0/5'), findsOneWidget);
      expect(find.textContaining('批次累计 0/10'), findsOneWidget);

      completer.complete(
        sampleBatch(id: 1, status: 'done', total: 10, processed: 5),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('本轮进度 5/5'), findsOneWidget);
      expect(find.textContaining('批次累计 5/10'), findsOneWidget);
      expect(find.text('本轮打标完成'), findsOneWidget);
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('ai-tagging-start-plan')))
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('审批失败 PLAN_CHANGED：错误横幅给重新准备动作，恢复重载并按原 limit 重试', (WidgetTester tester) async {
      final gateway = sampleGateway();
      gateway.failOn(
        'approvePlan',
        const BridgeFailure(code: 'PLAN_CHANGED', message: '计划已变更'),
      );
      await _pumpPage(tester, gateway: gateway);
      await tester.tap(find.byKey(const Key('ai-tagging-prepare')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai-tagging-approve-plan')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai-tagging-approval-confirm')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai-tagging-error-banner')), findsOneWidget);
      expect(find.text('需要重新准备打标计划'), findsOneWidget);
      expect(find.textContaining('打标计划已变更'), findsOneWidget);
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('ai-tagging-error-action')))
            .label,
        '重新准备计划',
      );
      expect(gateway.count('submitTaggingPlan'), 0);
      gateway.clearFailure('approvePlan');
      await tester.tap(find.byKey(const Key('ai-tagging-error-action')));
      await tester.pumpAndSettle();
      expect(gateway.count('prepareBatch'), 2);
      expect(gateway.callsOf('prepareBatch').last.args, <String, Object?>{
        'batchId': 1,
        'limit': 5,
      });
      expect(find.byKey(const Key('ai-tagging-error-banner')), findsNothing);
      expect(find.byKey(const Key('ai-tagging-approve-plan')), findsOneWidget);
    });

    testWidgets('UNAUTHORIZED 错误横幅走服务设置回调并清除错误', (WidgetTester tester) async {
      final gateway = sampleGateway();
      gateway.failOn(
        'startTagging',
        const BridgeFailure(code: 'UNAUTHORIZED', message: '授权已失效'),
      );
      int openedSettings = 0;
      await _pumpPage(
        tester,
        gateway: gateway,
        onOpenSettings: () => openedSettings += 1,
      );
      await _prepareAndApprove(tester);
      await tester.tap(find.byKey(const Key('ai-tagging-start-plan')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai-tagging-error-banner')), findsOneWidget);
      expect(find.text('AI 服务需要检查'), findsOneWidget);
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('ai-tagging-error-action')))
            .label,
        '打开服务设置',
      );
      await tester.tap(find.byKey(const Key('ai-tagging-error-action')));
      await tester.pumpAndSettle();
      expect(openedSettings, 1);
      expect(find.byKey(const Key('ai-tagging-error-banner')), findsNothing);
    });

    testWidgets('GRANT_REVOKED 错误横幅按素材库授权语义给刷新并重试，不调用服务设置回调', (WidgetTester tester) async {
      final gateway = sampleGateway();
      gateway.failOn(
        'setFacetActive',
        const BridgeFailure(code: 'GRANT_REVOKED', message: '素材库授权已撤销'),
      );
      int openedSettings = 0;
      await _pumpPage(
        tester,
        gateway: gateway,
        onOpenSettings: () => openedSettings += 1,
      );
      await tester.tap(find.byKey(const Key('ai-tagging-facet-switch-mood')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai-tagging-error-banner')), findsOneWidget);
      expect(find.text('素材库授权需要处理'), findsOneWidget);
      expect(find.textContaining('素材库授权或许可已被撤回'), findsOneWidget);
      expect(find.textContaining('AI 服务'), findsNothing);
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('ai-tagging-error-action')))
            .label,
        '刷新并重试',
      );
      final int batchesBefore = gateway.count('listBatches');
      await tester.tap(find.byKey(const Key('ai-tagging-error-action')));
      await tester.pumpAndSettle();
      expect(openedSettings, 0);
      expect(gateway.count('listBatches'), batchesBefore + 1);
      expect(find.byKey(const Key('ai-tagging-error-banner')), findsNothing);
      expect(
        tester
            .widget<TeaSwitch>(
              find.byKey(const Key('ai-tagging-facet-switch-mood')),
            )
            .value,
        isTrue,
      );
    });

    testWidgets('进度事件更新本轮与累计；迟到/畸形/回退事件被忽略；取消显示 cancelling', (WidgetTester tester) async {
      final gateway = sampleGateway();
      final Completer<AiTaggingBatch> completer = Completer<AiTaggingBatch>();
      gateway.startCompleter = completer;
      final _PageHarness harness = await _pumpPage(tester, gateway: gateway);
      await _prepareAndApprove(tester);
      await tester.tap(find.byKey(const Key('ai-tagging-start-plan')));
      await tester.pump();

      _emitProgress(
        harness.bridge,
        batchId: 1,
        processed: 2,
        total: 5,
        currentAssetId: 101,
      );
      await tester.pump();
      expect(find.textContaining('本轮进度 2/5'), findsOneWidget);
      expect(find.textContaining('批次累计 2/10'), findsOneWidget);
      expect(find.textContaining('当前素材 #101'), findsOneWidget);
      expect(find.text('正在打标…'), findsOneWidget);

      // 迟到事件：其他批次、另一轮分母、畸形帧、进度回退。
      _emitProgress(harness.bridge, batchId: 2, processed: 4, total: 5);
      _emitProgress(harness.bridge, batchId: 1, processed: 4, total: 8);
      harness.bridge.emitEvent(EventChannels.aiProgress, '{broken');
      _emitProgress(harness.bridge, batchId: 1, processed: 1, total: 5);
      await tester.pump();
      expect(find.textContaining('本轮进度 2/5'), findsOneWidget);
      expect(find.textContaining('批次累计 2/10'), findsOneWidget);
      expect(find.textContaining('当前素材 #101'), findsOneWidget);

      // 取消：进入 cancelling，等待运行 Future 返回 cancelled 后回到 idle。
      await tester.tap(find.byKey(const Key('ai-tagging-cancel')));
      await tester.pump();
      expect(gateway.callsOf('cancelBatch').single.args, <String, Object?>{
        'batchId': 1,
      });
      expect(find.text('正在取消本轮打标…'), findsOneWidget);
      completer.complete(
        sampleBatch(id: 1, status: 'cancelled', total: 10, processed: 2),
      );
      await tester.pumpAndSettle();
      expect(find.text('打标就绪'), findsOneWidget);
      expect(find.textContaining('本轮进度 2/5'), findsOneWidget);
      expect(find.byKey(const Key('ai-tagging-error-banner')), findsNothing);
    });

    testWidgets('进度断线显示自动重连提示（长退避），重连后恢复接收并可短退避续传', (WidgetTester tester) async {
      final gateway = sampleGateway();
      final Completer<AiTaggingBatch> completer = Completer<AiTaggingBatch>();
      gateway.startCompleter = completer;
      final _PageHarness harness = await _pumpPage(
        tester,
        gateway: gateway,
        busConfig: const EventBusConfig(
          reconnectBaseDelay: Duration(seconds: 30),
          reconnectMaxDelay: Duration(seconds: 30),
        ),
      );
      await _prepareAndApprove(tester);
      await tester.tap(find.byKey(const Key('ai-tagging-start-plan')));
      await tester.pump();
      for (int i = 0; i < 20 && harness.bridge.watchEventsCalls < 1; i++) {
        await tester.pump(const Duration(milliseconds: 5));
      }
      expect(harness.bridge.watchEventsCalls, greaterThanOrEqualTo(1));
      await harness.bridge.closeActiveEventStream();
      await tester.pump();
      expect(find.byKey(const Key('ai-tagging-reconnect-note')), findsOneWidget);
      expect(find.textContaining('正在自动重连'), findsOneWidget);
      // 显式卸载以取消 30s 重连计时器并完成总线清理。
      await tester.pumpWidget(const SizedBox());
      await tester.pump();

      // 短退避下自动重连后继续接收进度。
      final gateway2 = sampleGateway();
      final Completer<AiTaggingBatch> completer2 = Completer<AiTaggingBatch>();
      gateway2.startCompleter = completer2;
      final _PageHarness harness2 = await _pumpPage(
        tester,
        gateway: gateway2,
        busConfig: const EventBusConfig(
          reconnectBaseDelay: Duration(milliseconds: 5),
          reconnectMaxDelay: Duration(milliseconds: 20),
        ),
      );
      await _prepareAndApprove(tester);
      await tester.tap(find.byKey(const Key('ai-tagging-start-plan')));
      await tester.pump();
      for (int i = 0; i < 20 && harness2.bridge.watchEventsCalls < 1; i++) {
        await tester.pump(const Duration(milliseconds: 5));
      }
      _emitProgress(harness2.bridge, batchId: 1, processed: 1, total: 5);
      await tester.pump();
      expect(find.textContaining('本轮进度 1/5'), findsOneWidget);
      await harness2.bridge.closeActiveEventStream();
      for (int i = 0; i < 40 && harness2.bridge.watchEventsCalls < 2; i++) {
        await tester.pump(const Duration(milliseconds: 5));
      }
      expect(harness2.bridge.watchEventsCalls, greaterThanOrEqualTo(2));
      _emitProgress(harness2.bridge, batchId: 1, processed: 3, total: 5);
      await tester.pump();
      expect(find.textContaining('本轮进度 3/5'), findsOneWidget);
      expect(find.byKey(const Key('ai-tagging-reconnect-note')), findsNothing);
      completer2.complete(
        sampleBatch(id: 1, status: 'done', total: 10, processed: 5),
      );
      await tester.pumpAndSettle();
      expect(find.text('本轮打标完成'), findsOneWidget);
    });
  });

  group('审核动作', () {
    testWidgets('确认待确认建议后从待确认列表移除并进入已确认列表', (WidgetTester tester) async {
      final gateway = sampleGateway()
        ..suggestionsByBatch[1] = sampleReviewSuggestions();
      await _pumpPage(tester, gateway: gateway);
      expect(
        find.byKey(const Key('ai-tagging-suggestion-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('ai-tagging-suggestion-2')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('ai-tagging-suggestion-3')),
        findsNothing,
      );
      await tester.tap(find.byKey(const Key('ai-tagging-confirm-1')));
      await tester.pumpAndSettle();
      expect(gateway.callsOf('confirmSuggestion').single.args['id'], 1);
      expect(
        find.byKey(const Key('ai-tagging-suggestion-1')),
        findsNothing,
      );
      expect(
        gateway.suggestionsByBatch[1]!
            .firstWhere((AiSuggestion item) => item.id == 1)
            .status,
        'confirmed',
      );
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('ai-tagging-review-tabs')),
          matching: find.text('已确认'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ai-tagging-suggestion-1')),
        findsOneWidget,
      );
      expect(find.textContaining('已确认标签'), findsOneWidget);
    });

    testWidgets('拒绝建议保留 AI 数据，切到已拒绝列表可恢复回待确认', (WidgetTester tester) async {
      final gateway = sampleGateway()
        ..suggestionsByBatch[1] = sampleReviewSuggestions();
      await _pumpPage(tester, gateway: gateway);
      await tester.tap(find.byKey(const Key('ai-tagging-reject-1')));
      await tester.pumpAndSettle();
      expect(gateway.callsOf('rejectSuggestion').single.args['id'], 1);
      expect(
        find.byKey(const Key('ai-tagging-suggestion-1')),
        findsNothing,
      );
      final AiSuggestion rejected = gateway.suggestionsByBatch[1]!
          .firstWhere((AiSuggestion item) => item.id == 1);
      expect(rejected.status, 'rejected');
      expect(rejected.suggestedTags, isNotEmpty);
      expect(rejected.suggestedDescription, '窗边的茶席，柔光。');

      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('ai-tagging-review-tabs')),
          matching: find.text('已拒绝'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ai-tagging-suggestion-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('ai-tagging-suggestion-3')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('ai-tagging-restore-3')));
      await tester.pumpAndSettle();
      expect(gateway.callsOf('restoreSuggestion').single.args['id'], 3);
      expect(
        find.byKey(const Key('ai-tagging-suggestion-3')),
        findsNothing,
      );
      // 恢复后的建议回到待确认列表，不冒充已确认。
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('ai-tagging-review-tabs')),
          matching: find.text('待确认'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ai-tagging-suggestion-3')),
        findsOneWidget,
      );
      expect(
        gateway.suggestionsByBatch[1]!
            .firstWhere((AiSuggestion item) => item.id == 3)
            .status,
        'pending',
      );
    });

    testWidgets('审核失败展示错误横幅且建议保持待确认，不假装已确认', (WidgetTester tester) async {
      final gateway = sampleGateway()
        ..suggestionsByBatch[1] = sampleReviewSuggestions();
      gateway.failOn(
        'confirmSuggestion',
        const BridgeFailure(code: 'NOT_FOUND', message: '建议已不存在'),
      );
      await _pumpPage(tester, gateway: gateway);
      await tester.tap(find.byKey(const Key('ai-tagging-confirm-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai-tagging-error-banner')), findsOneWidget);
      expect(find.textContaining('目标批次、建议或计划已不存在'), findsOneWidget);
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('ai-tagging-error-action')))
            .label,
        '刷新批次',
      );
      expect(
        find.byKey(const Key('ai-tagging-suggestion-1')),
        findsOneWidget,
      );
      expect(
        gateway.suggestionsByBatch[1]!
            .firstWhere((AiSuggestion item) => item.id == 1)
            .status,
        'pending',
      );
    });

    testWidgets('编辑弹窗保存并确认传入修改后的标签与描述，列表标记已修改确认', (WidgetTester tester) async {
      final gateway = sampleGateway()
        ..suggestionsByBatch[1] = sampleReviewSuggestions();
      await _pumpPage(tester, gateway: gateway);
      await tester.tap(find.byKey(const Key('ai-tagging-edit-1')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ai-tagging-edit-description')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('ai-tagging-edit-tags')), findsOneWidget);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('ai-tagging-edit-description')),
          matching: find.byType(EditableText),
        ),
        '改过的茶席描述',
      );
      await tester.enterText(
        find.descendant(
          of: find.byKey(const Key('ai-tagging-edit-tags')),
          matching: find.byType(EditableText),
        ),
        '氛围: 安静\n主题: 茶会',
      );
      await tester.tap(find.byKey(const Key('ai-tagging-edit-save')));
      await tester.pumpAndSettle();
      final GatewayCall call = gateway.callsOf('confirmSuggestion').single;
      expect(call.args['id'], 1);
      expect(call.args['tags'], <String, Object?>{
        '氛围': <String>['安静'],
        '主题': <String>['茶会'],
      });
      expect(call.args['description'], '改过的茶席描述');
      expect(
        find.byKey(const Key('ai-tagging-suggestion-1')),
        findsNothing,
      );
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('ai-tagging-review-tabs')),
          matching: find.text('已确认'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ai-tagging-suggestion-1')),
        findsOneWidget,
      );
      expect(find.textContaining('已修改确认'), findsOneWidget);
      expect(find.textContaining('已确认标签'), findsOneWidget);
    });

    testWidgets('全部确认只确认带输出的待确认建议，失败保持待确认并展示错误码恢复', (WidgetTester tester) async {
      final gateway = sampleGateway()
        ..suggestionsByBatch[1] = sampleReviewSuggestions();
      gateway.failOn(
        'confirmAll',
        const BridgeFailure(code: 'BUDGET_EXCEEDED', message: '预算超限'),
      );
      await _pumpPage(tester, gateway: gateway);
      expect(find.text('全部确认（1）'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ai-tagging-confirm-all')));
      await tester.pumpAndSettle();
      expect(gateway.callsOf('confirmAll').single.args, <String, Object?>{
        'batchId': 1,
      });
      expect(find.byKey(const Key('ai-tagging-error-banner')), findsOneWidget);
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('ai-tagging-error-action')))
            .label,
        '重新准备计划',
      );
      expect(
        find.byKey(const Key('ai-tagging-suggestion-1')),
        findsOneWidget,
      );
      expect(find.text('全部确认（1）'), findsOneWidget);

      gateway.clearFailure('confirmAll');
      await tester.tap(find.byKey(const Key('ai-tagging-error-action')));
      await tester.pumpAndSettle();
      expect(gateway.count('prepareBatch'), 1);
      await tester.tap(find.byKey(const Key('ai-tagging-confirm-all')));
      await tester.pumpAndSettle();
      expect(gateway.count('confirmAll'), 2);
      expect(
        find.byKey(const Key('ai-tagging-suggestion-1')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('ai-tagging-suggestion-2')),
        findsOneWidget,
      );
      expect(find.text('全部确认（0）'), findsOneWidget);
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('ai-tagging-confirm-all')))
            .onPressed,
        isNull,
      );
    });

    testWidgets('全部确认跨页部分成功后失败：回载显示已提交部分且错误横幅继续可见', (WidgetTester tester) async {
      final gateway = sampleGateway()
        ..suggestionsByBatch[1] = <AiSuggestion>[
          ...sampleReviewSuggestions(),
          sampleSuggestion(
            id: 4,
            assetPath: 'F:/library/d.jpg',
            suggestedTags: const <String, List<String>>{
              '主题': <String>['茶会'],
            },
            suggestedDescription: '茶会记录。',
          ),
        ];
      gateway.confirmAllPartialCommitCount = 1;
      gateway.failOn(
        'confirmAll',
        const BridgeFailure(code: 'INTERNAL', message: '第二页提交失败'),
      );
      await _pumpPage(tester, gateway: gateway);
      expect(find.text('全部确认（2）'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ai-tagging-confirm-all')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai-tagging-error-banner')), findsOneWidget);
      expect(find.text('操作未完成'), findsOneWidget);
      expect(find.textContaining('发生未预期错误'), findsOneWidget);
      // 已提交的 #1 刷新后进入已确认列表，未提交的 #4 仍待确认。
      expect(
        find.byKey(const Key('ai-tagging-suggestion-1')),
        findsNothing,
      );
      expect(
        find.byKey(const Key('ai-tagging-suggestion-4')),
        findsOneWidget,
      );
      expect(find.text('全部确认（1）'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('ai-tagging-review-tabs')),
          matching: find.text('已确认'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ai-tagging-suggestion-1')),
        findsOneWidget,
      );
      expect(find.textContaining('已确认标签'), findsOneWidget);
      expect(find.byKey(const Key('ai-tagging-error-banner')), findsOneWidget);
    });

    testWidgets('候选明细可展开加载并对单项做接受/拒绝决策', (WidgetTester tester) async {
      final gateway = sampleGateway()
        ..suggestionsByBatch[1] = sampleReviewSuggestions();
      gateway.itemsBySuggestion[1] = <AiSuggestionItem>[
        sampleItem(id: 501, rawName: '温暖'),
        sampleItem(id: 502, rawName: '安静'),
      ];
      await _pumpPage(tester, gateway: gateway);
      await tester.tap(find.byKey(const Key('ai-tagging-items-toggle-1')));
      await tester.pumpAndSettle();
      expect(gateway.callsOf('listSuggestionItems').single.args, <String, Object?>{
        'suggestionId': 1,
      });
      expect(find.textContaining('氛围：温暖（置信度 92%）'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ai-tagging-item-accept-501')));
      await tester.pumpAndSettle();
      expect(
        gateway.callsOf('decideSuggestionItem').single.args['decision'],
        'accepted',
      );
      expect(find.textContaining('已接受'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ai-tagging-item-reject-502')));
      await tester.pumpAndSettle();
      expect(
        gateway.callsOf('decideSuggestionItem').last.args['decision'],
        'rejected',
      );
      expect(find.textContaining('氛围：安静（置信度 92%） · 已拒绝'), findsOneWidget);
    });
  });

  group('主题、语义与布局', () {
    testWidgets('深色模式使用主题 token 渲染，分类开关具备可读语义标签', (WidgetTester tester) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await _pumpPage(tester, themeMode: ThemeMode.dark);
      final BuildContext context = tester.element(
        find.byKey(const Key('ai-tagging-structure-note')),
      );
      final TeaThemeExtension tea = Theme.of(
        context,
      ).extension<TeaThemeExtension>()!;
      expect(tea.bg, TeaThemeExtension.dark.bg);
      final Scaffold scaffold = tester.widget<Scaffold>(
        find.byType(Scaffold),
      );
      expect(scaffold.backgroundColor, tea.bg);
      expect(find.bySemanticsLabel('启用分类 氛围'), findsOneWidget);
      expect(find.bySemanticsLabel('启用分类 主题'), findsOneWidget);
      handle.dispose();
      expect(tester.takeException(), isNull);
    });

    testWidgets('紧凑视口 960x640 下关键区域可完整构建且无布局异常', (WidgetTester tester) async {
      final gateway = sampleGateway()
        ..suggestionsByBatch[1] = sampleReviewSuggestions();
      await _pumpPage(
        tester,
        gateway: gateway,
        size: TeaTestViewport.compact,
      );
      expect(find.byKey(const Key('ai-tagging-plan-card')), findsOneWidget);
      expect(
        find.byKey(const Key('ai-tagging-facet-switch-mood')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('ai-tagging-confirm-all')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('ai-tagging-suggestion-1')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
