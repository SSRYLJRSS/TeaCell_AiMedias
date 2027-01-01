import 'dart:math' as math;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../theme/tea_theme.dart';
import 'tea_focus.dart';

/// 分割方向：horizontal 为左右两栏，vertical 为上下两区。
enum TeaSplitDirection { horizontal, vertical }

class _TeaSplitIncreaseIntent extends Intent {
  const _TeaSplitIncreaseIntent();
}

class _TeaSplitDecreaseIntent extends Intent {
  const _TeaSplitDecreaseIntent();
}

/// 可拖拽两栏/两行分割容器：start 尺寸受最小/最大宽度 clamp，边界不可拖过。
///
/// 拖动分隔条或在分隔条聚焦后按方向键（左右或上下）调整尺寸。
class TeaResizeSplit extends StatefulWidget {
  const TeaResizeSplit({
    super.key,
    required this.start,
    required this.end,
    required this.initialSize,
    this.direction = TeaSplitDirection.horizontal,
    this.minSize = 160,
    this.maxSize,
    this.endMinSize = 160,
    this.handleSize = 8,
    this.keyboardStep = 16,
    this.onResize,
    this.dividerKey,
    this.semanticLabel,
  }) : assert(minSize >= 0),
       assert(endMinSize >= 0),
       assert(maxSize == null || maxSize >= minSize);

  final Widget start;
  final Widget end;
  final double initialSize;
  final TeaSplitDirection direction;
  final double minSize;
  final double? maxSize;
  final double endMinSize;
  final double handleSize;
  final double keyboardStep;
  final ValueChanged<double>? onResize;
  final Key? dividerKey;
  final String? semanticLabel;

  @override
  State<TeaResizeSplit> createState() => _TeaResizeSplitState();
}

class _TeaResizeSplitState extends State<TeaResizeSplit> {
  late double _size = widget.initialSize;
  double _dragStartSize = 0;
  double _minBound = 0;
  double _maxBound = 0;
  bool _dragging = false;
  bool _hovered = false;
  bool _focused = false;

  @override
  void didUpdateWidget(covariant TeaResizeSplit oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSize != widget.initialSize) {
      _size = widget.initialSize;
    }
  }

  void _updateSize(double candidate) {
    final double clamped = candidate.clamp(_minBound, _maxBound).toDouble();
    if (clamped == _size) return;
    setState(() => _size = clamped);
    widget.onResize?.call(clamped);
  }

  @override
  Widget build(BuildContext context) {
    final bool horizontal = widget.direction == TeaSplitDirection.horizontal;
    final String label =
        widget.semanticLabel ?? (horizontal ? '调整左右面板宽度' : '调整上下区域高度');
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double total = horizontal
            ? constraints.maxWidth
            : constraints.maxHeight;
        final double available = math.max(0, total - widget.handleSize);
        final double lower = math.min(widget.minSize, available);
        double upper = available - widget.endMinSize;
        if (widget.maxSize != null) {
          upper = math.min(upper, widget.maxSize!);
        }
        upper = math.max(lower, upper);
        _minBound = lower;
        _maxBound = upper;
        final double size = _size.clamp(lower, upper).toDouble();
        _size = size;

        final Widget handle = _TeaSplitHandle(
          key: widget.dividerKey,
          horizontal: horizontal,
          dragging: _dragging,
          hovered: _hovered,
          focused: _focused,
          size: size,
          minBound: lower,
          maxBound: upper,
          step: widget.keyboardStep,
          handleSize: widget.handleSize,
          semanticLabel: label,
          onHoverChanged: (bool hovered) {
            if (hovered != _hovered && mounted) {
              setState(() => _hovered = hovered);
            }
          },
          onFocusChanged: (bool focused) {
            if (focused != _focused && mounted) {
              setState(() => _focused = focused);
            }
          },
          onDragStart: () {
            setState(() {
              _dragging = true;
              _dragStartSize = size;
            });
          },
          onDragUpdate: (double delta) {
            _updateSize(_dragStartSize + delta);
          },
          onDragEnd: () {
            if (_dragging && mounted) {
              setState(() => _dragging = false);
            }
          },
          onStep: (double delta) => _updateSize(_size + delta),
        );

        if (horizontal) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SizedBox(width: size, child: widget.start),
              handle,
              Expanded(child: widget.end),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SizedBox(height: size, child: widget.start),
            handle,
            Expanded(child: widget.end),
          ],
        );
      },
    );
  }
}

