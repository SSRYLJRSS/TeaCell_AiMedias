import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/contracts/platform_capabilities.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs_store.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_banner.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_button.dart';
import 'package:teacell_ai_media_manager/features/assistant/assistant_page.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/widgets/chat_message_list.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/widgets/composer.dart';
import 'package:teacell_ai_media_manager/features/floating_assistant/floating_assistant.dart';

import '../../helpers/fake_bridge_client.dart';
import '../../helpers/pump_tea_app.dart';
import '../assistant/chat/assistant_test_support.dart';

PlatformCapabilities _windowsCaps() => PlatformCapabilities.fromBridgeJson(
  FakeBridgeClient.defaultPlatformCapabilities(),
);

PlatformCapabilities _macCaps() => PlatformCapabilities.fromBridgeJson(
  FakeBridgeClient.defaultPlatformCapabilities(os: 'macos', agentHost: false),
);

class _MainContent extends StatelessWidget {
  const _MainContent({
    required this.focusNode,
    required this.autofocus,
    required this.onAction,
  });

  final FocusNode focusNode;
  final bool autofocus;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(80, 80, 0, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: 220,
              child: TextField(
                key: const Key('main-input'),
                focusNode: focusNode,
                autofocus: autofocus,
              ),
            ),
            const SizedBox(height: 12),
            TextButton(
              key: const Key('main-action'),
              onPressed: onAction,
              child: const Text('主页面按钮'),
            ),
          ],
        ),
      ),
    );
  }
}

class _OverlayRun {
  const _OverlayRun({
    required this.gateway,
    required this.bridge,
    required this.mainFocus,
  });

  final FakeAssistantGateway gateway;
  final FakeBridgeClient bridge;
  final FocusNode mainFocus;
}

Future<_OverlayRun> _pumpOverlay(
  WidgetTester tester, {
  required FakeBridgeClient bridge,
  FakeAssistantGateway? gateway,
  PlatformCapabilities? capabilities,
  bool passCapabilities = true,
  Size size = const Size(960, 640),
  ThemeMode themeMode = ThemeMode.light,
  FocusNode? mainFocus,
  bool mainAutofocus = false,
  VoidCallback? onMainAction,
  VoidCallback? onOpenAssistant,
  VoidCallback? onNewConversation,
  ValueChanged<String>? onViewPlan,
  VoidCallback? onEscape,
  List<Override> extraOverrides = const <Override>[],
  bool settle = true,
}) async {
  final FakeAssistantGateway resolvedGateway =
      gateway ?? FakeAssistantGateway();
  final FocusNode resolvedFocus = mainFocus ?? FocusNode();
  if (mainFocus == null) {
    addTearDown(resolvedFocus.dispose);
  }
  final PlatformCapabilities? overlayCaps = passCapabilities
      ? (capabilities ?? _windowsCaps())
      : null;
  await pumpTeaPage(
    tester,
    bridge: bridge,
    size: size,
    themeMode: themeMode,
    settle: settle,
    overrides: <Override>[
      assistantGatewayProvider.overrideWithValue(resolvedGateway),
      assistantRetryDelayProvider.overrideWithValue(Duration.zero),
      ...extraOverrides,
    ],
    page: Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Positioned.fill(
            child: _MainContent(
              focusNode: resolvedFocus,
              autofocus: mainAutofocus,
              onAction: onMainAction ?? () {},
            ),
          ),
          Positioned.fill(
            child: FloatingAssistantOverlay(
              capabilities: overlayCaps,
              onOpenAssistant: onOpenAssistant,
              onNewConversation: onNewConversation,
              onViewPlan: onViewPlan,
              onEscape: onEscape,
            ),
          ),
        ],
      ),
    ),
  );
  return _OverlayRun(
    gateway: resolvedGateway,
    bridge: bridge,
    mainFocus: resolvedFocus,
  );
}

