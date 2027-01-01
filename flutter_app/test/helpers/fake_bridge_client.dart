import 'dart:async';

import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_api.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus.dart';

/// One recorded method call on [FakeBridgeClient].
class FakeBridgeCall {
  const FakeBridgeCall(this.method, [this.args]);

  final String method;
  final Map<String, Object?>? args;

  @override
  String toString() => 'FakeBridgeCall($method)';
}

/// Zero-FFI test double for [BridgeClientApi].
///
/// Supports:
/// - call recording ([calls], typed lists/counters),
/// - error injection per method (`*Error` fields, [watchEventsErrorQueue]),
/// - controllable event stream injection ([emitEvent], [emitError],
///   [closeActiveEventStream]) where each `watchEvents()` call creates a fresh
///   stream so reconnect paths can be exercised.
///
/// It never touches `dart:ffi`, `RustLib` or the native bridge library.
class FakeBridgeClient implements BridgeClientApi {
  FakeBridgeClient({
    this.dataDir = '',
    Map<String, Object?>? platformCapabilities,
    List<String>? eventChannels,
    this.resetAppDataResult = const <String, Object?>{'preferencesReset': true},
  }) : platformCapabilities =
           platformCapabilities ?? defaultPlatformCapabilities(),
       eventChannels = eventChannels ?? List<String>.of(EventChannels.all);

  /// Returned by [getDataDir]; point prefs tests at a temporary directory.
  String dataDir;

  /// Returned by [getPlatformCapabilities].
  Map<String, Object?> platformCapabilities;

  @override
  List<String> eventChannels;

  /// Returned by [resetAppData].
  Map<String, Object?> resetAppDataResult;

  // ---- Error injection -----------------------------------------------------
  Object? getDataDirError;
  Object? getPlatformCapabilitiesError;
  Object? logFrontendError;
  Object? resetAppDataError;
  Object? shutdownError;

  /// Each `watchEvents()` call throws the next error if the queue is non-empty.
  final List<Object> watchEventsErrorQueue = <Object>[];

  // ---- Call records --------------------------------------------------------
  final List<FakeBridgeCall> calls = <FakeBridgeCall>[];
  final List<Map<String, Object?>> logFrontendCalls =
      <Map<String, Object?>>[];
  final List<Map<String, Object?>> resetAppDataCalls =
      <Map<String, Object?>>[];
  int getDataDirCalls = 0;
  int getPlatformCapabilitiesCalls = 0;
  int watchEventsCalls = 0;
  int eventSubscriptionCancelCalls = 0;
  int shutdownCalls = 0;

  int _nextSubscriptionId = 1;
  StreamController<BridgeEvent>? _activeController;
  final List<StreamController<BridgeEvent>> _controllers =
      <StreamController<BridgeEvent>>[];

  /// Full camelCase capability JSON mirroring the Rust `PlatformCapabilities`.
  static Map<String, Object?> defaultPlatformCapabilities({
    String os = 'windows',
    String arch = 'x86_64',
    bool? managedOllama,
    String preferredVideoProxy = 'h264_mp4',
    bool nativeWindowControls = false,
    String primaryModifier = 'ctrl',
    int? libraryTransferVersion,
    bool? agentHost,
  }) {
    final bool isWindows = os == 'windows';
    return <String, Object?>{
      'schemaVersion': 1,
      'os': os,
      'arch': arch,
      'managedOllama': managedOllama ?? isWindows,
      'preferredVideoProxy': preferredVideoProxy,
      'nativeWindowControls': nativeWindowControls,
      'primaryModifier': primaryModifier,
      'libraryTransferVersion': libraryTransferVersion,
      'agentHost': agentHost ?? isWindows,
    };
  }

  @override
  Future<String> getDataDir() async {
    calls.add(const FakeBridgeCall('getDataDir'));
    getDataDirCalls += 1;
    final Object? error = getDataDirError;
    if (error != null) throw error;
    return dataDir;
  }

  @override
  Future<Map<String, Object?>> getPlatformCapabilities() async {
    calls.add(const FakeBridgeCall('getPlatformCapabilities'));
    getPlatformCapabilitiesCalls += 1;
    final Object? error = getPlatformCapabilitiesError;
    if (error != null) throw error;
    return Map<String, Object?>.of(platformCapabilities);
  }

