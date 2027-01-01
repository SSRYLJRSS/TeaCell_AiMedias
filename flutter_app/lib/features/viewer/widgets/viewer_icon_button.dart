import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tea_theme.dart';
import '../../../core/widgets/tea_focus.dart';

/// 查看器图标按钮：主题 token 着色、hover/pressed 背景、键盘焦点环、语义标签。
class ViewerIconButton extends StatelessWidget {
  const ViewerIconButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.selected = false,
    this.size = 32,
    this.iconSize = 16,
    this.foreground,
    this.activeForeground,
    this.pressedBackground,
    this.hoverBackground,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final bool selected;
  final double size;
  final double iconSize;
  final Color? foreground;
  final Color? activeForeground;
  final Color? pressedBackground;
  final Color? hoverBackground;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final bool enabled = onPressed != null;
    final Color baseColor = selected
        ? (activeForeground ?? tea.accent)
        : (foreground ?? tea.textSecondary);
    final Color color = enabled ? baseColor : tea.textTertiary;
    return Semantics(
      label: label,
      button: true,
      enabled: enabled,
      selected: selected,
      child: Tooltip(
        message: tooltip ?? label,
        excludeFromSemantics: true,
        waitDuration: const Duration(milliseconds: 400),
        child: TeaPressable(
          onActivate: onPressed,
          enabled: enabled,
          builder: (BuildContext context, TeaPressableState state) {
            final Color? pressed = state.pressed ? pressedBackground : null;
            final Color? hovered = state.hovered
                ? (hoverBackground ?? tea.surfaceHover)
                : null;
            final Color? bg = pressed ?? hovered;
            return Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(tea.radiusControl),
                boxShadow: state.focused ? teaFocusRing(tea) : null,
              ),
              alignment: Alignment.center,
              child: Icon(
                icon,
                size: iconSize,
                color: enabled && state.hovered && hoverBackground == null
                    ? tea.text
                    : color,
              ),
            );
          },
        ),
      ),
    );
  }
}
