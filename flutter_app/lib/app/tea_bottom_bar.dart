import 'package:material_ui/material_ui.dart';

import '../core/theme/tea_theme.dart';
import 'app_navigation.dart';

/// 五项等距纯文字底栏（入库 / 素材库 / 助手 / 打标 / 百宝箱）。
///
/// 双击「素材库」进入超级搜索入口；单击仍按常规切换页面（不延迟单击响应）。
class TeaBottomBar extends StatefulWidget {
  const TeaBottomBar({
    super.key,
    required this.activeTab,
    required this.onSelect,
    required this.onLibraryDoubleTap,
  });

  final TeaTab activeTab;
  final ValueChanged<TeaTab> onSelect;
  final VoidCallback onLibraryDoubleTap;

  @override
  State<TeaBottomBar> createState() => _TeaBottomBarState();
}

class _TeaBottomBarState extends State<TeaBottomBar> {
  static const Duration _doubleTapWindow = Duration(milliseconds: 500);

  TeaTab? _lastTapTab;
  DateTime? _lastTapAt;
  DateTime? _ignoreTapsUntil;

  void _handleTap(TeaTab tab) {
    final now = DateTime.now();
    final ignoreUntil = _ignoreTapsUntil;
    if (ignoreUntil != null && now.isBefore(ignoreUntil)) {
      return;
    }
    final isLibraryDoubleTap = tab == TeaTab.library &&
        _lastTapTab == TeaTab.library &&
        _lastTapAt != null &&
        now.difference(_lastTapAt!) <= _doubleTapWindow;
    if (isLibraryDoubleTap) {
      _lastTapTab = null;
      _lastTapAt = null;
      _ignoreTapsUntil = now.add(_doubleTapWindow);
      widget.onLibraryDoubleTap();
      return;
    }
    _lastTapTab = tab;
    _lastTapAt = now;
    widget.onSelect(tab);
  }

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: tea.bg,
        border: Border(top: BorderSide(color: tea.border, width: 1)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final tab in TeaTab.values) ...<Widget>[
            if (tab != TeaTab.values.first) const SizedBox(width: 6),
            _TeaNavButton(
              tab: tab,
              active: tab == widget.activeTab,
              onTap: () => _handleTap(tab),
            ),
          ],
        ],
      ),
    );
  }
}

class _TeaNavButton extends StatefulWidget {
  const _TeaNavButton({
    required this.tab,
    required this.active,
    required this.onTap,
  });

  final TeaTab tab;
  final bool active;
  final VoidCallback onTap;

  @override
  State<_TeaNavButton> createState() => _TeaNavButtonState();
}

class _TeaNavButtonState extends State<_TeaNavButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final widgetTheme = Theme.of(context);
    final textColor = widget.active || _hovered
        ? tea.text
        : tea.textSecondary;
    return Semantics(
      button: true,
      selected: widget.active,
      label: widget.tab.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          key: ValueKey<String>('nav-${widget.tab.id}'),
          onTap: widget.onTap,
          hoverColor: tea.surfaceHover,
          borderRadius: BorderRadius.circular(6),
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Text(
                  widget.tab.label,
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: widgetTheme.textTheme.bodyMedium?.fontFamily,
                    fontSize: 12.5,
                    height: 1.2,
                    fontWeight: widget.active
                        ? FontWeight.w600
                        : FontWeight.w400,
                    color: textColor,
                  ),
                ),
              ),
              if (widget.active)
                Positioned(
                  left: 18,
                  right: 18,
                  bottom: 9,
                  child: Container(
                    height: 2,
                    decoration: BoxDecoration(
                      color: tea.accent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
