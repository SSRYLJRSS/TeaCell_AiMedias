import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';

/// Abstract seam consumed by the core state/prefs/logging layers.
///
/// Production wires [BridgeClientAdapter] around the real F2 [BridgeClient];
/// tests and headless provider flows inject a fake implementing this interface
/// so no native dynamic library (FFI) is loaded.
abstract interface class BridgeClientApi {
  /// `settings.getDataDir`: three-platform unified data directory.
  Future<String> getDataDir();

  /// `bootstrap.getPlatformCapabilities`: camelCase platform capability JSON.
  Future<Map<String, Object?>> getPlatformCapabilities();

  /// `bootstrap.logFrontend`: forward a frontend log entry (`level`,
  /// `message`, `context`).
  Future<void> logFrontend(Map<String, Object?> args);

  /// Subscribe to the single bridge event stream carrying all 12 channels.
  BridgeEventSubscription watchEvents({int? subscriptionId});

  /// Event channel catalog reported by `bootstrap()`.
  List<String> get eventChannels;

  /// `settings.resetAppData`: classified app data reset.
  Future<Object?> resetAppData(Map<String, Object?> args);

  /// Release lifecycle resources (matches `AppLifecycleContract.shutdown`).
  Future<void> shutdown();
}
