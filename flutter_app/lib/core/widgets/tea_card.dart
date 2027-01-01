import 'package:material_ui/material_ui.dart';

import '../theme/tea_theme.dart';
import 'tea_focus.dart';

/// 茶馆卡片：surfaceRaised 底、常规边框与卡片圆角；可选整卡点击与选中态。
class TeaCard extends StatelessWidget {
  const TeaCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.onTap,
    this.selected = false,
    this.autofocus = false,
    this.focusNode,
    this.semanticLabel,
    this.width,
    this.height,
    this.semanticButton = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool selected;
  final bool autofocus;
  final FocusNode? focusNode;
  final String? semanticLabel;
  final double? width;
  final double? height;

  /// 有 [onTap] 时是否标记为按钮；海报墙/素材格子可设为 false。
  final bool semanticButton;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final interactive = onTap != null;

    Widget buildSurface(TeaPressableState state) {
      final highlighted = state.hovered || state.pressed || state.focused;
      final borderColor = selected || state.focused
          ? tea.accent
          : state.hovered
          ? tea.borderStrong
          : tea.border;
      final shadows = <BoxShadow>[
        if (state.focused)
          ...teaFocusRing(tea)
        else if (selected)
          BoxShadow(color: tea.accent, spreadRadius: 1),
      ];
      return Container(
        width: width,
        height: height,
        padding: padding,
        decoration: BoxDecoration(
          color: highlighted && interactive
              ? tea.surfaceHover
              : tea.surfaceRaised,
          borderRadius: BorderRadius.circular(tea.radiusCard),
          border: Border.all(color: borderColor, width: 1),
          boxShadow: shadows.isEmpty ? null : shadows,
        ),
        child: child,
      );
    }

    if (!interactive) {
      return Semantics(
        container: true,
        selected: selected,
        label: semanticLabel,
        child: buildSurface(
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
      button: semanticButton,
      enabled: true,
      selected: selected,
      label: semanticLabel,
      onTap: onTap,
      excludeSemantics: semanticLabel != null,
      child: TeaPressable(
        focusNode: focusNode,
        autofocus: autofocus,
        enabled: true,
        onActivate: onTap,
        builder: (BuildContext context, TeaPressableState state) =>
            buildSurface(state),
      ),
    );
  }
}
