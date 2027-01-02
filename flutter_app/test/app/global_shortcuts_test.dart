import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/app/app_navigation.dart';
import 'package:teacell_ai_media_manager/app/app_shell.dart' show TeaShell;
import 'package:teacell_ai_media_manager/features/ai_tagging/ai_tagging_gateway.dart'
    show aiTaggingGatewayProvider;
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart'
    show ConversationWork;
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_providers.dart'
    show assistantGatewayProvider, assistantRetryDelayProvider;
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

import '../features/ai_tagging/ai_tagging_test_support.dart' show sampleGateway;
import '../features/assistant/chat/assistant_test_support.dart'
    show FakeAssistantGateway, summaryOf, viewOf;
import '../features/library/grid/support.dart'
    show FakeLibraryBackend, buildAsset, buildNode, buildTag;
import '../features/library/handoff/support.dart'
    show FakeHandoffGateway, FakeTrashGateway;
import '../features/onboarding/onboarding_test_support.dart';
import '../features/settings/settings_test_support.dart'
    show FakeSettingsEvents, FakeSettingsGateway;
import '../features/viewer/viewer_test_support.dart'
    show FakeViewerGateway, testImageAsset, testImageViewerBuilder;
import '../helpers/fake_bridge_client.dart';
import '../helpers/pump_tea_app.dart';

class _RecordingFloatingGateway implements FloatingAssistantSettingsGateway {
  _RecordingFloatingGateway({this.enabled = true});

  bool enabled;
  final List<bool> saved = <bool>[];

  @override
  Future<bool> loadEnabled() async => enabled;

  @override
  Future<void> saveEnabled(bool enabled) async {
    saved.add(enabled);
    this.enabled = enabled;
  }
}

class _ShortcutFakes {
  _ShortcutFakes({bool floatingEnabled = true})
    : floating = _RecordingFloatingGateway(enabled: floatingEnabled),
      assistant = FakeAssistantGateway(),
      settings = FakeSettingsGateway(),
      events = FakeSettingsEvents() {
    assistant.conversations.add(summaryOf('conv-1', title: '会话一'));
    assistant.views['conv-1'] = viewOf('conv-1', title: '会话一');
    assistant.works['conv-1'] = const ConversationWork(
      plans: <Never>[],
      operations: <Never>[],
    );
    addTearDown(events.disposeAll);
  }

  final _RecordingFloatingGateway floating;
  final FakeAssistantGateway assistant;
  final FakeSettingsGateway settings;
  final FakeSettingsEvents events;

  List<Override> get overrides => <Override>[
    floatingAssistantSettingsGatewayProvider.overrideWithValue(floating),
    assistantGatewayProvider.overrideWithValue(assistant),
    assistantRetryDelayProvider.overrideWithValue(Duration.zero),
    settingsGatewayProvider.overrideWithValue(settings),
    settingsEventsProvider.overrideWithValue(events),
    aiTaggingGatewayProvider.overrideWithValue(sampleGateway()),
  ];
}

Finder _key(String value, {bool skipOffstage = true}) {
  return find.byKey(ValueKey<String>(value), skipOffstage: skipOffstage);
}

Finder _keyObj(Key key, {bool skipOffstage = true}) {
  return find.byKey(key, skipOffstage: skipOffstage);
}

bool _focusInsideKey(Key key) {
  final BuildContext? focused = FocusManager.instance.primaryFocus?.context;
  if (focused is! Element) return false;
  bool inside = false;
  focused.visitAncestorElements((Element ancestor) {
    if (ancestor.widget.key == key) {
      inside = true;
      return false;
    }
    return true;
  });
  return inside;
}

Future<void> _pressJ(
  WidgetTester tester, {
  bool ctrl = false,
  bool meta = false,
  bool shift = false,
  bool alt = false,
}) async {
  final LogicalKeyboardKey? primary = ctrl
      ? LogicalKeyboardKey.controlLeft
      : (meta ? LogicalKeyboardKey.metaLeft : null);
  if (primary != null) await tester.sendKeyDownEvent(primary);
  if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  if (alt) await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
  await tester.sendKeyDownEvent(LogicalKeyboardKey.keyJ);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.keyJ);
  if (alt) await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
  if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  if (primary != null) await tester.sendKeyUpEvent(primary);
  await tester.pumpAndSettle();
}

