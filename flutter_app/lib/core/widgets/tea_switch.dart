import 'package:material_ui/material_ui.dart';

import '../theme/tea_theme.dart';
import 'tea_focus.dart';

/// 茶馆开关：Space/Enter 切换、可见焦点环与 toggled 无障碍语义。
class TeaSwitch extends StatelessWidget {
  const TeaSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.autofocus = false,
    this.focusNode,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool enabled;
  final bool autofocus;
  final FocusNode? focusNode;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final active = enabled && onChanged != null;
    void toggle() {
      if (!active) return;
      onChanged!(!value);
    }

    return Semantics(
      container: true,
      toggled: value,
      enabled: active,
      label: semanticLabel,
      onTap: active ? toggle : null,
      excludeSemantics: true,
      child: TeaPressable(
        focusNode: focusNode,
        autofocus: autofocus,
        enabled: active,
        onActivate: toggle,
        builder: (BuildContext context, TeaPressableState state) {
          final trackColor = !active
              ? tea.surfaceHover
              : value
              ? tea.accent
              : state.hovered
              ? tea.borderStrong
              : tea.border;
          final thumbColor = active ? tea.onAccent : tea.textTertiary;
          // 胶囊轨道圆角取轨道高度的一半（半高药丸几何，18 / 2 = 9）。
          const double trackHeight = 18;
          return Container(
            width: 32,
            height: trackHeight,
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: trackColor,
              borderRadius: BorderRadius.circular(trackHeight / 2),
              border: Border.all(
                color: state.focused ? tea.accent : trackColor,
                width: 1,
              ),
              boxShadow: state.focused ? teaFocusRing(tea) : null,
            ),
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: thumbColor,
                  shape: BoxShape.circle,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: tea.overlay.withValues(alpha: 0.28),
                      blurRadius: 2,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
