import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tea_theme.dart';
import '../../../core/widgets/tea_button.dart';
import '../../../core/widgets/tea_focus.dart';
import '../viewer_video.dart';
import 'viewer_icon_button.dart';

/// 视频播放器：media_kit 画面 + 自绘控件层 + 代理状态覆盖层。
///
/// 交互约定：
/// - 单击画面切换播放/暂停并取得焦点；双击切换沉浸；
/// - 焦点在播放器内时（[focusNode] 子树）：←/→ 跳 5 秒、Space/K 播放暂停、
///   M 静音切换、F 沉浸切换；外层查看器在播放器聚焦时屏蔽评级/收藏等快捷键；
/// - 播放中控件 1800ms 自动隐藏，指针移动/聚焦/暂停/错误时重新显示；
/// - 原文件播放失败由上层生成代理（variant 由平台能力决定）。
class ViewerVideoPlayer extends ConsumerStatefulWidget {
  const ViewerVideoPlayer({
    super.key,
    required this.filePath,
    required this.fileName,
    required this.immersive,
    required this.focusNode,
    this.proxying = false,
    this.proxyError,
    this.onCancelProxy,
    this.onRetryProxy,
    this.onError,
    this.onToggleImmersive,
    this.autoplay = true,
  });

  final String filePath;
  final String fileName;
  final bool immersive;
  final FocusNode focusNode;
  final bool proxying;
  final String? proxyError;
  final VoidCallback? onCancelProxy;
  final VoidCallback? onRetryProxy;
  final VoidCallback? onError;
  final VoidCallback? onToggleImmersive;
  final bool autoplay;

  @override
  ConsumerState<ViewerVideoPlayer> createState() => _ViewerVideoPlayerState();
}

class _ViewerVideoPlayerState extends ConsumerState<ViewerVideoPlayer> {
  late final ViewerVideoEngine _engine;
  bool _reportedError = false;
  bool _controlsVisible = true;
  Timer? _hideTimer;
  DateTime? _lastTapAt;

