import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';

import '../core/contracts/platform_capabilities.dart';
import '../core/theme/tea_theme.dart';
import 'app_identity.dart';
import 'app_navigation.dart';
import 'app_shell.dart';
import 'window_chrome.dart';

/// 茶馆 Flutter 根组件：注入平台能力、窗口控制与初始浅深色。
class TeaApp extends StatefulWidget {
  const TeaApp({
    super.key,
    required this.capabilities,
    required this.windowChrome,
    this.initialThemeMode = ThemeMode.light,
    this.initialTab = TeaTab.library,
  });

  final PlatformCapabilities capabilities;
  final WindowChromeController windowChrome;
  final ThemeMode initialThemeMode;
  final TeaTab initialTab;

  @override
  State<TeaApp> createState() => _TeaAppState();
}

class _TeaAppState extends State<TeaApp> {
  late ThemeMode _themeMode = widget.initialThemeMode;

  void _setThemeMode(ThemeMode mode) {
    if (mode != _themeMode) {
      setState(() => _themeMode = mode);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: <Override>[
        windowChromeControllerProvider.overrideWithValue(widget.windowChrome),
      ],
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
