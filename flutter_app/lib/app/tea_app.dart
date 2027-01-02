import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';

import '../core/contracts/platform_capabilities.dart';
import '../core/state/bridge_client_api.dart';
import '../core/state/event_bus_providers.dart' show bridgeClientProvider;
import '../core/state/platform_capabilities_provider.dart';
import '../core/theme/tea_theme.dart';
import '../features/assistant/assistant_page.dart'
    show AgentHostAvailability, agentHostAvailabilityProvider;
import 'app_identity.dart';
import 'app_navigation.dart';
import 'app_settings_gateway.dart';
import 'app_shell.dart';
import 'platform_capabilities_override.dart';
import 'window_chrome.dart';

/// 茶馆 Flutter 根组件：注入平台能力、窗口控制与初始浅深色。
class TeaApp extends StatefulWidget {
  const TeaApp({
    super.key,
    required this.capabilities,
    required this.windowChrome,
    this.initialThemeMode = ThemeMode.light,
    this.initialTab = TeaTab.library,
    this.overrides = const <Override>[],
    this.bridgeClient,
    this.settingsGateway,
    this.tutorialPromptHandled = true,
  });

  final PlatformCapabilities capabilities;
  final WindowChromeController windowChrome;
  final ThemeMode initialThemeMode;
  final TeaTab initialTab;

  /// 生产注入的真实（或测试替身）桥接；非空时覆盖根作用域的
  /// [bridgeClientProvider]，现有测试不传时保持既有外层注入路径。
  final BridgeClientApi? bridgeClient;

  /// 主题写回接缝；为空时切换主题只保留当前窗口内的即时预览。
  final AppSettingsGateway? settingsGateway;

  /// 启动设置 `tutorialPromptHandled`：为 false 时首次启动显示可跳过引导向导。
  final bool tutorialPromptHandled;

  /// 追加到根 `ProviderScope` 的覆盖；与壳层能力/窗口覆盖处于同一作用域，
  /// 避免外层 `ProviderScope` 依赖覆盖把 provider 分流到父容器。
  final List<Override> overrides;

  @override
  State<TeaApp> createState() => _TeaAppState();
}

class _TeaAppState extends State<TeaApp> {
  late ThemeMode _themeMode = widget.initialThemeMode;
  late List<Override> _scopeOverrides;

  @override
  void initState() {
    super.initState();
    _scopeOverrides = _buildOverrides();
  }

  @override
  void didUpdateWidget(covariant TeaApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.capabilities != widget.capabilities ||
        oldWidget.windowChrome != widget.windowChrome ||
        oldWidget.overrides != widget.overrides ||
        oldWidget.bridgeClient != widget.bridgeClient) {
      _scopeOverrides = _buildOverrides();
    }
    if (oldWidget.initialThemeMode != widget.initialThemeMode) {
      _themeMode = widget.initialThemeMode;
    }
  }

  List<Override> _buildOverrides() {
    return <Override>[
      ...widget.overrides,
      if (widget.bridgeClient != null)
        bridgeClientProvider.overrideWithValue(widget.bridgeClient!),
      windowChromeControllerProvider.overrideWithValue(widget.windowChrome),
      platformCapabilitiesProvider.overrideWith(
        () => ProvidedPlatformCapabilitiesNotifier(widget.capabilities),
      ),
      // 会话层的 `_unsupported` 读 `agentHostAvailabilityProvider`，它本身
      // 又 watch `platformCapabilitiesProvider`（异步）。根作用域用同一份
      // 能力直接给出可用性，避免首次读取落在 loading 间隙而误启动 Host。
      agentHostAvailabilityProvider.overrideWithValue(
        widget.capabilities.agentHost
            ? AgentHostAvailability.available
            : AgentHostAvailability.unsupported,
      ),
    ];
  }

  void _setThemeMode(ThemeMode mode) {
    if (mode != _themeMode) {
      setState(() => _themeMode = mode);
      final AppSettingsGateway? gateway = widget.settingsGateway;
      if (gateway != null) {
        unawaited(_persistThemeMode(gateway, mode));
      }
    }
  }

  Future<void> _persistThemeMode(
    AppSettingsGateway gateway,
    ThemeMode mode,
  ) async {
    try {
      await gateway.saveTheme(themeSettingFromMode(mode));
    } catch (_) {
      // 主题即时预览不因写回失败而回滚；下次切换或设置页保存会再次尝试。
    }
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: _scopeOverrides,
      child: MaterialApp(
        title: AppIdentity.displayName,
        debugShowCheckedModeBanner: false,
        theme: TeaTheme.light(),
        darkTheme: TeaTheme.dark(),
        themeMode: _themeMode,
        home: TeaShell(
          capabilities: widget.capabilities,
          windowChrome: widget.windowChrome,
          onThemeModeChanged: _setThemeMode,
          initialTab: widget.initialTab,
          showOnboarding: !widget.tutorialPromptHandled,
        ),
      ),
    );
  }
}
