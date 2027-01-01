import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../theme/tea_theme.dart';

/// 键盘激活快捷键：Enter / 小键盘 Enter / Space。
const Map<ShortcutActivator, Intent> teaActivateShortcuts =
    <ShortcutActivator, Intent>{
      SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
      SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
      SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
    };

/// 与主题 token 对齐的文字样式；字体族继承自 `ThemeData.textTheme`。
TextStyle teaTextStyle(
  BuildContext context, {
  double? fontSize,
  FontWeight? fontWeight,
  Color? color,
  double? height,
  double? letterSpacing,
}) {
  final base = Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
  final tea = context.tea;
  return base.copyWith(
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color ?? tea.text,
    height: height,
    letterSpacing: letterSpacing,
  );
}

/// 可见焦点环：以 accent 绘制 2px 外扩环，浅深色均有足够对比。
List<BoxShadow> teaFocusRing(TeaThemeExtension tea, {double spread = 2}) =>
    <BoxShadow>[BoxShadow(color: tea.accent, spreadRadius: spread)];

/// 交互态快照，交给组件按主题 token 渲染。
@immutable
class TeaPressableState {
  const TeaPressableState({
    required this.hovered,
    required this.pressed,
    required this.focused,
    required this.enabled,
  });

  final bool hovered;
  final bool pressed;
  final bool focused;
  final bool enabled;
}

typedef TeaPressableBuilder = Widget Function(
  BuildContext context,
  TeaPressableState state,
);

/// 桌面通用可交互容器：指针悬停/按下、键盘 Tab 焦点与 Enter/Space 激活。
class TeaPressable extends StatefulWidget {
  const TeaPressable({
    super.key,
    required this.builder,
    this.onActivate,
    this.focusNode,
    this.autofocus = false,
    this.enabled = true,
    this.cursor,
    this.behavior = HitTestBehavior.opaque,
    this.onSecondaryTapDown,
  });

  final TeaPressableBuilder builder;
  final VoidCallback? onActivate;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool enabled;
  final MouseCursor? cursor;
  final HitTestBehavior behavior;
  final GestureTapDownCallback? onSecondaryTapDown;

  @override
  State<TeaPressable> createState() => _TeaPressableState();
}

class _TeaPressableState extends State<TeaPressable> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  bool get _active => widget.enabled && widget.onActivate != null;

  void _activate() {
    if (!_active) return;
    widget.onActivate!();
  }

  @override
  Widget build(BuildContext context) {
    final active = _active;
    final cursor = active
        ? (widget.cursor ?? SystemMouseCursors.click)
        : MouseCursor.defer;
    return FocusableActionDetector(
      enabled: active,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      mouseCursor: cursor,
      shortcuts: teaActivateShortcuts,
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (ActivateIntent intent) {
            _activate();
            return null;
          },
        ),
      },
      onFocusChange: (bool focused) {
        if (focused != _focused && mounted) {
          setState(() => _focused = focused);
        }
      },
      child: MouseRegion(
        onEnter: (_) {
          if (!_hovered && mounted) {
            setState(() => _hovered = true);
          }
        },
        onExit: (_) {
          if ((_hovered || _pressed) && mounted) {
            setState(() {
              _hovered = false;
              _pressed = false;
            });
          }
        },
        child: GestureDetector(
          behavior: widget.behavior,
          onTap: active ? _activate : null,
          onTapDown: active ? (_) => setState(() => _pressed = true) : null,
          onTapUp: active ? (_) => setState(() => _pressed = false) : null,
          onTapCancel: active ? () => setState(() => _pressed = false) : null,
          onSecondaryTapDown: widget.onSecondaryTapDown,
          child: widget.builder(
            context,
            TeaPressableState(
              hovered: active && _hovered,
              pressed: active && _pressed,
              focused: active && _focused,
              enabled: active,
            ),
          ),
        ),
      ),
    );
  }
}
