/// Decoded result of the bridge `bootstrap()` lifecycle call.
class BridgeBootstrapInfo {
  const BridgeBootstrapInfo({
    required this.dataDir,
    required this.platformCapabilities,
    required this.eventChannels,
    required this.alreadyRunning,
  });

  factory BridgeBootstrapInfo.fromJson(Map<String, Object?> json) {
    final Object? channels = json['eventChannels'];
    return BridgeBootstrapInfo(
      dataDir: json['dataDir'] as String? ?? '',
      platformCapabilities: _stringKeyedMap(json['platformCapabilities']),
      eventChannels: channels is List
          ? List<String>.unmodifiable(channels.whereType<String>())
          : const <String>[],
      alreadyRunning: json['alreadyRunning'] == true,
    );
  }

  final String dataDir;
  final Map<String, Object?> platformCapabilities;
  final List<String> eventChannels;
  final bool alreadyRunning;
}

/// Decoded result of the bridge `shutdown()` lifecycle call.
class BridgeShutdownReport {
  const BridgeShutdownReport({
    required this.shutdownMs,
    required this.wasRunning,
  });

  factory BridgeShutdownReport.fromJson(Map<String, Object?> json) {
    return BridgeShutdownReport(
      shutdownMs: (json['shutdownMs'] as num?)?.toInt() ?? 0,
      wasRunning: json['wasRunning'] == true,
    );
  }

  final int shutdownMs;
  final bool wasRunning;
}

Map<String, Object?> _stringKeyedMap(Object? value) {
  if (value is Map<String, Object?>) {
    return Map<String, Object?>.unmodifiable(value);
  }
  if (value is Map<Object?, Object?>) {
    return Map<String, Object?>.unmodifiable(<String, Object?>{
      for (final MapEntry<Object?, Object?> entry in value.entries)
        if (entry.key is String) entry.key as String: entry.value,
    });
  }
  return const <String, Object?>{};
}
