import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus.dart';

import '../../helpers/fake_bridge_client.dart';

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

Future<void> _flush() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  group('EventChannels catalog', () {
    test('exactly 12 channels in Rust emission order', () {
      expect(EventChannels.all, _expectedChannels);
      expect(EventChannels.all.toSet().length, 12);
      for (final String channel in _expectedChannels) {
        expect(EventChannels.isKnown(channel), isTrue);
      }
      expect(EventChannels.isKnown('unknown://channel'), isFalse);
    });
  });

  group('EventBus dispatch', () {
    late FakeBridgeClient fake;
    late EventBus bus;

    setUp(() {
      fake = FakeBridgeClient();
      bus = EventBus(
        client: fake,
        reconnectBaseDelay: const Duration(milliseconds: 5),
        reconnectMaxDelay: const Duration(milliseconds: 20),
      );
    });

    tearDown(() async {
      await bus.dispose();
      await fake.disposeEventStreams();
    });

    test('dispatches all 12 channels to their typed streams and all-events',
        () async {
      final Map<String, List<BridgeEvent>> received =
          <String, List<BridgeEvent>>{};
      final List<StreamSubscription<BridgeEvent>> subscriptions =
          <StreamSubscription<BridgeEvent>>[];
      for (final String channel in _expectedChannels) {
        received[channel] = <BridgeEvent>[];
        subscriptions.add(
          bus.channel(channel).listen(received[channel]!.add),
        );
      }
      final List<BridgeEvent> all = <BridgeEvent>[];
      subscriptions.add(bus.events.listen(all.add));

      await bus.start();
      expect(fake.watchEventsCalls, 1);
      expect(bus.status.connection, EventBusConnectionStatus.connected);

      for (var i = 0; i < _expectedChannels.length; i++) {
        final String channel = _expectedChannels[i];
        fake.emitEvent(channel, '{"index":$i}');
      }
      await _flush();

      for (var i = 0; i < _expectedChannels.length; i++) {
        final String channel = _expectedChannels[i];
        expect(received[channel], hasLength(1), reason: channel);
        expect(received[channel]!.single.channel, channel);
        expect(received[channel]!.single.payload, '{"index":$i}');
      }
      expect(all, hasLength(12));
      expect(bus.status.totalEvents, 12);
      expect(bus.status.unknownChannelEvents, 0);
      expect(bus.status.lastError, isNull);

      for (final StreamSubscription<BridgeEvent> sub in subscriptions) {
        await sub.cancel();
      }
    });

    test('unknown channel is tolerated and routed to unknownEvents', () async {
      final List<BridgeEvent> unknown = <BridgeEvent>[];
      final List<BridgeEvent> all = <BridgeEvent>[];
      final List<BridgeEvent> callbacks = <BridgeEvent>[];
      final EventBus callbackBus = EventBus(
        client: fake,
        onUnknownChannel: callbacks.add,
      );
      final StreamSubscription<BridgeEvent> unknownSub =
          callbackBus.unknownEvents.listen(unknown.add);
      final StreamSubscription<BridgeEvent> allSub =
          callbackBus.events.listen(all.add);

      await callbackBus.start();
      fake.emitEvent('mystery://event', '{"ok":true}');
      fake.emitEvent(EventChannels.aiProgress, '{"batchId":1}');
      await _flush();

      expect(unknown, hasLength(1));
      expect(unknown.single.channel, 'mystery://event');
      expect(unknown.single.payload, '{"ok":true}');
      expect(callbacks, hasLength(1));
      expect(callbackBus.status.unknownChannelEvents, 1);
      expect(callbackBus.status.totalEvents, 2);
      expect(all, hasLength(2));

      await unknownSub.cancel();
      await allSub.cancel();
      await callbackBus.dispose();
    });

    test('cancelling a channel subscription stops further delivery', () async {
      final List<BridgeEvent> first = <BridgeEvent>[];
      final List<BridgeEvent> second = <BridgeEvent>[];
      final StreamSubscription<BridgeEvent> firstSub =
          bus.channel(EventChannels.exportProgress).listen(first.add);
      final StreamSubscription<BridgeEvent> secondSub =
          bus.channel(EventChannels.exportProgress).listen(second.add);

      await bus.start();
      fake.emitEvent(EventChannels.exportProgress, '{"done":1}');
      await _flush();
      expect(first, hasLength(1));
      expect(second, hasLength(1));

      await firstSub.cancel();
      fake.emitEvent(EventChannels.exportProgress, '{"done":2}');
      await _flush();
      expect(first, hasLength(1));
      expect(second, hasLength(2));

      await secondSub.cancel();
    });

    test('stop() cancels the bridge subscription and start() resumes', () async {
      final List<BridgeEvent> events = <BridgeEvent>[];
      final StreamSubscription<BridgeEvent> sub =
          bus.channel(EventChannels.importProgress).listen(events.add);

      await bus.start();
      fake.emitEvent(EventChannels.importProgress, '{"phase":"scanning"}');
      await _flush();
      expect(events, hasLength(1));

      await bus.stop();
      expect(fake.eventSubscriptionCancelCalls, greaterThanOrEqualTo(1));
      expect(bus.status.connection, EventBusConnectionStatus.idle);
      expect(bus.isStarted, isFalse);

      // Emitting on a stopped bus has no active stream to deliver to.
      await _flush();
      expect(events, hasLength(1));

      await bus.start();
      expect(fake.watchEventsCalls, 2);
      fake.emitEvent(EventChannels.importProgress, '{"phase":"done"}');
      await _flush();
      expect(events, hasLength(2));
      await sub.cancel();
    });

    test('malformed/empty payloads are forwarded verbatim without throwing',
        () async {
      final List<BridgeEvent> events = <BridgeEvent>[];
      final StreamSubscription<BridgeEvent> sub =
          bus.channel(EventChannels.paletteColorsDone).listen(events.add);

      await bus.start();
      fake.emitEvent(EventChannels.paletteColorsDone, 'not json {{{');
      fake.emitEvent(EventChannels.paletteColorsDone, '');
      await _flush();

      expect(events.map((BridgeEvent e) => e.payload).toList(), <String>[
        'not json {{{',
        '',
      ]);
      await sub.cancel();
    });
  });

  group('EventBus reconnect', () {
    late FakeBridgeClient fake;

    setUp(() {
      fake = FakeBridgeClient();
    });

    tearDown(() async {
      await fake.disposeEventStreams();
    });

    test('reconnects after stream error and dispatches from new subscription',
        () async {
      final EventBus bus = EventBus(
        client: fake,
        reconnectBaseDelay: const Duration(milliseconds: 10),
        reconnectMaxDelay: const Duration(milliseconds: 40),
      );
      final List<String> events = <String>[];
      final StreamSubscription<BridgeEvent> sub =
          bus.channel(EventChannels.aiProgress).listen(
            (BridgeEvent e) => events.add(e.payload),
          );
      await bus.start();
      expect(fake.watchEventsCalls, 1);

      fake.emitError(const BridgeFailure(code: 'INTERNAL', message: 'stream broke'));
      await _flush();
      expect(bus.status.connection, EventBusConnectionStatus.reconnecting);
      expect(bus.status.reconnectAttempts, 1);
      expect(bus.status.lastError, contains('stream broke'));

      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(fake.watchEventsCalls, 2);
      expect(bus.status.connection, EventBusConnectionStatus.connected);

      fake.emitEvent(EventChannels.aiProgress, '{"batchId":7,"processed":2,"total":4}');
      await _flush();
      expect(events, <String>['{"batchId":7,"processed":2,"total":4}']);
      // Receiving an event resets the reconnect attempt counter.
      expect(bus.status.reconnectAttempts, 0);
      expect(bus.status.lastError, isNull);

      await sub.cancel();
      await bus.dispose();
    });

    test('reconnects after stream done/disconnect', () async {
      final EventBus bus = EventBus(
        client: fake,
        reconnectBaseDelay: const Duration(milliseconds: 10),
        reconnectMaxDelay: const Duration(milliseconds: 40),
      );
      final List<String> events = <String>[];
      final StreamSubscription<BridgeEvent> sub =
          bus.channel(EventChannels.exportProgress).listen(
            (BridgeEvent e) => events.add(e.payload),
          );
      await bus.start();

      await fake.closeActiveEventStream();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(fake.watchEventsCalls, 2);

      fake.emitEvent(EventChannels.exportProgress, '{"taskId":1,"done":1,"total":2}');
      await _flush();
      expect(events, hasLength(1));

      await sub.cancel();
      await bus.dispose();
    });

    test('watchEvents throwing schedules a backoff reconnect', () async {
      fake.watchEventsErrorQueue.add(
        const BridgeFailure(code: 'INTERNAL', message: 'watch failed'),
      );
      final EventBus bus = EventBus(
        client: fake,
        reconnectBaseDelay: const Duration(milliseconds: 10),
        reconnectMaxDelay: const Duration(milliseconds: 40),
      );
      await bus.start();
      expect(fake.watchEventsCalls, 1);
      expect(bus.status.connection, EventBusConnectionStatus.reconnecting);
      expect(bus.status.lastError, contains('watch failed'));

      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(fake.watchEventsCalls, 2);
      expect(bus.status.connection, EventBusConnectionStatus.connected);
      await bus.dispose();
    });

    test('stops reconnecting after maxReconnectAttempts and reaches disconnected',
        () async {
      fake.watchEventsErrorQueue.addAll(<Object>[
        const BridgeFailure(code: 'INTERNAL', message: 'fail 1'),
        const BridgeFailure(code: 'INTERNAL', message: 'fail 2'),
        const BridgeFailure(code: 'INTERNAL', message: 'fail 3'),
      ]);
      final EventBus bus = EventBus(
        client: fake,
        reconnectBaseDelay: const Duration(milliseconds: 5),
        reconnectMaxDelay: const Duration(milliseconds: 10),
        maxReconnectAttempts: 2,
      );
      await bus.start();
      await Future<void>.delayed(const Duration(milliseconds: 80));

      expect(fake.watchEventsCalls, 3, reason: 'initial + 2 reconnect attempts');
      expect(bus.status.connection, EventBusConnectionStatus.disconnected);
      expect(bus.status.reconnectAttempts, 2);

      // No further reconnect attempts after the cap.
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(fake.watchEventsCalls, 3);
      await bus.dispose();
    });

    test('dispose cancels reconnect timer and closes exposed streams', () async {
      final EventBus bus = EventBus(
        client: fake,
        reconnectBaseDelay: const Duration(milliseconds: 10),
      );
      final List<BridgeEvent> events = <BridgeEvent>[];
      final List<bool> done = <bool>[];
      bus.channel(EventChannels.dedupProgress).listen(
        events.add,
        onDone: () => done.add(true),
      );
      await bus.start();
      fake.emitError(StateError('boom'));
      await _flush();
      await bus.dispose();

      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(fake.watchEventsCalls, 1, reason: 'no reconnect after dispose');
      expect(bus.status.connection, EventBusConnectionStatus.disposed);
      expect(done, <bool>[true]);
    });
  });
}
