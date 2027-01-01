import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart'
    show KeyDownEvent, KeyRepeatEvent, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../theme/tea_theme.dart';
import 'tea_focus.dart';

/// 上下文菜单条目基类。
sealed class TeaMenuEntry {
  const TeaMenuEntry();
}

/// 菜单分隔线。
class TeaMenuDivider extends TeaMenuEntry {
  const TeaMenuDivider();
}

/// 可执行菜单项。
class TeaMenuItem extends TeaMenuEntry {
  const TeaMenuItem({
    required this.label,
    required this.onSelected,
    this.icon,
    this.shortcut,
    this.enabled = true,
    this.danger = false,
    this.semanticLabel,
  });

  final String label;
  final VoidCallback? onSelected;
  final IconData? icon;
  final String? shortcut;
  final bool enabled;
  final bool danger;
  final String? semanticLabel;

  bool get isEnabled => enabled && onSelected != null;
}

/// 自绘上下文菜单：`OverlayEntry` 浮层，支持键盘上下/Enter/Esc 与点击外部关闭。
abstract final class TeaContextMenu {
  static VoidCallback? _activeDismiss;

  /// 覆盖打开时以取消语义（null）关闭旧菜单，确保旧 Future 完成。
  static void _dismissActive() {
    final VoidCallback? dismiss = _activeDismiss;
    _activeDismiss = null;
    dismiss?.call();
  }

  /// 在 [globalPosition] 处弹出菜单；返回被选中的菜单项，取消时返回 null。
  static Future<TeaMenuItem?> show({
    required BuildContext context,
    required Offset globalPosition,
    required List<TeaMenuEntry> entries,
    String? semanticLabel,
    double minWidth = 184,
    double maxWidth = 300,
  }) {
    _dismissActive();
    final OverlayState overlay = Overlay.of(context, rootOverlay: true);
    final Completer<TeaMenuItem?> completer = Completer<TeaMenuItem?>();
    late final OverlayEntry entry;
    late final VoidCallback dismiss;
    var closed = false;

    void close(TeaMenuItem? result) {
      if (closed) return;
      closed = true;
      if (identical(_activeDismiss, dismiss)) {
        _activeDismiss = null;
      }
      if (entry.mounted) {
        entry.remove();
      }
      if (result != null && result.isEnabled) {
        result.onSelected?.call();
      }
      if (!completer.isCompleted) {
        completer.complete(result);
      }
    }

    dismiss = () => close(null);

    final double estimatedHeight = _estimateHeight(entries);
    entry = OverlayEntry(
      builder: (BuildContext overlayContext) {
        final MediaQueryData media = MediaQuery.of(overlayContext);
        final double minLeft = media.padding.left + 4;
        final double maxLeft = math.max(
          minLeft,
          media.size.width - minWidth - media.padding.right - 4,
        );
        final double minTop = media.padding.top + 4;
        final double maxTop = math.max(
          minTop,
          media.size.height - estimatedHeight - media.padding.bottom - 4,
        );
        final double left = globalPosition.dx.clamp(minLeft, maxLeft);
        final double top = globalPosition.dy.clamp(minTop, maxTop);
        return Stack(
          children: <Widget>[
            Positioned.fill(
              child: BlockSemantics(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => close(null),
                  onSecondaryTap: () => close(null),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            Positioned(
              left: left,
              top: top,
              child: _TeaContextMenuPanel(
                entries: entries,
                semanticLabel: semanticLabel,
                minWidth: minWidth,
                maxWidth: maxWidth,
                onClose: close,
              ),
            ),
          ],
        );
      },
    );
    _activeDismiss = dismiss;
    overlay.insert(entry);
    return completer.future;
  }

  static double _estimateHeight(List<TeaMenuEntry> entries) {
    var height = 8.0;
    for (final TeaMenuEntry entry in entries) {
      height += switch (entry) {
        TeaMenuDivider() => 9.0,
        TeaMenuItem() => 30.0,
      };
    }
    return height;
  }
}

class _TeaContextMenuPanel extends StatefulWidget {
  const _TeaContextMenuPanel({
    required this.entries,
    required this.onClose,
    required this.minWidth,
    required this.maxWidth,
    this.semanticLabel,
  });

  final List<TeaMenuEntry> entries;
  final ValueChanged<TeaMenuItem?> onClose;
  final double minWidth;
  final double maxWidth;
  final String? semanticLabel;

  @override
  State<_TeaContextMenuPanel> createState() => _TeaContextMenuPanelState();
}

class _TeaContextMenuPanelState extends State<_TeaContextMenuPanel> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'TeaContextMenu');
  int? _highlighted;

