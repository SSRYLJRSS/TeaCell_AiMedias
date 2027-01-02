import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs_provider.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_api.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_adapter.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart';

import 'floating_assistant_models.dart';
import 'floating_assistant_settings_gateway.dart';

/// Settings seam for the in-app floating assistant on/off switch.
final Provider<FloatingAssistantSettingsGateway>
floatingAssistantSettingsGatewayProvider =
    Provider<FloatingAssistantSettingsGateway>((Ref ref) {
      try {
        if (!ref.watch(bridgeClientProvider.exists)) {
          return MemoryFloatingAssistantSettingsGateway();
        }
        final BridgeClientApi api = ref.watch(bridgeClientProvider);
        if (api is BridgeClientAdapter) {
          return BridgeFloatingAssistantSettingsGateway(api);
        }
      } catch (_) {
        // Bridge not mounted / unsupported test double: fall back to memory.
      }
      return MemoryFloatingAssistantSettingsGateway();
    });

/// Last readable settings error (load or save), mapped by `TeaAppError.code`.
class FloatingAssistantSettingsErrorNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void setError(String? message) {
    state = message;
  }

  void clear() => state = null;
}

final NotifierProvider<FloatingAssistantSettingsErrorNotifier, String?>
floatingAssistantSettingsErrorProvider =
    NotifierProvider<FloatingAssistantSettingsErrorNotifier, String?>(
      FloatingAssistantSettingsErrorNotifier.new,
    );

/// In-app floating assistant visibility setting, default ON.
///
/// Loads the persisted backend setting asynchronously; toggles optimistically
/// and reverts on save failure while recording the readable error.
class FloatingAssistantEnabledNotifier extends Notifier<bool> {
  late FloatingAssistantSettingsGateway _gateway;
  bool _disposed = false;
  int _userRevision = 0;

  @override
  bool build() {
    _gateway = ref.watch(floatingAssistantSettingsGatewayProvider);
    _disposed = false;
    _userRevision = 0;
    ref.onDispose(() {
      _disposed = true;
    });
    unawaited(_load());
    return true;
  }

  void _setError(String? message) {
    if (_disposed) return;
    ref.read(floatingAssistantSettingsErrorProvider.notifier).setError(message);
  }

  Future<bool> _load() async {
    final int revision = _userRevision;
    try {
      final bool enabled = await _gateway.loadEnabled();
      if (_disposed || revision != _userRevision) return state;
      state = enabled;
      _setError(null);
      return state;
    } catch (error) {
      if (_disposed || revision != _userRevision) return state;
      _setError(floatingAssistantErrorText(error));
      return state;
    }
  }

  Future<bool> refresh() => _load();

  Future<bool> setEnabled(bool enabled) async {
    // 用户意图序号递增，避免在途读取把刚切换的开关又改回去。
    final int revision = ++_userRevision;
    final bool previous = state;
    if (previous != enabled) {
      state = enabled;
    }
    try {
      await _gateway.saveEnabled(enabled);
      if (_disposed || revision != _userRevision) return true;
      _setError(null);
      return true;
    } catch (error) {
      if (_disposed || revision != _userRevision) return false;
      state = previous;
      _setError(floatingAssistantErrorText(error));
      return false;
    }
  }

  Future<bool> toggle() => setEnabled(!state);
}

final NotifierProvider<FloatingAssistantEnabledNotifier, bool>
floatingAssistantEnabledProvider =
    NotifierProvider<FloatingAssistantEnabledNotifier, bool>(
      FloatingAssistantEnabledNotifier.new,
    );

/// Persisted position from `ui_prefs.json`; defaults to bottom-left.
final Provider<FloatingAssistantPos> floatingAssistantPosProvider =
    Provider<FloatingAssistantPos>((Ref ref) {
      final AsyncValue<UiPrefsState> prefs = ref.watch(uiPrefsProvider);
      return prefs.when(
        data: (UiPrefsState state) =>
            state.prefs.floatingAssistantPos ?? FloatingAssistantPos.initial,
        loading: () => FloatingAssistantPos.initial,
        error: (Object error, StackTrace stackTrace) =>
            FloatingAssistantPos.initial,
      );
    });

typedef FloatingAssistantPersistPosition =
    Future<void> Function(FloatingAssistantPos position);

/// Persist a clamped position through `ui_prefs.json`.
final Provider<FloatingAssistantPersistPosition>
floatingAssistantPersistPositionProvider =
    Provider<FloatingAssistantPersistPosition>((Ref ref) {
      return (FloatingAssistantPos position) async {
        // Ensure the prefs document has finished loading before mutating it.
        await ref.read(uiPrefsProvider.future);
        await ref
            .read(uiPrefsProvider.notifier)
            .setFloatingAssistantPos(position);
      };
    });

/// Floating assistant panel open state (kept alive across page switches/Offstage).
class FloatingAssistantOpenNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void open() {
    if (!state) state = true;
  }

  void close() {
    if (state) state = false;
  }

  void toggle() {
    state = !state;
  }

  void dismiss() => close();
}

final NotifierProvider<FloatingAssistantOpenNotifier, bool>
floatingAssistantOpenProvider =
    NotifierProvider<FloatingAssistantOpenNotifier, bool>(
      FloatingAssistantOpenNotifier.new,
    );

/// External close hook for W3-B2 Esc priority orchestration.
///
/// `dismiss()` returns `true` when the floating panel was open and consumed
/// the Esc/dismiss request, so callers know whether to stop dispatching.
class FloatingAssistantDismissController {
  const FloatingAssistantDismissController(this._ref);

  final Ref _ref;

  bool get isOpen => _ref.read(floatingAssistantOpenProvider);

  bool close() {
    final bool wasOpen = _ref.read(floatingAssistantOpenProvider);
    if (wasOpen) {
      _ref.read(floatingAssistantOpenProvider.notifier).close();
    }
    return wasOpen;
  }

  bool dismiss() => close();
}

final Provider<FloatingAssistantDismissController>
floatingAssistantDismissProvider =
    Provider<FloatingAssistantDismissController>(
      (Ref ref) => FloatingAssistantDismissController(ref),
    );
