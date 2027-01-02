import 'dart:async';

import 'package:flutter/gestures.dart'
    show PointerScrollEvent, PointerSignalEvent;
import 'package:flutter/services.dart'
    show
        KeyDownEvent,
        KeyEvent,
        KeyRepeatEvent,
        LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/state/global_tasks.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';

import 'work_status_projection.dart';

/// 顶栏工作状态区：订阅真实 `globalTasksProvider` 并投影为入库/导出条目。
class WorkStatusArea extends ConsumerWidget {
  const WorkStatusArea({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final List<GlobalTask> tasks = ref.watch(
      globalTasksProvider.select((GlobalTasksState state) => state.tasks),
    );
    return WorkStatusView(entries: projectWorkStatus(tasks));
  }
}

/// 顶栏工作状态视图（可独立测试）：轮播 / 悬停聚焦暂停 / 滚轮与方向键手动切换 /
/// 8 秒手动保持期 / 减少动画不自动轮播 / 空态 / 截断 + 全量 Tooltip。
class WorkStatusView extends StatefulWidget {
  const WorkStatusView({super.key, required this.entries});

  final List<WorkStatusEntry> entries;

  @override
  State<WorkStatusView> createState() => _WorkStatusViewState();
}

class _WorkStatusViewState extends State<WorkStatusView> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'work-status');

  int _index = 0;
  bool _hovered = false;
  bool _focused = false;
  bool _reduceMotion = false;
  bool _manualHold = false;
  Timer? _rotateTimer;
  Timer? _holdTimer;

  bool get _paused => _hovered || _focused;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _syncRotation();
  }

  @override
  void didUpdateWidget(covariant WorkStatusView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final int clamped = clampWorkStatusIndex(_index, widget.entries.length);
    if (clamped != _index) _index = clamped;
    _syncRotation();
  }

  @override
  void dispose() {
    _rotateTimer?.cancel();
    _holdTimer?.cancel();
    _focusNode.dispose();
    super.dispose();
  }

  void _syncRotation() {
    _rotateTimer?.cancel();
    _rotateTimer = null;
    if (_paused || _reduceMotion || widget.entries.length <= 1) return;
    _rotateTimer = Timer.periodic(
      const Duration(milliseconds: workStatusRotateMs),
      (_) {
        if (!mounted) return;
        if (_manualHold || _paused || _reduceMotion) return;
        if (widget.entries.length <= 1) return;
        setState(() {
          _index = (_index + 1) % widget.entries.length;
        });
      },
    );
  }

  void _step(int delta) {
    if (widget.entries.length <= 1) return;
    setState(() {
      final int length = widget.entries.length;
      _index = (_index + delta + length) % length;
    });
    _manualHold = true;
    _holdTimer?.cancel();
    _holdTimer = Timer(
      const Duration(milliseconds: workStatusManualHoldMs),
      () {
        if (mounted) _manualHold = false;
      },
    );
  }

  void _setHovered(bool value) {
    if (_hovered == value) return;
    setState(() => _hovered = value);
    _syncRotation();
  }

  void _setFocused(bool value) {
    if (_focused == value) return;
    setState(() => _focused = value);
    _syncRotation();
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final LogicalKeyboardKey key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.pageDown) {
      _step(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.pageUp) {
      _step(-1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (widget.entries.length <= 1) return;
    _step(event.scrollDelta.dy >= 0 ? 1 : -1);
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final List<WorkStatusEntry> entries = widget.entries;
    final int count = entries.length;
    final int index = clampWorkStatusIndex(_index, count);
    final WorkStatusEntry? current = count == 0 ? null : entries[index];
    final String semanticValue = current == null
        ? '暂无进行中的任务'
        : '${current.state} · ${current.label}'
              '${current.detail == null || current.detail!.isEmpty ? '' : ' · ${current.detail}'}';

    final Widget content;
    if (current == null) {
      content = Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            key: const ValueKey<String>('work-status-dot'),
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: tea.borderStrong,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '暂无进行中的任务',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textTertiary,
                height: 1.2,
              ),
            ),
          ),
        ],
      );
    } else {
      final Color dotColor = switch (current.tone) {
        WorkStatusTone.failed => tea.danger,
        WorkStatusTone.done => tea.borderStrong,
        WorkStatusTone.running => tea.status,
      };
      final Color labelColor = switch (current.tone) {
        WorkStatusTone.failed => tea.danger,
        WorkStatusTone.done => tea.textTertiary,
        WorkStatusTone.running => tea.textSecondary,
      };
      final String? detail = current.detail?.trim();
      final String tooltipText =
          detail == null || detail.isEmpty || detail == current.label
          ? current.label
          : '${current.label} · $detail';

      content = Tooltip(
        message: tooltipText,
        waitDuration: const Duration(milliseconds: 500),
        child: MouseRegion(
          onEnter: (_) => _setHovered(true),
          onExit: (_) => _setHovered(false),
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerSignal: _onPointerSignal,
            child: Focus(
              focusNode: _focusNode,
              onKeyEvent: _onKeyEvent,
              onFocusChange: _setFocused,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _focusNode.requestFocus(),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  decoration: _hovered || _focused
                      ? BoxDecoration(
                          color: tea.surface,
                          borderRadius: BorderRadius.circular(
                            tea.radiusControl,
                          ),
                          border: _focused
                              ? Border.all(color: tea.borderStrong, width: 1)
                              : null,
                        )
                      : null,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Container(
                        key: const ValueKey<String>('work-status-dot'),
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: dotColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        current.state,
                        maxLines: 1,
                        style: teaTextStyle(
                          context,
                          fontSize: 12,
                          color: tea.textTertiary,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          current.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: teaTextStyle(
                            context,
                            fontSize: 12,
                            color: labelColor,
                            height: 1.2,
                          ),
                        ),
                      ),
                      if (count > 1) ...<Widget>[
                        const SizedBox(width: 6),
                        Text(
                          '${index + 1}/$count',
                          maxLines: 1,
                          style: teaTextStyle(
                            context,
                            fontSize: 10,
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
        ),
      );
    }

    return Semantics(
      key: const ValueKey<String>('work-status'),
      container: true,
      label: '工作状态',
      value: semanticValue,
      liveRegion: false,
      child: ExcludeSemantics(
        child: Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: content,
          ),
        ),
      ),
    );
  }
}
