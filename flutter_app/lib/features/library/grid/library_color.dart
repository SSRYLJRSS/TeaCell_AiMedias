import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_models.dart';

enum ColorStripHeight {
  thin(6),
  normal(10),
  thick(16);

  const ColorStripHeight(this.px);

  final double px;
}

enum ColorStripMode { ratio, equal }

/// 色条运行时归一化后的分段（`hue/sat/lum` 由 RGB 现场推导）。
@immutable
class ColorStripSegment {
  const ColorStripSegment({
    required this.hex,
    required this.ratio,
    required this.hue,
    required this.sat,
    required this.lum,
  });

  final String hex;
  final double ratio;
  final double hue;
  final double sat;
  final double lum;
}

@immutable
class ColorStripConfig {
  const ColorStripConfig({
    this.enabled = true,
    this.showInLibraryGrid = true,
    this.height = ColorStripHeight.normal,
    this.mode = ColorStripMode.ratio,
    this.count = 8,
  });

  final bool enabled;
  final bool showInLibraryGrid;
  final ColorStripHeight height;
  final ColorStripMode mode;
  final int count;

  bool get visibleInGrid => enabled && showInLibraryGrid;
  double get gridSlotHeight => visibleInGrid ? height.px : 0;

  ColorStripConfig copyWith({
    bool? enabled,
    bool? showInLibraryGrid,
    ColorStripHeight? height,
    ColorStripMode? mode,
    int? count,
  }) {
    return ColorStripConfig(
      enabled: enabled ?? this.enabled,
      showInLibraryGrid: showInLibraryGrid ?? this.showInLibraryGrid,
      height: height ?? this.height,
      mode: mode ?? this.mode,
      count: count ?? this.count,
    );
  }
}

/// RGB(0–255) → `(hue 0–360, sat 0–100, lum/value 0–100)`，四舍五入取整。
({double hue, double sat, double lum}) rgbToHsv(int r, int g, int b) {
  final double rn = r / 255;
  final double gn = g / 255;
  final double bn = b / 255;
  final double max = math.max(rn, math.max(gn, bn));
  final double min = math.min(rn, math.min(gn, bn));
  final double d = max - min;
  double h = 0;
  if (d != 0) {
    if (max == rn) {
      h = 60 * (((gn - bn) / d) % 6);
    } else if (max == gn) {
      h = 60 * ((bn - rn) / d + 2);
    } else {
      h = 60 * ((rn - gn) / d + 4);
    }
  }
  if (h < 0) h += 360;
  final double s = max == 0 ? 0 : (d / max) * 100;
  final double v = max * 100;
  return (
    hue: h.roundToDouble(),
    sat: s.roundToDouble(),
    lum: v.roundToDouble(),
  );
}

/// 后端色板 DTO → 组件分段（hue/sat/lum 由 RGB 现场推导）。
List<ColorStripSegment> segmentsFromPalette(
  List<LibraryPaletteSegment> palette,
) {
  if (palette.isEmpty) return const <ColorStripSegment>[];
  return palette
      .map((LibraryPaletteSegment dto) {
        final ({double hue, double sat, double lum}) hsv = rgbToHsv(
          dto.r,
          dto.g,
          dto.b,
        );
        final String fallbackHex =
            '#${dto.r.toRadixString(16).padLeft(2, '0')}'
            '${dto.g.toRadixString(16).padLeft(2, '0')}'
            '${dto.b.toRadixString(16).padLeft(2, '0')}';
        return ColorStripSegment(
          hex: dto.hex.isEmpty ? fallbackHex : dto.hex,
          ratio: dto.ratio,
          hue: hsv.hue,
          sat: hsv.sat,
          lum: hsv.lum,
        );
      })
      .toList(growable: false);
}

bool isSafeColorHex(String hex) => RegExp(r'^#[0-9a-fA-F]{3,8}$').hasMatch(hex);

double _normalizeRatio(double ratio) {
  if (!ratio.isFinite || ratio < 0) return 0;
  return ratio > 1 ? 1 : ratio;
}

/// 色板分段运行时归一化（非法 ratio 清零/夹断，总和为 0 回退等宽）。
List<ColorStripSegment> normalizeSegments(List<ColorStripSegment> segments) {
  final List<ColorStripSegment> safe = segments
      .map(
        (ColorStripSegment s) => ColorStripSegment(
          hex: s.hex,
          ratio: _normalizeRatio(s.ratio),
          hue: s.hue,
          sat: s.sat,
          lum: s.lum,
        ),
      )
      .toList(growable: false);
  final double total = safe.fold<double>(
    0,
    (double sum, ColorStripSegment s) => sum + s.ratio,
  );
  if (total <= 0) {
    final double n = safe.length.toDouble();
    return safe
        .map(
          (ColorStripSegment s) => ColorStripSegment(
            hex: s.hex,
            ratio: n > 0 ? 1 / n : 0,
            hue: s.hue,
            sat: s.sat,
            lum: s.lum,
          ),
        )
        .toList(growable: false);
  }
  return safe;
}

/// 归一化后的段宽百分比（0–100），输入应为 [normalizeSegments] 产物。
double segmentWidth(
  List<ColorStripSegment> segments,
  int index,
  ColorStripMode mode,
) {
  if (segments.isEmpty) return 0;
  if (mode == ColorStripMode.equal) return 100 / segments.length;
  final double total = segments.fold<double>(
    0,
    (double sum, ColorStripSegment s) => sum + _normalizeRatio(s.ratio),
  );
  if (total <= 0) return 100 / segments.length;
  if (index < 0 || index >= segments.length) return 0;
  return (_normalizeRatio(segments[index].ratio) / total) * 100;
}

