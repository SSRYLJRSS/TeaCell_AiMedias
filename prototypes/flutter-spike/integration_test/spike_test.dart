import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_spike/src/rust/api/probe.dart';
import 'package:flutter_spike/src/rust/frb_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';

BigInt _expectedChecksum(String payload) {
  // FNV-1a 64-bit, must match Rust frame_checksum.
  BigInt acc = BigInt.parse('1469598103934665603');
  final BigInt prime = BigInt.from(1099511628211);
  final BigInt mask = (BigInt.one << 64) - BigInt.one;
  for (final int byte in utf8.encode(payload)) {
    acc = ((acc ^ BigInt.from(byte)) * prime) & mask;
  }
  return acc;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('F0 Rust bridge probes: SQLite version, HEIF decode, 100-frame StreamSink', () async {
    await RustLib.init();

    final SqliteProbe sqlite = await probeSqlite();
    expect(sqlite.sqliteVersion, '3.45.0');
    expect(sqlite.engineVersion, '3.45.0');
    expect(sqlite.schemaVersion.toInt(), 42);
    expect(sqlite.roundtripValue, '茶馆-SQLite');
    // ignore: avoid_print
    print('SPIKE_SQLITE_OK version=${sqlite.sqliteVersion} schema=${sqlite.schemaVersion}');

    final HeifProbe heif = await probeHeif();
    expect(heif.libheifVersion, '1.23.1');
    expect(heif.width, 128);
    expect(heif.height, 96);
    expect(heif.encodedBytes.toInt(), greaterThan(0));
    expect(heif.decodedBytes.toInt(), 128 * 96 * 4);
    expect(heif.nonEmptyPixels.toInt(), greaterThan(0));
    // ignore: avoid_print
    print(
      'SPIKE_HEIF_OK libheif=${heif.libheifVersion} '
      '${heif.width}x${heif.height} encoded=${heif.encodedBytes} '
      'decoded=${heif.decodedBytes} nonEmpty=${heif.nonEmptyPixels}',
    );

    const int frameCount = 100;
    final List<Frame> received = <Frame>[];
    final Completer<void> done = Completer<void>();
    late final StreamSubscription<Frame> subscription;
    subscription = streamFrames(count: frameCount).listen(
      received.add,
      onError: (Object error, StackTrace stack) {
        if (!done.isCompleted) {
          done.completeError(error, stack);
        }
      },
      onDone: () {
        if (!done.isCompleted) {
          done.complete();
        }
      },
      cancelOnError: true,
    );
    try {
      await done.future.timeout(const Duration(seconds: 30));
    } finally {
      await subscription.cancel();
    }
    expect(received.length, frameCount, reason: 'StreamSink lost frames');
    for (int i = 0; i < frameCount; i++) {
      final Frame frame = received[i];
      final String expectedPayload = 'frame-${i.toString().padLeft(4, '0')}-茶馆';
      expect(frame.index, i);
      expect(frame.payload, expectedPayload);
      expect(frame.checksum, _expectedChecksum(expectedPayload));
    }
    // ignore: avoid_print
    print('SPIKE_STREAM_OK frames=${received.length} lost=${frameCount - received.length}');

    Object? caught;
    try {
      await probeErr(message: 'boom');
    } catch (error) {
      caught = error;
    }
    expect(caught, isNotNull, reason: 'probeErr must reject on the Dart side');
    expect(caught, isA<String>(), reason: 'Result<_, String> error must be decoded as String');
    expect(caught.toString(), contains('SPIKE_EXPECTED_ERR: boom'));
    // ignore: avoid_print
    print('SPIKE_ERROR_MAP_OK error=$caught');
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('F0 media_kit plays local MP4 and reports duration', () async {
    MediaKit.ensureInitialized();

    final String configured = Platform.environment['SPIKE_TEST_VIDEO'] ?? '';
    final String videoPath = configured.isNotEmpty
        ? configured
        : '${Directory.current.path}${Platform.pathSeparator}test_assets${Platform.pathSeparator}sample.mp4';
    final File video = File(videoPath);
    expect(video.existsSync(), isTrue, reason: 'missing test video: $videoPath');

    final Player player = Player();
    try {
      final Completer<Duration> durationReady = Completer<Duration>();
      final Completer<void> playingReady = Completer<void>();
      final Completer<void> positionAdvanced = Completer<void>();
      final List<Duration> durations = <Duration>[];
      final List<bool> playingEvents = <bool>[];
      final List<String> errors = <String>[];
      final List<StreamSubscription<dynamic>> subscriptions = <StreamSubscription<dynamic>>[];
      Duration advancedPosition = Duration.zero;

      void checkDuration(Duration value) {
        durations.add(value);
        if (value > Duration.zero && !durationReady.isCompleted) {
          durationReady.complete(value);
        }
      }

      if (player.state.duration > Duration.zero) {
        checkDuration(player.state.duration);
      }
      if (player.state.playing && !playingReady.isCompleted) {
        playingReady.complete();
      }
      if (player.state.position > Duration.zero && !positionAdvanced.isCompleted) {
        advancedPosition = player.state.position;
        positionAdvanced.complete();
      }

      subscriptions.add(player.stream.duration.listen(checkDuration));
      subscriptions.add(player.stream.playing.listen((bool playing) {
        playingEvents.add(playing);
        if (playing && !playingReady.isCompleted) {
          playingReady.complete();
        }
      }));
      subscriptions.add(player.stream.position.listen((Duration position) {
        if (position > Duration.zero) {
          advancedPosition = position;
          if (!positionAdvanced.isCompleted) {
            positionAdvanced.complete();
          }
        }
      }));
      subscriptions.add(player.stream.error.listen((String error) {
        errors.add(error);
      }));

      try {
        await player.open(Media(videoPath), play: true);
        final Duration duration = await durationReady.future.timeout(const Duration(seconds: 30));
        await playingReady.future.timeout(const Duration(seconds: 30));
        await positionAdvanced.future.timeout(const Duration(seconds: 30));
        expect(duration, greaterThan(Duration.zero));
        expect(duration.inMilliseconds, greaterThanOrEqualTo(1000));
        expect(advancedPosition, greaterThan(Duration.zero));
        expect(errors, isEmpty);
        expect(player.state.playing, isTrue);
        expect(playingEvents, contains(true));
        // ignore: avoid_print
        print(
          'SPIKE_MEDIA_KIT_OK durationMs=${duration.inMilliseconds} '
          'positionMs=${advancedPosition.inMilliseconds} '
          'statePlaying=${player.state.playing} '
          'playingEvents=$playingEvents durations=$durations',
        );
      } finally {
        for (final StreamSubscription<dynamic> subscription in subscriptions) {
          await subscription.cancel();
        }
      }
    } finally {
      await player.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
