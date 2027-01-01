import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_color.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_models.dart';

import 'support.dart';

void main() {
  group('RGB → HSV 与色板映射', () {
    test('rgbToHsv 计算红绿蓝与橙色、灰色、黑色', () {
      final ({double hue, double sat, double lum}) red = rgbToHsv(255, 0, 0);
      expect(red.hue, 0);
      expect(red.sat, 100);
      expect(red.lum, 100);
      final ({double hue, double sat, double lum}) green = rgbToHsv(0, 255, 0);
      expect(green.hue, 120);
      final ({double hue, double sat, double lum}) blue = rgbToHsv(0, 0, 255);
      expect(blue.hue, 240);
      final ({double hue, double sat, double lum}) orange = rgbToHsv(
        255,
        128,
        0,
      );
      expect(orange.hue, 30);
      expect(orange.sat, 100);
      expect(orange.lum, 100);
      final ({double hue, double sat, double lum}) gray = rgbToHsv(
        128,
        128,
        128,
      );
      expect(gray.hue, 0);
      expect(gray.sat, 0);
      expect(gray.lum, 50);
      final ({double hue, double sat, double lum}) black = rgbToHsv(0, 0, 0);
      expect(black.hue, 0);
      expect(black.sat, 0);
      expect(black.lum, 0);
    });

    test('segmentsFromPalette 现场推导 HSV 并补全空 hex', () {
      final List<ColorStripSegment> segments = segmentsFromPalette(
        <LibraryPaletteSegment>[
          buildSegment(255, 0, 0, ratio: 0.6, hex: ''),
          buildSegment(0, 0, 255, ratio: 0.4, hex: '#0000ff'),
        ],
      );
      expect(segments.length, 2);
      expect(segments[0].hex, '#ff0000');
      expect(segments[0].hue, 0);
      expect(segments[0].sat, 100);
      expect(segments[0].lum, 100);
      expect(segments[0].ratio, 0.6);
      expect(segments[1].hex, '#0000ff');
      expect(segments[1].hue, 240);
      expect(segmentsFromPalette(const <LibraryPaletteSegment>[]), isEmpty);
    });
  });

  group('色板归一化与段宽', () {
    const ColorStripSegment red = ColorStripSegment(
      hex: '#ff0000',
      ratio: 0.25,
      hue: 0,
      sat: 100,
      lum: 100,
    );

    test('非法 ratio 清零、超界夹断', () {
      final List<ColorStripSegment> normalized = normalizeSegments(
        <ColorStripSegment>[
          ColorStripSegment(
            hex: red.hex,
            ratio: -1,
            hue: red.hue,
            sat: red.sat,
            lum: red.lum,
          ),
          ColorStripSegment(
            hex: red.hex,
            ratio: double.nan,
            hue: red.hue,
            sat: red.sat,
            lum: red.lum,
          ),
          const ColorStripSegment(
            hex: '#0000ff',
            ratio: 2,
            hue: 240,
            sat: 100,
            lum: 100,
          ),
        ],
      );
      expect(normalized[0].ratio, 0);
      expect(normalized[1].ratio, 0);
      expect(normalized[2].ratio, 1);
    });

    test('总和为 0 时回退等宽，空列表保持空', () {
      final List<ColorStripSegment> equal = normalizeSegments(
        <ColorStripSegment>[
          ColorStripSegment(hex: red.hex, ratio: 0, hue: 0, sat: 100, lum: 100),
          const ColorStripSegment(
            hex: '#00ff00',
            ratio: 0,
            hue: 120,
            sat: 100,
            lum: 100,
          ),
        ],
      );
      expect(equal[0].ratio, 0.5);
      expect(equal[1].ratio, 0.5);
      expect(normalizeSegments(const <ColorStripSegment>[]), isEmpty);
    });

    test('segmentWidth 按 ratio 归一化或等宽模式计算', () {
      final List<ColorStripSegment> segments = <ColorStripSegment>[
        const ColorStripSegment(
          hex: '#ff0000',
          ratio: 0.25,
          hue: 0,
          sat: 100,
          lum: 100,
        ),
        const ColorStripSegment(
          hex: '#0000ff',
          ratio: 0.75,
          hue: 240,
          sat: 100,
          lum: 100,
        ),
      ];
      expect(segmentWidth(segments, 0, ColorStripMode.ratio), 25);
      expect(segmentWidth(segments, 1, ColorStripMode.ratio), 75);
      expect(segmentWidth(segments, 0, ColorStripMode.equal), 50);
      expect(segmentWidth(segments, 1, ColorStripMode.equal), 50);
      expect(segmentWidth(segments, -1, ColorStripMode.ratio), 0);
      expect(segmentWidth(segments, 2, ColorStripMode.ratio), 0);
      expect(
        segmentWidth(const <ColorStripSegment>[], 0, ColorStripMode.ratio),
        0,
      );
    });
  });

  group('色名、hex、文件大小与时长格式化', () {
    test('低饱和按亮度给出黑到白的中文名', () {
      expect(colorNameZh(0, 0, 5), '黑');
      expect(colorNameZh(0, 0, 30), '深灰');
      expect(colorNameZh(0, 0, 50), '灰');
      expect(colorNameZh(0, 0, 70), '浅灰');
      expect(colorNameZh(0, 0, 95), '白');
      expect(colorNameZh(0, 5, 50), '灰');
    });

    test('高饱和按色相区间与明度加前缀', () {
      expect(colorNameZh(10, 80, 50), '红');
      expect(colorNameZh(30, 80, 50), '橙');
      expect(colorNameZh(60, 80, 50), '黄');
      expect(colorNameZh(120, 80, 50), '绿');
      expect(colorNameZh(340, 80, 50), '品红');
      expect(colorNameZh(350, 80, 50), '玫红');
      expect(colorNameZh(30, 80, 10), '深橙');
      expect(colorNameZh(30, 80, 90), '浅橙');
      expect(colorNameZh(400, 80, 50), '橙');
    });

    test('colorFromHex 支持 #RGB / #RGBA / #RRGGBB / #RRGGBBAA', () {
      expect(colorFromHex('#F80'), const Color(0xFFFF8800));
      expect(colorFromHex('#F80A'), const Color(0xAAFF8800));
      expect(colorFromHex('#ff8800'), const Color(0xFFFF8800));
      expect(colorFromHex('#11223344'), const Color(0x44112233));
      expect(colorFromHex('#abcd'), const Color(0xDDAABBCC));
    });

    test('colorFromHex 拒绝非法输入', () {
      expect(colorFromHex(''), isNull);
      expect(colorFromHex('ff8800'), isNull);
      expect(colorFromHex('#12'), isNull);
      expect(colorFromHex('#12345'), isNull);
      expect(colorFromHex('#1234567'), isNull);
      expect(colorFromHex('#GGGGGG'), isNull);
      expect(colorFromHex('red'), isNull);
      expect(isSafeColorHex('#A1b2C3'), isTrue);
    });

    test('formatFileSize 覆盖 KB / MB / GB 档位', () {
      expect(formatFileSize(0), '0 KB');
      expect(formatFileSize(1024), '1 KB');
      expect(formatFileSize(1536), '2 KB');
      expect(formatFileSize(1024 * 1024), '1.0 MB');
      expect(formatFileSize(1572864), '1.5 MB');
      expect(formatFileSize(1 << 30), '1.0 GB');
      expect(formatFileSize(3 * (1 << 30)), '3.0 GB');
    });

    test('formatDuration 覆盖秒 / 分 / 小时', () {
      expect(formatDuration(0), '0:00');
      expect(formatDuration(9000), '0:09');
      expect(formatDuration(61000), '1:01');
      expect(formatDuration(600000), '10:00');
      expect(formatDuration(3600000), '1:00:00');
      expect(formatDuration(3661000), '1:01:01');
    });
  });

  group('ColorStripConfig', () {
    test('默认启用且影棚网格显示，档位高度映射', () {
      const ColorStripConfig config = ColorStripConfig();
      expect(config.enabled, isTrue);
      expect(config.showInLibraryGrid, isTrue);
      expect(config.height, ColorStripHeight.normal);
      expect(config.mode, ColorStripMode.ratio);
      expect(config.count, 8);
      expect(config.visibleInGrid, isTrue);
      expect(config.gridSlotHeight, 10);
      expect(ColorStripHeight.thin.px, 6);
      expect(ColorStripHeight.thick.px, 16);
    });

    test('关闭或仅查看器显示时网格占位为 0', () {
      const ColorStripConfig off = ColorStripConfig(enabled: false);
      expect(off.visibleInGrid, isFalse);
      expect(off.gridSlotHeight, 0);
      const ColorStripConfig viewerOnly = ColorStripConfig(
        showInLibraryGrid: false,
      );
      expect(viewerOnly.visibleInGrid, isFalse);
      expect(viewerOnly.gridSlotHeight, 0);
      final ColorStripConfig copy = viewerOnly.copyWith(
        showInLibraryGrid: true,
        height: ColorStripHeight.thick,
        mode: ColorStripMode.equal,
        count: 4,
      );
      expect(copy.visibleInGrid, isTrue);
      expect(copy.gridSlotHeight, 16);
      expect(copy.mode, ColorStripMode.equal);
      expect(copy.count, 4);
    });
  });

  group('ColorStrip 组件', () {
    testWidgets('渲染分段并只有主色段响应点击搜索', (tester) async {
      final SemanticsHandle semantics = tester.ensureSemantics();
      final List<ColorStripSegment> tapped = <ColorStripSegment>[];
      await tester.pumpWidget(
        teaTestWrapper(
          Center(
            child: SizedBox(
              width: 240,
              child: ColorStrip(
                palette: const <ColorStripSegment>[
                  ColorStripSegment(
                    hex: '#ff0000',
                    ratio: 0.5,
                    hue: 0,
                    sat: 100,
                    lum: 100,
                  ),
                  ColorStripSegment(
                    hex: '#0000ff',
                    ratio: 0.5,
                    hue: 240,
                    sat: 100,
                    lum: 100,
                  ),
                ],
                dominantKey: const ValueKey<String>('dominant'),
                onSearchDominant: tapped.add,
              ),
            ),
          ),
        ),
      );
      expect(find.bySemanticsLabel(RegExp('主色')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('搜索浅红系素材')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('搜索浅蓝系素材')), findsNothing);
      await tester.tap(find.byKey(const ValueKey<String>('dominant')));
      expect(tapped.length, 1);
      expect(tapped.single.hex, '#ff0000');
      expect(tapped.single.hue, 0);
      semantics.dispose();
    });

    testWidgets('键盘焦点激活主色段搜索', (tester) async {
      final List<ColorStripSegment> tapped = <ColorStripSegment>[];
      await tester.pumpWidget(
        teaTestWrapper(
          Center(
            child: SizedBox(
              width: 240,
              child: ColorStrip(
                palette: const <ColorStripSegment>[
                  ColorStripSegment(
                    hex: '#ff0000',
                    ratio: 1,
                    hue: 0,
                    sat: 100,
                    lum: 100,
                  ),
                ],
                dominantKey: const ValueKey<String>('dominant'),
                onSearchDominant: tapped.add,
              ),
            ),
          ),
        ),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(tapped.length, 1);
    });

    testWidgets('空色板不占位；无回调时主色段不可点击', (tester) async {
      final SemanticsHandle semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        teaTestWrapper(
          const Column(
            children: <Widget>[
              ColorStrip(palette: <ColorStripSegment>[]),
              SizedBox(
                width: 200,
                child: ColorStrip(
                  palette: <ColorStripSegment>[
                    ColorStripSegment(
                      hex: '#ff0000',
                      ratio: 1,
                      hue: 0,
                      sat: 100,
                      lum: 100,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      expect(find.byTooltip('搜索浅红系素材'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('主色')), findsOneWidget);
      semantics.dispose();
    });
  });
}
