import 'package:teacell_ai_media_manager/core/state/bridge_client_adapter.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

/// 读取后端设置中的 `floatingAssistant`（camelCase，默认开启）。
///
/// 只做防御式读取：非对象、缺失字段或非布尔值都回落到默认开启。
bool readFloatingAssistantEnabledFromSettings(Object? raw) {
  if (raw is! Map) return true;
  final Object? value = raw['floatingAssistant'];
  if (value is bool) return value;
  return true;
}

Map<String, Object?>? floatingAssistantSettingsMap(Object? raw) {
  if (raw is Map<String, Object?>) {
    return <String, Object?>{...raw};
  }
  if (raw is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in raw.entries)
        if (entry.key is String) entry.key as String: entry.value,
    };
  }
  return null;
}

/// 生成 `settings.saveSettings` 的 `{'s': next}` 载荷：保留其它设置字段，
/// 只改写 `floatingAssistant`。非对象结果抛 [TeaErrorCodes.invalidResponse]。
Map<String, Object?> buildFloatingAssistantSettingsPayload(
  Object? raw,
  bool enabled,
) {
  final Map<String, Object?>? current = floatingAssistantSettingsMap(raw);
  if (current == null) {
    throw const TeaAppError(
      code: TeaErrorCodes.invalidResponse,
      message: 'settings.getSettings 返回了非对象结果，无法保存悬浮助手开关。',
      requestId: '',
      durationMs: 0,
    );
  }
  return <String, Object?>{
    's': <String, Object?>{
      ...current,
      'floatingAssistant': enabled,
    },
  };
}

/// Feature-level seam over the settings bridge domain.
///
/// Production resolves [BridgeClientAdapter] from Riverpod; tests override
/// [floatingAssistantSettingsGatewayProvider] with a zero-FFI fake.
abstract interface class FloatingAssistantSettingsGateway {
  Future<bool> loadEnabled();

  Future<void> saveEnabled(bool enabled);
}

/// Fallback used when no concrete bridge adapter is mounted (for example bare
/// widget tests). It keeps toggles in memory instead of failing the UI.
class MemoryFloatingAssistantSettingsGateway
    implements FloatingAssistantSettingsGateway {
  MemoryFloatingAssistantSettingsGateway({bool enabled = true})
    : _enabled = enabled;

  bool _enabled;

  @override
  Future<bool> loadEnabled() async => _enabled;

  @override
  Future<void> saveEnabled(bool enabled) async {
    _enabled = enabled;
  }
}

/// Production gateway backed by `settings.getSettings` / `settings.saveSettings`.
///
/// Only depends on the public domain adapter via [BridgeClientAdapter]; never
/// imports `frb_generated.dart` or `src/rust/**`.
class BridgeFloatingAssistantSettingsGateway
    implements FloatingAssistantSettingsGateway {
  BridgeFloatingAssistantSettingsGateway(this.adapter);

  final BridgeClientAdapter adapter;

  @override
  Future<bool> loadEnabled() {
    return teaGuard<bool>(() async {
      final Object? raw = await adapter.client.settingsBridge.getSettings();
      return readFloatingAssistantEnabledFromSettings(raw);
    }, operation: 'floating-assistant-settings-load');
  }

  @override
  Future<void> saveEnabled(bool enabled) {
    return teaGuard<void>(() async {
      final Object? raw = await adapter.client.settingsBridge.getSettings();
      await adapter.client.settingsBridge.saveSettings(
        buildFloatingAssistantSettingsPayload(raw, enabled),
      );
    }, operation: 'floating-assistant-settings-save');
  }
}