  @override
  Future<void> logFrontend(Map<String, Object?> args) async {
    final Map<String, Object?> copy = Map<String, Object?>.of(args);
    calls.add(FakeBridgeCall('logFrontend', copy));
    logFrontendCalls.add(Map<String, Object?>.unmodifiable(copy));
    final Object? error = logFrontendError;
    if (error != null) throw error;
  }

  @override
  BridgeEventSubscription watchEvents({int? subscriptionId}) {
    calls.add(const FakeBridgeCall('watchEvents'));
    watchEventsCalls += 1;
    if (watchEventsErrorQueue.isNotEmpty) {
      throw watchEventsErrorQueue.removeAt(0);
    }
    final int id = subscriptionId ?? _nextSubscriptionId++;
    final StreamController<BridgeEvent> controller =
        StreamController<BridgeEvent>.broadcast();
    _activeController = controller;
    _controllers.add(controller);
    return BridgeEventSubscription(
      id: id,
      events: controller.stream,
      cancel: () async {
        eventSubscriptionCancelCalls += 1;
        if (!controller.isClosed) {
          await controller.close();
        }
      },
    );
  }

  @override
  Future<Object?> resetAppData(Map<String, Object?> args) async {
    final Map<String, Object?> copy = deepCopyMap(args);
    calls.add(FakeBridgeCall('resetAppData', copy));
    resetAppDataCalls.add(copy);
    final Object? error = resetAppDataError;
    if (error != null) throw error;
    return resetAppDataResult;
  }

  @override
  Future<void> shutdown() async {
    calls.add(const FakeBridgeCall('shutdown'));
    shutdownCalls += 1;
    final Object? error = shutdownError;
    if (error != null) throw error;
  }

  // ---- Event injection controls -------------------------------------------

  bool get hasActiveEventStream =>
      _activeController != null && !_activeController!.isClosed;

  /// Emit an event on the currently active (latest watched) stream.
  void emitEvent(String channel, String payload) {
    final StreamController<BridgeEvent>? controller = _activeController;
    if (controller == null || controller.isClosed) {
      throw StateError(
        'FakeBridgeClient: no active event stream for channel $channel',
      );
    }
    controller.add(BridgeEvent(channel: channel, payload: payload));
  }

  /// Emit an error on the currently active stream.
  void emitError(Object error, [StackTrace? stackTrace]) {
    final StreamController<BridgeEvent>? controller = _activeController;
    if (controller == null || controller.isClosed) {
      throw StateError('FakeBridgeClient: no active event stream');
    }
    controller.addError(error, stackTrace ?? StackTrace.current);
  }

  /// Close the active stream to simulate a disconnect (onDone).
  Future<void> closeActiveEventStream() async {
    final StreamController<BridgeEvent>? controller = _activeController;
    if (controller != null && !controller.isClosed) {
      await controller.close();
    }
  }

  /// Close every controller created so far (teardown).
  Future<void> disposeEventStreams() async {
    for (final StreamController<BridgeEvent> controller in _controllers) {
      if (!controller.isClosed) {
        try {
          await controller.close();
        } catch (_) {
          // Already closed by a cancellation.
        }
      }
    }
    _controllers.clear();
    _activeController = null;
  }
}

Map<String, Object?> deepCopyMap(Map<String, Object?> source) {
  return <String, Object?>{
    for (final MapEntry<String, Object?> entry in source.entries)
      entry.key: _deepCopyValue(entry.value),
  };
}

Object? _deepCopyValue(Object? value) {
  if (value is Map) {
    if (value.keys.every((Object? key) => key is String)) {
      return <String, Object?>{
        for (final MapEntry<Object?, Object?> entry in value.entries)
          entry.key as String: _deepCopyValue(entry.value),
      };
    }
    return <Object?, Object?>{
      for (final MapEntry<Object?, Object?> entry in value.entries)
        entry.key: _deepCopyValue(entry.value),
    };
  }
  if (value is List) {
    return value.map(_deepCopyValue).toList();
  }
  return value;
}
