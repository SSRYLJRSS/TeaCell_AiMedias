import 'dart:convert';

import 'package:teacell_ai_media_manager/core/bridge/bridge_invoker.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_models.dart';
import 'package:teacell_ai_media_manager/src/rust/api/bootstrap.dart' as rust;

/// `bootstrap` domain: platform capabilities, observability commands and the
/// application lifecycle (`bootstrap` / `shutdown`).
class BootstrapBridge {
  Future<Object?> logFrontend([
    Map<String, Object?> args = const <String, Object?>{},
  ]) {
    return invokeBridgeJson(rust.logFrontend, args);
  }

  Future<Object?> exportDiagnostics([
    Map<String, Object?> args = const <String, Object?>{},
  ]) {
    return invokeBridgeJson(rust.exportDiagnostics, args);
  }

  Future<Object?> getPlatformCapabilities([
    Map<String, Object?> args = const <String, Object?>{},
  ]) {
    return invokeBridgeJson(rust.getPlatformCapabilities, args);
  }

  /// Start the Rust runtime. When [dataDir] is provided the runtime uses that
  /// directory (isolated tests/dev); production calls omit it and use the core
  /// default data directory.
  Future<BridgeBootstrapInfo> bootstrap({String? dataDir}) async {
    final String raw = await guardBridge(
      () => dataDir == null
          ? rust.bootstrap()
          : rust.bootstrapWithDataDir(dataDir: dataDir),
    );
    final Map<String, Object?> json = _decodeObject(raw);
    return BridgeBootstrapInfo.fromJson(json);
  }

  /// Stop owned background services, close event streams and release the
  /// runtime. Idempotent on the Rust side.
  Future<BridgeShutdownReport> shutdown() async {
    final String raw = await guardBridge(rust.shutdown);
    return BridgeShutdownReport.fromJson(_decodeObject(raw));
  }
}

Map<String, Object?> _decodeObject(String raw) {
  final Object? decoded = jsonDecode(raw) as Object?;
  if (decoded is Map<String, Object?>) {
    return decoded;
  }
  if (decoded is Map<Object?, Object?>) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in decoded.entries)
        if (entry.key is String) entry.key as String: entry.value,
    };
  }
  return const <String, Object?>{};
}
