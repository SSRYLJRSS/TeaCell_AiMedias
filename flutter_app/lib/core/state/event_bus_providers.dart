import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_api.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus.dart';

/// Injected bridge abstraction. Every state/prefs/logging provider reads the
/// backend through this provider; tests override it with `FakeBridgeClient` so
/// no dynamic library is loaded.
final Provider<BridgeClientApi> bridgeClientProvider =
    Provider<BridgeClientApi>((Ref ref) {
      throw StateError(
        'bridgeClientProvider 未注入：请在 ProviderScope/ProviderContainer 中 '
        'overrideWithValue(BridgeClientAdapter(bridgeClient) 或 FakeBridgeClient)。',
      );
    });

@immutable
class EventBusConfig {
  const EventBusConfig({
    this.reconnectBaseDelay = const Duration(milliseconds: 200),
    this.reconnectMaxDelay = const Duration(seconds: 5),
    this.maxReconnectAttempts,
  });

  final Duration reconnectBaseDelay;
  final Duration reconnectMaxDelay;
  final int? maxReconnectAttempts;
}

final Provider<EventBusConfig> eventBusConfigProvider =
    Provider<EventBusConfig>((Ref ref) => const EventBusConfig());

final Provider<EventBus> eventBusProvider = Provider<EventBus>((Ref ref) {
  final BridgeClientApi client = ref.watch(bridgeClientProvider);
  final EventBusConfig config = ref.watch(eventBusConfigProvider);
  final EventBus bus = EventBus(
    client: client,
    reconnectBaseDelay: config.reconnectBaseDelay,
    reconnectMaxDelay: config.reconnectMaxDelay,
    maxReconnectAttempts: config.maxReconnectAttempts,
  );
  ref.onDispose(() {
    unawaited(bus.dispose());
  });
  return bus;
});

@immutable
class EventBusState {
  const EventBusState({
    this.connection = EventBusConnectionStatus.idle,
    this.reconnectAttempts = 0,
    this.totalEvents = 0,
    this.unknownChannelEvents = 0,
    this.channelEventCounts = const <String, int>{},
    this.lastEventByChannel = const <String, BridgeEvent>{},
    this.lastUnknownEvent,
    this.lastError,
  });

  final EventBusConnectionStatus connection;
  final int reconnectAttempts;
  final int totalEvents;
  final int unknownChannelEvents;
  final Map<String, int> channelEventCounts;
  final Map<String, BridgeEvent> lastEventByChannel;
  final BridgeEvent? lastUnknownEvent;
  final String? lastError;

  bool get isConnected => connection == EventBusConnectionStatus.connected;
  bool get isReconnecting =>
      connection == EventBusConnectionStatus.reconnecting;

  int countFor(String channel) => channelEventCounts[channel] ?? 0;
  BridgeEvent? lastEventFor(String channel) => lastEventByChannel[channel];

  EventBusState copyWith({
    EventBusConnectionStatus? connection,
    int? reconnectAttempts,
    int? totalEvents,
    int? unknownChannelEvents,
    Map<String, int>? channelEventCounts,
    Map<String, BridgeEvent>? lastEventByChannel,
    BridgeEvent? lastUnknownEvent,
    String? lastError,
    bool clearLastError = false,
  }) {
    return EventBusState(
      connection: connection ?? this.connection,
      reconnectAttempts: reconnectAttempts ?? this.reconnectAttempts,
      totalEvents: totalEvents ?? this.totalEvents,
      unknownChannelEvents: unknownChannelEvents ?? this.unknownChannelEvents,
      channelEventCounts: channelEventCounts ?? this.channelEventCounts,
      lastEventByChannel: lastEventByChannel ?? this.lastEventByChannel,
      lastUnknownEvent: lastUnknownEvent ?? this.lastUnknownEvent,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
    );
  }
}

/// Hand-written Riverpod [Notifier] tracking EventBus connection status and
/// per-channel counters. Consuming this provider auto-starts the underlying
/// [EventBus].
class EventBusNotifier extends Notifier<EventBusState> {
  EventBus? _bus;
  StreamSubscription<EventBusStatus>? _statusSubscription;
  StreamSubscription<BridgeEvent>? _eventSubscription;

  @override
  EventBusState build() {
    final EventBus bus = ref.watch(eventBusProvider);
    _bus = bus;
    unawaited(_statusSubscription?.cancel());
    unawaited(_eventSubscription?.cancel());
    _statusSubscription = null;
    _eventSubscription = null;
    // Start before subscribing: `EventBus.statusStream` is synchronous, and
    // the notifier's `state` cannot be touched until `build` returns.
    unawaited(bus.start());
    _eventSubscription = bus.events.listen(_onEvent);
    final EventBusStatus status = bus.status;
    _statusSubscription = bus.statusStream.listen(_onStatus);
    ref.onDispose(() {
      unawaited(_statusSubscription?.cancel());
      unawaited(_eventSubscription?.cancel());
      _statusSubscription = null;
      _eventSubscription = null;
    });
    return EventBusState(
      connection: status.connection,
      reconnectAttempts: status.reconnectAttempts,
      totalEvents: status.totalEvents,
      unknownChannelEvents: status.unknownChannelEvents,
      lastError: status.lastError,
    );
  }

  void _onStatus(EventBusStatus status) {
    state = state.copyWith(
      connection: status.connection,
      reconnectAttempts: status.reconnectAttempts,
      totalEvents: status.totalEvents,
      unknownChannelEvents: status.unknownChannelEvents,
      lastError: status.lastError,
      clearLastError: status.lastError == null,
    );
  }

  void _onEvent(BridgeEvent event) {
    final Map<String, int> counts = <String, int>{...state.channelEventCounts};
    counts[event.channel] = (counts[event.channel] ?? 0) + 1;
    final Map<String, BridgeEvent> last = <String, BridgeEvent>{
      ...state.lastEventByChannel,
      event.channel: event,
    };
    state = state.copyWith(
      channelEventCounts: Map<String, int>.unmodifiable(counts),
      lastEventByChannel: Map<String, BridgeEvent>.unmodifiable(last),
      lastUnknownEvent: EventChannels.isKnown(event.channel)
          ? state.lastUnknownEvent
          : event,
    );
  }

  Future<void> start() async {
    await _bus?.start();
  }

  Future<void> stop() async {
    await _bus?.stop();
  }
}

final NotifierProvider<EventBusNotifier, EventBusState> eventBusStateProvider =
    NotifierProvider<EventBusNotifier, EventBusState>(EventBusNotifier.new);
