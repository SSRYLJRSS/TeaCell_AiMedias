import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';

const List<String> _expectedChannels = <String>[
  'agent-host-event',
  'ai://progress',
  'dedup://progress',
  'export://progress',
  'import://progress',
  'palette://updated',
  'media_refill://progress',
  'palette_colors://done',
  'ollama://pull-progress',
  'ollama://install-log',
  'ollama://install-progress',
  'super-search://progress',
];

/// Real-FFI tests against the compiled `teacell_bridge` cdylib.
///
/// The native library is built with `cargo build -p teacell-bridge` (the Dart
/// loader also finds the copy bundled beside the Windows runner). Each run
/// bootstraps into a throwaway data directory so the user's library is never
/// touched.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late BridgeClient client;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('teacell_bridge_test_');
    client = await BridgeClient.initialize(dataDir: tempDir.path);
  });

  tearDownAll(() async {
    await client.shutdown();
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } on FileSystemException catch (error) {
      stderr.writeln('bridge test temp cleanup skipped: $error');
    }
  });

  test('bootstrap reports the isolated data dir, 12 channels, capabilities', () {
    expect(client.isClosed, isFalse);
    expect(client.bootstrapInfo.dataDir, tempDir.path);
    expect(client.bootstrapInfo.alreadyRunning, isFalse);
    expect(client.bootstrapInfo.eventChannels, _expectedChannels);
    expect(
      client.bootstrapInfo.platformCapabilities['schemaVersion'],
      1,
    );
  });

  test('real bridged commands round-trip canonical JSON through every domain',
      () async {
    final Object? capabilities =
        await client.bootstrapBridge.getPlatformCapabilities();
    expect(capabilities, isA<Map<String, Object?>>());
    expect(
      (capabilities! as Map<String, Object?>)['schemaVersion'],
      1,
    );

    final Object? settings = await client.settingsBridge.getSettings();
    expect(settings, isA<Map<String, Object?>>());
    expect(settings! as Map<String, Object?>, isNotEmpty);

    final Object? dataDir = await client.settingsBridge.getDataDir();
    expect(dataDir, tempDir.path);

    final Object? tags = await client.tagsBridge.listTags();
    expect(tags, isA<List<Object?>>());

    final Object? maintenance =
        await client.libraryMaintenanceBridge.libraryMaintenanceStatus();
    expect(maintenance, isA<Map<String, Object?>>());

    final Object? operationRecovery =
        await client.plansOpsBridge.listOperationRecovery();
    expect(operationRecovery, isA<List<Object?>>());

    final Object? workflowCatalog =
        await client.plansOpsBridge.workflowStepCatalog();
    expect(workflowCatalog, isA<List<Object?>>());
    expect(workflowCatalog! as List<Object?>, isNotEmpty);

    final Object? batches = await client.aiTaggingBridge.aiListBatches();
    expect(batches, isA<List<Object?>>());

    final Object? assetsPage = await client.assetsBridge.listAssets(
      <String, Object?>{'filter': <String, Object?>{}},
    );
    expect(assetsPage, isA<Map<String, Object?>>());
    expect(
      (assetsPage! as Map<String, Object?>)['items'],
      isA<List<Object?>>(),
    );
  });

  test('invalid arguments surface as BridgeFailure with code INVALID_ARG',
      () async {
    await expectLater(
      client.settingsBridge.saveAiConnection(),
      throwsA(
        isA<BridgeFailure>()
            .having((BridgeFailure failure) => failure.code, 'code', 'INVALID_ARG')
            .having(
              (BridgeFailure failure) => failure.message,
              'message',
              contains('命令参数 JSON 解析失败'),
            ),
      ),
    );

    await expectLater(
      client.settingsBridge.testAiConnection(
        <String, Object?>{'connectionId': 'no-such-connection'},
      ),
      throwsA(
        isA<BridgeFailure>()
            .having(
              (BridgeFailure failure) => failure.code,
              'code',
              'NOT_FOUND',
            )
            .having(
              (BridgeFailure failure) => failure.message,
              'message',
              contains('连接档案不存在'),
            ),
      ),
    );
  });

  test('restoreDb failure preserves core errors and does not restart', () async {
    final String missing =
        '${tempDir.path}${Platform.pathSeparator}missing-backup.db';
    expect(File(missing).existsSync(), isFalse);
    await expectLater(
      client.settingsBridge.restoreDb(<String, Object?>{'source': missing}),
      throwsA(
        isA<BridgeFailure>()
            .having((BridgeFailure failure) => failure.code, 'code', 'ERROR')
            .having(
              (BridgeFailure failure) => failure.message,
              'message',
              '备份文件不存在',
            ),
      ),
    );

    final File corrupt =
        File('${tempDir.path}${Platform.pathSeparator}corrupt-backup.db');
    corrupt.writeAsStringSync('not a sqlite database at all');
    await expectLater(
      client.settingsBridge.restoreDb(
        <String, Object?>{'source': corrupt.path},
      ),
      throwsA(
        isA<BridgeFailure>()
            .having((BridgeFailure failure) => failure.code, 'code', 'ERROR')
            .having(
              (BridgeFailure failure) => failure.message,
              'message',
              contains('备份'),
            ),
      ),
    );

    // A failed restore never triggers the restart hook and leaves the runtime
    // usable: the next command still reaches the same isolated data dir.
    expect(await client.settingsBridge.getDataDir(), tempDir.path);
    final List<String> channels = await client.eventsBridge.channels();
    expect(channels, _expectedChannels);
  });

  test('events expose the exact 12-channel catalog', () async {
    final List<String> channels = await client.eventsBridge.channels();
    expect(channels, _expectedChannels);
    expect(channels.toSet().length, 12);
  });

  test('single StreamSink subscription registers and unsubscribes in Rust',
      () async {
    const int subscriptionId = 7301;
    final BridgeEventSubscription subscription =
        client.eventsBridge.watch(subscriptionId: subscriptionId);
    final Completer<void> closed = Completer<void>();
    final StreamSubscription<BridgeEvent> streamSubscription = subscription
        .events
        .listen(
      (BridgeEvent event) {},
      onError: (Object error, StackTrace stackTrace) {
        if (!closed.isCompleted) {
          closed.completeError(error, stackTrace);
        }
      },
      onDone: () {
        if (!closed.isCompleted) {
          closed.complete();
        }
      },
    );

    var unsubscribed = false;
    for (var attempt = 0; attempt < 100 && !unsubscribed; attempt++) {
      unsubscribed = await client.eventsBridge.unsubscribe(subscriptionId);
      if (!unsubscribed) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }
    expect(unsubscribed, isTrue);
    await closed.future.timeout(const Duration(seconds: 5));
    await streamSubscription.cancel();
    expect(await client.eventsBridge.unsubscribe(subscriptionId), isFalse);
  });

  test('cancelling the Dart subscription releases the Rust stream', () async {
    const int subscriptionId = 7302;
    final BridgeEventSubscription subscription =
        client.eventsBridge.watch(subscriptionId: subscriptionId);
    final Completer<void> closed = Completer<void>();
    final StreamSubscription<BridgeEvent> streamSubscription = subscription
        .events
        .listen(
      (BridgeEvent event) {},
      onDone: () {
        if (!closed.isCompleted) {
          closed.complete();
        }
      },
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await subscription.cancel();
    expect(await client.eventsBridge.unsubscribe(subscriptionId), isFalse);
    await closed.future.timeout(const Duration(seconds: 5));
    await streamSubscription.cancel();
    // Cancelling twice is safe.
    await subscription.cancel();
  });

  test('stop/shutdown are idempotent and stay within the 1s shutdown budget',
      () async {
    final Stopwatch stopwatch = Stopwatch()..start();
    final BridgeShutdownReport report = await client.stop();
    stopwatch.stop();
    expect(report.wasRunning, isTrue);
    expect(report.shutdownMs, lessThanOrEqualTo(1000));
    expect(stopwatch.elapsedMilliseconds, lessThan(5000));
    expect(client.isClosed, isTrue);

    final BridgeShutdownReport second = await client.stop();
    expect(second.wasRunning, isFalse);
    expect(second.shutdownMs, 0);

    await client.shutdown();
  });
}
