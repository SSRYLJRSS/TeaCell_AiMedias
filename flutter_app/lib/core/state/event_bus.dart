import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_api.dart';

/// The complete 12-channel catalog emitted by the Rust core (appendix C).
abstract final class EventChannels {
  static const String agentHostEvent = 'agent-host-event';
  static const String aiProgress = 'ai://progress';
  static const String dedupProgress = 'dedup://progress';
  static const String exportProgress = 'export://progress';
  static const String importProgress = 'import://progress';
  static const String paletteUpdated = 'palette://updated';
  static const String mediaRefillProgress = 'media_refill://progress';
  static const String paletteColorsDone = 'palette_colors://done';
  static const String ollamaPullProgress = 'ollama://pull-progress';
  static const String ollamaInstallLog = 'ollama://install-log';
  static const String ollamaInstallProgress = 'ollama://install-progress';
  static const String superSearchProgress = 'super-search://progress';

  /// All channels in Rust emission order.
  static const List<String> all = <String>[
    agentHostEvent,
    aiProgress,
    dedupProgress,
    exportProgress,
    importProgress,
    paletteUpdated,
    mediaRefillProgress,
    paletteColorsDone,
    ollamaPullProgress,
    ollamaInstallLog,
    ollamaInstallProgress,
    superSearchProgress,
  ];

  static bool isKnown(String channel) => all.contains(channel);
}

enum EventBusConnectionStatus { idle, connected, reconnecting, disconnected, disposed }

@immutable
class EventBusStatus {
  const EventBusStatus({
    required this.connection,
    required this.reconnectAttempts,
    required this.totalEvents,
    required this.unknownChannelEvents,
    this.lastError,
  });

  final EventBusConnectionStatus connection;
  final int reconnectAttempts;
  final int totalEvents;
  final int unknownChannelEvents;
  final String? lastError;

  @override
  bool operator ==(Object other) {
    return other is EventBusStatus &&
        other.connection == connection &&
        other.reconnectAttempts == reconnectAttempts &&
        other.totalEvents == totalEvents &&
        other.unknownChannelEvents == unknownChannelEvents &&
        other.lastError == lastError;
  }

  @override
  int get hashCode => Object.hash(
    connection,
    reconnectAttempts,
    totalEvents,
    unknownChannelEvents,
    lastError,
  );
}

/// Subscribes to the single bridge event stream, fans events out to the 12
/// typed channel streams, tolerates unknown channels and reconnects with
/// exponential backoff after a stream error or disconnect.
class EventBus {
  EventBus({
    required this.client,
    this.reconnectBaseDelay = const Duration(milliseconds: 200),
    this.reconnectMaxDelay = const Duration(seconds: 5),
    this.maxReconnectAttempts,
    this.onUnknownChannel,
  });

  final BridgeClientApi client;

  /// Delay before the first reconnect attempt; doubles per failed attempt.
  final Duration reconnectBaseDelay;

  /// Upper bound of the exponential backoff delay.
  final Duration reconnectMaxDelay;

  /// Optional cap on consecutive reconnect attempts (`null` = unlimited).
  final int? maxReconnectAttempts;

  /// Optional observer called for events whose channel is not in
  /// [EventChannels.all]. Unknown channels are never an error.
  final void Function(BridgeEvent event)? onUnknownChannel;

  final StreamController<BridgeEvent> _allController =
      StreamController<BridgeEvent>.broadcast();
  final Map<String, StreamController<BridgeEvent>> _channelControllers =
      <String, StreamController<BridgeEvent>>{
        for (final String channel in EventChannels.all)
          channel: StreamController<BridgeEvent>.broadcast(),
      };
  final StreamController<BridgeEvent> _unknownController =
      StreamController<BridgeEvent>.broadcast();
  final StreamController<EventBusStatus> _statusController =
      StreamController<EventBusStatus>.broadcast(sync: true);

  EventBusConnectionStatus _connection = EventBusConnectionStatus.idle;
  int _reconnectAttempts = 0;
  int _totalEvents = 0;
  int _unknownEvents = 0;
  String? _lastError;
  EventBusStatus _status = const EventBusStatus(
    connection: EventBusConnectionStatus.idle,
    reconnectAttempts: 0,
    totalEvents: 0,
    unknownChannelEvents: 0,
  );

  BridgeEventSubscription? _bridgeSubscription;
  // Cancelled via _disposeSubscription on stop/dispose/reconnect.
  // ignore: cancel_subscriptions
  StreamSubscription<BridgeEvent>? _streamSubscription;
  Timer? _reconnectTimer;
  bool _started = false;
  bool _disposed = false;
  int _generation = 0;

  EventBusStatus get status => _status;
  Stream<EventBusStatus> get statusStream => _statusController.stream;

  /// Every event from every channel (including unknown channels) in arrival
  /// order with payload forwarded verbatim.
  Stream<BridgeEvent> get events => _allController.stream;

  /// Events whose channel is not part of [EventChannels.all].
  Stream<BridgeEvent> get unknownEvents => _unknownController.stream;

  bool get isStarted => _started;
  bool get isDisposed => _disposed;
  int get reconnectAttempts => _reconnectAttempts;

  /// Broadcast stream for one channel. Known channels are pre-created; unknown
  /// channel names are created lazily so tolerant consumers can still listen.
  Stream<BridgeEvent> channel(String channel) {
    return _channelControllers
        .putIfAbsent(
          channel,
          () => StreamController<BridgeEvent>.broadcast(),
        )
        .stream;
  }

  /// Start listening to the bridge event stream. Idempotent.
  Future<void> start() async {
    if (_disposed || _started) return;
    _started = true;
    _connect();
  }

