import 'package:cross_file_io/cross_file_io.dart' show CrossFileIO;
import 'package:desktop_drop/src/native_transport.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey, MethodCall;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/app/app_navigation.dart';
import 'package:teacell_ai_media_manager/app/app_shell.dart' show TeaShell;
import 'package:teacell_ai_media_manager/app/tea_app.dart' show TeaApp;
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart'
    show bridgeClientProvider;
import 'package:teacell_ai_media_manager/core/state/platform_capabilities_provider.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart'
    show TeaButton;
import 'package:teacell_ai_media_manager/features/ai_tagging/ai_tagging_gateway.dart';
import 'package:teacell_ai_media_manager/features/ai_tagging/ai_tagging_models.dart'
    show AiSuggestion, AiTaggingBatch;
import 'package:teacell_ai_media_manager/features/ai_tagging/ai_tagging_notifier.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart'
    show
        ConversationLink,
        ConversationSummary,
        ConversationWork,
        OperationSnapshot,
        PlanPreview;
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_providers.dart'
    show
        AgentHostAvailability,
        AssistantSessionContract,
        agentHostAvailabilityProvider,
        assistantConversationsProvider,
        assistantGatewayProvider,
        assistantRetryDelayProvider,
        assistantSessionContractProvider;
import 'package:teacell_ai_media_manager/features/floating_assistant/floating_assistant.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_backend.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_models.dart'
    show LibraryAsset, LibraryTagNode;
import 'package:teacell_ai_media_manager/features/library/handoff/handoff.dart';
import 'package:teacell_ai_media_manager/features/library/trash/trash.dart'
    show trashGatewayProvider;
import 'package:teacell_ai_media_manager/features/settings/settings_events.dart'
    show settingsEventsProvider;
import 'package:teacell_ai_media_manager/features/settings/settings_gateway.dart'
    show settingsGatewayProvider;
import 'package:teacell_ai_media_manager/features/viewer/viewer.dart'
    show viewerGatewayProvider, viewerImageBuilderProvider;

import '../helpers/pump_tea_app.dart';
import '../helpers/fake_bridge_client.dart' show FakeBridgeClient;
import '../features/ai_tagging/ai_tagging_test_support.dart'
    show FakeAiTaggingGateway, sampleGateway, sampleSuggestion;
import '../features/assistant/chat/assistant_test_support.dart'
    show FakeAssistantGateway, planOf, summaryOf, viewOf;
import '../features/library/grid/support.dart'
    show FakeLibraryBackend, buildAsset, buildNode, buildTag;
import '../features/library/handoff/support.dart'
    show FakeHandoffGateway, FakeTrashGateway, resultAsset, resultPage;
import '../features/settings/settings_test_support.dart'
    show FakeSettingsEvents, FakeSettingsGateway;
import '../features/viewer/viewer_test_support.dart'
    show FakeViewerGateway, testImageAsset, testImageViewerBuilder;

class _RecordingFloatingGateway implements FloatingAssistantSettingsGateway {
  bool enabled = true;
  final List<bool> saved = <bool>[];

  @override
  Future<bool> loadEnabled() async => enabled;

  @override
  Future<void> saveEnabled(bool enabled) async {
    saved.add(enabled);
    this.enabled = enabled;
  }
}

/// `ImportPage` 的 `DropTarget` 需要 desktop_drop 官方测试传输，避免在纯
/// widget 测试里加载原生插件库。
void _ensureFakeDesktopDropTransport() {
  if (NativeTransport.debugOverride != null) return;
  CrossFileIO.registerWith();
  final NativeTransport transport = NativeTransport.testing();
  transport.invokeHandler = (MethodCall call) async => <String, Object?>{
    'view': 0,
    'generation': 7,
  };
  NativeTransport.debugOverride = transport;
  addTearDown(() {
    transport.invokeHandler = null;
    NativeTransport.debugOverride = null;
  });
}

/// 以生产同形的单根 `ProviderScope` 挂载 [TeaApp]：桥接替身、功能替身与
/// 壳层能力/窗口覆盖都落在同一个根作用域，避免测试外层的 `ProviderScope`
/// 让依赖替身的 provider 被 Riverpod 自动作用域分流到父容器、看不到根覆盖。
Future<TeaAppHarness> _pumpRootScopeApp(
  WidgetTester tester, {
  required PlatformCapabilities capabilities,
  required List<Override> overrides,
  TeaTab initialTab = TeaTab.library,
  Size size = TeaTestViewport.standard,
}) async {
  final FakeBridgeClient bridge = FakeBridgeClient();
  addTearDown(bridge.disposeEventStreams);
  final FakeWindowChrome chrome = FakeWindowChrome();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    TeaApp(
      capabilities: capabilities,
      windowChrome: chrome,
      initialTab: initialTab,
      overrides: <Override>[
        bridgeClientProvider.overrideWithValue(bridge),
        ...overrides,
      ],
    ),
  );
  await tester.pumpAndSettle();
  return TeaAppHarness(
    bridge: bridge,
    chrome: chrome,
    capabilities: capabilities,
  );
}

/// 壳层集成测试共用替身集合：助手 / 打标 / 设置 / 事件 / 悬浮开关。
class _AppFakes {
  _AppFakes({
    FakeAssistantGateway? assistant,
    FakeAiTaggingGateway? tagging,
    FakeSettingsGateway? settings,
    this.floatingGateway,
  }) : assistant = assistant ?? FakeAssistantGateway(),
       tagging = tagging ?? sampleGateway(),
       settings = settings ?? FakeSettingsGateway(),
       events = FakeSettingsEvents() {
    addTearDown(events.disposeAll);
  }

  final FakeAssistantGateway assistant;
  final FakeAiTaggingGateway tagging;
  final FakeSettingsGateway settings;
  final FakeSettingsEvents events;
  final _RecordingFloatingGateway? floatingGateway;

  List<Override> get overrides => <Override>[
    assistantGatewayProvider.overrideWithValue(assistant),
    assistantRetryDelayProvider.overrideWithValue(Duration.zero),
    aiTaggingGatewayProvider.overrideWithValue(tagging),
    settingsGatewayProvider.overrideWithValue(settings),
    settingsEventsProvider.overrideWithValue(events),
    if (floatingGateway != null)
      floatingAssistantSettingsGatewayProvider.overrideWithValue(
        floatingGateway!,
      ),
  ];
}