const List<(double, String)> _hueNames = <(double, String)>[
  (15, '红'),
  (45, '橙'),
  (70, '黄'),
  (90, '黄绿'),
  (155, '绿'),
  (185, '青绿'),
  (225, '青'),
  (255, '天蓝'),
  (295, '蓝'),
  (320, '紫'),
  (345, '品红'),
  (360, '玫红'),
];

String _hueName(double hue) {
  final double h = ((hue % 360) + 360) % 360;
  for (final (double end, String name) in _hueNames) {
    if (h < end) return name;
  }
  return '红';
}

/// hue/sat/lum → 中文色名（仅用于色条无障碍标签与提示，不参与逻辑判断）。
String colorNameZh(double hue, double sat, double lum) {
  final double s = sat.clamp(0, 100);
  final double l = lum.clamp(0, 100);
  if (s < 10) {
    if (l < 20) return '黑';
    if (l < 40) return '深灰';
    if (l < 60) return '灰';
    if (l < 85) return '浅灰';
    return '白';
  }
  final String base = _hueName(hue);
  final String prefix = l < 25 ? '深' : (l > 75 ? '浅' : '');
  return '$prefix$base';
}

/// 解析数据驱动的 `#RGB` / `#RRGGBB` / `#RRGGBBAA`；非法输入返回 null。
Color? colorFromHex(String raw) {
  if (!isSafeColorHex(raw)) return null;
  String hex = raw.substring(1);
  if (hex.length == 3 || hex.length == 4) {
    hex = hex.split('').map((String ch) => '$ch$ch').join();
  }
  if (hex.length == 6) {
    hex = 'FF$hex';
  } else if (hex.length == 8) {
    hex = '${hex.substring(6, 8)}${hex.substring(0, 6)}';
  } else {
    return null;
  }
  final int? argb = int.tryParse(hex, radix: 16);
  return argb == null ? null : Color(argb);
}

String formatFileSize(int bytes) {
  if (bytes >= 1 << 30) {
    return '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';
  }
  if (bytes >= 1 << 20) {
    return '${(bytes / (1 << 20)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / 1024).round()} KB';
}

String formatDuration(int durationMs) {
  final int totalSeconds = (durationMs / 1000).round();
  final int hours = totalSeconds ~/ 3600;
  final int minutes = (totalSeconds % 3600) ~/ 60;
  final int seconds = totalSeconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  if (hours > 0) return '$hours:${two(minutes)}:${two(seconds)}';
  return '$minutes:${two(seconds)}';
}

/// 紧贴媒体下沿的无缝色条。只有主色段（index 0）在提供回调时可点击/键盘可达。
class ColorStrip extends StatelessWidget {
  const ColorStrip({
    super.key,
    required this.palette,
    this.mode = ColorStripMode.ratio,
    this.height = ColorStripHeight.normal,
    this.count = 8,
    this.onSearchDominant,
    this.dominantKey,
  });

  final List<ColorStripSegment> palette;
  final ColorStripMode mode;
  final ColorStripHeight height;
  final int count;
  final ValueChanged<ColorStripSegment>? onSearchDominant;
  final Key? dominantKey;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    if (palette.isEmpty) return const SizedBox.shrink();
    final List<ColorStripSegment> segments = normalizeSegments(
      palette.take(math.max(1, count)).toList(growable: false),
    );
    final String label =
        '主色：${segments.map((ColorStripSegment s) => '${colorNameZh(s.hue, s.sat, s.lum)} ${(s.ratio * 100).round()}%').join('、')}'
        '${onSearchDominant != null ? '（点击主色段可搜索同色系）' : ''}';
    final List<Widget> children = <Widget>[
      for (int i = 0; i < segments.length; i++)
        _buildSegment(context, tea, segments, i),
    ];
    return Semantics(
      container: true,
      image: true,
      label: label,
      child: SizedBox(
        height: height.px,
        child: ClipRRect(
          borderRadius: BorderRadius.vertical(
            bottom: Radius.circular(tea.radiusControl / 2),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }

  Widget _buildSegment(
    BuildContext context,
    TeaThemeExtension tea,
    List<ColorStripSegment> segments,
    int index,
  ) {
    final ColorStripSegment segment = segments[index];
    final double percent = segmentWidth(segments, index, mode);
    final int flex = math.max(1, (percent * 10).round());
    final Color color = colorFromHex(segment.hex) ?? tea.textTertiary;
    final bool dominantClickable = index == 0 && onSearchDominant != null;
    final String tip = '${segment.hex} · ${(segment.ratio * 100).round()}%';
    if (!dominantClickable) {
      return Expanded(
        flex: flex,
        child: Tooltip(
          message: tip,
          excludeFromSemantics: true,
          child: ColoredBox(color: color),
        ),
      );
    }
    final String colorName = colorNameZh(segment.hue, segment.sat, segment.lum);
    return Expanded(
      flex: flex,
      child: Semantics(
        key: dominantKey,
        container: true,
        button: true,
        label: '搜索$colorName系素材',
        onTap: () => onSearchDominant!(segment),
        excludeSemantics: true,
        child: Tooltip(
          message: '$tip · 搜索$colorName系素材',
          child: TeaPressable(
            onActivate: () => onSearchDominant!(segment),
            cursor: SystemMouseCursors.click,
            builder: (BuildContext context, TeaPressableState state) {
              return ColoredBox(
                color: color,
                child: state.focused
                    ? DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(color: tea.accent, width: 1.5),
                        ),
                        child: const SizedBox.expand(),
                      )
                    : const SizedBox.expand(),
              );
            },
          ),
        ),
      ),
    );
  }
}
