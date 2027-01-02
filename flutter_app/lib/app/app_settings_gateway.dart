import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_adapter.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

/// Raw settings map decoded from `settings.getSettings`.
Map<String, Object?>? appSettingsMap(Object? raw) {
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

/// Build the `settings.saveSettings` payload `{'s': next}` from the raw
/// backend map, patching only the given keys so unknown/future fields survive
/// the round-trip (Rust `reinstall_invites_tutorial_once_and_preserves_existing_settings`).
Map<String, Object?> buildAppSettingsPayload(
  Object? raw,
  Map<String, Object?> patch,
) {
  final Map<String, Object?>? current = appSettingsMap(raw);
  if (current == null) {
    throw const BridgeFailure(
      code: TeaErrorCodes.invalidResponse,
      message: 'settings.getSettings 返回了非对象结果，无法保存设置。',
    );
  }
  return <String, Object?>{
    's': <String, Object?>{...current, ...patch},
  };
}

/// 把后端 `settings.theme`（system|light|dark）映射为 [ThemeMode]。
ThemeMode themeModeFromSetting(Object? value) {
  switch (value) {
    case 'light':
      return ThemeMode.light;
    case 'dark':
      return ThemeMode.dark;
    case 'system':
    default:
      return ThemeMode.system;
  }
}

/// 把 [ThemeMode] 写回后端 `settings.theme` 的取值。
String themeSettingFromMode(ThemeMode mode) {
  switch (mode) {
    case ThemeMode.light:
      return 'light';
    case ThemeMode.dark:
      return 'dark';
    case ThemeMode.system:
      return 'system';
  }
}

/// 启动设置读写接缝：生产由 [BridgeAppSettingsGateway] 走 F2 桥接，测试注入
/// 零 FFI 的替身即可断言主题恢复与原始 Map 往返。
abstract interface class AppSettingsGateway {
  Future<Map<String, Object?>> loadSettings();

  /// 以 `{'s': next}` 载荷保存完整设置对象。
  Future<void> saveSettings(Map<String, Object?> settings);

  /// 读取当前原始设置，仅改写 `theme` 并写回，保留其它（含未知）字段。
  Future<void> saveTheme(String theme);
}

/// 生产实现：只依赖公开域适配器，不 import `frb_generated.dart`。
class BridgeAppSettingsGateway implements AppSettingsGateway {
  BridgeAppSettingsGateway(this.adapter);

  final BridgeClientAdapter adapter;

  @override
  Future<Map<String, Object?>> loadSettings() async {
    final Map<String, Object?>? map = appSettingsMap(
      await adapter.client.settingsBridge.getSettings(),
    );
    if (map == null) {
      throw const BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: 'settings.getSettings 返回了非对象结果。',
      );
    }
    return map;
  }

  @override
  Future<void> saveSettings(Map<String, Object?> settings) {
    return adapter.client.settingsBridge.saveSettings(<String, Object?>{
      's': <String, Object?>{...settings},
    });
  }

  @override
  Future<void> saveTheme(String theme) async {
    final Object? raw = await adapter.client.settingsBridge.getSettings();
    await adapter.client.settingsBridge.saveSettings(
      buildAppSettingsPayload(raw, <String, Object?>{'theme': theme}),
    );
  }
}

/// 未注入桥接时的安全实现：所有读写报 `UNSUPPORTED`，不伪造成功。
class UnavailableAppSettingsGateway implements AppSettingsGateway {
  const UnavailableAppSettingsGateway();

  Future<T> _fail<T>() async {
    throw const BridgeFailure(
      code: TeaErrorCodes.unsupported,
      message: '设置读写桥接不可用：请通过 BridgeClientAdapter 或注入 AppSettingsGateway。',
    );
  }

  @override
  Future<Map<String, Object?>> loadSettings() => _fail<Map<String, Object?>>();

  @override
  Future<void> saveSettings(Map<String, Object?> settings) => _fail<void>();

  @override
  Future<void> saveTheme(String theme) => _fail<void>();
}
