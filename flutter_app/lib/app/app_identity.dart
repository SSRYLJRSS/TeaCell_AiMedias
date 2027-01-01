/// 三端统一身份与窗口参数（与 `windows/runner`、`linux/runner`、
/// `macos/Runner` 中的值保持一致）。
abstract final class AppIdentity {
  static const String displayName = '茶馆';
  static const String windowTitle = displayName;

  /// 三端二进制 / 应用名。
  static const String binaryName = 'teacell_ai_media_manager';

  /// 产品版本（与 pubspec `version: 1.0.2+1` 及 Tauri 1.0.2 对齐）。
  static const String version = '1.0.2';

  /// GTK Application ID / macOS Bundle Identifier。
  static const String bundleIdentifier = 'com.bagertea.aimdeias';

  /// 顶栏品牌图标（取自 `src-tauri/icons`）。
  static const String brandIconAsset = 'assets/brand/tea_icon.png';

  static const double initialWidth = 1280;
  static const double initialHeight = 800;
  static const double minWidth = 960;
  static const double minHeight = 640;

  /// macOS `TitleBarStyle.hidden` 下保留红绿灯所需的安全区宽度。
  static const double macosTrafficLightInset = 78;
}
