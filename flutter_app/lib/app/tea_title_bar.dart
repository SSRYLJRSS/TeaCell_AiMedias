import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/theme/tea_theme.dart';
import '../features/work_status/work_status_area.dart';
import 'app_identity.dart';
import 'window_chrome.dart';

/// 顶栏：左侧绿色茶馆图标 + 工作状态，右侧主题切换、设置与窗口控制。
class TeaTitleBar extends StatelessWidget {
  const TeaTitleBar({
    super.key,
    required this.chrome,
    required this.isDark,
    required this.onToggleTheme,
    required this.onOpenSettings,
  });

  final WindowChromeController chrome;
  final bool isDark;
  final VoidCallback onToggleTheme;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: tea.bg,
        border: Border(bottom: BorderSide(color: tea.border, width: 1)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (_) => unawaited(chrome.startDragging()),
              onDoubleTap: () => unawaited(chrome.toggleMaximize()),
              child: Padding(
                padding: EdgeInsets.only(
                  left: 12 + chrome.leadingInset,
                  right: 8,
                ),
                child: Row(
                  children: <Widget>[
                    Image.asset(
                      AppIdentity.brandIconAsset,
                      width: 20,
                      height: 20,
                      filterQuality: FilterQuality.medium,
                      semanticLabel: '${AppIdentity.displayName}图标',
                    ),
                    const SizedBox(width: 8),
                    Text(
                      AppIdentity.displayName,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: tea.text,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(width: 1, height: 16, color: tea.border),
                    const SizedBox(width: 10),
                    const Expanded(child: WorkStatusArea()),
                  ],
                ),
              ),
            ),
          ),
          _ChromeIconButton(
            key: const ValueKey<String>('theme-toggle-button'),
            icon: isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            tooltip: isDark ? '切换到浅色' : '切换到深色',
            onPressed: onToggleTheme,
          ),
          const SizedBox(width: 2),
          _ChromeIconButton(
            key: const ValueKey<String>('settings-button'),
            icon: Icons.settings_outlined,
            tooltip: '设置',
            onPressed: onOpenSettings,
          ),
          if (chrome.showsWindowButtons) ...<Widget>[
            const SizedBox(width: 4),
            _WindowButton(
              key: const ValueKey<String>('window-minimize'),
              icon: Icons.remove,
              tooltip: '最小化',
              onPressed: () => unawaited(chrome.minimize()),
            ),
            _WindowButton(
              key: const ValueKey<String>('window-maximize'),
              icon: Icons.crop_square,
              tooltip: '最大化 / 还原',
              onPressed: () => unawaited(chrome.toggleMaximize()),
            ),
            _WindowButton(
              key: const ValueKey<String>('window-close'),
              icon: Icons.close,
              tooltip: '关闭',
              onPressed: () => unawaited(chrome.close()),
            ),
          ],
          const SizedBox(width: 8),
        ],
      ),
    );
  }
}

class _ChromeIconButton extends StatefulWidget {
  const _ChromeIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  State<_ChromeIconButton> createState() => _ChromeIconButtonState();
}

class _ChromeIconButtonState extends State<_ChromeIconButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final highlighted = _hovered || _pressed;
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: Semantics(
        button: true,
        label: widget.tooltip,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapCancel: () => setState(() => _pressed = false),
            onTap: () {
              setState(() => _pressed = false);
              widget.onPressed();
            },
            child: Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: highlighted ? tea.surfaceHover : null,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Icon(
                widget.icon,
                size: 16,
                color: highlighted ? tea.text : tea.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WindowButton extends StatefulWidget {
  const _WindowButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final highlighted = _hovered || _pressed;
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: Semantics(
        button: true,
        label: widget.tooltip,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapCancel: () => setState(() => _pressed = false),
            onTap: () {
              setState(() => _pressed = false);
              widget.onPressed();
            },
            child: Container(
              width: 32,
              height: 26,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: highlighted ? tea.surfaceHover : null,
                borderRadius: BorderRadius.circular(5),
              ),
              child: Icon(
                widget.icon,
                size: 13,
                color: highlighted ? tea.text : tea.textTertiary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
