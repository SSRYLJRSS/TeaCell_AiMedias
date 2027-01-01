import 'dart:async';

import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_invoker.dart';
import 'package:teacell_ai_media_manager/src/rust/api/events.dart' as rust;
import 'package:teacell_ai_media_manager/src/rust/error.dart' as rust_error;

/// One event delivered from Rust: the channel name and JSON payload are
/// forwarded verbatim (`payload` is decoded lazily by consumers).
class BridgeEvent {
  const BridgeEvent({required this.channel, required this.payload});

  final String channel;
  final String payload;

  @override
  bool operator ==(Object other) {
    return other is BridgeEvent &&
        other.channel == channel &&
        other.payload == payload;
  }

  @override
  int get hashCode => channel.hashCode ^ payload.hashCode;
}

/// Handle returned by [EventsBridge.watch].
///
/// Cancelling the Dart stream subscription also unsubscribes the Rust side;
/// [cancel] does the same explicitly and is safe to call more than once.
class BridgeEventSubscription {
  BridgeEventSubscription({
    required this.id,
    required this.events,
    required Future<void> Function() cancel,
  }) : _cancel = cancel;

  final int id;
  final Stream<BridgeEvent> events;
  final Future<void> Function() _cancel;

  Future<void> cancel() => _cancel();
}

/// Event domain adapter: one `StreamSink<AppEvent>` carries all 12 channels.
class EventsBridge {
  int _nextSubscriptionId = 1;

  /// The complete 12-channel catalog in Rust emission order.
  Future<List<String>> channels() {
    return guardBridge(rust.eventChannels);
  }

  /// Subscribe to every channel. The subscription starts when the returned
  /// stream is listened to; cancelling the subscription releases the Rust
  /// reader thread through `unsubscribeEvents`.
  BridgeEventSubscription watch({int? subscriptionId}) {
    final int id = subscriptionId ?? _nextSubscriptionId++;
    late final StreamController<BridgeEvent> controller;
    StreamSubscription<rust.AppEvent>? upstream;
    var stopped = false;

    Future<void> stop({required bool closeController}) async {
      if (stopped) return;
      stopped = true;
      try {
        await rust.unsubscribeEvents(subscriptionId: id);
      } on rust_error.BridgeError catch (error) {
        throw BridgeFailure.fromRust(error);
      } finally {
        await upstream?.cancel();
        upstream = null;
        if (closeController && !controller.isClosed) {
          await controller.close();
        }
      }
    }

    controller = StreamController<BridgeEvent>(
      onListen: () {
        if (stopped) {
          unawaited(controller.close());
          return;
        }
        upstream = rust
            .subscribeEvents(subscriptionId: id)
            .listen(
              (rust.AppEvent event) {
                if (!controller.isClosed) {
                  controller.add(
                    BridgeEvent(channel: event.channel, payload: event.payload),
                  );
                }
              },
              onError: (Object error, StackTrace stackTrace) {
                final Object mapped = error is rust_error.BridgeError
                    ? BridgeFailure.fromRust(error)
                    : error;
                if (!controller.isClosed) {
                  controller.addError(mapped, stackTrace);
                }
              },
              onDone: () {
                stopped = true;
                if (!controller.isClosed) {
                  unawaited(controller.close());
                }
              },
            );
      },
      onPause: () => upstream?.pause(),
      onResume: () => upstream?.resume(),
      onCancel: () async {
        if (stopped) return;
        stopped = true;
        try {
          await rust.unsubscribeEvents(subscriptionId: id);
        } on rust_error.BridgeError catch (error) {
          throw BridgeFailure.fromRust(error);
        } finally {
          await upstream?.cancel();
          upstream = null;
        }
      },
    );

    return BridgeEventSubscription(
      id: id,
      events: controller.stream,
      cancel: () => stop(closeController: true),
    );
  }

  /// Explicitly cancel a subscription id on the Rust side.
  Future<bool> unsubscribe(int subscriptionId) {
    return guardBridge(
      () => rust.unsubscribeEvents(subscriptionId: subscriptionId),
    );
  }
}