FakeAssistantGateway _assistantWith(
  String conversationRef, {
  String? title,
  List<PlanPreview> plans = const <PlanPreview>[],
  List<ConversationLink> links = const <ConversationLink>[],
}) {
  final FakeAssistantGateway gateway = FakeAssistantGateway();
  final String resolvedTitle = title ?? '会话 $conversationRef';
  gateway.conversations.add(
    summaryOf(conversationRef, title: resolvedTitle),
  );
  gateway.views[conversationRef] = viewOf(
    conversationRef,
    title: resolvedTitle,
    links: links,
  );
  gateway.works[conversationRef] = ConversationWork(
    plans: plans,
    operations: const <OperationSnapshot>[],
  );
  return gateway;
}

Finder _key(String key, {bool skipOffstage = true}) =>
    find.byKey(ValueKey<String>(key), skipOffstage: skipOffstage);

Finder _keyObj(Key key, {bool skipOffstage = true}) =>
    find.byKey(key, skipOffstage: skipOffstage);

Future<void> _tap(WidgetTester tester, Finder finder, {bool settle = true}) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

Future<void> _tapKey(
  WidgetTester tester,
  String key, {
  bool settle = true,
}) {
  return _tap(tester, _key(key), settle: settle);
}

Future<void> _tapBottom(WidgetTester tester, TeaTab tab) {
  return _tapKey(tester, 'nav-${tab.id}');
}

Future<void> _openFloating(WidgetTester tester) async {
  await tester.tap(find.byKey(FloatingAssistantKeys.logo));
  await tester.pumpAndSettle();
}

Future<void> _pressEscape(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
}

Future<void> _sendSuperSearchShortcut(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

Future<void> _doubleTap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 60));
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

bool _composerHasFocus(WidgetTester tester) {
  final Finder composer = find.byKey(const Key('assistant-composer-input'));
  if (composer.evaluate().isEmpty) return false;
  final TextField field = tester.widget<TextField>(composer);
  return field.focusNode?.hasFocus ?? false;
}

Future<void> _expectPlanRevealed(WidgetTester tester, String planId) async {
  expect(_key('page-assistant'), findsOneWidget);
  expect(_key('panel-tab-content-plans'), findsOneWidget);
  expect(_keyObj(Key('plan-card-$planId')), findsOneWidget);
  final Finder highlight = _keyObj(Key('assistant-plan-highlight-$planId'));
  expect(highlight, findsOneWidget);
  final Rect highlightRect = tester.getRect(highlight);
  final Rect cardRect = tester.getRect(_keyObj(Key('plan-card-$planId')));
  final Rect panelRect = tester.getRect(
    _keyObj(const Key('assistant-right-panel')),
  );
  expect(panelRect.contains(highlightRect.center), isTrue);
  expect(cardRect.overlaps(panelRect), isTrue);
  expect((highlightRect.top - cardRect.top).abs(), lessThanOrEqualTo(2));
  expect((highlightRect.height - cardRect.height).abs(), lessThanOrEqualTo(2));
  final Focus hostFocus = tester.widget<Focus>(
    _keyObj(const ValueKey<String>('assistant-panel-focus-host')),
  );
  expect(hostFocus.focusNode!.hasFocus, isTrue);
}

Future<void> _triggerOnViewPlan(WidgetTester tester, String planId) async {
  await _openFloating(tester);
  final Finder viewTarget = _keyObj(FloatingAssistantKeys.planView(planId));
  await tester.ensureVisible(viewTarget);
  await tester.pumpAndSettle();
  await _tap(tester, viewTarget);
  expect(_keyObj(FloatingAssistantKeys.panel), findsNothing);
}

bool _viewerOwnsFocus() {
  final BuildContext? focused = FocusManager.instance.primaryFocus?.context;
  if (focused is! Element) return false;
  bool underViewer = false;
  focused.visitAncestorElements((Element ancestor) {
    if (ancestor.widget.key == const ValueKey<String>('viewer-overlay')) {
      underViewer = true;
      return false;
    }
    return true;
  });
  return underViewer;
}

