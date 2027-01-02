import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/app/app.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';

import '../helpers/fake_bridge_client.dart';
import '../helpers/pump_tea_app.dart';

class _FakeAppSettingsGateway implements AppSettingsGateway {
  _FakeAppSettingsGateway({Map<String, Object?>? settings})
    : settings = <String, Object?>{
        'theme': 'light',
        'tutorialPromptHandled': true,
        'libraryRoot': 'D:/Library',
        'futureField': 'keep-me',
        ...?settings,
      };

  Map<String, Object?> settings;
  Object? loadError;
  Object? saveError;
  int loadCalls = 0;
  final List<Map<String, Object?>> saved = <Map<String, Object?>>[];

  @override
  Future<Map<String, Object?>> loadSettings() async {
    loadCalls += 1;
    final Object? error = loadError;
    if (error != null) throw error;
    return Map<String, Object?>.of(settings);
  }

  @override
  Future<void> saveSettings(Map<String, Object?> next) async {
    final Object? error = saveError;
    if (error != null) throw error;
    saved.add(<String, Object?>{
      's': <String, Object?>{...next},
    });
    settings = <String, Object?>{...next};
  }

  @override
  Future<void> saveTheme(String theme) async {
    await saveSettings(
      buildAppSettingsPayload(settings, <String, Object?>{'theme': theme})['s']
          as Map<String, Object?>,
    );
  }
}

PlatformCapabilities _caps({
  String os = 'windows',
  String primaryModifier = 'ctrl',
  bool agentHost = true,
}) {
  return PlatformCapabilities.fromBridgeJson(
    FakeBridgeClient.defaultPlatformCapabilities(
      os: os,
      primaryModifier: primaryModifier,
      agentHost: agentHost,
    ),
  );
}

