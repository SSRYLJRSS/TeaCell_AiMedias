import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/app/pages/settings_page.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_switch.dart';
import 'package:teacell_ai_media_manager/features/floating_assistant/floating_assistant.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_events.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_gateway.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_models.dart';

import '../../helpers/pump_tea_app.dart';
import 'settings_test_support.dart'
    show FakeSettingsEvents, FakeSettingsGateway, windowsCapabilities;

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

Future<void> _pumpSettings(
  WidgetTester tester, {
  required FakeSettingsGateway gateway,
  required FakeSettingsEvents events,
  bool focusAiConnections = false,
  Size size = const Size(960, 640),
  ThemeMode themeMode = ThemeMode.light,
  FloatingAssistantSettingsGateway? floatingGateway,
}) async {
  addTearDown(events.disposeAll);
  final List<Override> overrides = <Override>[
    settingsGatewayProvider.overrideWithValue(gateway),
    settingsEventsProvider.overrideWithValue(events),
    if (floatingGateway != null)
      floatingAssistantSettingsGatewayProvider.overrideWithValue(
        floatingGateway,
      ),
  ];
  await pumpTeaPage(
    tester,
    size: size,
    themeMode: themeMode,
    overrides: overrides,
    page: Scaffold(
      body: SafeArea(
        child: SettingsPage(
          capabilities: windowsCapabilities(),
          isDark: themeMode == ThemeMode.dark,
          onThemeModeChanged: (_) {},
          onBack: () {},
          focusAiConnections: focusAiConnections,
        ),
      ),
    ),
  );
}

bool _aiSectionFocusHasFocus(WidgetTester tester) {
  final Finder focus = find.ancestor(
    of: find.byKey(const ValueKey<String>('settings-ai-section')),
    matching: find.byType(Focus),
  );
  for (final Element element in focus.evaluate()) {
    final Widget widget = element.widget;
    if (widget is Focus &&
        widget.focusNode != null &&
        widget.focusNode!.debugLabel == 'settings-ai-section-focus') {
      return widget.focusNode!.hasFocus;
    }
  }
  return false;
}

