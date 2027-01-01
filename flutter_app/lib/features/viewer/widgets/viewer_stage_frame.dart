import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tea_theme.dart';

/// 查看器舞台底色：
/// - [app]：普通模式，跟随应用背景 token；
/// - [imageImmersive]：图片沉浸，固定纯白（`stageImage`）；
/// - [videoImmersive]：视频沉浸，固定纯黑（`stageVideo`）。
enum ViewerStageSurface { app, imageImmersive, videoImmersive }

/// 固定舞台容器：按 surface 取 token 底色，并按模式设置内边距。
class ViewerStageFrame extends StatelessWidget {
  const ViewerStageFrame({
    super.key,
    required this.surface,
    required this.child,
    this.stageKey = const Key('viewer-stage'),
  });

  final ViewerStageSurface surface;
  final Widget child;
  final Key stageKey;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final Color bg;
    switch (surface) {
      case ViewerStageSurface.app:
        bg = tea.bg;
      case ViewerStageSurface.imageImmersive:
        bg = tea.stageImage;
      case ViewerStageSurface.videoImmersive:
        bg = tea.stageVideo;
    }
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final EdgeInsets padding;
        switch (surface) {
          case ViewerStageSurface.app:
            padding = const EdgeInsets.all(16);
          case ViewerStageSurface.imageImmersive:
            padding = EdgeInsets.all(constraints.maxWidth >= 640 ? 24 : 12);
          case ViewerStageSurface.videoImmersive:
            padding = EdgeInsets.zero;
        }
        return ColoredBox(
          key: stageKey,
          color: bg,
          child: Padding(padding: padding, child: child),
        );
      },
    );
  }
}
