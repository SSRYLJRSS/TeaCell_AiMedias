import 'package:material_ui/material_ui.dart' show Offset, Rect;

/// 查看器坐标契约（对应旧 `viewportMath.ts`）：唯一的指针→舞台坐标换算。
///
/// - 只接收视口坐标与舞台矩形；
/// - rect 缺失、宽高非正、坐标非有限时安全返回中心 (0,0)；
/// - 平移约束在沉浸模式保证图像至少保留 [viewerImmersiveEdgeMargin] 像素边。

const double viewerZoomMin = 0.2;
const double viewerZoomMax = 8;
const double viewerDoubleClickZoom = 2;
const double viewerWheelZoomStep = 1.15;
const double viewerImmersiveEdgeMargin = 48;

/// 缩放钳制：非有限输入回退 1x，范围 [viewerZoomMin, viewerZoomMax]。
double clampViewerScale(double next) {
  if (!next.isFinite) return 1;
  if (next < viewerZoomMin) return viewerZoomMin;
  if (next > viewerZoomMax) return viewerZoomMax;
  return next;
}

/// 把视口坐标换算为以舞台中心为原点的坐标。
Offset viewerPointerInStage(double clientX, double clientY, Rect? rect) {
  if (rect == null) return Offset.zero;
  if (!clientX.isFinite || !clientY.isFinite) return Offset.zero;
  if (!rect.width.isFinite ||
      !rect.height.isFinite ||
      rect.width <= 0 ||
      rect.height <= 0) {
    return Offset.zero;
  }
  return Offset(
    clientX - (rect.left + rect.width / 2),
    clientY - (rect.top + rect.height / 2),
  );
}

/// 沉浸模式的平移约束：把 offset 钳制在「图像至少保留 margin 像素在画布内」的范围。
///
/// 任一尺寸未知/非正/非有限时原样返回（图片加载前或尺寸缺失的安全兜底）。
Offset clampViewerImmersiveOffset({
  required double offsetX,
  required double offsetY,
  required double scale,
  required double imageWidth,
  required double imageHeight,
  required double canvasWidth,
  required double canvasHeight,
  double margin = viewerImmersiveEdgeMargin,
}) {
  if (!offsetX.isFinite || !offsetY.isFinite) {
    return Offset(offsetX, offsetY);
  }
  if (!scale.isFinite || scale <= 0) return Offset(offsetX, offsetY);
  if (!imageWidth.isFinite ||
      !imageHeight.isFinite ||
      imageWidth <= 0 ||
      imageHeight <= 0 ||
      !canvasWidth.isFinite ||
      !canvasHeight.isFinite ||
      canvasWidth <= 0 ||
      canvasHeight <= 0) {
    return Offset(offsetX, offsetY);
  }
  final double halfW = imageWidth * scale / 2;
  final double halfH = imageHeight * scale / 2;
  final double minX = margin - halfW;
  final double maxX = canvasWidth / 2 + halfW - margin;
  final double minY = margin - halfH;
  final double maxY = canvasHeight / 2 + halfH - margin;
  return Offset(
    offsetX < minX ? minX : (offsetX > maxX ? maxX : offsetX),
    offsetY < minY ? minY : (offsetY > maxY ? maxY : offsetY),
  );
}
