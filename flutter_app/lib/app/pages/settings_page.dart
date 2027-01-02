import 'package:material_ui/material_ui.dart';

import '../../core/contracts/platform_capabilities.dart';
import '../../core/theme/tea_theme.dart';
import '../../features/settings/settings_view.dart';
import '../widgets/tea_back_button.dart';

/// 设置页入口（W3-D）：保留 `SettingsPage` 类名与构造签名供 `app_shell.dart`
/// 原样调用；标题栏与返回按钮保留在页面壳，七区内容全部委托给
/// `features/settings/settings_view.dart` 的 [SettingsView]。
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.capabilities,
    required this.isDark,
    required this.onThemeModeChanged,
    required this.onBack,
    this.focusAiConnections = false,
  });

  final PlatformCapabilities capabilities;
  final bool isDark;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final VoidCallback onBack;

  /// 为 true 时由设置内容滚动到「AI 连接与代理」区并高亮/聚焦；
  /// 默认 false 保持既有构造兼容与行为。
  final bool focusAiConnections;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
          child: Row(
            children: <Widget>[
              TeaBackButton(
                key: const ValueKey<String>('settings-back-button'),
                onPressed: onBack,
              ),
              const SizedBox(width: 6),
              Text(
                '设置',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: tea.text,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: SettingsView(
            capabilities: capabilities,
            isDark: isDark,
            onThemeModeChanged: onThemeModeChanged,
            focusAiConnections: focusAiConnections,
          ),
        ),
      ],
    );
  }
}