void main() {
  group('A0 启动装配', () {
    test('只初始化一次并读取真实能力/设置（非 placeholder、非默认主题）', () async {
      final FakeBridgeClient bridge = FakeBridgeClient(
        platformCapabilities: FakeBridgeClient.defaultPlatformCapabilities(
          os: 'macos',
          primaryModifier: 'meta',
          agentHost: true,
        ),
      );
      final _FakeAppSettingsGateway gateway = _FakeAppSettingsGateway(
        settings: <String, Object?>{
          'theme': 'dark',
          'tutorialPromptHandled': false,
          'futureField': 'keep-me',
        },
      );
      int initializeCalls = 0;
      final AppBootstrapper bootstrapper = AppBootstrapper(
        initializeBridge: () async {
          initializeCalls += 1;
          return bridge;
        },
        settingsGateway: gateway,
      );

      final AppBootstrapData boot = await bootstrapper.bootstrap();

      expect(initializeCalls, 1);
      expect(bridge.getPlatformCapabilitiesCalls, 1);
      expect(boot.bridgeClient, same(bridge));
      expect(boot.settingsGateway, same(gateway));
      expect(boot.capabilities, isNot(PlatformCapabilities.placeholder()));
      expect(boot.capabilities.primaryModifier, PrimaryModifier.meta);
      expect(boot.capabilities.agentHost, isTrue);
      expect(boot.initialThemeMode, ThemeMode.dark);
      expect(boot.tutorialPromptHandled, isFalse);
      expect(boot.settings['futureField'], 'keep-me');
      expect(gateway.loadCalls, 1);
    });

    test('设置读取失败不阻塞启动：默认主题、不误弹首次引导', () async {
      final FakeBridgeClient bridge = FakeBridgeClient();
      final _FakeAppSettingsGateway gateway = _FakeAppSettingsGateway()
        ..loadError = const BridgeFailure(code: 'PREFS_IO', message: '设置文件不可写');
      final AppBootstrapData boot = await AppBootstrapper(
        initializeBridge: () async => bridge,
        settingsGateway: gateway,
      ).bootstrap();

      expect(boot.capabilities, isNot(PlatformCapabilities.placeholder()));
      expect(boot.initialThemeMode, ThemeMode.system);
      expect(boot.tutorialPromptHandled, isTrue);
      expect(boot.settings, isEmpty);
    });

    test('未注入设置网关且桥接非适配器时安全失败，不伪造成功', () async {
      final FakeBridgeClient bridge = FakeBridgeClient();
      final AppBootstrapData boot = await AppBootstrapper(
        initializeBridge: () async => bridge,
      ).bootstrap();

      expect(boot.settingsGateway, isA<UnavailableAppSettingsGateway>());
      expect(boot.initialThemeMode, ThemeMode.system);
      expect(boot.tutorialPromptHandled, isTrue);
      expect(boot.settings, isEmpty);
    });
  });

  group('A0 根作用域注入与关停生命周期', () {
    testWidgets('根 ProviderScope 注入 bridgeClientProvider，窗口关闭只 shutdown 一次', (
      WidgetTester tester,
    ) async {
      final FakeBridgeClient bridge = FakeBridgeClient();
      addTearDown(bridge.disposeEventStreams);
      final FakeWindowChrome chrome = FakeWindowChrome();
      final PlatformCapabilities capabilities = _caps();

      // 直接以 TeaApp 为根（与生产 main.dart 相同）：TeaApp 内部 ProviderScope
      // 是根容器，bridgeClient 覆盖对全部 provider 生效；外层再套无覆盖的
      // ProviderScope 会让 provider 按 Riverpod 3 规则挂到外层根容器而看不到。
      await tester.pumpWidget(
        TeaApp(
          capabilities: capabilities,
          windowChrome: chrome,
          bridgeClient: bridge,
        ),
      );
      await tester.pumpAndSettle();

      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byType(TeaShell)),
      );
      expect(container.read(bridgeClientProvider), same(bridge));
      expect(container.read(windowChromeControllerProvider), same(chrome));

      final TeaWindowCloseHandler handler = TeaWindowCloseHandler(
        lifecycle: BridgeClientLifecycle(bridge),
      );
      int completed = 0;
      await Future.wait<void>(<Future<void>>[
        handler.onWindowClose(
          completeClose: () async {
            completed += 1;
          },
        ),
        handler.onWindowClose(
          completeClose: () async {
            completed += 1;
          },
        ),
      ]);
      expect(bridge.shutdownCalls, 1);
      expect(completed, 2);
      expect(handler.isShutdownStarted, isTrue);
    });
  });

  group('A0 主题恢复与写回', () {
    testWidgets('按启动 settings.theme 恢复深色主题；切换写回保留未知字段', (
      WidgetTester tester,
    ) async {
      final _FakeAppSettingsGateway gateway = _FakeAppSettingsGateway(
        settings: <String, Object?>{
          'theme': 'dark',
          'tutorialPromptHandled': true,
          'libraryRoot': 'D:/Library',
          'futureField': <String, Object?>{'nested': 1},
        },
      );
      final FakeBridgeClient bridge = FakeBridgeClient();
      final AppBootstrapData boot = await AppBootstrapper(
        initializeBridge: () async => bridge,
        settingsGateway: gateway,
      ).bootstrap();
      expect(boot.initialThemeMode, ThemeMode.dark);

      await pumpTeaApp(
        tester,
        initialThemeMode: boot.initialThemeMode,
        settingsGateway: boot.settingsGateway,
      );
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('theme-toggle-button')),
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.light,
      );
      expect(gateway.saved, hasLength(1));
      final Map<String, Object?> saved =
          gateway.saved.single['s'] as Map<String, Object?>;
      expect(saved['theme'], 'light');
      expect(saved['tutorialPromptHandled'], isTrue);
      expect(saved['libraryRoot'], 'D:/Library');
      expect(saved['futureField'], <String, Object?>{'nested': 1});
    });

    testWidgets('主题写回失败不崩溃、不阻断主题即时切换', (WidgetTester tester) async {
      final _FakeAppSettingsGateway gateway = _FakeAppSettingsGateway()
        ..saveError = const BridgeFailure(
          code: 'MAINTENANCE_ACTIVE',
          message: '总仓维护中',
        );
      await pumpTeaApp(
        tester,
        initialThemeMode: ThemeMode.light,
        settingsGateway: gateway,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('theme-toggle-button')),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
      );
      expect(gateway.saved, isEmpty);
    });
  });

  test('TeaTheme 仍可用于测试主题构建', () {
    expect(TeaTheme.light().brightness, Brightness.light);
    expect(TeaTheme.dark().brightness, Brightness.dark);
  });
}
