import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

/// 茶馆语义主题 Token（规划附录 D）。
///
/// 业务代码只能读取本扩展的语义字段，禁止在 `lib/core/theme/` 之外硬编码
/// `Color(0x...)` 或 `Colors.*`。
@immutable
class TeaThemeExtension extends ThemeExtension<TeaThemeExtension> {
  const TeaThemeExtension({
    required this.bg,
    required this.surface,
    required this.surfaceRaised,
    required this.surfaceHover,
    required this.border,
    required this.borderStrong,
    required this.hairline,
    required this.text,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.accentHover,
    required this.onAccent,
    required this.status,
    required this.statusSoft,
    required this.success,
    required this.danger,
    required this.stageImage,
    required this.stageVideo,
    required this.overlay,
    required this.rating,
    required this.radiusControl,
    required this.radiusCard,
  });

  /// 主画布。
  final Color bg;

  /// 顶底栏 / 侧栏 / 右栏 / 拖放区 / 用户轻底。
  final Color surface;

  /// 卡片 / 输入框 / 计划卡。
  final Color surfaceRaised;

  /// 悬停与导航选中态。
  final Color surfaceHover;

  /// 常规边框。
  final Color border;

  /// 强边框、虚线拖放区。
  final Color borderStrong;

  /// 极细分割线。
  final Color hairline;

  /// 主文字。
  final Color text;

  /// 次要文字。
  final Color textSecondary;

  /// 元数据 / 占位符。
  final Color textTertiary;

  /// 主按钮、选中框、底栏激活下划线。
  final Color accent;

  /// 主操作悬停。
  final Color accentHover;

  /// 主色之上的文字。
  final Color onAccent;

  /// 琥珀态：仅用于待审 / 进行中 / 注意。
  final Color status;

  /// 琥珀态轻底（待审卡片、提示底）。
  final Color statusSoft;

  /// 成功态。
  final Color success;

  /// 危险操作。
  final Color danger;

  /// 图片查看器舞台：固定白色，不随主题翻转。
  final Color stageImage;

  /// 视频查看器舞台：固定黑色，不随主题翻转。
  final Color stageVideo;

  /// 媒体角标遮罩。
  final Color overlay;

  /// 星标色。
  final Color rating;

  /// 控件圆角。
  final double radiusControl;

  /// 卡片圆角。
  final double radiusCard;

  static const TeaThemeExtension light = TeaThemeExtension(
    bg: Color(0xFFFAFAF8),
    surface: Color(0xFFF4F3EF),
    surfaceRaised: Color(0xFFFFFFFF),
    surfaceHover: Color(0xFFECEBE5),
    border: Color(0xFFE5E3DC),
    borderStrong: Color(0xFFD3D0C7),
    hairline: Color.fromRGBO(0, 0, 0, 0.06),
    text: Color(0xFF262521),
    textSecondary: Color(0xFF6F6C64),
    textTertiary: Color(0xFF9A968D),
    accent: Color(0xFF2E2C27),
    accentHover: Color(0xFF000000),
    onAccent: Color(0xFFFFFFFF),
    status: Color(0xFFA06A30),
    statusSoft: Color(0xFFF3EBDD),
    success: Color(0xFF4F6B52),
    danger: Color(0xFFBF4F4C),
    stageImage: Color(0xFFFFFFFF),
    stageVideo: Color(0xFF000000),
    overlay: Color.fromRGBO(20, 20, 22, 0.82),
    rating: Color(0xFFF5C542),
    radiusControl: 8.0,
    radiusCard: 10.0,
  );