void main() {
  group('SettingsView · AI 连接管理聚焦', () {
    testWidgets('默认 focusAiConnections=false 不滚动不高亮；true 时滚入 960×640 视口并聚焦', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      final FakeSettingsEvents events = FakeSettingsEvents();
      await _pumpSettings(tester, gateway: gateway, events: events);

      expect(
        find.byKey(const ValueKey<String>('settings-ai-focus-highlight')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('settings-floating-assistant-section')),
        findsOneWidget,
      );
      expect(_aiSectionFocusHasFocus(tester), isFalse);

      final FakeSettingsGateway secondGateway = FakeSettingsGateway();
      final FakeSettingsEvents secondEvents = FakeSettingsEvents();
      await _pumpSettings(
        tester,
        gateway: secondGateway,
        events: secondEvents,
        focusAiConnections: true,
      );

      final Finder highlight = find.byKey(
        const ValueKey<String>('settings-ai-focus-highlight'),
      );
      final Finder aiSection = find.byKey(
        const ValueKey<String>('settings-ai-section'),
      );
      expect(highlight, findsOneWidget);
      expect(highlight.hitTestable(), findsOneWidget);
      expect(aiSection, findsOneWidget);
      expect(aiSection.hitTestable(), findsOneWidget);
      expect(_aiSectionFocusHasFocus(tester), isTrue);

      // 高亮与滚动没有新增任何硬编码颜色：边框来自主题 token，浅深色均可读。
      final DecoratedBox box = tester.widget<DecoratedBox>(highlight);
      final BoxDecoration decoration = box.decoration as BoxDecoration;
      final Border border = decoration.border! as Border;
      expect(border.top.width, 2);
    });

    testWidgets('focusAiConnections false→true 动态切换后定位高亮；true→false 清除高亮', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      final FakeSettingsEvents events = FakeSettingsEvents();
      addTearDown(events.disposeAll);
      final ValueNotifier<bool> focus = ValueNotifier<bool>(false);
      addTearDown(focus.dispose);
      await pumpTeaPage(
        tester,
        size: const Size(960, 640),
        overrides: <Override>[
          settingsGatewayProvider.overrideWithValue(gateway),
          settingsEventsProvider.overrideWithValue(events),
        ],
        page: ValueListenableBuilder<bool>(
          valueListenable: focus,
          builder: (BuildContext context, bool value, Widget? child) {
            return Scaffold(
              body: SafeArea(
                child: SettingsPage(
                  capabilities: windowsCapabilities(),
                  isDark: false,
                  onThemeModeChanged: (_) {},
                  onBack: () {},
                  focusAiConnections: value,
                ),
              ),
            );
          },
        ),
      );

      final Finder highlight = find.byKey(
        const ValueKey<String>('settings-ai-focus-highlight'),
      );
      expect(highlight, findsNothing);

      focus.value = true;
      await tester.pumpAndSettle();
      expect(highlight, findsOneWidget);
      expect(
        find
            .byKey(const ValueKey<String>('settings-ai-section'))
            .hitTestable(),
        findsOneWidget,
      );
      expect(_aiSectionFocusHasFocus(tester), isTrue);

      focus.value = false;
      await tester.pumpAndSettle();
      expect(highlight, findsNothing);
    });

    testWidgets('深色主题下 AI 聚焦仍滚入视口、高亮并聚焦', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      final FakeSettingsEvents events = FakeSettingsEvents();
      await _pumpSettings(
        tester,
        gateway: gateway,
        events: events,
        focusAiConnections: true,
        themeMode: ThemeMode.dark,
      );

      expect(
        find
            .byKey(const ValueKey<String>('settings-ai-focus-highlight'))
            .hitTestable(),
        findsOneWidget,
      );
      expect(
        find
            .byKey(const ValueKey<String>('settings-ai-section'))
            .hitTestable(),
        findsOneWidget,
      );
      expect(_aiSectionFocusHasFocus(tester), isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  group('SettingsView · 悬浮助手开关挂载', () {
    testWidgets('设置页挂载悬浮助手开关，切换持久化并更新共享 enabled provider', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      final FakeSettingsEvents events = FakeSettingsEvents();
      final _RecordingFloatingGateway floating = _RecordingFloatingGateway();
      await _pumpSettings(
        tester,
        gateway: gateway,
        events: events,
        size: const Size(1280, 800),
        floatingGateway: floating,
      );

      final Finder section = find.byKey(
        const ValueKey<String>('settings-floating-assistant-section'),
      );
      await tester.ensureVisible(section);
      await tester.pumpAndSettle();
      expect(section, findsOneWidget);
      expect(
        find.byKey(const Key('floating-assistant-settings-card')),
        findsOneWidget,
      );
      expect(find.byKey(FloatingAssistantKeys.settingsSwitch), findsOneWidget);

      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byKey(FloatingAssistantKeys.settingsSwitch)),
      );
      expect(container.read(floatingAssistantEnabledProvider), isTrue);
      expect(
        tester
            .widget<TeaSwitch>(
              find.byKey(FloatingAssistantKeys.settingsSwitch),
            )
            .onChanged,
        isNotNull,
      );

      await tester.tap(find.byKey(FloatingAssistantKeys.settingsSwitch));
      await tester.pumpAndSettle();
      expect(floating.saved, <bool>[false]);
      expect(container.read(floatingAssistantEnabledProvider), isFalse);
      expect(
        tester
            .widget<TeaSwitch>(
              find.byKey(FloatingAssistantKeys.settingsSwitch),
            )
            .value,
        isFalse,
      );

      await tester.tap(find.byKey(FloatingAssistantKeys.settingsSwitch));
      await tester.pumpAndSettle();
      expect(floating.saved, <bool>[false, true]);
      expect(container.read(floatingAssistantEnabledProvider), isTrue);
    });

    testWidgets('维护进行中悬浮助手开关置灰不可操作且不发起保存', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..maintenanceStatus = const LibraryMaintenanceStatus(
          active: true,
          reason: '正在迁移总仓',
          migration: null,
        );
      final FakeSettingsEvents events = FakeSettingsEvents();
      final _RecordingFloatingGateway floating = _RecordingFloatingGateway();
      await _pumpSettings(
        tester,
        gateway: gateway,
        events: events,
        size: const Size(1280, 800),
        floatingGateway: floating,
      );

      final Finder section = find.byKey(
        const ValueKey<String>('settings-floating-assistant-section'),
      );
      await tester.ensureVisible(section);
      await tester.pumpAndSettle();
      final Finder switchFinder = find.byKey(
        FloatingAssistantKeys.settingsSwitch,
      );
      final TeaSwitch toggle = tester.widget<TeaSwitch>(switchFinder);
      expect(toggle.onChanged, isNull);
      expect(toggle.enabled, isFalse);
      await tester.tap(switchFinder, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(floating.saved, isEmpty);
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(switchFinder),
      );
      expect(container.read(floatingAssistantEnabledProvider), isTrue);
    });

    testWidgets('维护状态读取失败时保守锁定悬浮助手开关（不假装可写）', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..maintenanceStatusError = StateError('维护状态不可用');
      final FakeSettingsEvents events = FakeSettingsEvents();
      final _RecordingFloatingGateway floating = _RecordingFloatingGateway();
      await _pumpSettings(
        tester,
        gateway: gateway,
        events: events,
        size: const Size(1280, 800),
        floatingGateway: floating,
      );

      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('settings-floating-assistant-section')),
      );
      await tester.pumpAndSettle();
      final TeaSwitch toggle = tester.widget<TeaSwitch>(
        find.byKey(FloatingAssistantKeys.settingsSwitch),
      );
      expect(toggle.onChanged, isNull);
      expect(floating.saved, isEmpty);
    });
  });
}
