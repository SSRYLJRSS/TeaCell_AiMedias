import 'package:material_ui/material_ui.dart';

import '../../core/theme/tea_theme.dart';

/// 返回按钮：设置页与超级搜索入口共用。
class TeaBackButton extends StatefulWidget {
  const TeaBackButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  State<TeaBackButton> createState() => _TeaBackButtonState();
}

class _TeaBackButtonState extends State<TeaBackButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final foreground = _hovered ? tea.text : tea.textSecondary;
    return Semantics(
      button: true,
      label: '返回',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          child: Container(
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: _hovered ? tea.surfaceHover : null,
              borderRadius: BorderRadius.circular(tea.radiusControl),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(Icons.arrow_back, size: 15, color: foreground),
                const SizedBox(width: 4),
                Text(
                  '返回',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: foreground,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