Future<void> _waitForRealAsync(WidgetTester tester, {int cycles = 30}) async {
  for (int i = 0; i < cycles; i++) {
    await tester.pump();
    await tester.runAsync<void>(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  await tester.pumpAndSettle();
}

Future<FloatingAssistantPos?> _persistedPos(
  WidgetTester tester,
  FakeBridgeClient bridge,
) async {
  final FloatingAssistantPos? result = await tester.runAsync<
    FloatingAssistantPos?
  >(() async {
    final UiPrefsLoadResult loaded = await UiPrefsStore(bridge: bridge).load();
    return loaded.prefs.floatingAssistantPos;
  });
  return result;
}

void _writeRawPrefs(Directory dir, String content) {
  File(
    '${dir.path}${Platform.pathSeparator}ui_prefs.json',
  ).writeAsStringSync(content);
}

Future<void> _dragLogo(
  WidgetTester tester,
  Offset delta, {
  bool waitForPersist = true,
}) async {
  final Offset center = tester.getCenter(
    find.byKey(FloatingAssistantKeys.logo),
  );
  final TestGesture gesture = await tester.startGesture(center);
  await gesture.moveBy(Offset(delta.dx / 2, delta.dy / 2));
  await tester.pump();
  await gesture.moveBy(Offset(delta.dx / 2, delta.dy / 2));
  await tester.pump();
  await gesture.up();
  await tester.pump();
  if (waitForPersist) {
    await _waitForRealAsync(tester);
  } else {
    await tester.pump();
  }
}

void main() {
  late Directory tempDir;
  late FakeBridgeClient bridge;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('floating_assistant_ui_');
    bridge = FakeBridgeClient(dataDir: tempDir.path);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('挂载与打开准备', () {
    testWidgets('300ms 内不抢焦点、空区域放行主页面点击，默认 48px Logo 在左下安全区', (
      WidgetTester tester,
    ) async {
      int mainTaps = 0;
      final FocusNode mainFocus = FocusNode();
      addTearDown(mainFocus.dispose);
      final _OverlayRun run = await _pumpOverlay(
        tester,
        bridge: bridge,
        mainFocus: mainFocus,
        mainAutofocus: true,
        onMainAction: () => mainTaps += 1,
        settle: false,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump(const Duration(milliseconds: 150));

      expect(mainFocus.hasFocus, isTrue);
      expect(find.byKey(FloatingAssistantKeys.logo), findsOneWidget);
      expect(find.byKey(FloatingAssistantKeys.panel), findsNothing);
      expect(run.gateway.calls, isEmpty);

      final Rect logo = tester.getRect(
        find.byKey(FloatingAssistantKeys.logo),
      );
      expect(logo.size, const Size(48, 48));
      expect(logo.left, 16);
      expect(logo.bottom, 640 - 50 - 16);
      expect(logo.top, greaterThanOrEqualTo(44 + 16));
      expect(logo.bottom, lessThanOrEqualTo(640 - 50));

      await tester.tap(find.byKey(const Key('main-action')));
      await tester.pump();
      expect(mainTaps, 1);
    });

    testWidgets('点击 Logo 打开卡片并准备最近非归档会话，不启动 Host', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.conversations.addAll(<ConversationSummary>[
        summaryOf('c-archived', updatedAtUnixSeconds: 999, archived: true),
        summaryOf('c-old', title: '旧对话', updatedAtUnixSeconds: 100),
        summaryOf('c-new', title: '最近对话', updatedAtUnixSeconds: 200),
      ]);
      gateway.views['c-new'] = viewOf('c-new', title: '最近对话');
      await _pumpOverlay(tester, bridge: bridge, gateway: gateway);

      await tester.tap(find.byKey(FloatingAssistantKeys.logo));
      await tester.pumpAndSettle();

      expect(find.byKey(FloatingAssistantKeys.panel), findsOneWidget);
      expect(find.text('继续最近对话'), findsOneWidget);
      expect(find.text('新建对话'), findsOneWidget);
      expect(find.text('打开完整助手'), findsOneWidget);
      expect(gateway.callsOf('listConversations'), hasLength(1));
      expect(gateway.lastCallOf('getConversation')?.args['conversationRef'], 'c-new');
      expect(
        gateway.callsOf('getConversationWork').last.args['conversationRef'],
        'c-new',
      );
      expect(gateway.methods(), isNot(contains('agentHostStart')));
      expect(gateway.methods(), isNot(contains('openAgentConversation')));
      expect(
        gateway.methods(),
        isNot(contains('approvePlan')),
      );
      expect(
        gateway.methods(),
        isNot(contains('rejectPlan')),
      );

      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(FloatingAssistantOverlay)),
      );
      expect(
        container.read(assistantConversationsProvider).activeRef,
        'c-new',
      );
      expect(container.read(floatingAssistantOpenProvider), isTrue);

      final List<Focus> panelFoci = tester
          .widgetList<Focus>(
            find.descendant(
              of: find.byKey(FloatingAssistantKeys.panel),
              matching: find.byType(Focus),
            ),
          )
          .toList();
      expect(
        panelFoci.any(
          (Focus focus) => focus.focusNode?.hasFocus ?? false,
        ),
        isTrue,
      );
    });

    testWidgets('打开后的卡片在 960×640 与 1366×768 内不越过顶栏/底栏且不越界', (
      WidgetTester tester,
    ) async {
      for (final Size size in <Size>[
        const Size(960, 640),
        const Size(1366, 768),
      ]) {
        final FakeAssistantGateway gateway = FakeAssistantGateway();
        gateway.conversations.add(summaryOf('c1', title: '布局会话'));
        await _pumpOverlay(
          tester,
          bridge: bridge,
          gateway: gateway,
          size: size,
        );
        await tester.tap(find.byKey(FloatingAssistantKeys.logo));
        await tester.pumpAndSettle();

        final Rect logo = tester.getRect(
          find.byKey(FloatingAssistantKeys.logo),
        );
        final Rect panel = tester.getRect(
          find.byKey(FloatingAssistantKeys.panel),
        );
        expect(logo.left, greaterThanOrEqualTo(16));
        expect(logo.right, lessThanOrEqualTo(size.width - 16));
        expect(logo.top, greaterThanOrEqualTo(44 + 16));
        expect(
          logo.bottom,
          lessThanOrEqualTo(size.height - 50 - 16),
        );
        expect(panel.left, greaterThanOrEqualTo(16));
        expect(panel.right, lessThanOrEqualTo(size.width - 16));
        expect(panel.top, greaterThanOrEqualTo(44 + 16));
        expect(
          panel.bottom,
          lessThanOrEqualTo(size.height - 50 - 16),
        );
        // 收起面板，避免同一测试内的 ProviderScope 复用打开态影响下一档尺寸。
        await tester.tap(find.byKey(FloatingAssistantKeys.close));
        await tester.pumpAndSettle();
      }
    });
  });

  group('继续最近对话 / 新建 / 打开完整助手', () {
    testWidgets('继续最近对话：hydrate 后 open(resume) 并触发 onOpenAssistant', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.conversations.add(summaryOf('c1', title: '最近会话'));
      gateway.views['c1'] = viewOf('c1', title: '最近会话');
      int openAssistantCalls = 0;
      await _pumpOverlay(
        tester,
        bridge: bridge,
        gateway: gateway,
        onOpenAssistant: () => openAssistantCalls += 1,
      );
      await tester.tap(find.byKey(FloatingAssistantKeys.logo));
      await tester.pumpAndSettle();
      expect(openAssistantCalls, 0);
      expect(gateway.callsOf('agentHostStart'), isEmpty);

      await tester.tap(find.byKey(FloatingAssistantKeys.continueRecent));
      await tester.pumpAndSettle();

      expect(openAssistantCalls, 1);
      expect(gateway.callsOf('agentHostStart'), hasLength(1));
      final AssistantCall? openCall = gateway.lastCallOf(
        'openAgentConversation',
      );
      expect(openCall?.args['conversationRef'], 'c1');
      expect(openCall?.args['mode'], 'resume');
      // 浮层动作只 resume，绝不触发审批/取消/执行网关。
      for (final String forbidden in <String>[
        'approvePlan',
        'rejectPlan',
        'cancelOperation',
        'resumeOperation',
        'startOperation',
      ]) {
        expect(gateway.methods(), isNot(contains(forbidden)));
      }
    });

    testWidgets('没有对话时点击继续只显示提示，不启动 Host', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      int openAssistantCalls = 0;
      await _pumpOverlay(
        tester,
        bridge: bridge,
        gateway: gateway,
        onOpenAssistant: () => openAssistantCalls += 1,
      );
      await tester.tap(find.byKey(FloatingAssistantKeys.logo));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(FloatingAssistantKeys.continueRecent));
      await tester.pumpAndSettle();

      expect(find.byKey(FloatingAssistantKeys.notice), findsOneWidget);
      expect(find.text('还没有对话，点「新建对话」开始。'), findsOneWidget);
      expect(openAssistantCalls, 0);
      expect(gateway.methods(), isNot(contains('agentHostStart')));
      expect(gateway.methods(), isNot(contains('openAgentConversation')));
    });

    testWidgets('新建对话：create 新对话 → select → open(mode=new) → onNewConversation', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.nextCreatedRef = 'conv-new';
      int newCalls = 0;
      int openCalls = 0;
      await _pumpOverlay(
        tester,
        bridge: bridge,
        gateway: gateway,
        onOpenAssistant: () => openCalls += 1,
        onNewConversation: () => newCalls += 1,
      );
      await tester.tap(find.byKey(FloatingAssistantKeys.logo));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(FloatingAssistantKeys.newConversation));
      await tester.pumpAndSettle();

      expect(gateway.lastCallOf('createConversation')?.args['title'], '新对话');
      expect(gateway.lastCallOf('getConversation')?.args['conversationRef'], 'conv-new');
      final AssistantCall? openCall = gateway.lastCallOf('openAgentConversation');
      expect(openCall?.args['conversationRef'], 'conv-new');
      expect(openCall?.args['mode'], 'new');
      expect(newCalls, 1);
      expect(openCalls, 0);
    });

    testWidgets('打开完整助手只回调导航，不启动 Host', (WidgetTester tester) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      int openCalls = 0;
      await _pumpOverlay(
        tester,
        bridge: bridge,
        gateway: gateway,
        onOpenAssistant: () => openCalls += 1,
      );
      await tester.tap(find.byKey(FloatingAssistantKeys.logo));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(FloatingAssistantKeys.openFull));
      await tester.pumpAndSettle();

      expect(openCalls, 1);
      expect(gateway.methods(), isNot(contains('agentHostStart')));
      expect(gateway.methods(), isNot(contains('openAgentConversation')));
      expect(find.byKey(FloatingAssistantKeys.panel), findsOneWidget);
    });
  });

  group('待确认计划只读摘要', () {
    testWidgets('只列 pending 摘要与「查看并确认」，不出现审批/取消/执行按钮也不调网关动作', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.conversations.add(summaryOf('c1', title: '导出计划'));
      gateway.views['c1'] = viewOf('c1', title: '导出计划');
      gateway.works['c1'] = ConversationWork(
        plans: <PlanPreview>[
          planOf(
            'plan-pending',
            capability: 'exports.prepare',
            summary: '导出 2 项素材',
          ),
          planOf(
            'plan-approved',
            reviewStatus: 'approved',
            capability: 'exports.prepare',
            summary: '已批准摘要不应出现',
          ),
          planOf(
            'plan-expired',
            reviewStatus: 'expired',
            capability: 'tagging.prepare',
            summary: '过期摘要不应出现',
          ),
        ],
        operations: const <OperationSnapshot>[],
      );
      final List<String> viewed = <String>[];
      await _pumpOverlay(
        tester,
        bridge: bridge,
        gateway: gateway,
        onViewPlan: viewed.add,
      );
      await tester.tap(find.byKey(FloatingAssistantKeys.logo));
      await tester.pumpAndSettle();

      expect(find.byKey(FloatingAssistantKeys.plans), findsOneWidget);
      expect(find.text('准备导出 · 2 项 · 导出 2 项素材'), findsOneWidget);
      expect(find.textContaining('已批准摘要不应出现'), findsNothing);
      expect(find.textContaining('过期摘要不应出现'), findsNothing);
      expect(find.text('查看并确认'), findsOneWidget);
      expect(
        find.byKey(FloatingAssistantKeys.planView('plan-pending')),
        findsOneWidget,
      );
      expect(
        find.byKey(FloatingAssistantKeys.planView('plan-approved')),
        findsNothing,
      );

      final List<String> buttonLabels = tester
          .widgetList<TeaButton>(find.byType(TeaButton))
          .map((TeaButton button) => button.label)
          .toList();
      for (final String forbidden in <String>[
        '批准',
        '全部确认',
        '拒绝',
        '取消',
        '执行',
        '清空',
      ]) {
        expect(
          buttonLabels.any((String label) => label.contains(forbidden)),
          isFalse,
          reason: '浮层不得出现按钮：$forbidden',
        );
      }

      await tester.tap(
        find.byKey(FloatingAssistantKeys.planView('plan-pending')),
      );
      await tester.pump();
      expect(viewed, <String>['plan-pending']);

      for (final String forbidden in <String>[
        'approvePlan',
        'rejectPlan',
        'cancelOperation',
        'resumeOperation',
        'startOperation',
      ]) {
        expect(gateway.methods(), isNot(contains(forbidden)));
      }
    });
  });

  group('不塞完整历史与工作台', () {
    testWidgets('打开带历史、草稿与任务工作的会话，只显示三入口与待审摘要，不渲染消息列表/输入区/工作台', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.conversations.add(summaryOf('c1', title: '导出计划'));
      gateway.views['c1'] = viewOf(
        'c1',
        title: '导出计划',
        drafts: <ConversationDraft>[assistantDraftOf('草稿正文不应出现在浮层')],
      );
      gateway.works['c1'] = ConversationWork(
        plans: <PlanPreview>[
          planOf(
            'plan-a',
            capability: 'exports.prepare',
            summary: '导出 2 项素材',
          ),
          planOf(
            'plan-b',
            capability: 'tagging.prepare',
            summary: '打标 3 项素材',
          ),
        ],
        operations: <OperationSnapshot>[operationOf('op-running')],
      );
      gateway.histories['c1'] = const <AgentHistoryMessage>[
        AgentHistoryMessage(
          id: 'h1',
          role: AgentMessageRole.user,
          text: '历史提问正文不应出现在浮层',
        ),
        AgentHistoryMessage(
          id: 'h2',
          role: AgentMessageRole.assistant,
          text: '历史回答正文不应出现在浮层',
        ),
      ];
      await _pumpOverlay(tester, bridge: bridge, gateway: gateway);
      await tester.tap(find.byKey(FloatingAssistantKeys.logo));
      await tester.pumpAndSettle();

      // 先证明历史、草稿与任务工作已进入共享状态，下面的负向缺席断言才有意义。
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(FloatingAssistantOverlay)),
      );
      final AssistantSessionState session = container.read(
        assistantSessionProvider,
      );
      final ConversationRuntime runtime = session.runtimeOf('c1');
      expect(
        runtime.messages.map((AgentMessage message) => message.text),
        containsAll(<String>[
          '历史提问正文不应出现在浮层',
          '历史回答正文不应出现在浮层',
        ]),
      );
      expect(session.operations, contains('op-running'));
      expect(
        container
            .read(assistantConversationsProvider)
            .draftsByConversation['c1']?[assistantDraftKind]?['text'],
        '草稿正文不应出现在浮层',
      );

      final Finder panel = find.byKey(FloatingAssistantKeys.panel);
      expect(panel, findsOneWidget);

      // 历史消息正文与草稿正文一律不进入浮层。
      expect(find.textContaining('历史提问正文'), findsNothing);
      expect(find.textContaining('历史回答正文'), findsNothing);
      expect(find.textContaining('草稿正文'), findsNothing);

      // 不渲染消息列表、输入区与工作台组件/文案。
      for (final Finder absent in <Finder>[
        find.byType(AssistantChatMessageList),
        find.byType(AssistantComposer),
        find.descendant(
          of: panel,
          matching: find.byType(AssistantChatMessageList),
        ),
        find.descendant(of: panel, matching: find.byType(AssistantComposer)),
        find.descendant(of: panel, matching: find.byType(TextField)),
        find.descendant(of: panel, matching: find.byType(EditableText)),
        find.descendant(
          of: panel,
          matching: find.byKey(const Key('assistant-message-list')),
        ),
        find.descendant(
          of: panel,
          matching: find.byKey(const Key('assistant-composer-input')),
        ),
        find.descendant(of: panel, matching: find.textContaining('工作台')),
        find.descendant(of: panel, matching: find.textContaining('op-running')),
      ]) {
        expect(absent, findsNothing);
      }

      // 浮层内按钮只有 3 个入口 + 每个待审计划 1 个「查看并确认」。
      final List<String> labels = tester
          .widgetList<TeaButton>(
            find.descendant(of: panel, matching: find.byType(TeaButton)),
          )
          .map((TeaButton button) => button.label)
          .toList();
      expect(labels, <String>[
        '继续最近对话',
        '新建对话',
        '打开完整助手',
        '查看并确认',
        '查看并确认',
      ]);
      expect(
        find.descendant(of: panel, matching: find.text('查看并确认')),
        findsNWidgets(2),
      );
      expect(
        find.byKey(FloatingAssistantKeys.planView('plan-a')),
        findsOneWidget,
      );
      expect(
        find.byKey(FloatingAssistantKeys.planView('plan-b')),
        findsOneWidget,
      );
    });
  });

  group('Esc、焦点与外部关闭', () {
    testWidgets('面板内 Esc 关闭并调用 onEscape，焦点还给 Logo，可再次 Enter 打开', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.conversations.add(summaryOf('c1'));
      int escapeCalls = 0;
      await _pumpOverlay(
        tester,
        bridge: bridge,
        gateway: gateway,
        onEscape: () => escapeCalls += 1,
      );
      await tester.tap(find.byKey(FloatingAssistantKeys.logo));
      await tester.pumpAndSettle();
      expect(find.byKey(FloatingAssistantKeys.panel), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(escapeCalls, 1);
      expect(find.byKey(FloatingAssistantKeys.panel), findsNothing);

      // 焦点在 Logo 上时 Enter 能重新打开。
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byKey(FloatingAssistantKeys.panel), findsOneWidget);
      expect(escapeCalls, 1);

      // 关闭按钮同样收起并把焦点交还 Logo。
      await tester.tap(find.byKey(FloatingAssistantKeys.close));
      await tester.pumpAndSettle();
      expect(find.byKey(FloatingAssistantKeys.panel), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byKey(FloatingAssistantKeys.panel), findsOneWidget);
    });

    testWidgets('外部 dismiss 消耗一次打开态；未聚焦面板时关闭不抢主页面焦点', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.conversations.add(summaryOf('c1'));
      final FocusNode mainFocus = FocusNode();
      addTearDown(mainFocus.dispose);
      await _pumpOverlay(
        tester,
        bridge: bridge,
        gateway: gateway,
        mainFocus: mainFocus,
      );
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(FloatingAssistantOverlay)),
      );
      final FloatingAssistantDismissController dismiss = container.read(
        floatingAssistantDismissProvider,
      );

      container.read(floatingAssistantOpenProvider.notifier).open();
      await tester.pumpAndSettle();
      expect(find.byKey(FloatingAssistantKeys.panel), findsOneWidget);
      expect(container.read(floatingAssistantDismissProvider).dismiss(), isTrue);
      await tester.pumpAndSettle();
      expect(find.byKey(FloatingAssistantKeys.panel), findsNothing);
      expect(dismiss.dismiss(), isFalse);

      // 打开后焦点在面板内，Esc 关闭后应归还 Logo。
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byKey(FloatingAssistantKeys.panel), findsOneWidget);

      // 主页面持有焦点时，外部关闭不能把焦点抢到 Logo。
      mainFocus.requestFocus();
      await tester.pump();
      expect(mainFocus.hasFocus, isTrue);
      expect(dismiss.close(), isTrue);
      await tester.pumpAndSettle();
      expect(find.byKey(FloatingAssistantKeys.panel), findsNothing);
      expect(mainFocus.hasFocus, isTrue);
    });
  });

  group('平台能力与错误提示', () {
    testWidgets('capabilities.agentHost=false：显示不支持提示、禁用继续/新建且零助手网关调用', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.conversations.add(summaryOf('c1', title: '不应被读取'));
      int openCalls = 0;
      await _pumpOverlay(
        tester,
        bridge: bridge,
        gateway: gateway,
        capabilities: _macCaps(),
        onOpenAssistant: () => openCalls += 1,
      );
      await tester.tap(find.byKey(FloatingAssistantKeys.logo));
      await tester.pumpAndSettle();

      expect(find.byKey(FloatingAssistantKeys.unsupported), findsOneWidget);
      expect(find.text(agentHostUnsupportedTitle), findsOneWidget);
      expect(find.text(agentHostUnsupportedMessage), findsOneWidget);
      expect(
        tester
            .widget<TeaButton>(
              find.byKey(FloatingAssistantKeys.continueRecent),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<TeaButton>(
              find.byKey(FloatingAssistantKeys.newConversation),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<TeaButton>(find.byKey(FloatingAssistantKeys.openFull))
            .onPressed,
        isNotNull,
      );

      await tester.tap(find.byKey(FloatingAssistantKeys.continueRecent));
      await tester.pump();
      await tester.tap(find.byKey(FloatingAssistantKeys.newConversation));
      await tester.pump();
      expect(gateway.calls, isEmpty);
      await tester.tap(find.byKey(FloatingAssistantKeys.openFull));
      await tester.pump();
      expect(openCalls, 1);
      expect(gateway.calls, isEmpty);
    });

    testWidgets('未传 capabilities 时读取后端平台能力（非 Windows 同样不支持）', (
      WidgetTester tester,
    ) async {
      final FakeBridgeClient macBridge = FakeBridgeClient(
        dataDir: tempDir.path,
        platformCapabilities: FakeBridgeClient.defaultPlatformCapabilities(
          os: 'macos',
          agentHost: false,
        ),
      );
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.conversations.add(summaryOf('c1'));
      await _pumpOverlay(
        tester,
        bridge: macBridge,
        gateway: gateway,
        passCapabilities: false,
      );
      await tester.tap(find.byKey(FloatingAssistantKeys.logo));
      await tester.pumpAndSettle();

      expect(find.byKey(FloatingAssistantKeys.unsupported), findsOneWidget);
      expect(
        tester
            .widget<TeaButton>(
              find.byKey(FloatingAssistantKeys.continueRecent),
            )
            .onPressed,
        isNull,
      );
      expect(gateway.calls, isEmpty);
    });

    testWidgets('准备失败按 TeaAppError.code 映射可读错误，不显示后端原文', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.conversations.add(summaryOf('c1'));
      gateway.failNext(
        'getConversation',
        const TeaAppError(
          code: 'NOT_FOUND',
          message: 'backend raw not found',
          requestId: 'req-1',
          durationMs: 1,
        ),
      );
      await _pumpOverlay(tester, bridge: bridge, gateway: gateway);
      await tester.tap(find.byKey(FloatingAssistantKeys.logo));
      await tester.pumpAndSettle();

      expect(find.byKey(FloatingAssistantKeys.error), findsOneWidget);
      final TeaBanner banner = tester.widget<TeaBanner>(
        find.byKey(FloatingAssistantKeys.error),
      );
      expect(banner.message, floatingAssistantErrorMessages['NOT_FOUND']);
      expect(find.text('backend raw not found'), findsNothing);
    });

    testWidgets('未绑定 AI 服务时继续给出设置 → AI 服务提示', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.conversations.add(summaryOf('c1', title: '最近会话'));
      gateway.views['c1'] = viewOf('c1', title: '最近会话');
      gateway.failNext(
        'openAgentConversation',
        const TeaAppError(
          code: 'AGENT_SERVICE_UNBOUND',
          message: 'backend raw unbound',
          requestId: 'req-2',
          durationMs: 1,
        ),
      );
      int openCalls = 0;
      await _pumpOverlay(
        tester,
        bridge: bridge,
        gateway: gateway,
        onOpenAssistant: () => openCalls += 1,
      );
      await tester.tap(find.byKey(FloatingAssistantKeys.logo));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(FloatingAssistantKeys.continueRecent));
      await tester.pumpAndSettle();

      expect(find.byKey(FloatingAssistantKeys.error), findsOneWidget);
      final TeaBanner banner = tester.widget<TeaBanner>(
        find.byKey(FloatingAssistantKeys.error),
      );
      expect(banner.message, contains('设置 → AI 服务'));
      expect(find.textContaining('backend raw unbound'), findsNothing);
      expect(openCalls, 0);
    });
  });

  group('拖动吸附、位置持久化与容错', () {
    testWidgets('纯点击不写位置；拖到四边吸附并写入 ui_prefs.json', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.conversations.add(summaryOf('c1'));
      await _pumpOverlay(tester, bridge: bridge, gateway: gateway);
      await _waitForRealAsync(tester);

      // 纯点击只开面板，不持久化位置。
      await tester.tap(find.byKey(FloatingAssistantKeys.logo));
      await tester.pumpAndSettle();
      expect(find.byKey(FloatingAssistantKeys.panel), findsOneWidget);
      expect(await _persistedPos(tester, bridge), isNull);
      // 收起，后续拖动从收起态开始。
      await tester.tap(find.byKey(FloatingAssistantKeys.close));
      await tester.pumpAndSettle();

      // 默认中心 (40, 550) at 960×640 → 顶部中心 (40, 84)：吸顶+吸左。
      await _dragLogo(tester, const Offset(0, -466));
      expect(await _persistedPos(tester, bridge), const FloatingAssistantPos(x: 16, bottomGap: 482));
      Rect logo = tester.getRect(find.byKey(FloatingAssistantKeys.logo));
      expect(logo.left, 16);
      expect(logo.top, 60);
      expect(find.byKey(FloatingAssistantKeys.panel), findsNothing);

      // 顶部左 → 顶部右：吸右。
      await _dragLogo(tester, const Offset(880, 0));
      expect(
        await _persistedPos(tester, bridge),
        const FloatingAssistantPos(x: 896, bottomGap: 482),
      );
      logo = tester.getRect(find.byKey(FloatingAssistantKeys.logo));
      expect(logo.left, 896);
      expect(logo.top, 60);

      // 顶部右 → 底部右：吸底。
      await _dragLogo(tester, const Offset(0, 466));
      expect(
        await _persistedPos(tester, bridge),
        const FloatingAssistantPos(x: 896, bottomGap: 16),
      );
      logo = tester.getRect(find.byKey(FloatingAssistantKeys.logo));
      expect(logo.left, 896);
      expect(logo.top, 526);

      // 底部右 → 底部左：吸左。
      await _dragLogo(tester, const Offset(-880, 0));
      expect(
        await _persistedPos(tester, bridge),
        const FloatingAssistantPos(x: 16, bottomGap: 16),
      );
      logo = tester.getRect(find.byKey(FloatingAssistantKeys.logo));
      expect(logo.left, 16);
      expect(logo.top, 526);

      // 中间高度不吸顶/底，只吸最近竖边（右）。
      await _dragLogo(tester, const Offset(460, -226));
      expect(
        await _persistedPos(tester, bridge),
        const FloatingAssistantPos(x: 896, bottomGap: 242),
      );
      logo = tester.getRect(find.byKey(FloatingAssistantKeys.logo));
      expect(logo.left, 896);
      expect(logo.top, 300);

      // 拖完后的下一次点击仍能打开（不被拖动标记吞掉）。
      await tester.tap(find.byKey(FloatingAssistantKeys.logo));
      await tester.pumpAndSettle();
      expect(find.byKey(FloatingAssistantKeys.panel), findsOneWidget);
    });

    testWidgets('持久化后的位置在新挂载中恢复；缩窗夹紧后再放大保留用户摆放', (
      WidgetTester tester,
    ) async {
      _writeRawPrefs(
        tempDir,
        jsonEncode(<String, Object?>{
          'version': 1,
          'floatingAssistantPos': <String, Object?>{
            'x': 1302,
            'bottomGap': 16,
          },
        }),
      );
      await _pumpOverlay(
        tester,
        bridge: bridge,
        size: const Size(1366, 768),
      );
      await _waitForRealAsync(tester);

      Rect logo = tester.getRect(find.byKey(FloatingAssistantKeys.logo));
      expect(logo.left, 1302);
      expect(logo.top, 768 - 50 - 48 - 16);
      expect(logo.size, const Size(48, 48));

      // 缩到 640×480：仅显示夹紧，不改写已存位置。
      tester.view.physicalSize = const Size(640, 480);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpAndSettle();
      logo = tester.getRect(find.byKey(FloatingAssistantKeys.logo));
      expect(logo.left, 640 - 48 - 16);
      expect(logo.top, lessThanOrEqualTo(480 - 50 - 48 - 16));
      expect(logo.bottom, lessThanOrEqualTo(480 - 50));

      // 放大回 1366×768：仍停在用户摆放的右侧贴底，而不是默认左下。
      tester.view.physicalSize = const Size(1366, 768);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpAndSettle();
      logo = tester.getRect(find.byKey(FloatingAssistantKeys.logo));
      expect(logo.left, 1302);
      expect(logo.top, 768 - 50 - 48 - 16);
    });

    testWidgets('位置持久化失败时保留本次吸附位置并显示映射后的错误', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.conversations.add(summaryOf('c1'));
      await _pumpOverlay(
        tester,
        bridge: bridge,
        gateway: gateway,
        extraOverrides: <Override>[
          floatingAssistantPersistPositionProvider.overrideWithValue((
            FloatingAssistantPos position,
          ) async {
            throw const TeaAppError(
              code: TeaErrorCodes.prefsIo,
              message: 'raw prefs failure',
              requestId: 'req-persist',
              durationMs: 2,
            );
          }),
        ],
      );
      await _waitForRealAsync(tester);

      await _dragLogo(tester, const Offset(0, -466));
      await tester.pumpAndSettle();

      expect(find.byKey(FloatingAssistantKeys.error), findsOneWidget);
      expect(find.text(floatingAssistantErrorMessages['PREFS_IO']!), findsOneWidget);
      expect(find.textContaining('raw prefs failure'), findsNothing);
      final Rect logo = tester.getRect(find.byKey(FloatingAssistantKeys.logo));
      expect(logo.left, 16);
      expect(logo.top, 60);
      expect(await _persistedPos(tester, bridge), isNull);
    });

    testWidgets('坏 JSON 位置文件不阻止浮层可用，回落默认左下', (
      WidgetTester tester,
    ) async {
      _writeRawPrefs(tempDir, '{broken json');
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.conversations.add(summaryOf('c1'));
      await _pumpOverlay(tester, bridge: bridge, gateway: gateway);
      await _waitForRealAsync(tester);

      expect(find.byKey(FloatingAssistantKeys.logo), findsOneWidget);
      final Rect logo = tester.getRect(find.byKey(FloatingAssistantKeys.logo));
      expect(logo.left, 16);
      expect(logo.bottom, 640 - 50 - 16);

      // 浮层仍可打开并准备会话。
      await tester.tap(find.byKey(FloatingAssistantKeys.logo));
      await tester.pumpAndSettle();
      expect(find.byKey(FloatingAssistantKeys.panel), findsOneWidget);
      expect(gateway.methods(), contains('listConversations'));
    });
  });

  group('页面切换 / Offstage、主题与无障碍', () {
    testWidgets('Offstage 切走后返回仍保留打开态', (WidgetTester tester) async {
      final ValueNotifier<bool> hidden = ValueNotifier<bool>(false);
      addTearDown(hidden.dispose);
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.conversations.add(summaryOf('c1'));
      await pumpTeaPage(
        tester,
        bridge: bridge,
        overrides: <Override>[
          assistantGatewayProvider.overrideWithValue(gateway),
          assistantRetryDelayProvider.overrideWithValue(Duration.zero),
        ],
        page: Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              ValueListenableBuilder<bool>(
                valueListenable: hidden,
                builder: (BuildContext context, bool value, Widget? child) {
                  return Offstage(offstage: value, child: child);
                },
                child: FloatingAssistantOverlay(
                  capabilities: _windowsCaps(),
                  onOpenAssistant: () {},
                  onNewConversation: () {},
                  onViewPlan: (_) {},
                  onEscape: () {},
                ),
              ),
            ],
          ),
        ),
      );
      await tester.tap(find.byKey(FloatingAssistantKeys.logo));
      await tester.pumpAndSettle();
      expect(find.byKey(FloatingAssistantKeys.panel), findsOneWidget);

      hidden.value = true;
      await tester.pumpAndSettle();
      expect(find.byKey(FloatingAssistantKeys.logo), findsNothing);
      expect(find.byKey(FloatingAssistantKeys.panel), findsNothing);

      hidden.value = false;
      await tester.pumpAndSettle();
      expect(find.byKey(FloatingAssistantKeys.logo), findsOneWidget);
      expect(find.byKey(FloatingAssistantKeys.panel), findsOneWidget);
    });

    testWidgets('浅/深色主题使用语义 token，Logo 与面板具备可访问语义', (
      WidgetTester tester,
    ) async {
      for (final ThemeMode mode in <ThemeMode>[
        ThemeMode.light,
        ThemeMode.dark,
      ]) {
        final FakeAssistantGateway gateway = FakeAssistantGateway();
        gateway.conversations.add(summaryOf('c1'));
        await _pumpOverlay(
          tester,
          bridge: bridge,
          gateway: gateway,
          themeMode: mode,
        );
        final TeaThemeExtension tea = mode == ThemeMode.dark
            ? TeaThemeExtension.dark
            : TeaThemeExtension.light;

        final logoNode = tester.getSemantics(
          find.byKey(FloatingAssistantKeys.logo),
        );
        expect(
          logoNode,
          isSemantics(
            label: '打开助手浮窗',
            isButton: true,
            hasTapAction: true,
          ),
        );
        final List<Container> logoContainers = tester
            .widgetList<Container>(
              find.descendant(
                of: find.byKey(FloatingAssistantKeys.logo),
                matching: find.byType(Container),
              ),
            )
            .toList();
        expect(
          logoContainers.any(
            (Container container) =>
                container.decoration is BoxDecoration &&
                (container.decoration! as BoxDecoration).color == tea.surface,
          ),
          isTrue,
        );

        await tester.tap(find.byKey(FloatingAssistantKeys.logo));
        await tester.pumpAndSettle();
        expect(find.byKey(FloatingAssistantKeys.panel), findsOneWidget);
        expect(
          tester.getSemantics(find.byKey(FloatingAssistantKeys.panel)).label,
          contains('悬浮助手'),
        );
        expect(
          tester
              .widgetList<Container>(
                find.descendant(
                  of: find.byKey(FloatingAssistantKeys.panel),
                  matching: find.byType(Container),
                ),
              )
              .any(
                (Container container) =>
                    container.decoration is BoxDecoration &&
                    (container.decoration! as BoxDecoration).color == tea.bg,
              ),
          isTrue,
        );
        // 关闭面板，准备下一次主题的独立挂载。
        await tester.tap(find.byKey(FloatingAssistantKeys.close));
        await tester.pumpAndSettle();
      }
    });
  });

  group('设置开关联动', () {
    testWidgets('设置关闭时隐藏入口，重新开启后恢复 Logo', (
      WidgetTester tester,
    ) async {
      final MemoryFloatingAssistantSettingsGateway settings =
          MemoryFloatingAssistantSettingsGateway(enabled: false);
      await _pumpOverlay(
        tester,
        bridge: bridge,
        extraOverrides: <Override>[
          floatingAssistantSettingsGatewayProvider.overrideWithValue(settings),
        ],
      );
      expect(find.byKey(FloatingAssistantKeys.logo), findsNothing);
      expect(find.byKey(FloatingAssistantKeys.disabled), findsOneWidget);

      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(FloatingAssistantOverlay)),
      );
      await container
          .read(floatingAssistantEnabledProvider.notifier)
          .setEnabled(true);
      await tester.pumpAndSettle();
      expect(find.byKey(FloatingAssistantKeys.logo), findsOneWidget);
      expect(find.byKey(FloatingAssistantKeys.disabled), findsNothing);
    });
  });
}
