import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart';

import 'settings_models.dart';

/// Event seam for the three Ollama managed-runtime streams. Feature tests
/// override [settingsEventsProvider] with an in-memory source so no bridge or
/// event bus is required.
abstract interface class SettingsEventSource {
  Stream<Map<String, Object?>> get ollamaPullProgress;

  Stream<Map<String, Object?>> get ollamaInstallProgress;

  Stream<Map<String, Object?>> get ollamaInstallLog;
}

/// Production adapter: maps the typed `EventBus` channels into decoded JSON
/// maps, tolerating malformed payloads instead of throwing into the UI.
class BridgeSettingsEventSource implements SettingsEventSource {
  BridgeSettingsEventSource(this.bus);

  final EventBus bus;

  Stream<Map<String, Object?>> _decoded(String channel) {
    return bus.channel(channel).map((event) {
      try {
        return settingsJsonMap(jsonDecode(event.payload)) ??
            const <String, Object?>{};
      } catch (_) {
        return const <String, Object?>{};
      }
    });
  }

  @override
  Stream<Map<String, Object?>> get ollamaPullProgress =>
      _decoded(EventChannels.ollamaPullProgress);

  @override
  Stream<Map<String, Object?>> get ollamaInstallProgress =>
      _decoded(EventChannels.ollamaInstallProgress);

  @override
  Stream<Map<String, Object?>> get ollamaInstallLog =>
      _decoded(EventChannels.ollamaInstallLog);
}

/// Resolves the event source only when the bridge is actually mounted. Returns
/// null in app-shell tests (no bridge override), avoiding both bridge
/// initialization and EventBus reconnect timers.
final Provider<SettingsEventSource?> settingsEventsProvider =
    Provider<SettingsEventSource?>((Ref ref) {
      try {
        if (!ref.read(bridgeClientProvider.exists)) return null;
        ref.watch(bridgeClientProvider);
        final EventBus bus = ref.watch(eventBusProvider);
        unawaited(bus.start());
        return BridgeSettingsEventSource(bus);
      } catch (_) {
        return null;
      }
    });
