import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/contracts/platform_capabilities.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';

import '../../helpers/fake_bridge_client.dart';

Future<void> _flush([int ms = 5]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  group('bridgeClientProvider', () {
    test('throws a clear StateError when not overridden', () {
      final ProviderContainer container = ProviderContainer(
        retry: (_, _) => null,
      );
      addTearDown(container.dispose);
      expect(
        () => container.read(bridgeClientProvider),
        throwsA(
          predicate<Object>(
            (Object error) =>
                error.toString().contains('bridgeClientProvider 未注入'),
          ),
        ),
      );
    });
  });

  group('platformCapabilitiesProvider', () {
    test('loads and parses Windows capabilities from the injected bridge',
        () async {
      final FakeBridgeClient fake = FakeBridgeClient();
      final ProviderContainer container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [bridgeClientProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);

      final PlatformCapabilities caps =
          await container.read(platformCapabilitiesProvider.future);

      expect(caps.os, PlatformOs.windows);
      expect(caps.managedOllama, isTrue);
      expect(caps.agentHost, isTrue);
      expect(caps.primaryModifier, PrimaryModifier.ctrl);
      expect(caps.preferredVideoProxy, VideoProxyVariant.h264Mp4);
      expect(caps.superSearchShortcutLabel, 'Ctrl+Shift+F');
      expect(caps.schemaVersion, 1);
      expect(fake.getPlatformCapabilitiesCalls, 1);
      // Zero FFI: the fake path never initializes the native bridge library.
      expect(BridgeClient.isRustLibInitialized, isFalse);
    });

    test('macOS and Linux capabilities drive capability differences', () async {
      final FakeBridgeClient macFake = FakeBridgeClient(
        platformCapabilities: FakeBridgeClient.defaultPlatformCapabilities(
          os: 'macos',
          arch: 'aarch64',
          preferredVideoProxy: 'h264_mp4',
          primaryModifier: 'meta',
          libraryTransferVersion: 1,
        ),
      );
      final ProviderContainer macContainer = ProviderContainer(
        retry: (_, _) => null,
        overrides: [bridgeClientProvider.overrideWithValue(macFake)],
      );
      addTearDown(macContainer.dispose);
      final PlatformCapabilities mac =
          await macContainer.read(platformCapabilitiesProvider.future);
      expect(mac.os, PlatformOs.macos);
      expect(mac.arch, PlatformArch.aarch64);
      expect(mac.managedOllama, isFalse);
      expect(mac.agentHost, isFalse);
      expect(mac.primaryModifier, PrimaryModifier.meta);
      expect(mac.superSearchShortcutLabel, '⌘+Shift+F');
      expect(mac.libraryTransferVersion, 1);

      final FakeBridgeClient linuxFake = FakeBridgeClient(
        platformCapabilities: FakeBridgeClient.defaultPlatformCapabilities(
          os: 'linux',
          arch: 'x86_64',
          preferredVideoProxy: 'vp8_webm',
          primaryModifier: 'ctrl',
        ),
      );
      final ProviderContainer linuxContainer = ProviderContainer(
        retry: (_, _) => null,
        overrides: [bridgeClientProvider.overrideWithValue(linuxFake)],
      );
      addTearDown(linuxContainer.dispose);
      final PlatformCapabilities linux =
          await linuxContainer.read(platformCapabilitiesProvider.future);
      expect(linux.os, PlatformOs.linux);
      expect(linux.preferredVideoProxy, VideoProxyVariant.vp8Webm);
      expect(linux.managedOllama, isFalse);
      expect(linux.agentHost, isFalse);
      expect(linux.videoProxyLabel, 'VP8 / WebM');
    });

    test('maps BridgeFailure to TeaAppError keeping code/cause/requestId',
        () async {
      final FakeBridgeClient fake = FakeBridgeClient()
        ..getPlatformCapabilitiesError = const BridgeFailure(
          code: 'MAINTENANCE_ACTIVE',
          message: '维护中',
          cause: 'maintenance gate',
        );
      final ProviderContainer container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [bridgeClientProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);
      // Keep the provider alive while awaiting its failing future.
      container.listen(platformCapabilitiesProvider, (_, _) {});

      await expectLater(
        container.read(platformCapabilitiesProvider.future),
        throwsA(
          isA<TeaAppError>()
              .having(
                (TeaAppError e) => e.code,
                'code',
                TeaErrorCodes.maintenanceActive,
              )
              .having((TeaAppError e) => e.cause, 'cause', 'maintenance gate')
              .having(
                (TeaAppError e) => e.requestId,
                'requestId',
                startsWith('platform-capabilities-'),
              )
              .having(
                (TeaAppError e) => e.durationMs,
                'durationMs',
                isNonNegative,
              ),
        ),
      );
      expect(BridgeClient.isRustLibInitialized, isFalse);
    });

    test('reload clears the error after the backend recovers', () async {
      final FakeBridgeClient fake = FakeBridgeClient()
        ..getPlatformCapabilitiesError = const BridgeFailure(
          code: 'INTERNAL',
          message: 'temporary',
        );
      final ProviderContainer container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [bridgeClientProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);
      container.listen(platformCapabilitiesProvider, (_, _) {});

      await expectLater(
        container.read(platformCapabilitiesProvider.future),
        throwsA(isA<TeaAppError>()),
      );
      fake.getPlatformCapabilitiesError = null;

      final PlatformCapabilitiesNotifier notifier =
          container.read(platformCapabilitiesProvider.notifier);
      await notifier.reload();
      final PlatformCapabilities caps =
          container.read(platformCapabilitiesProvider).requireValue;
      expect(caps.os, PlatformOs.windows);
      expect(fake.getPlatformCapabilitiesCalls, 2);
    });
  });

  group('eventBusStateProvider', () {
    test('auto-starts the bus and tracks channel counts, unknown events and stop',
        () async {
      final FakeBridgeClient fake = FakeBridgeClient();
      final ProviderContainer container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          bridgeClientProvider.overrideWithValue(fake),
          eventBusConfigProvider.overrideWithValue(
            const EventBusConfig(
              reconnectBaseDelay: Duration(milliseconds: 5),
              reconnectMaxDelay: Duration(milliseconds: 20),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      EventBusState state = container.read(eventBusStateProvider);
      expect(state.connection, EventBusConnectionStatus.connected);
      expect(fake.watchEventsCalls, 1);

      fake.emitEvent(EventChannels.importProgress, '{"phase":"scanning"}');
      fake.emitEvent(EventChannels.importProgress, '{"phase":"done"}');
      fake.emitEvent(EventChannels.aiProgress, '{"batchId":1}');
      fake.emitEvent('unknown://channel', '{"x":1}');
      await _flush();

      state = container.read(eventBusStateProvider);
      expect(state.totalEvents, 4);
      expect(state.countFor(EventChannels.importProgress), 2);
      expect(state.countFor(EventChannels.aiProgress), 1);
      expect(
        state.lastEventFor(EventChannels.importProgress)?.payload,
        '{"phase":"done"}',
      );
      expect(state.unknownChannelEvents, 1);
      expect(state.lastUnknownEvent?.channel, 'unknown://channel');
      expect(state.isConnected, isTrue);

      await container.read(eventBusStateProvider.notifier).stop();
      state = container.read(eventBusStateProvider);
      expect(state.connection, EventBusConnectionStatus.idle);
      expect(BridgeClient.isRustLibInitialized, isFalse);
    });

    test('reconnect status propagates into EventBusState', () async {
      final FakeBridgeClient fake = FakeBridgeClient();
      final ProviderContainer container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          bridgeClientProvider.overrideWithValue(fake),
          eventBusConfigProvider.overrideWithValue(
            const EventBusConfig(
              reconnectBaseDelay: Duration(milliseconds: 5),
              reconnectMaxDelay: Duration(milliseconds: 20),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.read(eventBusStateProvider);
      fake.emitError(const BridgeFailure(code: 'INTERNAL', message: 'lost'));
      await _flush();

      EventBusState state = container.read(eventBusStateProvider);
      expect(state.connection, EventBusConnectionStatus.reconnecting);
      expect(state.reconnectAttempts, 1);
      expect(state.lastError, contains('lost'));

      await _flush(40);
      state = container.read(eventBusStateProvider);
      expect(state.connection, EventBusConnectionStatus.connected);
      expect(fake.watchEventsCalls, 2);
    });
  });

  group('globalTasksProvider', () {
    Future<ProviderContainer> makeContainer(FakeBridgeClient fake) async {
      final ProviderContainer container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [bridgeClientProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);
      container.read(globalTasksProvider);
      await container.read(eventBusProvider).start();
      return container;
    }

    test('supports manual begin/update/complete/fail/cancel/clear skeleton',
        () async {
      final FakeBridgeClient fake = FakeBridgeClient();
      final ProviderContainer container = await makeContainer(fake);
      final GlobalTasksNotifier notifier =
          container.read(globalTasksProvider.notifier);

      notifier.begin(
        id: 'export:1',
        kind: GlobalTaskKind.export,
        title: '导出素材',
        progress: 0.25,
        meta: const <String, Object?>{'dest': 'D:/out'},
      );
      var state = container.read(globalTasksProvider);
      expect(state.activeCount, 1);
      expect(state.byId('export:1')!.status, GlobalTaskStatus.running);
      expect(state.byId('export:1')!.progress, 0.25);
      expect(state.primaryActiveTask?.title, '导出素材');

      notifier.update(id: 'export:1', progress: 1.5, message: '收尾');
      state = container.read(globalTasksProvider);
      expect(state.byId('export:1')!.progress, 1, reason: 'progress clamped');
      expect(state.byId('export:1')!.message, '收尾');

      notifier.complete('export:1', message: '已完成');
      expect(
        container.read(globalTasksProvider).byId('export:1')!.status,
        GlobalTaskStatus.succeeded,
      );

      notifier.begin(id: 'import:1', kind: GlobalTaskKind.import);
      notifier.fail('import:1', message: '失败');
      notifier.begin(id: 'ai:1', kind: GlobalTaskKind.aiTagging);
      notifier.cancelTask('ai:1');
      state = container.read(globalTasksProvider);
      expect(state.activeCount, 0);
      expect(state.byId('import:1')!.status, GlobalTaskStatus.failed);
      expect(state.byId('ai:1')!.status, GlobalTaskStatus.cancelled);

      notifier.clearCompleted();
      expect(container.read(globalTasksProvider).tasks, isEmpty);

      notifier.begin(id: 'tmp', kind: GlobalTaskKind.other);
      notifier.remove('tmp');
      expect(container.read(globalTasksProvider).tasks, isEmpty);

      notifier.begin(id: 'x', kind: GlobalTaskKind.other);
      notifier.clearAll();
      expect(container.read(globalTasksProvider).tasks, isEmpty);
    });

    test('updates from import/export/ai/dedup/refill/super-search/ollama events',
        () async {
      final FakeBridgeClient fake = FakeBridgeClient();
      final ProviderContainer container = await makeContainer(fake);

      fake.emitEvent(
        EventChannels.importProgress,
        jsonEncode(<String, Object?>{
          'taskId': 'task-1',
          'phase': 'processing',
          'phaseCurrent': 2,
          'phaseTotal': 5,
          'imported': 2,
          'failed': 0,
        }),
      );
      fake.emitEvent(
        EventChannels.exportProgress,
        jsonEncode(<String, Object?>{'taskId': 9, 'done': 1, 'total': 4}),
      );
      fake.emitEvent(
        EventChannels.aiProgress,
        jsonEncode(<String, Object?>{
          'batchId': 3,
          'processed': 2,
          'total': 2,
          'currentAssetId': 11,
        }),
      );
      fake.emitEvent(
        EventChannels.dedupProgress,
        jsonEncode(<String, Object?>{'loaded': 10, 'compared': 20}),
      );
      fake.emitEvent(
        EventChannels.mediaRefillProgress,
        jsonEncode(<String, Object?>{'done': 3, 'total': 10}),
      );
      fake.emitEvent(
        EventChannels.superSearchProgress,
        jsonEncode(<String, Object?>{'requestId': 'r1', 'phase': 'parsing'}),
      );
      fake.emitEvent(
        EventChannels.ollamaPullProgress,
        jsonEncode(<String, Object?>{
          'model': 'qwen3',
          'status': 'downloading',
          'total': 100,
          'completed': 50,
          'done': false,
        }),
      );
      fake.emitEvent(
        EventChannels.ollamaInstallProgress,
        jsonEncode(<String, Object?>{
          'phase': 'download',
          'downloaded': 10,
          'total': 100,
        }),
      );
      await _flush();

      final GlobalTasksState state = container.read(globalTasksProvider);
      final GlobalTask importTask = state.byId('import:task-1')!;
      expect(importTask.kind, GlobalTaskKind.import);
      expect(importTask.status, GlobalTaskStatus.running);
      expect(importTask.progress, closeTo(0.4, 1e-9));
      expect(importTask.meta['imported'], 2);

      final GlobalTask exportTask = state.byId('export:9')!;
      expect(exportTask.kind, GlobalTaskKind.export);
      expect(exportTask.progress, closeTo(0.25, 1e-9));

      final GlobalTask aiTask = state.byId('ai:3')!;
      expect(aiTask.status, GlobalTaskStatus.succeeded);
      expect(aiTask.progress, 1);

      expect(state.byId('dedup')!.kind, GlobalTaskKind.dedup);
      expect(state.byId('media_refill')!.progress, closeTo(0.3, 1e-9));
      expect(
        state.byId('super-search:r1')!.kind,
        GlobalTaskKind.superSearch,
      );
      final GlobalTask pull = state.byId('ollama-pull:qwen3')!;
      expect(pull.progress, closeTo(0.5, 1e-9));
      expect(pull.status, GlobalTaskStatus.running);
      expect(
        state.byId('ollama-install')!.progress,
        closeTo(0.1, 1e-9),
      );
      expect(state.tasks, hasLength(8));
    });

    test('terminal progress events mark tasks done/failed', () async {
      final FakeBridgeClient fake = FakeBridgeClient();
      final ProviderContainer container = await makeContainer(fake);

      fake.emitEvent(
        EventChannels.importProgress,
        jsonEncode(<String, Object?>{'taskId': 't', 'phase': 'done', 'failed': 0}),
      );
      fake.emitEvent(
        EventChannels.ollamaPullProgress,
        jsonEncode(<String, Object?>{
          'model': 'm',
          'done': true,
          'error': 'checksum',
        }),
      );
      fake.emitEvent(
        EventChannels.superSearchProgress,
        jsonEncode(<String, Object?>{'requestId': 'r2', 'phase': 'done'}),
      );
      await _flush();

      final GlobalTasksState state = container.read(globalTasksProvider);
      expect(state.byId('import:t')!.status, GlobalTaskStatus.succeeded);
      expect(state.byId('ollama-pull:m')!.status, GlobalTaskStatus.failed);
      expect(state.byId('super-search:r2')!.status, GlobalTaskStatus.succeeded);
    });

    test('malformed payloads are tolerated and do not create tasks', () async {
      final FakeBridgeClient fake = FakeBridgeClient();
      final ProviderContainer container = await makeContainer(fake);
      final GlobalTasksNotifier notifier =
          container.read(globalTasksProvider.notifier);
      notifier.begin(id: 'keep', kind: GlobalTaskKind.other, progress: 0.5);

      fake.emitEvent(EventChannels.importProgress, 'not-json{{{');
      fake.emitEvent(EventChannels.exportProgress, '');
      fake.emitEvent(EventChannels.aiProgress, '[1,2,3]');
      fake.emitEvent(EventChannels.ollamaPullProgress, '"just a string"');
      await _flush();

      final GlobalTasksState state = container.read(globalTasksProvider);
      expect(state.tasks, hasLength(1));
      expect(state.byId('keep')!.progress, 0.5);
      expect(state.byId('import') , isNull);
    });
  });

  group('ProviderScope injection', () {
    testWidgets(
        'injects FakeBridgeClient with zero FFI for capabilities/events/tasks',
        (tester) async {
      // Keep this widget test free of real file IO: prefs file IO runs under
      // FakeAsync in testWidgets and would never complete without runAsync;
      // prefs providers are covered by real-async ProviderContainer tests.
      final FakeBridgeClient fake = FakeBridgeClient();

      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            bridgeClientProvider.overrideWithValue(fake),
            eventBusConfigProvider.overrideWithValue(
              const EventBusConfig(
                reconnectBaseDelay: Duration(milliseconds: 5),
                reconnectMaxDelay: Duration(milliseconds: 20),
              ),
            ),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (BuildContext context, WidgetRef ref, Widget? child) {
                final AsyncValue<PlatformCapabilities> caps = ref.watch(
                  platformCapabilitiesProvider,
                );
                final GlobalTasksState tasks = ref.watch(globalTasksProvider);
                final EventBusState bus = ref.watch(eventBusStateProvider);
                return Text(
                  'caps=${caps.value?.os.name ?? 'loading'};'
                  'tasks=${tasks.tasks.length};'
                  'bus=${bus.connection.name}',
                  textDirection: TextDirection.ltr,
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('caps=windows;tasks=0;bus=connected'),
        findsOneWidget,
      );
      expect(BridgeClient.isRustLibInitialized, isFalse);
      expect(fake.getPlatformCapabilitiesCalls, 1);
      expect(fake.watchEventsCalls, 1);
    });
  });
}
