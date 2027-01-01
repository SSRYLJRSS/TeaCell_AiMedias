import 'package:material_ui/material_ui.dart';

import '../theme/tea_theme.dart';
import 'tea_focus.dart';

/// 列表行：侧栏导航、会话、最近入库与菜单行共用。可点击时具备按钮语义。
class TeaListItem extends StatelessWidget {
  const TeaListItem({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.selected = false,
    this.enabled = true,
    this.dense = false,
    this.onTap,
    this.autofocus = false,
    this.focusNode,
    this.semanticLabel,
    this.padding,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final bool selected;
  final bool enabled;
  final bool dense;
  final VoidCallback? onTap;
  final bool autofocus;
  final FocusNode? focusNode;
  final String? semanticLabel;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final active = enabled && onTap != null;
    final label =
        semanticLabel ??
        (subtitle == null || subtitle!.isEmpty ? title : '$title，$subtitle');

    Widget buildRow(TeaPressableState state) {
      final highlighted =
          state.hovered || state.pressed || state.focused || selected;
      final titleColor = !enabled
          ? tea.textTertiary
          : (state.hovered || state.focused || selected)
          ? tea.text
          : tea.textSecondary;
      return Container(
        padding:
            padding ??
            EdgeInsets.symmetric(horizontal: 8, vertical: dense ? 4 : 6),
        decoration: BoxDecoration(
          color: highlighted ? tea.surfaceHover : null,
          borderRadius: BorderRadius.circular(tea.radiusControl),
          boxShadow: state.focused ? teaFocusRing(tea, spread: 1.5) : null,
        ),
        child: Row(
          children: <Widget>[
            if (leading != null) ...<Widget>[
              IconTheme.merge(
                data: IconThemeData(
                  size: 15,
                  color: enabled ? tea.textSecondary : tea.textTertiary,
                ),
                child: leading!,
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: teaTextStyle(
                      context,
                      fontSize: dense ? 12 : 12.5,
                      fontWeight: selected || state.focused
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: titleColor,
                      height: 1.25,
                    ),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: teaTextStyle(
                          context,
                          fontSize: 11,
                          color: tea.textTertiary,
                          height: 1.25,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (trailing != null) ...<Widget>[
              const SizedBox(width: 8),
              DefaultTextStyle.merge(
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.textTertiary,
                  height: 1.2,
                ),
                child: trailing!,
              ),
            ],
          ],
        ),
      );
    }

    if (!active) {
      return Semantics(
        container: true,
        selected: selected,
        label: semanticLabel,
        child: buildRow(
          const TeaPressableState(
            hovered: false,
            pressed: false,
            focused: false,
            enabled: false,
          ),
        ),
      );
    }

    return Semantics(
      container: true,
      button: true,
      enabled: true,
      selected: selected,
      label: label,
      onTap: onTap,
      excludeSemantics: true,
      child: TeaPressable(
        focusNode: focusNode,
        autofocus: autofocus,
        enabled: true,
        onActivate: onTap,
        builder: (BuildContext context, TeaPressableState state) =>
            buildRow(state),
      ),
    );
  }
}