class _TeaSplitHandle extends StatelessWidget {
  const _TeaSplitHandle({
    super.key,
    required this.horizontal,
    required this.dragging,
    required this.hovered,
    required this.focused,
    required this.size,
    required this.minBound,
    required this.maxBound,
    required this.step,
    required this.handleSize,
    required this.semanticLabel,
    required this.onHoverChanged,
    required this.onFocusChanged,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    required this.onStep,
  });

  final bool horizontal;
  final bool dragging;
  final bool hovered;
  final bool focused;
  final double size;
  final double minBound;
  final double maxBound;
  final double step;
  final double handleSize;
  final String semanticLabel;
  final ValueChanged<bool> onHoverChanged;
  final ValueChanged<bool> onFocusChanged;
  final VoidCallback onDragStart;
  final ValueChanged<double> onDragUpdate;
  final VoidCallback onDragEnd;
  final ValueChanged<double> onStep;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final bool active = dragging || hovered || focused;
    final Color lineColor = active ? tea.accent : tea.border;
    final double lineThickness = active ? 2 : 1;
    final Map<ShortcutActivator, Intent> shortcuts =
        <ShortcutActivator, Intent>{
          if (horizontal) ...<ShortcutActivator, Intent>{
            const SingleActivator(LogicalKeyboardKey.arrowLeft):
                const _TeaSplitDecreaseIntent(),
            const SingleActivator(LogicalKeyboardKey.arrowRight):
                const _TeaSplitIncreaseIntent(),
          } else ...<ShortcutActivator, Intent>{
            const SingleActivator(LogicalKeyboardKey.arrowUp):
                const _TeaSplitDecreaseIntent(),
            const SingleActivator(LogicalKeyboardKey.arrowDown):
                const _TeaSplitIncreaseIntent(),
          },
        };
    final MouseCursor cursor = horizontal
        ? SystemMouseCursors.resizeColumn
        : SystemMouseCursors.resizeRow;

    return Semantics(
      container: true,
      label: semanticLabel,
      value: '${size.round()}',
      increasedValue: '${math.min(maxBound, size + step).round()}',
      decreasedValue: '${math.max(minBound, size - step).round()}',
      onIncrease: size < maxBound ? () => onStep(step) : null,
      onDecrease: size > minBound ? () => onStep(-step) : null,
      child: FocusableActionDetector(
        mouseCursor: cursor,
        shortcuts: shortcuts,
        actions: <Type, Action<Intent>>{
          _TeaSplitIncreaseIntent: CallbackAction<_TeaSplitIncreaseIntent>(
            onInvoke: (_) {
              onStep(step);
              return null;
            },
          ),
          _TeaSplitDecreaseIntent: CallbackAction<_TeaSplitDecreaseIntent>(
            onInvoke: (_) {
              onStep(-step);
              return null;
            },
          ),
        },
        onFocusChange: onFocusChanged,
        child: MouseRegion(
          onEnter: (_) => onHoverChanged(true),
          onExit: (_) => onHoverChanged(false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: horizontal ? (_) => onDragStart() : null,
            onHorizontalDragUpdate: horizontal
                ? (DragUpdateDetails d) => onDragUpdate(d.delta.dx)
                : null,
            onHorizontalDragEnd: horizontal ? (_) => onDragEnd() : null,
            onHorizontalDragCancel: horizontal ? onDragEnd : null,
            onVerticalDragStart: horizontal ? null : (_) => onDragStart(),
            onVerticalDragUpdate: horizontal
                ? null
                : (DragUpdateDetails d) => onDragUpdate(d.delta.dy),
            onVerticalDragEnd: horizontal ? null : (_) => onDragEnd(),
            onVerticalDragCancel: horizontal ? null : onDragEnd,
            child: SizedBox(
              width: horizontal ? handleSize : null,
              height: horizontal ? null : handleSize,
              child: Center(
                child: Container(
                  width: horizontal ? lineThickness : double.infinity,
                  height: horizontal ? double.infinity : lineThickness,
                  decoration: BoxDecoration(
                    color: lineColor,
                    boxShadow: focused ? teaFocusRing(tea, spread: 1.5) : null,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