  /// Cancel the current bridge subscription and any pending reconnect timer.
  /// Can be resumed with [start].
  Future<void> stop() async {
    if (_disposed) return;
    _started = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _generation += 1;
    final StreamSubscription<BridgeEvent>? oldStream = _streamSubscription;
    final BridgeEventSubscription? oldBridge = _bridgeSubscription;
    _streamSubscription = null;
    _bridgeSubscription = null;
    await _disposeSubscription(oldStream, oldBridge);
    if (!_disposed) {
      _reconnectAttempts = 0;
      _publish(EventBusConnectionStatus.idle);
    }
  }

  /// Stop listening, cancel timers and close every exposed stream. Idempotent.
  Future<void> dispose() async {
    if (_disposed) return;
    _started = false;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _generation += 1;
    final StreamSubscription<BridgeEvent>? oldStream = _streamSubscription;
    final BridgeEventSubscription? oldBridge = _bridgeSubscription;
    _streamSubscription = null;
    _bridgeSubscription = null;
    await _disposeSubscription(oldStream, oldBridge);
    _disposed = true;
    _publish(EventBusConnectionStatus.disposed);
    if (!_statusController.isClosed) await _statusController.close();
    for (final StreamController<BridgeEvent> controller
        in _channelControllers.values) {
      if (!controller.isClosed) await controller.close();
    }
    if (!_unknownController.isClosed) await _unknownController.close();
    if (!_allController.isClosed) await _allController.close();
  }

  void _connect() {
    if (_disposed || !_started) return;
    _reconnectTimer = null;
    final int generation = ++_generation;
    final BridgeEventSubscription subscription;
    try {
      subscription = client.watchEvents();
    } catch (error) {
      _lastError = error.toString();
      _scheduleReconnect();
      return;
    }
    _bridgeSubscription = subscription;
    _streamSubscription = subscription.events.listen(
      (BridgeEvent event) {
        if (generation == _generation) _handleEvent(event);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (generation == _generation) {
          _lastError = error.toString();
          _scheduleReconnect();
        }
      },
      onDone: () {
        if (generation == _generation) {
          _scheduleReconnect();
        }
      },
      cancelOnError: false,
    );
    _publish(EventBusConnectionStatus.connected);
  }

  void _handleEvent(BridgeEvent event) {
    if (_disposed) return;
    _totalEvents += 1;
    // Controllers are owned and closed by this bus in dispose().
    // ignore: close_sinks
    final StreamController<BridgeEvent>? channelController =
        _channelControllers[event.channel];
    if (channelController != null && !channelController.isClosed) {
      channelController.add(event);
    }
    if (!EventChannels.isKnown(event.channel)) {
      _unknownEvents += 1;
      if (!_unknownController.isClosed) {
        _unknownController.add(event);
      }
      onUnknownChannel?.call(event);
    }
    if (!_allController.isClosed) {
      _allController.add(event);
    }
    if (_reconnectAttempts != 0) {
      _reconnectAttempts = 0;
    }
    _lastError = null;
    _publish(EventBusConnectionStatus.connected);
  }

  void _scheduleReconnect() {
    if (_disposed || !_started) return;
    if (_reconnectTimer != null) return;
    final int? max = maxReconnectAttempts;
    if (max != null && _reconnectAttempts >= max) {
      _generation += 1;
      final StreamSubscription<BridgeEvent>? oldStream = _streamSubscription;
      final BridgeEventSubscription? oldBridge = _bridgeSubscription;
      _streamSubscription = null;
      _bridgeSubscription = null;
      unawaited(_disposeSubscription(oldStream, oldBridge));
      _publish(EventBusConnectionStatus.disconnected);
      return;
    }
    // Invalidate callbacks from the failed subscription and release it.
    _generation += 1;
    final StreamSubscription<BridgeEvent>? oldStream = _streamSubscription;
    final BridgeEventSubscription? oldBridge = _bridgeSubscription;
    _streamSubscription = null;
    _bridgeSubscription = null;
    unawaited(_disposeSubscription(oldStream, oldBridge));

    final int attemptIndex = _reconnectAttempts;
    _reconnectAttempts += 1;
    final Duration delay = _backoffDelay(attemptIndex);
    _publish(EventBusConnectionStatus.reconnecting);
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (_disposed || !_started) return;
      _connect();
    });
  }

  Duration _backoffDelay(int attemptIndex) {
    final int baseMicros = reconnectBaseDelay.inMicroseconds;
    final int maxMicros = reconnectMaxDelay.inMicroseconds;
    if (baseMicros <= 0) return Duration.zero;
    var micros = baseMicros;
    for (var i = 0; i < attemptIndex && micros < maxMicros; i++) {
      micros *= 2;
      if (micros <= 0) {
        micros = maxMicros;
        break;
      }
    }
    if (micros > maxMicros) micros = maxMicros;
    return Duration(microseconds: micros);
  }

  Future<void> _disposeSubscription(
    StreamSubscription<BridgeEvent>? streamSub,
    BridgeEventSubscription? bridgeSub,
  ) async {
    try {
      await streamSub?.cancel();
    } catch (_) {
      // The failing stream may refuse cancellation; the subscription is
      // already detached and its callbacks are ignored by generation checks.
    }
    try {
      await bridgeSub?.cancel();
    } catch (_) {
      // Best-effort release of the Rust stream; reconnect still proceeds.
    }
  }

  void _publish(EventBusConnectionStatus connection) {
    _connection = connection;
    _status = EventBusStatus(
      connection: _connection,
      reconnectAttempts: _reconnectAttempts,
      totalEvents: _totalEvents,
      unknownChannelEvents: _unknownEvents,
      lastError: _lastError,
    );
    if (!_statusController.isClosed) {
      _statusController.add(_status);
    }
  }
}