  @override
  void initState() {
    super.initState();
    _engine = ref.read(viewerVideoEngineFactoryProvider)();
    _engine.changes.addListener(_onEngineChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_openSource());
    });
  }

  @override
  void didUpdateWidget(covariant ViewerVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      _reportedError = false;
      unawaited(_openSource());
    }
    if (oldWidget.proxying != widget.proxying ||
        oldWidget.proxyError != widget.proxyError) {
      _syncControls();
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _engine.changes.removeListener(_onEngineChanged);
    unawaited(_engine.dispose());
    super.dispose();
  }

  Future<void> _openSource() {
    return _engine.open(widget.filePath, play: widget.autoplay);
  }

  void _onEngineChanged() {
    if (!mounted) return;
    final ViewerVideoPlaybackState s = _engine.state;
    if (s.error != null && !_reportedError) {
      _reportedError = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onError?.call();
      });
    }
    setState(() {});
    _syncControls();
  }

  void _syncControls() {
    if (!mounted) return;
    final ViewerVideoPlaybackState s = _engine.state;
    final bool busy =
        s.error != null ||
        !s.initialized ||
        s.buffering ||
        widget.proxying ||
        widget.proxyError != null;
    if (!s.playing || busy) {
      _hideTimer?.cancel();
      _hideTimer = null;
      if (!_controlsVisible) {
        setState(() => _controlsVisible = true);
      }
      return;
    }
    if (_controlsVisible && _hideTimer == null) {
      _armHide();
    }
  }

  void _armHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 1800), () {
      _hideTimer = null;
      if (!mounted) return;
      setState(() => _controlsVisible = false);
    });
  }

  void _showControls() {
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    _syncControls();
  }

  bool _isEditingText() {
    final BuildContext? focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    if (focusContext.widget is EditableText) return true;
    return focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  Future<void> _togglePlay() async {
    if (_engine.state.playing) {
      await _engine.pause();
    } else {
      await _engine.play();
    }
  }

  Future<void> _toggleMute() async {
    await _engine.setMuted(!_engine.state.muted);
  }

  void _seekBy(Duration delta) {
    final ViewerVideoPlaybackState s = _engine.state;
    Duration target = s.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (s.durationKnown && target > s.duration) target = s.duration;
    unawaited(_engine.seek(target));
  }

  void _handleSurfaceTap() {
    final DateTime now = DateTime.now();
    final DateTime? last = _lastTapAt;
    _lastTapAt = now;
    if (last != null &&
        now.difference(last) < const Duration(milliseconds: 350)) {
      _lastTapAt = null;
      widget.onToggleImmersive?.call();
      return;
    }
    widget.focusNode.requestFocus();
    _showControls();
    unawaited(_togglePlay());
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isAltPressed) {
      return KeyEventResult.ignored;
    }
    if (_isEditingText()) return KeyEventResult.ignored;
    final LogicalKeyboardKey key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      _seekBy(const Duration(seconds: -5));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _seekBy(const Duration(seconds: 5));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.space || key == LogicalKeyboardKey.keyK) {
      if (event is KeyDownEvent) unawaited(_togglePlay());
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyM) {
      if (event is KeyDownEvent) unawaited(_toggleMute());
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyF) {
      if (event is KeyDownEvent) widget.onToggleImmersive?.call();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final ViewerVideoPlaybackState s = _engine.state;
    final Widget surface = _engine.buildSurface(
      context,
      fill: tea.stageVideo,
      fit: BoxFit.contain,
    );
    return Focus(
      focusNode: widget.focusNode,
      onKeyEvent: _handleKeyEvent,
      child: MouseRegion(
        onEnter: (_) => _showControls(),
        onHover: (_) => _showControls(),
        child: GestureDetector(
          key: const Key('viewer-video-player'),
          behavior: HitTestBehavior.opaque,
          onTap: _handleSurfaceTap,
          child: ColoredBox(
            color: tea.stageVideo,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                surface,
                if (widget.proxying)
                  _overlay(
                    context,
                    tea,
                    key: const Key('viewer-proxy-overlay'),
                    title: '正在生成兼容代理…',
                    actionLabel: widget.onCancelProxy == null ? null : '取消',
                    onAction: widget.onCancelProxy,
                  ),
                if (!widget.proxying && widget.proxyError != null)
                  _overlay(
                    context,
                    tea,
                    key: const Key('viewer-proxy-error'),
                    title: widget.proxyError!,
                    actionLabel: widget.onRetryProxy == null ? null : '重试',
                    onAction: widget.onRetryProxy,
                  ),
                if (!widget.proxying &&
                    widget.proxyError == null &&
                    s.error != null)
                  _overlay(
                    context,
                    tea,
                    key: const Key('viewer-video-error'),
                    title: '无法播放该视频',
                    detail: s.error,
                  ),
                if (!widget.proxying &&
                    widget.proxyError == null &&
                    s.error == null &&
                    !s.initialized)
                  _overlay(
                    context,
                    tea,
                    key: const Key('viewer-video-loading'),
                    title: '加载中…',
                  ),
                if (!widget.proxying &&
                    widget.proxyError == null &&
                    s.error == null &&
                    s.initialized &&
                    s.buffering)
                  Center(
                    child: DecoratedBox(
                      key: const Key('viewer-video-buffering'),
                      decoration: BoxDecoration(
                        color: tea.overlay,
                        borderRadius: BorderRadius.circular(tea.radiusCard),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Text(
                          '缓冲中…',
                          style: teaTextStyle(
                            context,
                            fontSize: 12,
                            color: tea.stageImage,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_controlsVisible &&
                    !widget.proxying &&
                    widget.proxyError == null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _buildControls(context, tea, s),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _overlay(
    BuildContext context,
    TeaThemeExtension tea, {
    required Key key,
    required String title,
    String? detail,
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    return Center(
      child: DecoratedBox(
        key: key,
        decoration: BoxDecoration(
          color: tea.overlay,
          borderRadius: BorderRadius.circular(tea.radiusCard),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                title,
                textAlign: TextAlign.center,
                style: teaTextStyle(
                  context,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: tea.stageImage,
                ),
              ),
              if (detail != null && detail.isNotEmpty) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  detail,
                  textAlign: TextAlign.center,
                  style: teaTextStyle(
                    context,
                    fontSize: 12,
                    color: tea.stageImage,
                  ),
                ),
              ],
              if (actionLabel != null) ...<Widget>[
                const SizedBox(height: 12),
                TeaButton(
                  label: actionLabel,
                  size: TeaButtonSize.small,
                  onPressed: onAction,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildControls(
    BuildContext context,
    TeaThemeExtension tea,
    ViewerVideoPlaybackState s,
  ) {
    final bool known = s.durationKnown;
    final double maxSeconds = known ? s.duration.inMilliseconds / 1000 : 1.0;
    final double positionSeconds = (s.position.inMilliseconds / 1000)
        .clamp(0.0, maxSeconds)
        .toDouble();
    final String timeLabel =
        '${formatViewerTime(positionSeconds)} / '
        '${known ? formatViewerTime(maxSeconds) : '--:--'}';
    final SliderThemeData sliderTheme = SliderTheme.of(context).copyWith(
      activeTrackColor: tea.stageImage,
      inactiveTrackColor: tea.stageImage.withValues(alpha: 0.24),
      disabledActiveTrackColor: tea.stageImage.withValues(alpha: 0.4),
      disabledInactiveTrackColor: tea.stageImage.withValues(alpha: 0.16),
      thumbColor: tea.stageImage,
      overlayColor: tea.stageImage.withValues(alpha: 0.12),
      valueIndicatorColor: tea.stageImage,
      valueIndicatorTextStyle: TextStyle(color: tea.stageVideo),
    );
    return ColoredBox(
      key: const Key('viewer-video-controls'),
      color: tea.overlay,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 2, 8, 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SliderTheme(
              data: sliderTheme,
              child: Slider(
                key: const Key('viewer-video-progress'),
                min: 0,
                max: maxSeconds,
                value: positionSeconds,
                onChanged: known
                    ? (double value) {
                        unawaited(
                          _engine.seek(
                            Duration(milliseconds: (value * 1000).round()),
                          ),
                        );
                      }
                    : null,
              ),
            ),
            Row(
              children: <Widget>[
                ViewerIconButton(
                  key: const Key('viewer-video-play'),
                  label: s.playing ? '暂停' : '播放',
                  icon: s.playing
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  size: 34,
                  iconSize: 20,
                  foreground: tea.stageImage,
                  activeForeground: tea.stageImage,
                  hoverBackground: tea.stageImage.withValues(alpha: 0.16),
                  onPressed: () => unawaited(_togglePlay()),
                ),
                ViewerIconButton(
                  label: '后退 5 秒',
                  icon: Icons.replay_5,
                  foreground: tea.stageImage,
                  activeForeground: tea.stageImage,
                  hoverBackground: tea.stageImage.withValues(alpha: 0.16),
                  onPressed: () => _seekBy(const Duration(seconds: -5)),
                ),
                ViewerIconButton(
                  label: '前进 5 秒',
                  icon: Icons.forward_5,
                  foreground: tea.stageImage,
                  activeForeground: tea.stageImage,
                  hoverBackground: tea.stageImage.withValues(alpha: 0.16),
                  onPressed: () => _seekBy(const Duration(seconds: 5)),
                ),
                const SizedBox(width: 6),
                Text(
                  timeLabel,
                  key: const Key('viewer-video-time'),
                  style: teaTextStyle(
                    context,
                    fontSize: 12,
                    color: tea.stageImage,
                  ),
                ),
                const Spacer(),
                PopupMenuButton<double>(
                  tooltip: '播放速度',
                  initialValue: s.rate,
                  onSelected: (double value) {
                    unawaited(_engine.setRate(value));
                  },
                  itemBuilder: (BuildContext context) =>
                      <PopupMenuEntry<double>>[
                        for (final double rate in const <double>[
                          0.5,
                          1,
                          1.5,
                          2,
                        ])
                          PopupMenuItem<double>(
                            value: rate,
                            child: Text('${_formatRate(rate)}x'),
                          ),
                      ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 6,
                    ),
                    child: Text(
                      '${_formatRate(s.rate)}x',
                      key: const Key('viewer-video-rate'),
                      style: teaTextStyle(
                        context,
                        fontSize: 12,
                        color: tea.stageImage,
                      ),
                    ),
                  ),
                ),
                ViewerIconButton(
                  label: s.muted ? '取消静音' : '静音',
                  icon: s.muted
                      ? Icons.volume_off_rounded
                      : Icons.volume_up_rounded,
                  foreground: tea.stageImage,
                  activeForeground: tea.stageImage,
                  hoverBackground: tea.stageImage.withValues(alpha: 0.16),
                  onPressed: () => unawaited(_toggleMute()),
                ),
                Semantics(
                  label: '音量',
                  child: SizedBox(
                    width: 84,
                    child: SliderTheme(
                      data: sliderTheme,
                      child: Slider(
                        key: const Key('viewer-video-volume'),
                        min: 0,
                        max: 1,
                        value: s.volume.clamp(0.0, 1.0).toDouble(),
                        onChanged: (double value) {
                          unawaited(_engine.setVolume(value));
                        },
                      ),
                    ),
                  ),
                ),
                ViewerIconButton(
                  label: widget.immersive ? '退出全屏' : '全屏',
                  icon: widget.immersive
                      ? Icons.fullscreen_exit_rounded
                      : Icons.fullscreen_rounded,
                  foreground: tea.stageImage,
                  activeForeground: tea.stageImage,
                  hoverBackground: tea.stageImage.withValues(alpha: 0.16),
                  onPressed: widget.onToggleImmersive,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _formatRate(double rate) {
  if (rate == rate.roundToDouble()) return rate.toStringAsFixed(0);
  return rate.toString();
}
