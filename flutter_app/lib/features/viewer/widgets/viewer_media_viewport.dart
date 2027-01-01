import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show
        kPrimaryButton,
        kMiddleMouseButton,
        PointerDownEvent,
        PointerMoveEvent,
        PointerSignalEvent,
        PointerScrollEvent;
import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tea_theme.dart';
import '../../../core/widgets/tea_button.dart';
import '../../../core/widgets/tea_focus.dart';
import 'viewer_image.dart';
import '../viewport_math.dart';
import 'viewer_icon_button.dart';
import 'viewer_stage_frame.dart';

/// 舞台内容视口：图片缩放/平移/临时旋转，视频占位，致命错误兜底。
///
/// 缩放范围 20%–800%；双击 1x↔2x；Alt+滚轮以指针为锚点（步进 1.15）；
/// 放大或沉浸模式可拖拽平移；沉浸模式平移受 [clampViewerImmersiveOffset] 约束；
/// 切换素材/换源/切换沉浸时重置缩放、偏移与临时旋转。
class ViewerMediaViewport extends ConsumerStatefulWidget {
  const ViewerMediaViewport({
    super.key,
    required this.assetId,
    required this.fileName,
    required this.isVideo,
    required this.immersive,
    this.imagePath,
    this.imageWidth,
    this.imageHeight,
    this.fatal = false,
    this.onImageError,
    this.onRetryCurrent,
    this.onBackToLibrary,
    this.video,
  });

  final int assetId;
  final String fileName;
  final bool isVideo;
  final bool immersive;
  final String? imagePath;
  final int? imageWidth;
  final int? imageHeight;
  final bool fatal;
  final VoidCallback? onImageError;
  final VoidCallback? onRetryCurrent;
  final VoidCallback? onBackToLibrary;
  final Widget? video;

  @override
  ConsumerState<ViewerMediaViewport> createState() =>
      _ViewerMediaViewportState();
}

class _ViewerMediaViewportState extends ConsumerState<ViewerMediaViewport> {
  double _scale = 1;
  double _offsetX = 0;
  double _offsetY = 0;
  int _rotationDegrees = 0;

  int? _activePointer;
  Offset? _dragStartLocal;
  Offset _dragStartOffset = Offset.zero;
  bool _dragging = false;
  Offset _doubleTapLocal = Offset.zero;

  bool _rotateHovered = false;
  bool _rotateFocused = false;

  bool get _rotateVisible => _rotateHovered || _rotateFocused;

  bool get _canLeftPan => widget.immersive || _scale > 1;

  ViewerStageSurface get _surface {
    if (widget.isVideo) {
      return widget.immersive
          ? ViewerStageSurface.videoImmersive
          : ViewerStageSurface.app;
    }
    return widget.immersive
        ? ViewerStageSurface.imageImmersive
        : ViewerStageSurface.app;
  }