  static const TeaThemeExtension dark = TeaThemeExtension(
    bg: Color(0xFF191919),
    surface: Color(0xFF202020),
    surfaceRaised: Color(0xFF232323),
    surfaceHover: Color(0xFF2A2A2A),
    border: Color(0xFF2F2F2F),
    borderStrong: Color(0xFF404040),
    hairline: Color.fromRGBO(255, 255, 255, 0.07),
    text: Color(0xFFD6D5D2),
    textSecondary: Color(0xFFA5A39D),
    textTertiary: Color(0xFF85847E),
    accent: Color(0xFFE6E5E2),
    accentHover: Color(0xFFFFFFFF),
    onAccent: Color(0xFF1A1A1A),
    status: Color(0xFFCC9D62),
    statusSoft: Color(0xFF332B21),
    success: Color(0xFF93A590),
    danger: Color(0xFFE06462),
    stageImage: Color(0xFFFFFFFF),
    stageVideo: Color(0xFF000000),
    overlay: Color.fromRGBO(20, 20, 22, 0.82),
    rating: Color(0xFFF5C542),
    radiusControl: 8.0,
    radiusCard: 10.0,
  );

  static TeaThemeExtension ofBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;

  @override
  TeaThemeExtension copyWith({
    Color? bg,
    Color? surface,
    Color? surfaceRaised,
    Color? surfaceHover,
    Color? border,
    Color? borderStrong,
    Color? hairline,
    Color? text,
    Color? textSecondary,
    Color? textTertiary,
    Color? accent,
    Color? accentHover,
    Color? onAccent,
    Color? status,
    Color? statusSoft,
    Color? success,
    Color? danger,
    Color? stageImage,
    Color? stageVideo,
    Color? overlay,
    Color? rating,
    double? radiusControl,
    double? radiusCard,
  }) {
    return TeaThemeExtension(
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      surfaceRaised: surfaceRaised ?? this.surfaceRaised,
      surfaceHover: surfaceHover ?? this.surfaceHover,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      hairline: hairline ?? this.hairline,
      text: text ?? this.text,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      accent: accent ?? this.accent,
      accentHover: accentHover ?? this.accentHover,
      onAccent: onAccent ?? this.onAccent,
      status: status ?? this.status,
      statusSoft: statusSoft ?? this.statusSoft,
      success: success ?? this.success,
      danger: danger ?? this.danger,
      stageImage: stageImage ?? this.stageImage,
      stageVideo: stageVideo ?? this.stageVideo,
      overlay: overlay ?? this.overlay,
      rating: rating ?? this.rating,
      radiusControl: radiusControl ?? this.radiusControl,
      radiusCard: radiusCard ?? this.radiusCard,
    );
  }

