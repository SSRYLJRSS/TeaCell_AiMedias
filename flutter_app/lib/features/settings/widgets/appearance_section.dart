import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tea_theme.dart';
import '../../../core/widgets/tea_focus.dart';
import '../settings_widgets.dart';

/// 外观：浅/深色分段控件（语义 Token 由主题层统一驱动）。
class AppearanceSection extends StatelessWidget {
  const AppearanceSection({
    super.key,
    required this.isDark,
    required this.onThemeModeChanged,
  });

  final bool isDark;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return SettingsSection(
      title: '外观',
      child: SettingsCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '主题',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: tea.text,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '浅色为暖米白，深色为 Notion 暗色系；媒体舞台始终固定。',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: tea.textTertiary,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            ThemeSegmentedControl(
              isDark: isDark,
              onChanged: onThemeModeChanged,
            ),
          ],
        ),
      ),
    );
  }
}

class ThemeSegmentedControl extends StatelessWidget {
  const ThemeSegmentedControl({
    super.key,
    required this.isDark,
    required this.onChanged,
  });

  final bool isDark;
  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: tea.surfaceHover,
        borderRadius: BorderRadius.circular(tea.radiusControl),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _ThemeChoice(
            key: const ValueKey<String>('settings-theme-light'),
            label: '浅色',
            selected: !isDark,
            onTap: () => onChanged(ThemeMode.light),
          ),
          const SizedBox(width: 2),
          _ThemeChoice(
            key: const ValueKey<String>('settings-theme-dark'),
            label: '深色',
            selected: isDark,
            onTap: () => onChanged(ThemeMode.dark),
          ),
        ],
      ),
    );
  }
}

class _ThemeChoice extends StatelessWidget {
  const _ThemeChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      enabled: true,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: TeaPressable(
        onActivate: onTap,
        builder: (BuildContext context, TeaPressableState state) {
          final Color? background = selected
              ? tea.surfaceRaised
              : (state.hovered || state.pressed)
              ? tea.surfaceHover
              : null;
          return Container(
            height: 26,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(6),
              border: selected || state.focused
                  ? Border.all(color: state.focused ? tea.accent : tea.hairline)
                  : null,
              boxShadow: state.focused ? teaFocusRing(tea) : null,
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                height: 1.2,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? tea.text : tea.textSecondary,
              ),
            ),
          );
        },
      ),
    );
  }
}
