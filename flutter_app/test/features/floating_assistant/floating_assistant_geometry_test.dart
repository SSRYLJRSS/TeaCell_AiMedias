import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Rect, Size;
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs.dart';
import 'package:teacell_ai_media_manager/features/floating_assistant/floating_assistant.dart';

FloatingAssistantGeometry _geometry(
  double width,
  double height, {
  double titleBarHeight = kFloatingAssistantTitleBarHeight,
  double bottomBarHeight = kFloatingAssistantBottomBarHeight,
}) {
  return FloatingAssistantGeometry(
    viewportWidth: width,
    viewportHeight: height,
    titleBarHeight: titleBarHeight,
    bottomBarHeight: bottomBarHeight,
  );
}

void main() {
  group('FloatingAssistantGeometry 默认位置与边界', () {
    test('默认停在左下（顶栏之下、底栏之上），尺寸为 48×48', () {
      for (final Size size in <Size>[
        const Size(960, 640),
        const Size(1366, 768),
      ]) {
        final FloatingAssistantGeometry geometry = _geometry(
          size.width,
          size.height,
        );
        final FloatingAssistantPlacement placement = geometry.resolve(
          FloatingAssistantPos.initial,
        );
        expect(placement.x, 16);
        expect(
          placement.y,
          size.height -
              kFloatingAssistantBottomBarHeight -
              FloatingAssistantPos.logoSize -
              FloatingAssistantPos.edgeMargin,
        );
        final Rect rect = geometry.logoRect(placement);
        expect(rect.size, const Size(48, 48));
        expect(rect.left, 16);
        expect(
          rect.bottom,
          size.height - kFloatingAssistantBottomBarHeight - 16,
        );
        expect(rect.top, greaterThan(kFloatingAssistantTitleBarHeight + 16));
        expect(geometry.containsLogo(placement), isTrue);
      }
    });

    test('960×640 与 1366×768 下越界位置被夹紧且不压顶栏/底栏', () {
      final List<FloatingAssistantPos> positions = <FloatingAssistantPos>[
        const FloatingAssistantPos(x: -500, bottomGap: -200),
        const FloatingAssistantPos(x: 99999, bottomGap: 99999),
        const FloatingAssistantPos(x: 0, bottomGap: 0),
        const FloatingAssistantPos(
          x: double.nan,
          bottomGap: double.infinity,
        ),
      ];
      for (final Size size in <Size>[
        const Size(960, 640),
        const Size(1366, 768),
      ]) {
        final FloatingAssistantGeometry geometry = _geometry(
          size.width,
          size.height,
        );
        for (final FloatingAssistantPos position in positions) {
          final FloatingAssistantPlacement placement = geometry.resolve(
            position,
          );
          expect(placement.x.isFinite, isTrue);
          expect(placement.y.isFinite, isTrue);
          expect(placement.x, greaterThanOrEqualTo(16));
          expect(
            placement.x,
            lessThanOrEqualTo(size.width - 48 - 16),
          );
          expect(
            placement.y,
            greaterThanOrEqualTo(
              kFloatingAssistantTitleBarHeight + 16,
            ),
          );
          expect(
            placement.y,
            lessThanOrEqualTo(
              size.height -
                  kFloatingAssistantBottomBarHeight -
                  48 -
                  16,
            ),
          );
          expect(geometry.containsLogo(placement), isTrue);
          final FloatingAssistantPos clamped = geometry.clampPosition(
            position,
          );
          final FloatingAssistantPlacement reparsed = geometry.resolve(
            clamped,
          );
          expect(reparsed.x, placement.x);
          expect(reparsed.y, placement.y);
          expect(reparsed.wasClamped, isFalse);
        }
      }
    });

    test('positionFromAbsolute 夹紧并换算 bottomGap', () {
      final FloatingAssistantGeometry geometry = _geometry(960, 640);
      final FloatingAssistantPos bottomRight = geometry.positionFromAbsolute(
        9999,
        9999,
      );
      expect(bottomRight.x, 960 - 48 - 16);
      expect(bottomRight.bottomGap, 16);

      final FloatingAssistantPos topLeft = geometry.positionFromAbsolute(
        -100,
        -100,
      );
      expect(topLeft.x, 16);
      final FloatingAssistantPlacement placement = geometry.resolve(topLeft);
      expect(placement.y, 44 + 16);
      expect(
        placement.bottomGap,
        640 - 50 - (60 + 48),
      );
    });
  });

  group('FloatingAssistantGeometry 面板矩形', () {
    test('960×640 与 1366×768 下贴邻入口且不越过顶栏/底栏', () {
      for (final Size size in <Size>[
        const Size(960, 640),
        const Size(1366, 768),
      ]) {
        final FloatingAssistantGeometry geometry = _geometry(
          size.width,
          size.height,
        );
        for (final FloatingAssistantPos position in <FloatingAssistantPos>[
          FloatingAssistantPos(
            x: 16,
            bottomGap:
                size.height -
                kFloatingAssistantBottomBarHeight -
                48 -
                16,
          ),
          FloatingAssistantPos(
            x: size.width - 48 - 16,
            bottomGap: 16,
          ),
          const FloatingAssistantPos(
            x: 16,
            bottomGap: 200,
          ),
          FloatingAssistantPos(
            x: size.width - 48 - 16,
            bottomGap: 300,
          ),
        ]) {
          final FloatingAssistantPlacement placement = geometry.resolve(
            position,
          );
          final Rect logo = geometry.logoRect(placement);
          final Rect panel = geometry.panelRect(placement);
          expect(panel.width, lessThanOrEqualTo(380));
          expect(panel.height, lessThanOrEqualTo(420));
          expect(panel.width, greaterThanOrEqualTo(120));
          expect(panel.height, greaterThanOrEqualTo(120));
          expect(panel.left, greaterThanOrEqualTo(16));
          expect(panel.right, lessThanOrEqualTo(size.width - 16));
          expect(
            panel.top,
            greaterThanOrEqualTo(kFloatingAssistantTitleBarHeight + 16),
          );
          expect(
            panel.bottom,
            lessThanOrEqualTo(
              size.height - kFloatingAssistantBottomBarHeight - 16,
            ),
          );
          // 左侧入口面板在其右方；右侧入口面板在其左方，间距 12。
          if (logo.center.dx <= size.width / 2) {
            expect(panel.left, greaterThanOrEqualTo(logo.right + 12 - 0.01));
          } else {
            expect(panel.right, lessThanOrEqualTo(logo.left - 12 + 0.01));
          }
        }
      }
    });

    test('极小窗口下面板尺寸受可用宽高约束且不越出窗口', () {
      final FloatingAssistantGeometry geometry = _geometry(280, 200);
      final FloatingAssistantPlacement placement = geometry.resolve(
        FloatingAssistantPos.initial,
      );
      final Rect panel = geometry.panelRect(placement);
      expect(panel.left, greaterThanOrEqualTo(16));
      expect(panel.right, lessThanOrEqualTo(280 - 16));
      expect(panel.top, greaterThanOrEqualTo(0));
      expect(panel.bottom, lessThanOrEqualTo(200));
      expect(panel.width, lessThanOrEqualTo(280 - 32));
    });
  });

  group('FloatingAssistantGeometry 吸附', () {
    test('横向恒吸最近左/右边缘，纵向靠近顶/底才吸边', () {
      final FloatingAssistantGeometry geometry = _geometry(960, 640);
      expect(geometry.minLogoY, 60);
      expect(geometry.maxLogoY, 640 - 50 - 48 - 16);

      final FloatingAssistantPos leftTop = geometry.snapPosition(
        FloatingAssistantPos.initial,
      );
      // 默认左下：x 贴左，y 已贴底（gap=16）。
      expect(leftTop.x, 16);
      expect(leftTop.bottomGap, 16);

      // 靠近顶部：吸顶。
      final FloatingAssistantPos nearTop = geometry.snapPosition(
        geometry.positionFromAbsolute(40, 80),
      );
      expect(nearTop.x, 16);
      expect(nearTop.bottomGap, 640 - 50 - (60 + 48));

      // 右侧且靠近底部：吸右吸底。
      final FloatingAssistantPos nearBottomRight = geometry.snapPosition(
        geometry.positionFromAbsolute(920, 520),
      );
      expect(nearBottomRight.x, 960 - 48 - 16);
      expect(nearBottomRight.bottomGap, 16);

      // 纵向在中间：不吸顶/底，保留原 y。
      final FloatingAssistantPos middle = geometry.snapPosition(
        geometry.positionFromAbsolute(500, 300),
      );
      expect(middle.x, 960 - 48 - 16);
      final FloatingAssistantPlacement middlePlacement = geometry.resolve(
        middle,
      );
      expect(middlePlacement.y, 300);

      // 靠近左边缘但在中间高度：吸左，保留 y。
      final FloatingAssistantPos nearLeftMid = geometry.snapPosition(
        geometry.positionFromAbsolute(100, 300),
      );
      expect(nearLeftMid.x, 16);
      expect(geometry.resolve(nearLeftMid).y, 300);
    });
  });
}
