import 'package:material_ui/material_ui.dart';

import '../theme/tea_theme.dart';
import 'tea_focus.dart';

/// 按钮语义类型。
enum TeaButtonVariant { primary, secondary, ghost, danger }

/// 按钮尺寸档位。
enum TeaButtonSize { small, medium }

/// 茶馆按钮：低饱和、克制圆角，全量颜色取自 [TeaThemeExtension]。
class TeaButton extends StatelessWidget {
  const TeaButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = TeaButtonVariant.secondary,
    this.size = TeaButtonSize.medium,
    this.icon,
    this.loading = false,
    this.expand = false,
    this.autofocus = false,
    this.focusNode,
    this.tooltip,
    this.semanticLabel,
  });

  final String label;

  /// 为 null 或 [loading] 为 true 时禁用。
  final VoidCallback? onPressed;
  final TeaButtonVariant variant;
  final TeaButtonSize size;
  final IconData? icon;
  final bool loading;
  final bool expand;
  final bool autofocus;
  final FocusNode? focusNode;
  final String? tooltip;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final enabled = onPressed != null && !loading;
    final small = size == TeaButtonSize.small;
    final height = small ? 26.0 : 30.0;
    final horizontal = small ? 9.0 : 12.0;
    final fontSize = small ? 11.5 : 12.5;
    final iconSize = small ? 13.0 : 14.0;

    Widget content(TeaPressableState state) {
      final Color? background;
      final Color foreground;
      final Color? borderColor;
      switch (variant) {
        case TeaButtonVariant.primary:
          background = !enabled
              ? tea.surfaceHover
              : (state.hovered || state.pressed)
              ? tea.accentHover
              : tea.accent;
          foreground = enabled ? tea.onAccent : tea.textTertiary;
          borderColor = null;
        case TeaButtonVariant.secondary:
          background = !enabled
              ? tea.surface
              : (state.hovered || state.pressed)
              ? tea.surfaceHover
              : tea.surfaceRaised;
          foreground = enabled ? tea.text : tea.textTertiary;
          borderColor = !enabled
              ? tea.border
              : state.focused
              ? tea.accent
              : state.hovered
              ? tea.borderStrong
              : tea.border;
        case TeaButtonVariant.ghost:
          background = enabled && (state.hovered || state.pressed)
              ? tea.surfaceHover
              : null;
          foreground = !enabled
              ? tea.textTertiary
              : (state.hovered || state.pressed)
              ? tea.text
              : tea.textSecondary;
          borderColor = null;
        case TeaButtonVariant.danger:
          background = !enabled
              ? tea.surfaceHover
              : state.pressed
              ? tea.danger.withValues(alpha: 0.78)
              : state.hovered
              ? tea.danger.withValues(alpha: 0.9)
              : tea.danger;
          foreground = enabled ? tea.onAccent : tea.textTertiary;
          borderColor = null;
      }
      return Container(
        width: expand ? double.infinity : null,
        height: height,
        padding: EdgeInsets.symmetric(horizontal: horizontal),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(tea.radiusControl),
          border: borderColor == null
              ? null
              : Border.all(color: borderColor, width: 1),
          boxShadow: state.focused ? teaFocusRing(tea) : null,
        ),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            if (loading) ...<Widget>[
              SizedBox(
                width: iconSize - 1,
                height: iconSize - 1,
                child: CircularProgressIndicator(
                  strokeWidth: 1.6,
                  color: foreground,
                ),
              ),
            ] else if (icon != null) ...<Widget>[
              Icon(icon, size: iconSize, color: foreground),
            ],
            if ((loading || icon != null) && label.isNotEmpty)
              const SizedBox(width: 6),
            if (label.isNotEmpty)
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: teaTextStyle(
                    context,
                    fontSize: fontSize,
                    fontWeight: variant == TeaButtonVariant.primary
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: foreground,
                    height: 1.2,
                  ),
                ),
              ),
          ],
        ),
      );
    }

    Widget button = Semantics(
      container: true,
      button: true,
      enabled: enabled,
      label: semanticLabel ?? label,
      onTap: enabled ? onPressed : null,
      excludeSemantics: true,
      child: TeaPressable(
        focusNode: focusNode,
        autofocus: autofocus,
        enabled: enabled,
        onActivate: onPressed,
        builder: (BuildContext context, TeaPressableState state) =>
            content(state),
      ),
    );
    if (tooltip != null && tooltip!.isNotEmpty) {
      button = Tooltip(message: tooltip!, child: button);
    }
    return button;
  }
}