  @override
  TeaThemeExtension lerp(covariant TeaThemeExtension? other, double t) {
    if (other == null) return this;
    return TeaThemeExtension(
      bg: Color.lerp(bg, other.bg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceRaised: Color.lerp(surfaceRaised, other.surfaceRaised, t)!,
      surfaceHover: Color.lerp(surfaceHover, other.surfaceHover, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      text: Color.lerp(text, other.text, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentHover: Color.lerp(accentHover, other.accentHover, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      status: Color.lerp(status, other.status, t)!,
      statusSoft: Color.lerp(statusSoft, other.statusSoft, t)!,
      success: Color.lerp(success, other.success, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      stageImage: Color.lerp(stageImage, other.stageImage, t)!,
      stageVideo: Color.lerp(stageVideo, other.stageVideo, t)!,
      overlay: Color.lerp(overlay, other.overlay, t)!,
      rating: Color.lerp(rating, other.rating, t)!,
      radiusControl: radiusControl + (other.radiusControl - radiusControl) * t,
      radiusCard: radiusCard + (other.radiusCard - radiusCard) * t,
    );
  }
}

/// 构建三端 `ThemeData`：Token 来自 [TeaThemeExtension]，中文字体按目标平台回退。
abstract final class TeaTheme {
  static const String windowsFontFamily = 'Microsoft YaHei UI';
  static const String macosFontFamily = 'PingFang SC';
  static const String linuxFontFamily = 'Noto Sans CJK SC';

  /// Win `Microsoft YaHei UI` / macOS `PingFang SC` / Linux `Noto Sans CJK SC`。
  static String fontFamilyFor(TargetPlatform platform) => switch (platform) {
        TargetPlatform.macOS => macosFontFamily,
        TargetPlatform.linux => linuxFontFamily,
        _ => windowsFontFamily,
      };

  static List<String> fontFamilyFallbackFor(TargetPlatform platform) {
    final primary = fontFamilyFor(platform);
    return <String>[
      windowsFontFamily,
      macosFontFamily,
      linuxFontFamily,
    ].where((family) => family != primary).toList(growable: false);
  }

  static ThemeData light({TargetPlatform? platform}) => _build(
        brightness: Brightness.light,
        tokens: TeaThemeExtension.light,
        platform: platform ?? defaultTargetPlatform,
      );

  static ThemeData dark({TargetPlatform? platform}) => _build(
        brightness: Brightness.dark,
        tokens: TeaThemeExtension.dark,
        platform: platform ?? defaultTargetPlatform,
      );

  static ThemeData forBrightness(
    Brightness brightness, {
    TargetPlatform? platform,
  }) {
    return brightness == Brightness.dark
        ? dark(platform: platform)
        : light(platform: platform);
  }

  static ThemeData _build({
    required Brightness brightness,
    required TeaThemeExtension tokens,
    required TargetPlatform platform,
  }) {
    final fontFamily = fontFamilyFor(platform);
    final fallback = fontFamilyFallbackFor(platform);
    final baseScheme = brightness == Brightness.dark
        ? ColorScheme.dark(
            primary: tokens.accent,
            onPrimary: tokens.onAccent,
            secondary: tokens.status,
            onSecondary: tokens.onAccent,
            error: tokens.danger,
            onError: tokens.onAccent,
            surface: tokens.bg,
            onSurface: tokens.text,
          )
        : ColorScheme.light(
            primary: tokens.accent,
            onPrimary: tokens.onAccent,
            secondary: tokens.status,
            onSecondary: tokens.onAccent,
            error: tokens.danger,
            onError: tokens.onAccent,
            surface: tokens.bg,
            onSurface: tokens.text,
          );
    final colorScheme = baseScheme.copyWith(
      outline: tokens.border,
      outlineVariant: tokens.borderStrong,
      surfaceContainerLowest: tokens.surfaceRaised,
      surfaceContainerLow: tokens.surface,
      surfaceContainer: tokens.surface,
      surfaceContainerHigh: tokens.surfaceRaised,
      surfaceContainerHighest: tokens.surfaceHover,
      onSurfaceVariant: tokens.textSecondary,
      onPrimaryContainer: tokens.onAccent,
      primaryContainer: tokens.accent,
      secondaryContainer: tokens.statusSoft,
      onSecondaryContainer: tokens.status,
      errorContainer: tokens.statusSoft,
      onErrorContainer: tokens.danger,
    );
    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: tokens.bg,
      canvasColor: tokens.bg,
      dividerColor: tokens.border,
      fontFamily: fontFamily,
      fontFamilyFallback: fallback,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      extensions: <ThemeExtension<dynamic>>[tokens],
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: fontFamily,
        fontFamilyFallback: fallback,
        bodyColor: tokens.text,
        displayColor: tokens.text,
      ),
      iconTheme: IconThemeData(color: tokens.textSecondary, size: 16),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: tokens.accent,
          borderRadius: BorderRadius.circular(tokens.radiusControl),
        ),
        textStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 12,
          color: tokens.onAccent,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: tokens.accent,
        selectionColor: tokens.accent.withValues(alpha: 0.18),
        selectionHandleColor: tokens.accent,
      ),
    );
  }
}

extension TeaThemeContext on BuildContext {
  /// 当前主题的茶馆 Token；未挂载扩展时退回浅色，避免崩溃。
  TeaThemeExtension get tea =>
      Theme.of(this).extension<TeaThemeExtension>() ?? TeaThemeExtension.light;
}