Future<void> _tapKey(WidgetTester tester, String value) async {
  final Finder finder = _key(value);
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void _focusShellRoot(WidgetTester tester) {
  final Focus root = tester
      .widgetList<Focus>(find.byType(Focus))
      .firstWhere(
        (Focus focus) => focus.focusNode?.debugLabel == 'tea-shell-root',
      );
  root.focusNode!.requestFocus();
}

void main() {
  testWidgets('Ctrl+J 打开悬浮助手并聚焦输入框（浮层无输入区时聚焦面板）', (WidgetTester tester) async {
    final _ShortcutFakes fakes = _ShortcutFakes();
    await pumpTeaApp(tester, overrides: fakes.overrides);
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(TeaShell)),
    );
    expect(container.read(floatingAssistantOpenProvider), isFalse);
    expect(_keyObj(FloatingAssistantKeys.panel), findsNothing);

    await _pressJ(tester, ctrl: true);

    expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);
    expect(container.read(floatingAssistantOpenProvider), isTrue);
    // 浮层为只读快捷卡片、无输入框：聚焦面板本身（缺口在 W4-A 报告注明）。
    expect(_focusInsideKey(FloatingAssistantKeys.panel), isTrue);
  });

  testWidgets('悬浮助手已打开时 Ctrl+J 只聚焦输入框，不重复打开', (WidgetTester tester) async {
    final _ShortcutFakes fakes = _ShortcutFakes();
    await pumpTeaApp(tester, overrides: fakes.overrides);
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(TeaShell)),
    );
    await tester.tap(find.byKey(FloatingAssistantKeys.logo));
    await tester.pumpAndSettle();
    expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);
    expect(container.read(floatingAssistantOpenProvider), isTrue);

    _focusShellRoot(tester);
    await tester.pump();
    expect(_focusInsideKey(FloatingAssistantKeys.panel), isFalse);

    await _pressJ(tester, ctrl: true);
    expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);
    expect(container.read(floatingAssistantOpenProvider), isTrue);
    expect(_focusInsideKey(FloatingAssistantKeys.panel), isTrue);

    await _pressJ(tester, ctrl: true);
    expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);
    expect(container.read(floatingAssistantOpenProvider), isTrue);
    expect(_focusInsideKey(FloatingAssistantKeys.panel), isTrue);
  });

  testWidgets('⌘+J（meta）在 macOS 能力下打开悬浮助手，Ctrl+J 不触发', (
    WidgetTester tester,
  ) async {
    final FakeBridgeClient bridge = FakeBridgeClient(
      platformCapabilities: FakeBridgeClient.defaultPlatformCapabilities(
        os: 'macos',
        primaryModifier: 'meta',
      ),
    );
    final _ShortcutFakes fakes = _ShortcutFakes();
    await pumpTeaApp(tester, bridge: bridge, overrides: fakes.overrides);
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(TeaShell)),
    );

    await _pressJ(tester, ctrl: true);
    expect(_keyObj(FloatingAssistantKeys.panel), findsNothing);
    expect(container.read(floatingAssistantOpenProvider), isFalse);

    await _pressJ(tester, meta: true);
    expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);
    expect(container.read(floatingAssistantOpenProvider), isTrue);
    expect(_focusInsideKey(FloatingAssistantKeys.panel), isTrue);
  });

  testWidgets('Ctrl+J 排除 Shift/Alt 修饰键与纯 J', (WidgetTester tester) async {
    final _ShortcutFakes fakes = _ShortcutFakes();
    await pumpTeaApp(tester, overrides: fakes.overrides);
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(TeaShell)),
    );

    await _pressJ(tester, ctrl: true, shift: true);
    await _pressJ(tester, ctrl: true, alt: true);
    await _pressJ(tester);
    expect(_keyObj(FloatingAssistantKeys.panel), findsNothing);
    expect(container.read(floatingAssistantOpenProvider), isFalse);

    await _pressJ(tester, ctrl: true);
    expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);
    expect(container.read(floatingAssistantOpenProvider), isTrue);
  });

  testWidgets('模态弹窗打开时 Ctrl+J 不抢焦点', (WidgetTester tester) async {
    final _ShortcutFakes fakes = _ShortcutFakes();
    await pumpTeaApp(tester, overrides: fakes.overrides);
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(TeaShell)),
    );
    await tester.tap(find.byKey(FloatingAssistantKeys.logo));
    await tester.pumpAndSettle();

    await _tapKey(tester, 'settings-button');
    expect(_key('page-settings'), findsOneWidget);
    await _tapKey(tester, 'reset-option-assets');
    await _tapKey(tester, 'reset-run-button');
    expect(find.text('重置应用数据'), findsOneWidget);
    final FocusNode? focusBefore = FocusManager.instance.primaryFocus;

    await _pressJ(tester, ctrl: true);
    expect(find.text('重置应用数据'), findsOneWidget);
    expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);
    expect(FocusManager.instance.primaryFocus, same(focusBefore));
    expect(_focusInsideKey(FloatingAssistantKeys.panel), isFalse);
    expect(container.read(floatingAssistantOpenProvider), isTrue);
  });

  testWidgets('查看器打开时 Ctrl+J 不打开悬浮助手也不抢焦点', (WidgetTester tester) async {
    final FakeLibraryBackend backend = FakeLibraryBackend(
      assets: <LibraryAsset>[for (int i = 1; i <= 3; i += 1) buildAsset(i)],
      tagTree: <LibraryTagNode>[buildNode(buildTag(1, '茶'))],
    );
    final FakeViewerGateway viewer = FakeViewerGateway();
    for (int i = 1; i <= 3; i += 1) {
      viewer.assets[i] = testImageAsset(i);
    }
    final _ShortcutFakes fakes = _ShortcutFakes();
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
    Future<void> openViewer() async {
      final Finder card = find.byKey(const Key('library-card-1'));
      await tester.tap(card);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('viewer-overlay')),
        findsOneWidget,
      );
    }

    await openViewer();
    await _pressJ(tester, ctrl: true);
    expect(_keyObj(FloatingAssistantKeys.panel), findsNothing);
    expect(
      _keyObj(FloatingAssistantKeys.panel, skipOffstage: false),
      findsNothing,
    );
    expect(container.read(floatingAssistantOpenProvider), isFalse);
    expect(_focusInsideKey(const ValueKey<String>('viewer-overlay')), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(FloatingAssistantKeys.logo));
    await tester.pumpAndSettle();
    expect(_keyObj(FloatingAssistantKeys.panel), findsOneWidget);

    await openViewer();
    await _pressJ(tester, ctrl: true);
    expect(container.read(floatingAssistantOpenProvider), isTrue);
    expect(_focusInsideKey(const ValueKey<String>('viewer-overlay')), isTrue);
    expect(_focusInsideKey(FloatingAssistantKeys.panel), isFalse);
  });

  testWidgets('助手页 Ctrl+J 不触发悬浮助手打开', (WidgetTester tester) async {
    final _ShortcutFakes fakes = _ShortcutFakes();
    await pumpTeaApp(
      tester,
      initialTab: TeaTab.assistant,
      overrides: fakes.overrides,
    );
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(TeaShell)),
    );
    await _pressJ(tester, ctrl: true);
    expect(_keyObj(FloatingAssistantKeys.panel), findsNothing);
    expect(container.read(floatingAssistantOpenProvider), isFalse);
  });

  testWidgets('悬浮助手开关关闭时 Ctrl+J 不触发', (WidgetTester tester) async {
    final _ShortcutFakes fakes = _ShortcutFakes(floatingEnabled: false);
    await pumpTeaApp(tester, overrides: fakes.overrides);
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(TeaShell)),
    );
    expect(container.read(floatingAssistantEnabledProvider), isFalse);
    await _pressJ(tester, ctrl: true);
    expect(_keyObj(FloatingAssistantKeys.panel), findsNothing);
    expect(_keyObj(FloatingAssistantKeys.disabled), findsOneWidget);
    expect(container.read(floatingAssistantOpenProvider), isFalse);
  });

  testWidgets('首次引导模态期间 Ctrl+J 不抢焦点', (WidgetTester tester) async {
    final _ShortcutFakes fakes = _ShortcutFakes();
    await pumpTeaApp(
      tester,
      tutorialPromptHandled: false,
      overrides: <Override>[
        ...fakes.overrides,
        ...onboardingOverrides(FakeOnboardingGateway()),
      ],
    );
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(TeaShell)),
    );
    expect(_key('onboarding-wizard'), findsOneWidget);
    final FocusNode? focusBefore = FocusManager.instance.primaryFocus;
    await _pressJ(tester, ctrl: true);
    expect(_key('onboarding-wizard'), findsOneWidget);
    expect(_keyObj(FloatingAssistantKeys.panel), findsNothing);
    expect(container.read(floatingAssistantOpenProvider), isFalse);
    expect(FocusManager.instance.primaryFocus, same(focusBefore));
    expect(_focusInsideKey(FloatingAssistantKeys.panel), isFalse);
  });
}
