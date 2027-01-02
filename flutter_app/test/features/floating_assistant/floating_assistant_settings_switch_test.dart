import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_switch.dart';
import 'package:teacell_ai_media_manager/features/floating_assistant/floating_assistant.dart';

import '../../helpers/fake_bridge_client.dart';
import '../../helpers/pump_tea_app.dart';

class _FakeSettingsGateway implements FloatingAssistantSettingsGateway {
  _FakeSettingsGateway({this.enabled = true});

  bool enabled;
  Object? loadError;
  Object? saveError;
  int loadCalls = 0;
  final List<bool> saved = <bool>[];

  @override
  Future<bool> loadEnabled() async {
    loadCalls += 1;
    final Object? error = loadError;
    if (error != null) throw error;
    return enabled;
  }

  @override
  Future<void> saveEnabled(bool value) async {
    saved.add(value);
    final Object? error = saveError;
    if (error != null) throw error;
    enabled = value;
  }
}

TeaAppError _tea(String code, {String message = 'raw settings error'}) {
  return TeaAppError(
    code: code,
    message: message,
    requestId: 'req-settings',
    durationMs: 1,
  );
}

Future<_FakeSettingsGateway> _pumpSwitch(
  WidgetTester tester, {
  _FakeSettingsGateway? gateway,
  ThemeMode themeMode = ThemeMode.light,
  bool enabled = true,
  bool settle = true,
}) async {
  final _FakeSettingsGateway resolved = gateway ?? _FakeSettingsGateway();
  await pumpTeaPage(
    tester,
    bridge: FakeBridgeClient(),
    themeMode: themeMode,
    settle: settle,
    overrides: <Override>[
      floatingAssistantSettingsGatewayProvider.overrideWithValue(resolved),
    ],
    page: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: FloatingAssistantSettingsSwitch(enabled: enabled),
      ),
    ),
  );
  return resolved;
}

void main() {
  group('FloatingAssistantSettingsSwitch', () {
    testWidgets('显示旧设置页文案并读取已保存的关闭值', (
      WidgetTester tester,
    ) async {
      final _FakeSettingsGateway gateway = await _pumpSwitch(
        tester,
        gateway: _FakeSettingsGateway(enabled: false),
      );
      expect(gateway.loadCalls, 1);
      expect(find.text('显示悬浮助手'), findsOneWidget);
      expect(
        find.textContaining('关掉只隐藏入口，正在执行的任务不受影响。'),
        findsOneWidget,
      );
      expect(
        tester.widget<TeaSwitch>(find.byKey(FloatingAssistantKeys.settingsSwitch)).value,
        isFalse,
      );
      expect(
        tester.getSemantics(find.byKey(FloatingAssistantKeys.settingsSwitch)),
        isSemantics(
          label: '显示悬浮助手',
          hasToggledState: true,
          isToggled: false,
          hasTapAction: true,
        ),
      );
      expect(find.byKey(FloatingAssistantKeys.settingsError), findsNothing);
    });

    testWidgets('点击切换保存并更新 Provider 值', (WidgetTester tester) async {
      final _FakeSettingsGateway gateway = await _pumpSwitch(tester);
      expect(
        tester.widget<TeaSwitch>(find.byKey(FloatingAssistantKeys.settingsSwitch)).value,
        isTrue,
      );

      await tester.tap(find.byKey(FloatingAssistantKeys.settingsSwitch));
      await tester.pumpAndSettle();

      expect(gateway.saved, <bool>[false]);
      expect(
        tester.widget<TeaSwitch>(find.byKey(FloatingAssistantKeys.settingsSwitch)).value,
        isFalse,
      );
      expect(find.byKey(FloatingAssistantKeys.settingsError), findsNothing);
    });

    testWidgets('保存失败回退原值并显示按 code 映射的错误', (
      WidgetTester tester,
    ) async {
      final _FakeSettingsGateway gateway = _FakeSettingsGateway(enabled: true)
        ..saveError = _tea('CONFLICT');
      await _pumpSwitch(tester, gateway: gateway);

      await tester.tap(find.byKey(FloatingAssistantKeys.settingsSwitch));
      await tester.pumpAndSettle();

      expect(gateway.saved, <bool>[false]);
      expect(
        tester.widget<TeaSwitch>(find.byKey(FloatingAssistantKeys.settingsSwitch)).value,
        isTrue,
      );
      expect(find.byKey(FloatingAssistantKeys.settingsError), findsOneWidget);
      expect(
        find.text(floatingAssistantErrorMessages['CONFLICT']!),
        findsOneWidget,
      );
      expect(find.textContaining('raw settings error'), findsNothing);
    });

    testWidgets('加载失败保留默认开启并显示映射后的错误', (
      WidgetTester tester,
    ) async {
      final _FakeSettingsGateway gateway = _FakeSettingsGateway(enabled: false)
        ..loadError = _tea('PREFS_IO');
      await _pumpSwitch(tester, gateway: gateway);

      expect(
        tester.widget<TeaSwitch>(find.byKey(FloatingAssistantKeys.settingsSwitch)).value,
        isTrue,
      );
      expect(
        find.text(floatingAssistantErrorMessages['PREFS_IO']!),
        findsOneWidget,
      );
      expect(find.textContaining('raw settings error'), findsNothing);
    });

    testWidgets('enabled=false 时开关不可操作且不发起保存', (
      WidgetTester tester,
    ) async {
      final _FakeSettingsGateway gateway = await _pumpSwitch(
        tester,
        enabled: false,
      );
      final TeaSwitch teaSwitch = tester.widget<TeaSwitch>(
        find.byKey(FloatingAssistantKeys.settingsSwitch),
      );
      expect(teaSwitch.enabled, isFalse);
      expect(teaSwitch.onChanged, isNull);

      await tester.tap(find.byKey(FloatingAssistantKeys.settingsSwitch));
      await tester.pumpAndSettle();
      expect(gateway.saved, isEmpty);
      expect(gateway.loadCalls, 1);
    });

    testWidgets('深色主题使用语义 token 渲染卡片与错误文案', (
      WidgetTester tester,
    ) async {
      final _FakeSettingsGateway gateway = _FakeSettingsGateway(enabled: true)
        ..saveError = _tea('TIMEOUT');
      await _pumpSwitch(
        tester,
        gateway: gateway,
        themeMode: ThemeMode.dark,
      );
      const TeaThemeExtension tea = TeaThemeExtension.dark;

      final Container card = tester.widget<Container>(
        find.byKey(const Key('floating-assistant-settings-card')),
      );
      final BoxDecoration decoration = card.decoration! as BoxDecoration;
      expect(decoration.color, tea.surfaceRaised);
      expect(
        (decoration.border! as Border).top.color,
        tea.border,
      );

      await tester.tap(find.byKey(FloatingAssistantKeys.settingsSwitch));
      await tester.pumpAndSettle();
      final Text errorText = tester.widget<Text>(
        find.byKey(FloatingAssistantKeys.settingsError),
      );
      expect(errorText.style?.color, tea.danger);
      expect(
        errorText.data,
        floatingAssistantErrorMessages['TIMEOUT'],
      );
    });
  });
}
