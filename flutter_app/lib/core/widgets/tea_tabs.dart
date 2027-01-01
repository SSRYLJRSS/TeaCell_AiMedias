import 'package:flutter/services.dart'
    show KeyDownEvent, KeyRepeatEvent, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../theme/tea_theme.dart';
import 'tea_focus.dart';

/// 标签页条目。
@immutable
class TeaTabItem {
  const TeaTabItem({
    required this.label,
    this.badge,
    this.semanticLabel,
    this.key,
  });

  final String label;
  final String? badge;
  final String? semanticLabel;
  final Key? key;
}

/// 下划线式标签栏：Tab 进入当前项，左右方向键切换，聚焦项显示可见焦点环。
class TeaTabs extends StatefulWidget {
  const TeaTabs({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onChanged,
    this.expand = false,
  });

  final List<TeaTabItem> tabs;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  /// 为 true 时各项等宽铺满。
  final bool expand;

  @override
  State<TeaTabs> createState() => _TeaTabsState();
}

class _TeaTabsState extends State<TeaTabs> {
  final List<FocusNode> _nodes = <FocusNode>[];
  int? _hoveredIndex;
  int? _focusedIndex;

  @override
  void initState() {
    super.initState();
    _syncNodes();
  }

  @override
  void didUpdateWidget(covariant TeaTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabs.length != widget.tabs.length) {
      _syncNodes();
    }
    if (oldWidget.selectedIndex != widget.selectedIndex &&
        _focusedIndex != null) {
      final target = widget.selectedIndex;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && target >= 0 && target < _nodes.length) {
          _nodes[target].requestFocus();
        }
      });
    }
  }

  @override
  void dispose() {
    for (final node in _nodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _syncNodes() {
    while (_nodes.length < widget.tabs.length) {
      final index = _nodes.length;
      _nodes.add(FocusNode(debugLabel: 'TeaTab-$index'));
    }
    while (_nodes.length > widget.tabs.length) {
      _nodes.removeLast().dispose();
    }
  }

  void _moveTo(int index) {
    if (index < 0 || index >= widget.tabs.length) return;
    if (index != widget.selectedIndex) {
      widget.onChanged(index);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && index < _nodes.length) {
        _nodes[index].requestFocus();
      }
    });
  }

  KeyEventResult _handleKey(int index, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final count = widget.tabs.length;
    if (count == 0) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowRight) {
      _moveTo((index + 1) % count);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _moveTo((index - 1 + count) % count);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.home) {
      _moveTo(0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.end) {
      _moveTo(count - 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space) {
      _moveTo(index);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    if (widget.tabs.isEmpty) {
      return const SizedBox.shrink();
    }
    final selectedIndex = widget.selectedIndex.clamp(0, widget.tabs.length - 1);
    final children = <Widget>[];
    for (var index = 0; index < widget.tabs.length; index++) {
      final tab = widget.tabs[index];
      final selected = index == selectedIndex;
      final focused = _focusedIndex == index;
      final hovered = _hoveredIndex == index;
      final label = tab.badge == null || tab.badge!.isEmpty
          ? tab.label
          : '${tab.label} ${tab.badge!}';
      final tabWidget = Semantics(
        key: tab.key,
        container: true,
        button: true,
        selected: selected,
        label: tab.semanticLabel ?? label,
        onTap: () => _moveTo(index),
        excludeSemantics: true,
        child: Focus(
          focusNode: _nodes[index],
          canRequestFocus: selected,
          onKeyEvent: (FocusNode node, KeyEvent event) =>
              _handleKey(index, event),
          onFocusChange: (bool hasFocus) {
            if (!mounted) return;
            if (hasFocus) {
              if (_focusedIndex != index) {
                setState(() => _focusedIndex = index);
              }
            } else if (_focusedIndex == index) {
              setState(() => _focusedIndex = null);
            }
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hoveredIndex = index),
            onExit: (_) {
              if (_hoveredIndex == index) {
                setState(() => _hoveredIndex = null);
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _moveTo(index),
              child: Container(
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: hovered || focused ? tea.surfaceHover : null,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(tea.radiusControl),
                  ),
                  boxShadow: focused ? teaFocusRing(tea, spread: 1.5) : null,
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          tab.label,
                          maxLines: 1,
                          style: teaTextStyle(
                            context,
                            fontSize: 12,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: selected || hovered || focused
                                ? tea.text
                                : tea.textSecondary,
                            height: 1.2,
                          ),
                        ),
                        if (tab.badge != null &&
                            tab.badge!.isNotEmpty) ...<Widget>[
                          const SizedBox(width: 4),
                          Text(
                            tab.badge!,
                            style: teaTextStyle(
                              context,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w500,
                              color: tea.textTertiary,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (selected)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Container(
                          height: 2,
                          decoration: BoxDecoration(
                            color: tea.accent,
                            // 选中下划线圆角取控件圆角的 1/4：radiusControl / 4（8 / 4 = 2）。
                            borderRadius: BorderRadius.circular(
                              tea.radiusControl / 4,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      children.add(widget.expand ? Expanded(child: tabWidget) : tabWidget);
    }
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: tea.border, width: 1)),
      ),
      child: Row(
        mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
        children: children,
      ),
    );
  }
}
