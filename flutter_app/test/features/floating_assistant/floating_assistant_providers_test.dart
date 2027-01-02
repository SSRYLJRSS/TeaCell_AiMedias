import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs_store.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs_provider.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart'
    show bridgeClientProvider;
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/floating_assistant/floating_assistant.dart';

import '../../helpers/fake_bridge_client.dart';

class _FakeSettingsGateway implements FloatingAssistantSettingsGateway {
  _FakeSettingsGateway({this.enabled = true});

  bool enabled;
  Object? loadError;
  Object? saveError;
  Completer<bool>? pendingLoad;
  int loadCalls = 0;
  final List<bool> saved = <bool>[];

  @override
  Future<bool> loadEnabled() async {
    loadCalls += 1;
    final Object? error = loadError;
    if (error != null) throw error;
    final Completer<bool>? pending = pendingLoad;
    if (pending != null) return pending.future;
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

Future<void> _pumpMicrotasks() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

TeaAppError _tea(String code, {String message = 'raw backend error'}) {
  return TeaAppError(
    code: code,
    message: message,
    requestId: 'req-test',
    durationMs: 1,
  );
}

void main() {
  group('floatingAssistantEnabledProvider', () {
    test('默认开启，并异步读取持久化值', () async {
      final _FakeSettingsGateway gateway = _FakeSettingsGateway(enabled: false);
      final ProviderContainer container = ProviderContainer(
        overrides: [
          floatingAssistantSettingsGatewayProvider.overrideWithValue(gateway),
        ],
      );
      addTearDown(container.dispose);
      container.listen<bool>(floatingAssistantEnabledProvider, (_, _) {});

      expect(container.read(floatingAssistantEnabledProvider), isTrue);
      await _pumpMicrotasks();
      expect(gateway.loadCalls, 1);
      expect(container.read(floatingAssistantEnabledProvider), isFalse);
      expect(container.read(floatingAssistantSettingsErrorProvider), isNull);
    });

    test('加载失败保留默认开启并记录按 code 映射的错误', () async {
      final _FakeSettingsGateway gateway = _FakeSettingsGateway(enabled: false)
        ..loadError = _tea('PREFS_IO');
      final ProviderContainer container = ProviderContainer(
        overrides: [
          floatingAssistantSettingsGatewayProvider.overrideWithValue(gateway),
        ],
      );
      addTearDown(container.dispose);
      container.listen<bool>(floatingAssistantEnabledProvider, (_, _) {});

      await _pumpMicrotasks();
      expect(container.read(floatingAssistantEnabledProvider), isTrue);
      expect(
        container.read(floatingAssistantSettingsErrorProvider),
        floatingAssistantErrorMessages['PREFS_IO'],
      );
    });

    test('切换乐观更新并持久化成功', () async {
      final _FakeSettingsGateway gateway = _FakeSettingsGateway(enabled: true);
      final ProviderContainer container = ProviderContainer(
        overrides: [
          floatingAssistantSettingsGatewayProvider.overrideWithValue(gateway),
        ],
      );
      addTearDown(container.dispose);
      container.listen<bool>(floatingAssistantEnabledProvider, (_, _) {});
      await _pumpMicrotasks();

      final Future<bool> pending = container
          .read(floatingAssistantEnabledProvider.notifier)
          .setEnabled(false);
      expect(container.read(floatingAssistantEnabledProvider), isFalse);
      expect(await pending, isTrue);
      expect(gateway.saved, <bool>[false]);
      expect(container.read(floatingAssistantEnabledProvider), isFalse);
      expect(container.read(floatingAssistantSettingsErrorProvider), isNull);
    });

    test('保存失败回退原值并记录映射后的错误', () async {
      final _FakeSettingsGateway gateway = _FakeSettingsGateway(enabled: true)
        ..saveError = _tea('CONFLICT');
      final ProviderContainer container = ProviderContainer(
        overrides: [
          floatingAssistantSettingsGatewayProvider.overrideWithValue(gateway),
        ],
      );
      addTearDown(container.dispose);
      container.listen<bool>(floatingAssistantEnabledProvider, (_, _) {});
      await _pumpMicrotasks();

      final Future<bool> pending = container
          .read(floatingAssistantEnabledProvider.notifier)
          .setEnabled(false);
      expect(container.read(floatingAssistantEnabledProvider), isFalse);
      expect(await pending, isFalse);
      expect(gateway.saved, <bool>[false]);
      expect(container.read(floatingAssistantEnabledProvider), isTrue);
      expect(
        container.read(floatingAssistantSettingsErrorProvider),
        floatingAssistantErrorMessages['CONFLICT'],
      );

      // 下一次成功保存清除错误。
      gateway.saveError = null;
      gateway.enabled = true;
      expect(
        await container
            .read(floatingAssistantEnabledProvider.notifier)
            .setEnabled(false),
        isTrue,
      );
      expect(container.read(floatingAssistantEnabledProvider), isFalse);
      expect(container.read(floatingAssistantSettingsErrorProvider), isNull);
    });

    test('在途加载不会覆盖用户刚切换的值', () async {
      final Completer<bool> pendingLoad = Completer<bool>();
      final _FakeSettingsGateway gateway = _FakeSettingsGateway(enabled: true)
        ..pendingLoad = pendingLoad;
      final ProviderContainer container = ProviderContainer(
        overrides: [
          floatingAssistantSettingsGatewayProvider.overrideWithValue(gateway),
        ],
      );
      addTearDown(container.dispose);
      container.listen<bool>(floatingAssistantEnabledProvider, (_, _) {});
      await _pumpMicrotasks();

      final Future<bool> toggled = container
          .read(floatingAssistantEnabledProvider.notifier)
          .setEnabled(false);
      expect(await toggled, isTrue);
      pendingLoad.complete(true);
      await _pumpMicrotasks();

      expect(container.read(floatingAssistantEnabledProvider), isFalse);
    });

    test('toggle 取反当前值', () async {
      final _FakeSettingsGateway gateway = _FakeSettingsGateway(enabled: true);
      final ProviderContainer container = ProviderContainer(
        overrides: [
          floatingAssistantSettingsGatewayProvider.overrideWithValue(gateway),
        ],
      );
      addTearDown(container.dispose);
      container.listen<bool>(floatingAssistantEnabledProvider, (_, _) {});
      await _pumpMicrotasks();

      expect(
        await container.read(floatingAssistantEnabledProvider.notifier).toggle(),
        isTrue,
      );
      expect(container.read(floatingAssistantEnabledProvider), isFalse);
      expect(gateway.saved, <bool>[false]);
    });
  });

  group('floatingAssistantSettingsGatewayProvider', () {
    test('测试注入的非适配器桥接回退到内存网关', () {
      final ProviderContainer container = ProviderContainer(
        overrides: [bridgeClientProvider.overrideWithValue(FakeBridgeClient())],
      );
      addTearDown(container.dispose);
      expect(
        container.read(floatingAssistantSettingsGatewayProvider),
        isA<MemoryFloatingAssistantSettingsGateway>(),
      );
    });
  });

  group('位置偏好与持久化 Provider', () {
    late Directory tempDir;
    late FakeBridgeClient fake;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('floating_assistant_pos_');
      fake = FakeBridgeClient(dataDir: tempDir.path);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    ProviderContainer makeContainer(FakeBridgeClient bridge) {
      final ProviderContainer container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [bridgeClientProvider.overrideWithValue(bridge)],
      );
      container.listen(uiPrefsProvider, (_, _) {});
      return container;
    }

    test('默认位置为初始左下；已保存位置可读取并重新持久化', () async {
      final ProviderContainer empty = makeContainer(fake);
      addTearDown(empty.dispose);
      await empty.read(uiPrefsProvider.future);
      expect(
        empty.read(floatingAssistantPosProvider),
        FloatingAssistantPos.initial,
      );

      final UiPrefsStore store = UiPrefsStore(bridge: fake);
      await store.save(
        UiPrefs.defaults().withFloatingAssistantPos(
          const FloatingAssistantPos(x: 120, bottomGap: 80),
        ),
      );

      final ProviderContainer container = makeContainer(fake);
      addTearDown(container.dispose);
      await container.read(uiPrefsProvider.future);
      expect(
        container.read(floatingAssistantPosProvider),
        const FloatingAssistantPos(x: 120, bottomGap: 80),
      );

      final FloatingAssistantPersistPosition persist = container.read(
        floatingAssistantPersistPositionProvider,
      );
      const FloatingAssistantPos nextPos = FloatingAssistantPos(
        x: 900,
        bottomGap: 16,
      );
      await persist(nextPos);
      await _pumpMicrotasks();

      expect(container.read(floatingAssistantPosProvider), nextPos);
      final UiPrefsLoadResult loaded = await store.load();
      expect(loaded.prefs.floatingAssistantPos, nextPos);
    });

    test('坏 JSON 与旧 v1 {x,y} 位置回落初始且可继续持久化', () async {
      final File prefsFile = File(
        '${tempDir.path}${Platform.pathSeparator}ui_prefs.json',
      );
      prefsFile.writeAsStringSync('{broken json');
      final ProviderContainer corrupted = makeContainer(fake);
      addTearDown(corrupted.dispose);
      await corrupted.read(uiPrefsProvider.future);
      expect(
        corrupted.read(floatingAssistantPosProvider),
        FloatingAssistantPos.initial,
      );

      final File v1File = File(
        '${tempDir.path}${Platform.pathSeparator}ui_prefs.json',
      );
      v1File.writeAsStringSync(
        jsonEncode(<String, Object?>{
          'version': 1,
          'floatingAssistantPos': <String, Object?>{'x': 10, 'y': 20},
        }),
      );
      final FakeBridgeClient secondFake = FakeBridgeClient(
        dataDir: tempDir.path,
      );
      final ProviderContainer legacy = makeContainer(secondFake);
      addTearDown(legacy.dispose);
      await legacy.read(uiPrefsProvider.future);
      expect(
        legacy.read(floatingAssistantPosProvider),
        FloatingAssistantPos.initial,
      );

      await legacy.read(floatingAssistantPersistPositionProvider)(
        const FloatingAssistantPos(x: 300, bottomGap: 20),
      );
      final UiPrefsLoadResult loaded = await UiPrefsStore(
        bridge: secondFake,
      ).load();
      expect(
        loaded.prefs.floatingAssistantPos,
        const FloatingAssistantPos(x: 300, bottomGap: 20),
      );
    });
  });

  group('floatingAssistantOpenProvider 与 dismissProvider', () {
    test('打开/关闭/切换与 dismiss 消耗一次', () {
      final ProviderContainer container = ProviderContainer();
      addTearDown(container.dispose);
      container.listen<bool>(floatingAssistantOpenProvider, (_, _) {});

      expect(container.read(floatingAssistantOpenProvider), isFalse);
      final FloatingAssistantDismissController dismiss = container.read(
        floatingAssistantDismissProvider,
      );
      expect(dismiss.isOpen, isFalse);
      expect(dismiss.close(), isFalse);
      expect(dismiss.dismiss(), isFalse);

      container.read(floatingAssistantOpenProvider.notifier).open();
      expect(container.read(floatingAssistantOpenProvider), isTrue);
      expect(dismiss.isOpen, isTrue);
      expect(dismiss.dismiss(), isTrue);
      expect(container.read(floatingAssistantOpenProvider), isFalse);
      expect(dismiss.dismiss(), isFalse);

      container.read(floatingAssistantOpenProvider.notifier).toggle();
      expect(container.read(floatingAssistantOpenProvider), isTrue);
      expect(dismiss.close(), isTrue);
      container.read(floatingAssistantOpenProvider.notifier).toggle();
      container.read(floatingAssistantOpenProvider.notifier).close();
      expect(container.read(floatingAssistantOpenProvider), isFalse);
    });
  });
}
