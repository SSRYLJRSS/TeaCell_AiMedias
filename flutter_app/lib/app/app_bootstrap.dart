import 'package:flutter/foundation.dart' show immutable;
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:teacell_ai_media_manager/core/contracts/app_lifecycle_contract.dart';
import 'package:teacell_ai_media_manager/core/contracts/platform_capabilities.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_adapter.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_api.dart';

import 'app_settings_gateway.dart';

/// 生产启动装配结果：真实桥接、真实平台能力、设置恢复出的主题与首次引导
/// 状态。由 `main.dart` 交给 [TeaApp] 注入根作用域。
@immutable
class AppBootstrapData {
  const AppBootstrapData({
    required this.bridgeClient,
    required this.capabilities,
    required this.initialThemeMode,
    required this.tutorialPromptHandled,
    required this.settingsGateway,
    required this.settings,
  });

  final BridgeClientApi bridgeClient;
  final PlatformCapabilities capabilities;
  final ThemeMode initialThemeMode;
  final bool tutorialPromptHandled;
  final AppSettingsGateway settingsGateway;
  final Map<String, Object?> settings;
}

/// 可测的启动装配：
/// 1. 只调用一次 [initializeBridge]（生产为 `BridgeClient.initialize()`，
///    内建 Rust `bootstrap()`，读取真实数据目录/库路径）；
/// 2. 通过同一桥接读取真实 [PlatformCapabilities]（绝不使用 placeholder）；
/// 3. 读取 `settings.getSettings`，恢复主题与 `tutorialPromptHandled`；
///    设置读取失败不阻塞启动，沿用默认主题且不误弹首次引导。
class AppBootstrapper {
  AppBootstrapper({
    required this.initializeBridge,
    AppSettingsGateway? settingsGateway,
  }) : settingsGateway = settingsGateway;

  final Future<BridgeClientApi> Function() initializeBridge;
  final AppSettingsGateway? settingsGateway;

  Future<AppBootstrapData> bootstrap() async {
    final BridgeClientApi bridge = await initializeBridge();
    final AppSettingsGateway gateway =
        settingsGateway ??
        (bridge is BridgeClientAdapter
            ? BridgeAppSettingsGateway(bridge)
            : const UnavailableAppSettingsGateway());

    final Map<String, Object?> capsRaw = await bridge.getPlatformCapabilities();
    final PlatformCapabilities capabilities =
        PlatformCapabilities.fromBridgeJson(Map<String, dynamic>.from(capsRaw));

    Map<String, Object?> settings = const <String, Object?>{};
    bool settingsLoaded = false;
    try {
      settings = await gateway.loadSettings();
      settingsLoaded = true;
    } catch (_) {
      // 设置读取失败不阻塞首屏；未知设置不触发首次引导。
    }

    return AppBootstrapData(
      bridgeClient: bridge,
      capabilities: capabilities,
      initialThemeMode: themeModeFromSetting(settings['theme']),
      tutorialPromptHandled: settingsLoaded
          ? settings['tutorialPromptHandled'] == true
          : true,
      settingsGateway: gateway,
      settings: settings,
    );
  }
}

/// 把注入的 [BridgeClientApi] 接到窗口关闭生命周期上；与
/// `TeaWindowCloseHandler` 搭配时重复关闭只触发一次 `shutdown()`。
class BridgeClientLifecycle implements AppLifecycleContract {
  BridgeClientLifecycle(this.bridge);

  final BridgeClientApi bridge;

  @override
  Future<void> shutdown() => bridge.shutdown();
}
