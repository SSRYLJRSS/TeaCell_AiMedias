import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs.dart';

/// 窗口壳层固定占用：顶栏 44px、底栏 50px（与 `TeaTitleBar` / `TeaBottomBar` 一致）。
const double kFloatingAssistantTitleBarHeight = 44;
const double kFloatingAssistantBottomBarHeight = 50;

/// 面板与入口之间的间距，以及面板的最大尺寸。
const double kFloatingAssistantPanelGap = 12;
const double kFloatingAssistantPanelMaxWidth = 380;
const double kFloatingAssistantPanelMaxHeight = 420;

/// 纵向接近顶/底边多少像素时吸附到对应边缘。
const double kFloatingAssistantVerticalSnapThreshold = 48;

/// 极小窗口下仍保留的最小面板尺寸。
const double kFloatingAssistantPanelMinSize = 120;

/// 悬浮入口与面板的几何计算（纯布局，不触碰主题、平台或桥接）。
///
/// 入口始终落在顶栏之下、底栏之上并保留 [FloatingAssistantPos.edgeMargin]
/// 的安全边距；持久化使用 `FloatingAssistantPos(x, bottomGap)`。
@immutable
class FloatingAssistantGeometry {
  const FloatingAssistantGeometry({
    required this.viewportWidth,
    required this.viewportHeight,
    this.titleBarHeight = kFloatingAssistantTitleBarHeight,
    this.bottomBarHeight = kFloatingAssistantBottomBarHeight,
  });

  final double viewportWidth;
  final double viewportHeight;
  final double titleBarHeight;
  final double bottomBarHeight;

  static const double logoSize = FloatingAssistantPos.logoSize;
  static const double edgeMargin = FloatingAssistantPos.edgeMargin;

  double get _safeWidth =>
      viewportWidth.isFinite ? math.max(0.0, viewportWidth) : 0.0;
  double get _safeHeight =>
      viewportHeight.isFinite ? math.max(0.0, viewportHeight) : 0.0;

  /// 可落位区域底边：底栏上边缘。
  double get usableBottomY =>
      math.max(0.0, _safeHeight - math.max(0.0, bottomBarHeight));

  double get minLogoX => edgeMargin;

  double get maxLogoX =>
      math.max(edgeMargin, _safeWidth - logoSize - edgeMargin);

  /// 顶栏之下的最小 y（窗口极矮时退让到可用范围）。
  double get maxLogoY =>
      math.max(0.0, usableBottomY - logoSize - edgeMargin);

  double get minLogoY =>
      math.min(math.max(0.0, math.max(0.0, titleBarHeight) + edgeMargin), maxLogoY);

  /// 解析并夹紧持久化位置，返回绝对像素坐标与夹紧后的 bottomGap。
  FloatingAssistantPlacement resolve(FloatingAssistantPos position) {
    final double rawX = position.x.isFinite ? position.x : edgeMargin;
    final double rawGap = position.bottomGap.isFinite
        ? position.bottomGap
        : FloatingAssistantPos.defaultBottomGap;
    final double rawY = usableBottomY - logoSize - rawGap;
    final double x = rawX.clamp(minLogoX, maxLogoX).toDouble();
    final double y = rawY.clamp(minLogoY, maxLogoY).toDouble();
    final double gap = math.max(0.0, usableBottomY - (y + logoSize));
    return FloatingAssistantPlacement(
      x: x,
      y: y,
      bottomGap: gap,
      wasClamped: x != position.x || y != rawY,
    );
  }

  /// 把任意绝对左/上坐标转为夹紧后的持久化位置。
  FloatingAssistantPos positionFromAbsolute(double x, double y) {
    final double clampedX = (x.isFinite ? x : edgeMargin)
        .clamp(minLogoX, maxLogoX)
        .toDouble();
    final double clampedY = (y.isFinite ? y : maxLogoY)
        .clamp(minLogoY, maxLogoY)
        .toDouble();
    final double gap = math.max(0.0, usableBottomY - (clampedY + logoSize));
    return FloatingAssistantPos(x: clampedX, bottomGap: gap);
  }

  /// 夹紧到当前可落位区域。
  FloatingAssistantPos clampPosition(FloatingAssistantPos position) {
    final FloatingAssistantPlacement placement = resolve(position);
    return FloatingAssistantPos(x: placement.x, bottomGap: placement.bottomGap);
  }

  /// 松手吸附：横向恒吸最近左/右边缘；纵向在阈值内吸顶/底，否则保持。
  FloatingAssistantPos snapPosition(FloatingAssistantPos position) {
    final FloatingAssistantPlacement placement = resolve(position);
    final double snappedX =
        placement.x - minLogoX <= maxLogoX - placement.x ? minLogoX : maxLogoX;
    double snappedY = placement.y;
    if (placement.y - minLogoY <= kFloatingAssistantVerticalSnapThreshold) {
      snappedY = minLogoY;
    } else if (maxLogoY - placement.y <=
        kFloatingAssistantVerticalSnapThreshold) {
      snappedY = maxLogoY;
    }
    return positionFromAbsolute(snappedX, snappedY);
  }

  /// 入口的 48×48 矩形。
  Rect logoRect(FloatingAssistantPlacement placement) {
    return Rect.fromLTWH(placement.x, placement.y, logoSize, logoSize);
  }

  /// 面板矩形：紧邻入口朝向屏幕内侧，且始终在顶栏下、底栏上。
  Rect panelRect(FloatingAssistantPlacement anchor) {
    final double availableWidth = math.max(
      kFloatingAssistantPanelMinSize,
      _safeWidth - edgeMargin * 2,
    );
    final double availableHeight = math.max(
      kFloatingAssistantPanelMinSize,
      usableBottomY - math.max(0.0, titleBarHeight) - edgeMargin * 2,
    );
    final double panelWidth = math.min(
      kFloatingAssistantPanelMaxWidth,
      availableWidth,
    );
    final double panelHeight = math.min(
      kFloatingAssistantPanelMaxHeight,
      availableHeight,
    );
    final bool onRight = anchor.x + logoSize / 2 > _safeWidth / 2;
    final double rawX = onRight
        ? anchor.x - panelWidth - kFloatingAssistantPanelGap
        : anchor.x + logoSize + kFloatingAssistantPanelGap;
    const double minX = edgeMargin;
    final double maxX = math.max(
      minX,
      _safeWidth - panelWidth - edgeMargin,
    );
    final double x = rawX.clamp(minX, maxX).toDouble();
    final double minY = math.min(
      math.max(0.0, titleBarHeight) + edgeMargin,
      math.max(0.0, _safeHeight - panelHeight - edgeMargin),
    );
    final double maxY = math.max(
      minY,
      usableBottomY - panelHeight - edgeMargin,
    );
    final double rawY = anchor.y - panelHeight + logoSize;
    final double y = rawY.clamp(minY, maxY).toDouble();
    return Rect.fromLTWH(x, y, panelWidth, panelHeight);
  }

  /// 面板是否完整落在顶栏之下、底栏之上（供几何测试断言）。
  bool containsLogo(FloatingAssistantPlacement placement) {
    final Rect rect = logoRect(placement);
    return rect.left >= edgeMargin - 0.01 &&
        rect.right <= _safeWidth - edgeMargin + 0.01 &&
        rect.top >= titleBarHeight + edgeMargin - 0.01 &&
        rect.bottom <= usableBottomY - edgeMargin + 0.01;
  }
}