void main() {
  setUp(_ensureFakeDesktopDropTransport);

  group('AppShell 接线', () {
    testWidgets('助手 tab 显示三栏 AssistantPage + W3-B1 右栏面板（非占位）并合并全局待审', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway assistant = _assistantWith(
        'conv-1',
        title: '会话一',
        plans: <PlanPreview>[planOf('p-linked', summary: '本对话待审')],
      );
      assistant.pendingPlans.addAll(<PlanPreview>[
        planOf('p-linked', summary: '本对话待审'),
        planOf('p-global', summary: '全局待审', originLabel: 'MCP · 配对'),
      ]);
      final _AppFakes fakes = _AppFakes(assistant: assistant);
      await pumpTeaApp(
        tester,
        initialTab: TeaTab.assistant,
        overrides: fakes.overrides,
      );

      expect(_key('page-assistant'), findsOneWidget);
      expect(_keyObj(const Key('assistant-shell')), findsOneWidget);
      expect(_keyObj(const Key('assistant-sidebar')), findsOneWidget);
      expect(_keyObj(const Key('assistant-right-panel')), findsOneWidget);
      expect(_keyObj(const Key('assistant-panel')), findsOneWidget);
      expect(_keyObj(const Key('assistant-right-panel-empty')), findsNothing);
      expect(_key('assistant-workspace'), findsOneWidget);
      expect(_keyObj(const Key('assistant-composer-input')), findsOneWidget);
      // 旧占位页文案不再出现。
      expect(find.textContaining('Codex 式克制对话'), findsNothing);
      expect(find.textContaining('将在后续批次接入'), findsNothing);

      expect(
        tester.widget<Text>(_keyObj(const Key('panel-pending-heading'))).data,
        '待审计划 · 2',
      );
      expect(_keyObj(const Key('plan-card-p-linked')), findsOneWidget);
      expect(_keyObj(const Key('plan-card-p-global')), findsOneWidget);
      expect(
        find.descendant(
          of: _keyObj(const Key('plan-card-p-linked')),
          matching: find.text('归属：本对话'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _keyObj(const Key('plan-card-p-global')),
          matching: find.text('归属：全局待审（无对话归属）'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('打标 tab 无服务时打开设置并聚焦/高亮 AI 连接区，返回回到打标', (
      WidgetTester tester,
    ) async {
      final _AppFakes fakes = _AppFakes(tagging: FakeAiTaggingGateway());
      await pumpTeaApp(
        tester,
        initialTab: TeaTab.tagging,
        size: const Size(960, 640),
        overrides: fakes.overrides,
      );

      expect(_key('page-tagging'), findsOneWidget);
      expect(_keyObj(const Key('ai-tagging-no-service')), findsOneWidget);
      expect(find.textContaining('AI 打标批次、前 N 张进度'), findsNothing);

      await _tapKey(tester, 'ai-tagging-open-settings-primary');
      expect(_key('page-settings'), findsOneWidget);
      expect(_key('page-tagging'), findsNothing);
      final Finder highlight = _key('settings-ai-focus-highlight');
      final Finder aiSection = _key('settings-ai-section');
      expect(highlight, findsOneWidget);
      expect(highlight.hitTestable(), findsOneWidget);
      expect(aiSection.hitTestable(), findsOneWidget);

      await _tapKey(tester, 'settings-back-button');
      expect(_key('page-tagging'), findsOneWidget);
      expect(_key('page-settings'), findsNothing);
      expect(_key('settings-ai-focus-highlight'), findsNothing);

      // 顶栏设置按钮进入不聚焦 AI 区；返回仍回到打标。
      await _tapKey(tester, 'settings-button');
      expect(_key('page-settings'), findsOneWidget);
      expect(_key('settings-ai-focus-highlight'), findsNothing);
      await _tapKey(tester, 'settings-back-button');
      expect(_key('page-tagging'), findsOneWidget);
    });

    testWidgets('打标无批次提示「前往素材库」切到素材库 tab', (WidgetTester tester) async {
      final FakeAiTaggingGateway tagging = sampleGateway()
        ..batches = <AiTaggingBatch>[];
      final _AppFakes fakes = _AppFakes(tagging: tagging);
      await pumpTeaApp(
        tester,
        initialTab: TeaTab.tagging,
        overrides: fakes.overrides,
      );

      expect(_keyObj(const Key('ai-tagging-empty-batches')), findsOneWidget);
      await _tapKey(tester, 'ai-tagging-open-library');
      expect(_key('page-library'), findsOneWidget);
      expect(_key('page-tagging'), findsNothing);
      expect(_key('nav-library'), findsOneWidget);
    });

    testWidgets('凭证与打标状态共享：打标页与右栏工作台读同一 aiTaggingProvider 实例', (
      WidgetTester tester,
    ) async {
      final FakeAiTaggingGateway tagging = sampleGateway();
      tagging.suggestionsByBatch[1] = <AiSuggestion>[
        sampleSuggestion(id: 1, batchId: 1),
      ];
      final FakeAssistantGateway assistant = _assistantWith('conv-1');
      final _AppFakes fakes = _AppFakes(assistant: assistant, tagging: tagging);
      await pumpTeaApp(tester, overrides: fakes.overrides);

      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(TeaShell)),
      );

      await _tapBottom(tester, TeaTab.tagging);
      expect(_key('page-tagging'), findsOneWidget);
      final AiTaggingState taggingState = container.read(aiTaggingProvider);
      expect(taggingState.initialized, isTrue);
      expect(taggingState.connections, hasLength(1));
      expect(taggingState.suggestions, hasLength(1));
      expect(taggingState.suggestions.single.status, 'pending');

      await _tapBottom(tester, TeaTab.assistant);
      expect(_key('page-assistant'), findsOneWidget);
      await _tap(tester, _keyObj(const Key('panel-tab-workbench')));
      expect(_keyObj(const Key('workbench-tagging-section')), findsOneWidget);
      expect(
        tester
            .widget<Text>(_keyObj(const Key('workbench-tagging-pending')))
            .data,
        '待确认建议：1 条',
      );
      expect(
        _keyObj(const Key('workbench-tagging-suggestion-1')),
        findsOneWidget,
      );

      // 确认动作走共享的 aiTaggingContract → aiTaggingProvider；工作台与
      // 打标页看到的是同一份状态，没有第二份副本。
      await _tap(tester, _keyObj(const Key('workbench-tagging-confirm-1')));
      expect(tagging.callsOf('confirmSuggestion'), hasLength(1));
      expect(tagging.callsOf('confirmSuggestion').single.args['id'], 1);
      final AiTaggingState afterConfirm = container.read(aiTaggingProvider);
      expect(afterConfirm.suggestions.single.status, 'confirmed');
      expect(
        tester
            .widget<Text>(_keyObj(const Key('workbench-tagging-pending')))
            .data,
        '待确认建议：0 条',
      );
      expect(_keyObj(const Key('workbench-tagging-empty')), findsOneWidget);

      // 回到打标页仍读同一 provider（状态未被页面切走清空）。
      await _tapBottom(tester, TeaTab.tagging);
      expect(_key('page-tagging'), findsOneWidget);
      expect(container.read(aiTaggingProvider).suggestions.single.status, 'confirmed');
    });

    testWidgets('待审 badge 随未知外部事件与设置关闭刷新（MCP 配对改名/撤销路径）', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway assistant = _assistantWith(
        'conv-1',
        plans: <PlanPreview>[
          planOf('p-1', summary: '旧配对摘要', originLabel: 'MCP · 旧配对'),
        ],
      );
      assistant.pendingPlans.add(
        planOf('p-1', summary: '旧配对摘要', originLabel: 'MCP · 旧配对'),
      );
      final _AppFakes fakes = _AppFakes(assistant: assistant);
      final TeaAppHarness harness = await pumpTeaApp(
        tester,
        initialTab: TeaTab.assistant,
        overrides: fakes.overrides,
      );

      expect(
        tester.widget<Text>(_keyObj(const Key('panel-pending-heading'))).data,
        '待审计划 · 1',
      );
      expect(
        find.descendant(
          of: _keyObj(const Key('panel-tab-plans')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      final int beforeEvent = assistant.callsOf('listPendingPlans').length;

      // 外部配对/计划事件（未来通道）：未知通道事件也应触发刷新。
      assistant.pendingPlans.add(
        planOf('p-2', summary: '外部新增计划', originLabel: 'MCP · 新配对'),
      );
      harness.bridge.emitEvent('agent-plans://updated', '{}');
      await tester.pumpAndSettle();
      expect(
        assistant.callsOf('listPendingPlans').length,
        greaterThan(beforeEvent),
      );
      expect(
        tester.widget<Text>(_keyObj(const Key('panel-pending-heading'))).data,
        '待审计划 · 2',
      );
      expect(
        find.descendant(
          of: _keyObj(const Key('panel-tab-plans')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );

      // 在设置里完成 MCP 配对改名/撤销后返回：设置关闭触发刷新并看到新归属。
      assistant.pendingPlans
        ..removeWhere((PlanPreview plan) => plan.planId == 'p-1')
        ..add(
          planOf('p-1', summary: '新配对摘要', originLabel: 'MCP · 新配对'),
        );
      final int beforeSettings = assistant.callsOf('listPendingPlans').length;
      await _tapKey(tester, 'settings-button');
      expect(_key('page-settings'), findsOneWidget);
      await _tapKey(tester, 'settings-back-button');
      expect(_key('page-assistant'), findsOneWidget);
      expect(
        assistant.callsOf('listPendingPlans').length,
        greaterThan(beforeSettings),
      );
      expect(
        tester.widget<Text>(_keyObj(const Key('panel-pending-heading'))).data,
        '待审计划 · 2',
      );
      expect(find.textContaining('新配对摘要'), findsWidgets);
    });

    testWidgets('会话切换触发待审刷新：右栏切到新对话的待审归属', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway assistant = FakeAssistantGateway();
      assistant.conversations.addAll(<ConversationSummary>[
        summaryOf('conv-1', title: '会话一'),
        summaryOf('conv-2', title: '会话二'),
      ]);
      assistant.views['conv-1'] = viewOf('conv-1', title: '会话一');
      assistant.views['conv-2'] = viewOf('conv-2', title: '会话二');
      assistant.works['conv-1'] = ConversationWork(
        plans: <PlanPreview>[planOf('p-a', summary: '一')],
        operations: const <OperationSnapshot>[],
      );
      assistant.works['conv-2'] = ConversationWork(
        plans: <PlanPreview>[planOf('p-b', summary: '二')],
        operations: const <OperationSnapshot>[],
      );
      assistant.pendingPlans.addAll(<PlanPreview>[
        planOf('p-a', summary: '一'),
        planOf('p-b', summary: '二'),
      ]);
      final _AppFakes fakes = _AppFakes(assistant: assistant);
      final ProviderContainer container;
      await pumpTeaApp(
        tester,
        initialTab: TeaTab.assistant,
        overrides: fakes.overrides,
      );
      container = ProviderScope.containerOf(
        tester.element(find.byType(TeaShell)),
      );

      expect(_keyObj(const Key('plan-card-p-a')), findsOneWidget);
      final int beforeSwitch = assistant.callsOf('listPendingPlans').length;
      await _tap(tester, _keyObj(const Key('assistant-conversation-conv-2')));
      expect(
        container.read(assistantConversationsProvider).activeRef,
        'conv-2',
      );
      expect(
        assistant.callsOf('listPendingPlans').length,
        greaterThan(beforeSwitch),
      );
      expect(
        _keyObj(const ValueKey<String>('panel-conversation-conv-2')),
        findsOneWidget,
      );
      expect(_keyObj(const Key('plan-card-p-b')), findsOneWidget);
      expect(
        tester.widget<Text>(_keyObj(const Key('panel-pending-heading'))).data,
        '待审计划 · 2',
      );
    });
  });

  group('应用内悬浮助手', () {
    testWidgets('挂载 Logo/面板（只读无批准无输入区）；打开完整助手切 tab 并聚焦输入区', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway assistant = _assistantWith(
        'conv-1',
        title: '会话一',
        plans: <PlanPreview>[planOf('p-1', summary: '待确认')],
      );
      assistant.pendingPlans.add(planOf('p-1', summary: '待确认'));
      final _AppFakes fakes = _AppFakes(
        assistant: assistant,
        floatingGateway: _RecordingFloatingGateway(),
      );
      await pumpTeaApp(tester, overrides: fakes.overrides);

      expect(_keyObj(FloatingAssistantKeys.logo), findsOneWidget);
      await _openFloating(tester);
      expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.continueRecent), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.newConversation), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.openFull), findsOneWidget);
      expect(
        _keyObj(FloatingAssistantKeys.planView('p-1')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _keyObj(FloatingAssistantKeys.panel),
          matching: _keyObj(const Key('plan-approve-p-1')),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: _keyObj(FloatingAssistantKeys.panel),
          matching: _keyObj(const Key('plan-reject-p-1')),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: _keyObj(FloatingAssistantKeys.panel),
          matching: _keyObj(const Key('assistant-composer-input')),
        ),
        findsNothing,
      );
      expect(find.text('批准'), findsNothing);
      expect(find.text('拒绝'), findsNothing);

      await _tap(tester, _keyObj(FloatingAssistantKeys.openFull));
      expect(_key('page-assistant'), findsOneWidget);
      expect(_keyObj(const Key('assistant-shell')), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.panel), findsNothing);
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(TeaShell)),
      );
      expect(container.read(floatingAssistantOpenProvider), isFalse);
      expect(_keyObj(const Key('assistant-composer-input')), findsOneWidget);
      expect(_composerHasFocus(tester), isTrue);
    });

    testWidgets('助手页保持挂载时连续「打开完整助手 / 新建对话」都聚焦输入区（不交替丢请求）', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway assistant = _assistantWith('conv-1');
      final ConversationSummary created = summaryOf(
        'conv-created-1',
        title: '新对话',
      );
      assistant.conversations.add(created);
      assistant.createQueue.add(created);
      assistant.views['conv-created-1'] = viewOf('conv-created-1', title: '新对话');
      assistant.works['conv-created-1'] = ConversationWork.empty;
      final _AppFakes fakes = _AppFakes(
        assistant: assistant,
        floatingGateway: _RecordingFloatingGateway(),
      );
      await pumpTeaApp(tester, overrides: fakes.overrides);

      // 首次「打开完整助手」：从素材库切到助手 tab 并聚焦输入区。
      await _openFloating(tester);
      await _tap(tester, _keyObj(FloatingAssistantKeys.openFull));
      expect(_key('page-assistant'), findsOneWidget);
      expect(_composerHasFocus(tester), isTrue);
      final Element workspace = tester.element(
        _keyObj(const ValueKey<String>('assistant-workspace')),
      );

      // 把焦点移回壳层根节点（Esc 无浮层可关），助手页保持挂载。
      await _pressEscape(tester);
      expect(_composerHasFocus(tester), isFalse);
      expect(
        tester.element(
          _keyObj(const ValueKey<String>('assistant-workspace')),
        ),
        same(workspace),
      );

      // 第二次请求（新建对话）在同一挂载实例上再次聚焦输入区。
      await _openFloating(tester);
      await _tap(tester, _keyObj(FloatingAssistantKeys.newConversation));
      expect(_key('page-assistant'), findsOneWidget);
      expect(
        tester.element(
          _keyObj(const ValueKey<String>('assistant-workspace')),
        ),
        same(workspace),
      );
      expect(_composerHasFocus(tester), isTrue);

      // 第三次请求（再次打开完整助手）验证不会退回交替丢请求。
      await _pressEscape(tester);
      expect(_composerHasFocus(tester), isFalse);
      await _openFloating(tester);
      await _tap(tester, _keyObj(FloatingAssistantKeys.openFull));
      expect(_key('page-assistant'), findsOneWidget);
      expect(
        tester.element(
          _keyObj(const ValueKey<String>('assistant-workspace')),
        ),
        same(workspace),
      );
      expect(_composerHasFocus(tester), isTrue);

      // 保留「切回 tab 不抢焦点」：无新请求的普通 tab 往返不聚焦输入区。
      await _tapBottom(tester, TeaTab.library);
      expect(_key('page-library'), findsOneWidget);
      expect(_composerHasFocus(tester), isFalse);
      await _tapBottom(tester, TeaTab.assistant);
      expect(_key('page-assistant'), findsOneWidget);
      expect(_composerHasFocus(tester), isFalse);
    });

    testWidgets('悬浮助手「新建对话」：create→select→open(fresh) 后切助手 tab 并聚焦输入区', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway assistant = _assistantWith('conv-1');
      final ConversationSummary created = summaryOf(
        'conv-created-1',
        title: '新对话',
      );
      assistant.conversations.add(created);
      assistant.createQueue.add(created);
      assistant.views['conv-created-1'] = viewOf('conv-created-1', title: '新对话');
      assistant.works['conv-created-1'] = ConversationWork.empty;
      final _AppFakes fakes = _AppFakes(
        assistant: assistant,
        floatingGateway: _RecordingFloatingGateway(),
      );
      await pumpTeaApp(tester, overrides: fakes.overrides);

      await _openFloating(tester);
      await _tap(tester, _keyObj(FloatingAssistantKeys.newConversation));

      expect(assistant.callsOf('createConversation'), isNotEmpty);
      expect(assistant.callsOf('openAgentConversation'), isNotEmpty);
      expect(_key('page-assistant'), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.panel), findsNothing);
      expect(_keyObj(const Key('assistant-composer-input')), findsOneWidget);
      expect(_composerHasFocus(tester), isTrue);
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(TeaShell)),
      );
      expect(
        container.read(assistantConversationsProvider).activeRef,
        'conv-created-1',
      );
    });

    testWidgets('跨页保活：切换素材库/入库/助手/打标/百宝箱/设置/超搜后浮层打开态与挂载不丢', (
      WidgetTester tester,
    ) async {
      final _AppFakes fakes = _AppFakes(
        assistant: _assistantWith('conv-1'),
        floatingGateway: _RecordingFloatingGateway(),
      );
      await pumpTeaApp(
        tester,
        initialTab: TeaTab.library,
        overrides: fakes.overrides,
      );
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(TeaShell)),
      );
      await _openFloating(tester);
      expect(container.read(floatingAssistantOpenProvider), isTrue);

      for (final TeaTab tab in <TeaTab>[
        TeaTab.import,
        TeaTab.library,
        TeaTab.assistant,
        TeaTab.tagging,
        TeaTab.treasure,
      ]) {
        await _tapBottom(tester, tab);
        expect(_key('page-${tab.id}'), findsOneWidget);
        expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);
        expect(container.read(floatingAssistantOpenProvider), isTrue);
        expect(tester.takeException(), isNull);
      }

      await _tapKey(tester, 'settings-button');
      expect(_key('page-settings'), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);
      expect(container.read(floatingAssistantOpenProvider), isTrue);
      await _tapKey(tester, 'settings-back-button');
      expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);

      await _sendSuperSearchShortcut(tester);
      expect(_key('page-super-search'), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);
      expect(container.read(floatingAssistantOpenProvider), isTrue);
    });

    testWidgets('设置页开关联动：关闭后隐藏 Logo 只留 disabled 占位；重开恢复入口', (
      WidgetTester tester,
    ) async {
      final _RecordingFloatingGateway floating = _RecordingFloatingGateway();
      final _AppFakes fakes = _AppFakes(
        assistant: _assistantWith('conv-1'),
        floatingGateway: floating,
      );
      await pumpTeaApp(tester, overrides: fakes.overrides);
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(TeaShell)),
      );
      expect(_keyObj(FloatingAssistantKeys.logo), findsOneWidget);

      await _tapKey(tester, 'settings-button');
      await _tap(tester, _key('settings-floating-assistant-section'));
      await _tap(tester, _keyObj(FloatingAssistantKeys.settingsSwitch));
      expect(floating.saved, <bool>[false]);
      expect(container.read(floatingAssistantEnabledProvider), isFalse);
      await _tapKey(tester, 'settings-back-button');
      expect(_key('page-library'), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.logo), findsNothing);
      expect(_keyObj(FloatingAssistantKeys.disabled), findsOneWidget);

      await _tapKey(tester, 'settings-button');
      await _tap(tester, _key('settings-floating-assistant-section'));
      await _tap(tester, _keyObj(FloatingAssistantKeys.settingsSwitch));
      expect(floating.saved, <bool>[false, true]);
      expect(container.read(floatingAssistantEnabledProvider), isTrue);
      await _tapKey(tester, 'settings-back-button');
      expect(_keyObj(FloatingAssistantKeys.logo), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.disabled), findsNothing);
    });

    testWidgets('onViewPlan：从浮层切助手 tab，滚动到列表底部的目标待审计划并高亮/聚焦，不调审批', (
      WidgetTester tester,
    ) async {
      final List<PlanPreview> plans = <PlanPreview>[
        for (int i = 1; i <= 12; i += 1)
          planOf('p-${i.toString().padLeft(2, '0')}', summary: '待审计划 $i'),
      ];
      final FakeAssistantGateway assistant = _assistantWith(
        'conv-1',
        title: '会话一',
        plans: plans,
      );
      assistant.pendingPlans.addAll(plans);
      final _AppFakes fakes = _AppFakes(
        assistant: assistant,
        floatingGateway: _RecordingFloatingGateway(),
      );
      await pumpTeaApp(
        tester,
        size: const Size(960, 640),
        overrides: fakes.overrides,
      );
      expect(_key('page-library'), findsOneWidget);

      await _openFloating(tester);
      final Finder viewTarget = _keyObj(
        FloatingAssistantKeys.planView('p-12'),
      );
      await tester.ensureVisible(viewTarget);
      await tester.pumpAndSettle();
      await _tap(tester, viewTarget);

      expect(_key('page-assistant'), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.panel), findsNothing);
      expect(_keyObj(const Key('plan-card-p-12')), findsOneWidget);
      final Finder highlight = _keyObj(
        const Key('assistant-plan-highlight-p-12'),
      );
      expect(highlight, findsOneWidget);
      final Rect highlightRect = tester.getRect(highlight);
      final Rect cardRect = tester.getRect(_keyObj(const Key('plan-card-p-12')));
      final Rect panelRect = tester.getRect(
        _keyObj(const Key('assistant-right-panel')),
      );
      expect(panelRect.contains(highlightRect.center), isTrue);
      expect(cardRect.overlaps(panelRect), isTrue);
      expect((highlightRect.top - cardRect.top).abs(), lessThanOrEqualTo(2));
      expect((highlightRect.height - cardRect.height).abs(), lessThanOrEqualTo(2));
      final Focus hostFocus = tester.widget<Focus>(
        _keyObj(const ValueKey<String>('assistant-panel-focus-host')),
      );
      expect(hostFocus.focusNode!.hasFocus, isTrue);
      expect(assistant.callsOf('approvePlan'), isEmpty);
      expect(assistant.callsOf('rejectPlan'), isEmpty);
    });

    testWidgets('onViewPlan 重复触发：超搜往返与打开助手/新建对话往返后仍重挂待审面板并高亮聚焦', (
      WidgetTester tester,
    ) async {
      final List<PlanPreview> plans = <PlanPreview>[
        for (int i = 1; i <= 12; i += 1)
          planOf('p-${i.toString().padLeft(2, '0')}', summary: '待审计划 $i'),
      ];
      final FakeAssistantGateway assistant = _assistantWith(
        'conv-1',
        title: '会话一',
        plans: plans,
      );
      final ConversationSummary created = summaryOf(
        'conv-created-1',
        title: '新对话',
      );
      assistant.conversations.add(created);
      assistant.createQueue.add(created);
      assistant.views['conv-created-1'] = viewOf('conv-created-1', title: '新对话');
      assistant.works['conv-created-1'] = ConversationWork(
        plans: plans,
        operations: const <OperationSnapshot>[],
      );
      assistant.pendingPlans.addAll(plans);
      final _AppFakes fakes = _AppFakes(
        assistant: assistant,
        floatingGateway: _RecordingFloatingGateway(),
      );
      await pumpTeaApp(
        tester,
        size: const Size(960, 640),
        overrides: fakes.overrides,
      );
      expect(_key('page-library'), findsOneWidget);

      // 首次 onViewPlan：切助手 tab、面板在「待审」页签、滚到 p-12 并高亮聚焦。
      await _triggerOnViewPlan(tester, 'p-12');
      await _expectPlanRevealed(tester, 'p-12');
      expect(assistant.callsOf('approvePlan'), isEmpty);
      expect(assistant.callsOf('rejectPlan'), isEmpty);

      // 把右栏面板切离「待审」，确认后续重复请求确实重挂了面板。
      await _tap(tester, _key('panel-tab-tasks'));
      expect(_key('panel-tab-content-tasks'), findsOneWidget);
      expect(_key('panel-tab-content-plans'), findsNothing);

      // 往返 1：Ctrl+Shift+F 打开超搜再 Esc 关闭（助手页 Offstage 保活不卸载）。
      final Element workspace = tester.element(
        _keyObj(const ValueKey<String>('assistant-workspace')),
      );
      await _sendSuperSearchShortcut(tester);
      expect(_key('page-super-search'), findsOneWidget);
      expect(
        _key('panel-tab-content-tasks', skipOffstage: false),
        findsOneWidget,
      );
      expect(_key('panel-tab-content-plans', skipOffstage: false), findsNothing);
      await _pressEscape(tester);
      expect(_key('page-super-search'), findsNothing);
      expect(_key('page-assistant'), findsOneWidget);
      expect(
        tester.element(
          _keyObj(const ValueKey<String>('assistant-workspace')),
        ),
        same(workspace),
      );
      expect(_key('panel-tab-content-tasks'), findsOneWidget);
      expect(_key('panel-tab-content-plans'), findsNothing);
      expect(_keyObj(const Key('assistant-plan-highlight-p-12')), findsNothing);

      // 再次 onViewPlan：面板必须重挂回「待审」并重新定位高亮聚焦。
      await _triggerOnViewPlan(tester, 'p-12');
      await _expectPlanRevealed(tester, 'p-12');

      // 往返 2：切离「待审」→ 打开完整助手 → 再次 onViewPlan。
      await _tap(tester, _key('panel-tab-tasks'));
      expect(_key('panel-tab-content-tasks'), findsOneWidget);
      await _openFloating(tester);
      await _tap(tester, _keyObj(FloatingAssistantKeys.openFull));
      expect(_key('page-assistant'), findsOneWidget);
      expect(
        tester.element(
          _keyObj(const ValueKey<String>('assistant-workspace')),
        ),
        same(workspace),
      );
      expect(_key('panel-tab-content-tasks'), findsOneWidget);
      expect(_key('panel-tab-content-plans'), findsNothing);
      expect(_keyObj(const Key('assistant-plan-highlight-p-12')), findsNothing);
      await _triggerOnViewPlan(tester, 'p-12');
      await _expectPlanRevealed(tester, 'p-12');

      // 往返 3：切离「待审」→ 新建对话 → 再次 onViewPlan。
      await _tap(tester, _key('panel-tab-tasks'));
      expect(_key('panel-tab-content-tasks'), findsOneWidget);
      await _openFloating(tester);
      await _tap(tester, _keyObj(FloatingAssistantKeys.newConversation));
      expect(_key('page-assistant'), findsOneWidget);
      expect(assistant.callsOf('createConversation'), isNotEmpty);
      expect(_key('panel-tab-content-tasks'), findsOneWidget);
      expect(_key('panel-tab-content-plans'), findsNothing);
      await _triggerOnViewPlan(tester, 'p-12');
      await _expectPlanRevealed(tester, 'p-12');
      expect(assistant.callsOf('approvePlan'), isEmpty);
      expect(assistant.callsOf('rejectPlan'), isEmpty);
    });
  });

  group('Esc 优先级与查看器共存', () {
    testWidgets('浮层打开时 Esc 先关超级搜索，再关浮层；不误关下层', (
      WidgetTester tester,
    ) async {
      final _AppFakes fakes = _AppFakes(
        assistant: _assistantWith('conv-1'),
        floatingGateway: _RecordingFloatingGateway(),
      );
      await pumpTeaApp(tester, overrides: fakes.overrides);
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(TeaShell)),
      );
      await _openFloating(tester);
      await _sendSuperSearchShortcut(tester);
      expect(_key('page-super-search'), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);

      await _pressEscape(tester);
      expect(_key('page-super-search'), findsNothing);
      expect(_key('page-library'), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);
      expect(container.read(floatingAssistantOpenProvider), isTrue);

      await _pressEscape(tester);
      expect(_keyObj(FloatingAssistantKeys.panel), findsNothing);
      expect(container.read(floatingAssistantOpenProvider), isFalse);
      expect(_key('page-library'), findsOneWidget);
    });

    testWidgets('浮层打开时 Esc 先关设置并返回原处，再关浮层', (
      WidgetTester tester,
    ) async {
      final _AppFakes fakes = _AppFakes(
        assistant: _assistantWith('conv-1'),
        floatingGateway: _RecordingFloatingGateway(),
      );
      await pumpTeaApp(tester, overrides: fakes.overrides);
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(TeaShell)),
      );
      await _openFloating(tester);
      await _tapKey(tester, 'settings-button');
      expect(_key('page-settings'), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);

      await _pressEscape(tester);
      expect(_key('page-settings'), findsNothing);
      expect(_key('page-library'), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);
      expect(container.read(floatingAssistantOpenProvider), isTrue);

      await _pressEscape(tester);
      expect(_keyObj(FloatingAssistantKeys.panel), findsNothing);
      expect(container.read(floatingAssistantOpenProvider), isFalse);
    });

    testWidgets('对话框层由组件自理：Esc 先关重置确认框，再关设置，再关浮层', (
      WidgetTester tester,
    ) async {
      final _AppFakes fakes = _AppFakes(
        assistant: _assistantWith('conv-1'),
        floatingGateway: _RecordingFloatingGateway(),
      );
      await pumpTeaApp(
        tester,
        overrides: fakes.overrides,
      );
      await _openFloating(tester);
      await _tapKey(tester, 'settings-button');
      expect(_key('page-settings'), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);

      await _tap(tester, _key('reset-option-assets'));
      expect(
        tester.widget<TeaButton>(_key('reset-run-button')).onPressed,
        isNotNull,
      );
      await _tap(tester, _key('reset-run-button'));
      expect(find.text('重置应用数据'), findsOneWidget);
      expect(_key('page-settings'), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);

      await _pressEscape(tester);
      expect(find.text('重置应用数据'), findsNothing);
      expect(_key('page-settings'), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);

      await _pressEscape(tester);
      expect(_key('page-settings'), findsNothing);
      expect(_key('page-library'), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);

      await _pressEscape(tester);
      expect(_keyObj(FloatingAssistantKeys.panel), findsNothing);
    });

    testWidgets('查看器与浮层共存：查看器期间浮层 Offstage/排除焦点；Esc 先关查看器再关浮层', (
      WidgetTester tester,
    ) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[
          for (int i = 1; i <= 3; i += 1) buildAsset(i),
        ],
        tagTree: <LibraryTagNode>[
          buildNode(buildTag(1, '茶')),
        ],
      );
      final FakeViewerGateway viewer = FakeViewerGateway();
      for (int i = 1; i <= 3; i += 1) {
        viewer.assets[i] = testImageAsset(i);
      }
      final _AppFakes fakes = _AppFakes(
        assistant: _assistantWith('conv-1'),
        floatingGateway: _RecordingFloatingGateway(),
      );
      await pumpTeaApp(
        tester,
        initialTab: TeaTab.library,
        overrides: <Override>[
          ...fakes.overrides,
          libraryBackendProvider.overrideWithValue(backend),
          handoffGatewayProvider.overrideWithValue(FakeHandoffGateway()),
          trashGatewayProvider.overrideWithValue(FakeTrashGateway()),
          viewerGatewayProvider.overrideWithValue(viewer),
          viewerImageBuilderProvider.overrideWithValue(testImageViewerBuilder()),
        ],
      );
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(TeaShell)),
      );
      await _openFloating(tester);
      expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);

      await _doubleTap(tester, _keyObj(const Key('library-card-1')));
      expect(_keyObj(const ValueKey<String>('viewer-overlay')), findsOneWidget);
      // 浮层在查看器期间不可见、不接收焦点，但仍挂载并保留打开态。
      expect(_keyObj(FloatingAssistantKeys.logo), findsNothing);
      expect(_keyObj(FloatingAssistantKeys.panel), findsNothing);
      expect(
        _keyObj(FloatingAssistantKeys.panel, skipOffstage: false),
        findsOneWidget,
      );
      expect(container.read(floatingAssistantOpenProvider), isTrue);
      expect(_viewerOwnsFocus(), isTrue);

      await _pressEscape(tester);
      expect(_keyObj(const ValueKey<String>('viewer-overlay')), findsNothing);
      expect(_keyObj(FloatingAssistantKeys.logo), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);
      expect(container.read(floatingAssistantOpenProvider), isTrue);

      await _pressEscape(tester);
      expect(_keyObj(FloatingAssistantKeys.panel), findsNothing);
      expect(container.read(floatingAssistantOpenProvider), isFalse);
      expect(_key('page-library'), findsOneWidget);
    });
  });

  group('跨页流程与能力一致性', () {
    testWidgets('素材库「交给助手」→ 右栏选择卡「查看本次结果」→ 只读结果视图 → 退出回网格', (
      WidgetTester tester,
    ) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[
          for (int i = 1; i <= 3; i += 1) buildAsset(i),
        ],
        tagTree: <LibraryTagNode>[
          buildNode(buildTag(1, '茶')),
        ],
      );
      final FakeHandoffGateway handoff = FakeHandoffGateway();
      handoff.onCreateConversation = (String title) async => 'conv-1';
      handoff.onPage = (String selectionRef, int offset, int limit) async {
        return resultPage(
          selectionRef: selectionRef,
          query: '素材库中的选择',
          snapshot: 1,
          available: 1,
          items: <SelectionAsset>[resultAsset(1)],
        );
      };
      final FakeAssistantGateway assistant = _assistantWith(
        'conv-1',
        title: '素材库交接',
        links: const <ConversationLink>[
          ConversationLink(kind: 'selection', reference: 'sel_1'),
        ],
      );
      final _AppFakes fakes = _AppFakes(
        assistant: assistant,
        floatingGateway: _RecordingFloatingGateway(),
      );
      await pumpTeaApp(
        tester,
        initialTab: TeaTab.library,
        overrides: <Override>[
          ...fakes.overrides,
          libraryBackendProvider.overrideWithValue(backend),
          handoffGatewayProvider.overrideWithValue(handoff),
          trashGatewayProvider.overrideWithValue(FakeTrashGateway()),
        ],
      );
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(TeaShell)),
      );

      await _tap(tester, _keyObj(const Key('library-card-1')));
      // 卡片同时注册 onTap/onDoubleTap：单击要等双击判定窗口结束后才落选择。
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(_key('library-selected-count')).data,
        '已选 1 项',
      );
      await _tapKey(tester, 'library-handoff');
      expect(_key('handoff-dialog'), findsOneWidget);
      await _tapKey(tester, 'handoff-confirm');

      // 交接成功：素材库结果单槽已写入，并切到助手 tab 的对应会话。
      expect(_key('page-assistant'), findsOneWidget);
      expect(
        container.read(selectionResultProvider).target?.selectionRef,
        'sel_1',
      );
      expect(handoff.createdTitles, isNotEmpty);
      expect(handoff.linkRequests.single.conversationRef, 'conv-1');
      expect(handoff.linkRequests.single.kind, 'selection');
      expect(handoff.linkRequests.single.reference, 'sel_1');
      expect(assistant.callsOf('openAgentConversation'), isNotEmpty);

      await _tap(tester, _keyObj(const Key('panel-tab-selections')));
      expect(_keyObj(const Key('selection-card-sel_1')), findsOneWidget);
      final Finder openResult = _keyObj(
        const Key('selection-open-result-sel_1'),
      );
      expect(openResult, findsOneWidget);
      await _tap(tester, openResult);

      expect(_key('page-library'), findsOneWidget);
      expect(_keyObj(const Key('selection-result-view')), findsOneWidget);
      expect(
        handoff.pageRequests.last.selectionRef,
        'sel_1',
      );
      expect(assistant.callsOf('approvePlan'), isEmpty);
      expect(assistant.callsOf('rejectPlan'), isEmpty);

      await _tapKey(tester, 'selection-result-exit');
      expect(_keyObj(const Key('selection-result-view')), findsNothing);
      expect(container.read(selectionResultProvider).target, isNull);
      expect(_keyObj(const Key('library-card-1')), findsOneWidget);
    });

    testWidgets('平台能力一致（W3-A 观察 3）：根 ProviderScope 覆盖 platformCapabilitiesProvider，页面与会话层同源', (
      WidgetTester tester,
    ) async {
      final PlatformCapabilities macos = PlatformCapabilities.placeholder(
        platform: TargetPlatform.macOS,
        managedOllama: false,
        agentHost: false,
      );
      final FakeAssistantGateway assistant = FakeAssistantGateway();
      final _AppFakes fakes = _AppFakes(
        assistant: assistant,
        floatingGateway: _RecordingFloatingGateway(),
      );
      final TeaAppHarness harness = await _pumpRootScopeApp(
        tester,
        capabilities: macos,
        initialTab: TeaTab.assistant,
        overrides: fakes.overrides,
      );
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(TeaShell)),
      );

      // 桥接替身默认回报 Windows 能力；根覆盖后页面与会话层都读到 macOS。
      expect(harness.bridge.platformCapabilities['agentHost'], isTrue);
      final PlatformCapabilities resolved = await container.read(
        platformCapabilitiesProvider.future,
      );
      await tester.pump();
      expect(resolved, macos);
      expect(resolved.agentHost, isFalse);
      expect(
        container.read(platformCapabilitiesProvider),
        isA<AsyncData<PlatformCapabilities>>(),
      );
      expect(
        container.read(agentHostAvailabilityProvider),
        AgentHostAvailability.unsupported,
      );
      expect(find.textContaining('当前平台不提供本机 AI 助手'), findsOneWidget);

      final AssistantSessionContract session = container.read(
        assistantSessionContractProvider,
      );
      await expectLater(session.ensureHost(), throwsA(isA<TeaAppError>()));
      expect(assistant.callsOf('agentHostStart'), isEmpty);
      expect(assistant.callsOf('openAgentConversation'), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('960×640 紧凑无 overflow 冒烟：真实助手/打标/设置页 + 浮层打开', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway assistant = _assistantWith(
        'conv-1',
        title: '会话一',
        plans: <PlanPreview>[planOf('p-1', summary: '紧凑待审')],
      );
      assistant.pendingPlans.add(planOf('p-1', summary: '紧凑待审'));
      final _AppFakes fakes = _AppFakes(
        assistant: assistant,
        floatingGateway: _RecordingFloatingGateway(),
      );
      await pumpTeaApp(
        tester,
        initialTab: TeaTab.library,
        size: const Size(960, 640),
        overrides: fakes.overrides,
      );
      await _openFloating(tester);
      expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);
      expect(tester.takeException(), isNull);

      for (final TeaTab tab in <TeaTab>[
        TeaTab.import,
        TeaTab.library,
        TeaTab.assistant,
        TeaTab.tagging,
        TeaTab.treasure,
      ]) {
        await _tapBottom(tester, tab);
        expect(_key('page-${tab.id}'), findsOneWidget);
        expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      // 打标页进入设置并聚焦 AI 区：960×640 + 浮层同时存在仍无 overflow。
      await _tapBottom(tester, TeaTab.tagging);
      await _tapKey(tester, 'ai-tagging-open-settings');
      expect(_key('page-settings'), findsOneWidget);
      expect(_key('settings-ai-focus-highlight'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _tapKey(tester, 'settings-back-button');
      expect(_key('page-tagging'), findsOneWidget);
      expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);

      await _tapBottom(tester, TeaTab.library);
      await _sendSuperSearchShortcut(tester);
      expect(_key('page-super-search'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _pressEscape(tester);
      expect(_key('page-super-search'), findsNothing);
      expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);
      await _pressEscape(tester);
      expect(_keyObj(FloatingAssistantKeys.panel), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
