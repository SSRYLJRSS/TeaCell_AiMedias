import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs_store.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_api.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

@immutable
class UiPrefsState {
  const UiPrefsState({
    required this.prefs,
    this.filePath,
    this.recoveredFromCorruption = false,
    this.warnings = const <String>[],
  });

  final UiPrefs prefs;
  final String? filePath;

  /// True when load degraded a corrupt file or dropped invalid fields.
  final bool recoveredFromCorruption;
  final List<String> warnings;

  UiPrefsState copyWith({
    UiPrefs? prefs,
    String? filePath,
    bool? recoveredFromCorruption,
    List<String>? warnings,
  }) {
    return UiPrefsState(
      prefs: prefs ?? this.prefs,
      filePath: filePath ?? this.filePath,
      recoveredFromCorruption:
          recoveredFromCorruption ?? this.recoveredFromCorruption,
      warnings: warnings ?? this.warnings,
    );
  }
}

/// Riverpod state for the five `ui_prefs.json` preferences.
///
/// Every mutation persists atomically to `<dataDir>/ui_prefs.json` (data dir
/// resolved through `bridge.getDataDir()`) and updates in-memory state only
/// after the write succeeds. Failures surface as [TeaAppError] with preserved
/// bridge code/requestId/durationMs.
class UiPrefsNotifier extends AsyncNotifier<UiPrefsState> {
  UiPrefsStore _createStore() =>
      UiPrefsStore(bridge: ref.read(bridgeClientProvider));

  UiPrefsState get _current => state.requireValue;

  @override
  Future<UiPrefsState> build() {
    return teaGuard<UiPrefsState>(() async {
      final BridgeClientApi client = ref.watch(bridgeClientProvider);
      final UiPrefsStore store = UiPrefsStore(bridge: client);
      final UiPrefsLoadResult result = await store.load();
      final List<String> warnings = <String>[...result.warnings];
      if (result.needsRewrite) {
        try {
          await store.save(result.prefs);
        } catch (error) {
          warnings.add('rewrite_failed: $error');
        }
      }
      return UiPrefsState(
        prefs: result.prefs,
        filePath: result.filePath,
        recoveredFromCorruption:
            result.corrupted || result.warnings.isNotEmpty,
        warnings: List<String>.unmodifiable(warnings),
      );
    }, operation: 'ui-prefs-load');
  }

  Future<void> _commit(UiPrefs next, {String operation = 'ui-prefs-save'}) {
    return teaGuard<void>(() async {
      final UiPrefsState current = _current;
      await _createStore().save(next);
      state = AsyncData<UiPrefsState>(
        UiPrefsState(
          prefs: next,
          filePath: current.filePath,
          recoveredFromCorruption: false,
          warnings: const <String>[],
        ),
      );
    }, operation: operation);
  }

  /// Reload from disk, discarding in-memory edits.
  Future<void> reload() async {
    ref.invalidateSelf();
    await future;
  }

  Future<void> setPanelWidth(String panelKey, double width) {
    return _commit(
      _current.prefs.withPanelWidth(panelKey, width),
      operation: 'ui-prefs-panel-width',
    );
  }

  Future<void> removePanelWidth(String panelKey) {
    return _commit(
      _current.prefs.withoutPanelWidth(panelKey),
      operation: 'ui-prefs-panel-width',
    );
  }

  Future<void> setPanelWidths(Map<String, double> widths) {
    return _commit(
      _current.prefs.withPanelWidths(widths),
      operation: 'ui-prefs-panel-widths',
    );
  }

  Future<void> setSuperSearchPlan(Map<String, Object?>? plan) {
    return _commit(
      _current.prefs.withSuperSearchPlan(plan),
      operation: 'ui-prefs-super-search-plan',
    );
  }

  Future<void> setSuperSearchRecentFields(List<String> fields) {
    return _commit(
      _current.prefs.withSuperSearchRecentFields(fields),
      operation: 'ui-prefs-super-search-fields',
    );
  }

  Future<void> setManualWorkbenchRef(String? ref) {
    return _commit(
      _current.prefs.withManualWorkbenchRef(ref),
      operation: 'ui-prefs-workbench-ref',
    );
  }

  Future<void> setFloatingAssistantPos(FloatingAssistantPos? position) {
    return _commit(
      _current.prefs.withFloatingAssistantPos(position),
      operation: 'ui-prefs-assistant-pos',
    );
  }

  /// Seed a raw position, clamp it inside the viewport (above the bottom bar),
  /// persist the clamped v2 value and return it.
  Future<FloatingAssistantPos> placeFloatingAssistant({
    required double x,
    required double bottomGap,
    required double viewportWidth,
    required double viewportHeight,
    double bottomBarHeight = 0,
  }) async {
    final FloatingAssistantPos seeded = FloatingAssistantPos(
      x: x.isFinite ? x : FloatingAssistantPos.initial.x,
      bottomGap: bottomGap.isFinite
          ? bottomGap
          : FloatingAssistantPos.initial.bottomGap,
    );
    final FloatingAssistantPos clamped = seeded.clamped(
      viewportWidth: viewportWidth,
      viewportHeight: viewportHeight,
      bottomBarHeight: bottomBarHeight,
    );
    await _commit(
      _current.prefs.withFloatingAssistantPos(clamped),
      operation: 'ui-prefs-assistant-pos',
    );
    return clamped;
  }

  /// "清偏好": delete `ui_prefs.json` and reset in-memory state to defaults.
  Future<void> clearPreferences() {
    return teaGuard<void>(() async {
      final UiPrefsState current = _current;
      await _createStore().delete();
      state = AsyncData<UiPrefsState>(
        UiPrefsState(
          prefs: UiPrefs.defaults(),
          filePath: current.filePath,
        ),
      );
    }, operation: 'ui-prefs-clear');
  }

  /// Reset the "preferences" category through Rust `reset_app_data`, which
  /// deletes `ui_prefs.json` as a backend fallback; the Dart side deletes it
  /// idempotently and resets memory to defaults.
  Future<void> resetPreferences() {
    return teaGuard<void>(() async {
      final BridgeClientApi client = ref.read(bridgeClientProvider);
      final UiPrefsState current = _current;
      await client.resetAppData(<String, Object?>{
        'selection': <String, Object?>{'preferences': true},
      });
      await _createStore().delete();
      state = AsyncData<UiPrefsState>(
        UiPrefsState(
          prefs: UiPrefs.defaults(),
          filePath: current.filePath,
        ),
      );
    }, operation: 'ui-prefs-reset');
  }
}

final AsyncNotifierProvider<UiPrefsNotifier, UiPrefsState> uiPrefsProvider =
    AsyncNotifierProvider<UiPrefsNotifier, UiPrefsState>(UiPrefsNotifier.new);