  @override
  void initState() {
    super.initState();
    _highlighted = _firstEnabledIndex();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _focusNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  bool _isEnabledAt(int index) {
    final TeaMenuEntry entry = widget.entries[index];
    return entry is TeaMenuItem && entry.isEnabled;
  }

  int? _firstEnabledIndex() {
    for (var index = 0; index < widget.entries.length; index++) {
      if (_isEnabledAt(index)) return index;
    }
    return null;
  }

  List<int> _enabledIndices() {
    final List<int> result = <int>[];
    for (var index = 0; index < widget.entries.length; index++) {
      if (_isEnabledAt(index)) result.add(index);
    }
    return result;
  }

  void _moveHighlight(int delta) {
    final List<int> enabled = _enabledIndices();
    if (enabled.isEmpty) return;
    final int currentPosition = _highlighted == null
        ? -1
        : enabled.indexOf(_highlighted!);
    final int nextPosition;
    if (currentPosition < 0) {
      nextPosition = delta > 0 ? 0 : enabled.length - 1;
    } else {
      nextPosition = (currentPosition + delta) % enabled.length;
    }
    final int nextIndex =
        enabled[(nextPosition + enabled.length) % enabled.length];
    if (nextIndex != _highlighted) {
      setState(() => _highlighted = nextIndex);
    }
  }

  void _activateHighlighted() {
    final int? index = _highlighted;
    if (index == null || !_isEnabledAt(index)) return;
    final TeaMenuEntry entry = widget.entries[index];
    if (entry is TeaMenuItem) {
      widget.onClose(entry);
    }
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final LogicalKeyboardKey key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      _moveHighlight(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _moveHighlight(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      widget.onClose(null);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space) {
      _activateHighlighted();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.tab) {
      widget.onClose(null);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final bool hasIcons = widget.entries.any(
      (TeaMenuEntry entry) => entry is TeaMenuItem && entry.icon != null,
    );
    final List<Widget> children = <Widget>[];
    for (var index = 0; index < widget.entries.length; index++) {
      final TeaMenuEntry entry = widget.entries[index];
      if (entry is TeaMenuDivider) {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Container(height: 1, color: tea.hairline),
          ),
        );
        continue;
      }
      final TeaMenuItem item = entry as TeaMenuItem;
      final bool enabled = item.isEnabled;
      final bool highlighted = enabled && _highlighted == index;
      final Color foreground = !enabled
          ? tea.textTertiary
          : item.danger
          ? tea.danger
          : tea.text;
      children.add(
        Semantics(
          container: true,
          button: true,
          enabled: enabled,
          label: item.semanticLabel ?? item.label,
          onTap: enabled ? () => widget.onClose(item) : null,
          excludeSemantics: true,
          child: MouseRegion(
            onEnter: (_) {
              if (enabled && _highlighted != index) {
                setState(() => _highlighted = index);
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: enabled ? () => widget.onClose(item) : null,
              child: Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: highlighted ? tea.surfaceHover : null,
                  borderRadius: BorderRadius.circular(tea.radiusControl),
                  border: Border.all(
                    color: highlighted ? tea.accent : tea.surfaceRaised,
                    width: 1,
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    if (hasIcons) ...<Widget>[
                      SizedBox(
                        width: 18,
                        child: item.icon == null
                            ? null
                            : Icon(
                                item.icon,
                                size: 14,
                                color: enabled
                                    ? item.danger
                                          ? tea.danger
                                          : tea.textSecondary
                                    : tea.textTertiary,
                              ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: teaTextStyle(
                          context,
                          fontSize: 12.5,
                          fontWeight: highlighted
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: foreground,
                          height: 1.2,
                        ),
                      ),
                    ),
                    if (item.shortcut != null &&
                        item.shortcut!.isNotEmpty) ...<Widget>[
                      const SizedBox(width: 16),
                      Text(
                        item.shortcut!,
                        style: teaTextStyle(
                          context,
                          fontSize: 11,
                          color: tea.textTertiary,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: widget.semanticLabel ?? '上下文菜单',
      child: Focus(
        focusNode: _focusNode,
        onKeyEvent: _handleKey,
        child: Container(
          constraints: BoxConstraints(
            minWidth: widget.minWidth,
            maxWidth: widget.maxWidth,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          decoration: BoxDecoration(
            color: tea.surfaceRaised,
            borderRadius: BorderRadius.circular(tea.radiusCard),
            border: Border.all(color: tea.border, width: 1),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: tea.overlay.withValues(alpha: 0.22),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
              BoxShadow(
                color: tea.overlay.withValues(alpha: 0.1),
                blurRadius: 4,
                offset: const Offset(0, 1),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}