  @override
  void didUpdateWidget(covariant ViewerMediaViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.assetId != widget.assetId ||
        oldWidget.imagePath != widget.imagePath ||
        oldWidget.immersive != widget.immersive ||
        oldWidget.fatal != widget.fatal) {
      _resetView(clearRotate: true);
    }
  }

  void _resetView({required bool clearRotate}) {
    _activePointer = null;
    _dragStartLocal = null;
    _dragging = false;
    _scale = 1;
    _offsetX = 0;
    _offsetY = 0;
    if (clearRotate) {
      _rotationDegrees = 0;
      _rotateHovered = false;
      _rotateFocused = false;
    }
  }

  Matrix4 _matrix() {
    final double radians = _rotationDegrees * math.pi / 180;
    final double cos = math.cos(radians) * _scale;
    final double sin = math.sin(radians) * _scale;
    return Matrix4.identity()
      ..setEntry(0, 0, cos)
      ..setEntry(0, 1, -sin)
      ..setEntry(1, 0, sin)
      ..setEntry(1, 1, cos)
      ..setEntry(0, 3, _offsetX)
      ..setEntry(1, 3, _offsetY);
  }

  void _zoomAt(Offset centered, double nextRaw, {bool clearRotation = false}) {
    final double next = clampViewerScale(nextRaw);
    if ((next - 1).abs() < 1e-6) {
      setState(() {
        _scale = 1;
        _offsetX = 0;
        _offsetY = 0;
        if (clearRotation) _rotationDegrees = 0;
      });
      return;
    }
    final double imgX = (centered.dx - _offsetX) / _scale;
    final double imgY = (centered.dy - _offsetY) / _scale;
    setState(() {
      _scale = next;
      _offsetX = centered.dx - imgX * next;
      _offsetY = centered.dy - imgY * next;
      if (clearRotation) _rotationDegrees = 0;
    });
  }

  void _handleDoubleTap(Offset localPosition, Size stageSize) {
    final Rect rect = Rect.fromLTWH(0, 0, stageSize.width, stageSize.height);
    final Offset centered = viewerPointerInStage(
      localPosition.dx,
      localPosition.dy,
      rect,
    );
    if (_scale == 1) {
      _zoomAt(centered, viewerDoubleClickZoom);
    } else {
      setState(() {
        _scale = 1;
        _offsetX = 0;
        _offsetY = 0;
      });
    }
  }

  void _handlePointerSignal(PointerSignalEvent event, Size stageSize) {
    if (event is! PointerScrollEvent) return;
    if (!HardwareKeyboard.instance.isAltPressed) return;
    final Rect rect = Rect.fromLTWH(0, 0, stageSize.width, stageSize.height);
    final Offset centered = viewerPointerInStage(
      event.localPosition.dx,
      event.localPosition.dy,
      rect,
    );
    final double factor = event.scrollDelta.dy < 0
        ? viewerWheelZoomStep
        : 1 / viewerWheelZoomStep;
    _zoomAt(centered, _scale * factor);
  }

  void _handlePointerDown(PointerDownEvent event) {
    final bool primary = event.buttons & kPrimaryButton != 0;
    final bool middle = event.buttons & kMiddleMouseButton != 0;
    if (primary) {
      if (!_canLeftPan) return;
    } else if (!middle) {
      return;
    }
    _activePointer = event.pointer;
    _dragStartLocal = event.localPosition;
    _dragStartOffset = Offset(_offsetX, _offsetY);
    setState(() => _dragging = true);
  }

  void _handlePointerMove(PointerMoveEvent event, Size stageSize) {
    if (_activePointer != event.pointer) return;
    final Offset? start = _dragStartLocal;
    if (start == null) return;
    final double dx = event.localPosition.dx - start.dx;
    final double dy = event.localPosition.dy - start.dy;
    double x = _dragStartOffset.dx + dx;
    double y = _dragStartOffset.dy + dy;
    if (widget.immersive) {
      final Offset clamped = clampViewerImmersiveOffset(
        offsetX: x,
        offsetY: y,
        scale: _scale,
        imageWidth: (widget.imageWidth ?? 0).toDouble(),
        imageHeight: (widget.imageHeight ?? 0).toDouble(),
        canvasWidth: stageSize.width,
        canvasHeight: stageSize.height,
      );
      x = clamped.dx;
      y = clamped.dy;
    }
    setState(() {
      _offsetX = x;
      _offsetY = y;
    });
  }

  void _handlePointerEnd(PointerEvent event) {
    if (_activePointer != event.pointer) return;
    _activePointer = null;
    _dragStartLocal = null;
    if (_dragging) setState(() => _dragging = false);
  }

  void _rotateClockwise() {
    setState(() {
      _rotationDegrees += 90;
      _offsetX = 0;
      _offsetY = 0;
    });
    _rotateFocused = true;
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final ViewerStageSurface surface = _surface;
    if (widget.isVideo) {
      return ViewerStageFrame(
        surface: surface,
        child: SizedBox.expand(
          child: widget.video ?? const SizedBox.shrink(),
        ),
      );
    }
    if (widget.fatal) {
      return ViewerStageFrame(
        surface: surface,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                '当前素材暂时无法显示',
                style: teaTextStyle(
                  context,
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '可能是文件损坏、路径不可用或媒体解码失败。',
                textAlign: TextAlign.center,
                style: teaTextStyle(
                  context,
                  fontSize: 13,
                  color: tea.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  TeaButton(
                    label: '重新加载当前素材',
                    onPressed: widget.onRetryCurrent,
                  ),
                  const SizedBox(width: 8),
                  TeaButton(
                    label: '返回素材库',
                    variant: TeaButtonVariant.secondary,
                    onPressed: widget.onBackToLibrary,
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final String? imagePath = widget.imagePath;
    return ViewerStageFrame(
      surface: surface,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final Size stageSize = constraints.biggest;
          return MouseRegion(
            cursor: _canLeftPan
                ? (_dragging
                      ? SystemMouseCursors.grabbing
                      : SystemMouseCursors.grab)
                : MouseCursor.defer,
            child: ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onDoubleTapDown: (TapDownDetails details) =>
                        _doubleTapLocal = details.localPosition,
                    onDoubleTap: () =>
                        _handleDoubleTap(_doubleTapLocal, stageSize),
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerSignal: (PointerSignalEvent event) =>
                          _handlePointerSignal(event, stageSize),
                      onPointerDown: _handlePointerDown,
                      onPointerMove: (PointerMoveEvent event) =>
                          _handlePointerMove(event, stageSize),
                      onPointerUp: _handlePointerEnd,
                      onPointerCancel: _handlePointerEnd,
                      child: imagePath == null
                          ? Center(
                              child: SizedBox(
                                key: const Key('viewer-image-placeholder'),
                                width: 128,
                                height: 128,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: tea.surface,
                                    borderRadius: BorderRadius.circular(
                                      tea.radiusControl,
                                    ),
                                    border: Border.all(color: tea.border),
                                  ),
                                ),
                              ),
                            )
                          : Center(
                              child: Transform(
                                key: const Key('viewer-image-transform'),
                                alignment: Alignment.center,
                                transform: _matrix(),
                                child: SizedBox.expand(
                                  child: Builder(
                                    builder: (BuildContext context) {
                                      final ViewerImageWidgetBuilder builder =
                                          ref.watch(viewerImageBuilderProvider);
                                      return builder(
                                        context: context,
                                        path: imagePath,
                                        semanticLabel: widget.fileName,
                                        fit: BoxFit.contain,
                                        onError: () =>
                                            widget.onImageError?.call(),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                  if (imagePath != null)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: MouseRegion(
                        onEnter: (_) {
                          if (!_rotateHovered) {
                            setState(() => _rotateHovered = true);
                          }
                        },
                        onExit: (_) {
                          if (_rotateHovered && !_rotateFocused) {
                            setState(() => _rotateHovered = false);
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Opacity(
                            opacity: _rotateVisible ? 1 : 0,
                            child: IgnorePointer(
                              ignoring: !_rotateVisible,
                              child: ExcludeSemantics(
                                excluding: !_rotateVisible,
                                child: Focus(
                                  canRequestFocus: false,
                                  onFocusChange: (bool focused) {
                                    if (!mounted) return;
                                    setState(() {
                                      _rotateFocused = focused;
                                      if (!focused) _rotateHovered = false;
                                    });
                                  },
                                  child: ViewerIconButton(
                                    label: '顺时针旋转',
                                    icon: Icons.rotate_right,
                                    size: 36,
                                    iconSize: 18,
                                    foreground: tea.stageImage,
                                    activeForeground: tea.stageImage,
                                    pressedBackground: tea.overlay,
                                    hoverBackground: tea.overlay,
                                    onPressed: _rotateVisible
                                        ? _rotateClockwise
                                        : null,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_scale != 1 && !widget.immersive)
                    Positioned(
                      top: 8,
                      right: 12,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: tea.overlay,
                          borderRadius: BorderRadius.circular(
                            tea.radiusControl,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          child: Text(
                            '${(_scale * 100).round()}%',
                            key: const Key('viewer-zoom-badge'),
                            style: teaTextStyle(
                              context,
                              fontSize: 12,
                              color: tea.stageImage,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}