import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Offset, Rect;
import 'package:teacell_ai_media_manager/features/viewer/viewport_math.dart';

void main() {
  group('clampViewerScale', () {
    test('范围 0.2–8 内原样返回', () {
      expect(clampViewerScale(1), 1);
      expect(clampViewerScale(0.2), 0.2);
      expect(clampViewerScale(8), 8);
      expect(clampViewerScale(2.3), closeTo(2.3, 1e-9));
    });

    test('下溢与上溢钳制到边界', () {
      expect(clampViewerScale(0.01), viewerZoomMin);
      expect(clampViewerScale(100), viewerZoomMax);
      expect(clampViewerScale(0), viewerZoomMin);
      expect(clampViewerScale(-3), viewerZoomMin);
    });

    test('NaN 与无穷回退 1x', () {
      expect(clampViewerScale(double.nan), 1);
      expect(clampViewerScale(double.infinity), 1);
      expect(clampViewerScale(double.negativeInfinity), 1);
    });
  });

  group('viewerPointerInStage', () {
    test('rect 缺失或宽高非正返回原点', () {
      expect(viewerPointerInStage(10, 20, null), Offset.zero);
      expect(viewerPointerInStage(10, 20, Rect.zero), Offset.zero);
      expect(
        viewerPointerInStage(10, 20, const Rect.fromLTWH(0, 0, -10, 10)),
        Offset.zero,
      );
      expect(
        viewerPointerInStage(10, 20, const Rect.fromLTWH(0, 0, 10, 0)),
        Offset.zero,
      );
    });

    test('非有限坐标返回原点', () {
      const Rect rect = Rect.fromLTWH(0, 0, 800, 600);
      expect(viewerPointerInStage(double.nan, 20, rect), Offset.zero);
      expect(viewerPointerInStage(10, double.infinity, rect), Offset.zero);
      expect(
        viewerPointerInStage(
          10,
          20,
          const Rect.fromLTWH(0, 0, double.infinity, 600),
        ),
        Offset.zero,
      );
    });

    test('以舞台中心为原点换算', () {
      const Rect rect = Rect.fromLTWH(100, 50, 800, 600);
      // 中心 = (500, 350)
      expect(viewerPointerInStage(500, 350, rect), Offset.zero);
      expect(viewerPointerInStage(600, 400, rect), const Offset(100, 50));
      expect(viewerPointerInStage(420, 310, rect), const Offset(-80, -40));
    });
  });

  group('clampViewerImmersiveOffset', () {
    double clampX(double x) => clampViewerImmersiveOffset(
      offsetX: x,
      offsetY: 0,
      scale: 1,
      imageWidth: 1000,
      imageHeight: 800,
      canvasWidth: 800,
      canvasHeight: 600,
    ).dx;

    test('越界偏移被钳制到保留 48px 图像边', () {
      // halfW = 500 → minX = 48 - 500 = -452；maxX = 400 + 500 - 48 = 852
      expect(clampX(-5000), -452);
      expect(clampX(5000), 852);
    });

    test('边界内偏移原样返回', () {
      expect(clampX(-452), -452);
      expect(clampX(852), 852);
      expect(clampX(123), 123);
    });

    test('纵轴同样钳制', () {
      // halfH = 400 → minY = 48 - 400 = -352；maxY = 300 + 400 - 48 = 652
      final Offset low = clampViewerImmersiveOffset(
        offsetX: 0,
        offsetY: -900,
        scale: 1,
        imageWidth: 1000,
        imageHeight: 800,
        canvasWidth: 800,
        canvasHeight: 600,
      );
      final Offset high = clampViewerImmersiveOffset(
        offsetX: 0,
        offsetY: 900,
        scale: 1,
        imageWidth: 1000,
        imageHeight: 800,
        canvasWidth: 800,
        canvasHeight: 600,
      );
      expect(low.dy, -352);
      expect(high.dy, 652);
    });

    test('缩放放大后的可移动范围随之增大', () {
      // scale 2: halfW = 1000 → minX = 48 - 1000 = -952；maxX = 400 + 1000 - 48 = 1352
      final Offset clamped = clampViewerImmersiveOffset(
        offsetX: -2000,
        offsetY: 0,
        scale: 2,
        imageWidth: 1000,
        imageHeight: 800,
        canvasWidth: 800,
        canvasHeight: 600,
      );
      expect(clamped.dx, -952);
    });

    test('自定义 margin 生效', () {
      final Offset clamped = clampViewerImmersiveOffset(
        offsetX: -9999,
        offsetY: 0,
        scale: 1,
        imageWidth: 1000,
        imageHeight: 800,
        canvasWidth: 800,
        canvasHeight: 600,
        margin: 10,
      );
      expect(clamped.dx, -490);
    });

    test('尺寸未知 / 非正 / 非有限时原样返回', () {
      Offset raw({
        double scale = 1,
        double imageWidth = 1000,
        double imageHeight = 800,
        double canvasWidth = 800,
        double canvasHeight = 600,
        double offsetX = -9999,
      }) => clampViewerImmersiveOffset(
        offsetX: offsetX,
        offsetY: 17,
        scale: scale,
        imageWidth: imageWidth,
        imageHeight: imageHeight,
        canvasWidth: canvasWidth,
        canvasHeight: canvasHeight,
      );

      expect(raw(imageWidth: 0), const Offset(-9999, 17));
      expect(raw(imageHeight: -1), const Offset(-9999, 17));
      expect(raw(canvasWidth: 0), const Offset(-9999, 17));
      expect(raw(canvasHeight: double.nan), const Offset(-9999, 17));
      expect(raw(imageWidth: double.infinity), const Offset(-9999, 17));
      expect(raw(scale: 0), const Offset(-9999, 17));
      expect(raw(scale: double.nan), const Offset(-9999, 17));
    });

    test('非有限 offset 原样返回', () {
      final Offset clamped = clampViewerImmersiveOffset(
        offsetX: double.nan,
        offsetY: 10,
        scale: 1,
        imageWidth: 1000,
        imageHeight: 800,
        canvasWidth: 800,
        canvasHeight: 600,
      );
      expect(clamped.dx.isNaN, isTrue);
      expect(clamped.dy, 10);
    });
  });
}
