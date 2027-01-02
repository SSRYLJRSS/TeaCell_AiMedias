import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';

import '../core/contracts/platform_capabilities.dart';
import '../core/state/platform_capabilities_provider.dart';
import '../core/theme/tea_theme.dart';
import '../features/assistant/assistant_page.dart'
    show AgentHostAvailability, agentHostAvailabilityProvider;
import 'app_identity.dart';
import 'app_navigation.dart';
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
  });

  final PlatformCapabilities capabilities;
  final WindowChromeController windowChrome;
  final ThemeMode initialThemeMode;
  final TeaTab initialTab;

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
        oldWidget.overrides != widget.overrides) {
      _scopeOverrides = _buildOverrides();
    }
  }

  List<Override> _buildOverrides() {
    return <Override>[
      ...widget.overrides,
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
        ),
      ),
    );
  }
}
