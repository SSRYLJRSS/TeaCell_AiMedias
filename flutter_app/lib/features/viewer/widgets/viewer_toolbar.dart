import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tea_theme.dart';
import '../../../core/widgets/tea_focus.dart';
import 'viewer_icon_button.dart';

/// 查看器顶部工具栏：返回素材库、文件名、位置 `(index+1 / total)`、
/// 信息面板显隐、沉浸切换、关闭查看器。
class ViewerToolbar extends StatelessWidget {
  const ViewerToolbar({
    super.key,
    required this.fileName,
    required this.position,
    required this.detailsOpen,
    required this.immersive,
    required this.onToggleDetails,
    required this.onToggleImmersive,
    required this.onClose,
  });

  final String fileName;
  final String position;
  final bool detailsOpen;
  final bool immersive;
  final VoidCallback onToggleDetails;
  final VoidCallback onToggleImmersive;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return SizedBox(
      key: const Key('viewer-toolbar'),
      height: 40,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: tea.bg,
          border: Border(bottom: BorderSide(color: tea.border)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: <Widget>[
              ViewerIconButton(
                label: '返回素材库',
                icon: Icons.arrow_back,
                onPressed: onClose,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        fileName,
                        key: const Key('viewer-toolbar-filename'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: teaTextStyle(
                          context,
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    if (position.isNotEmpty) ...<Widget>[
                      const SizedBox(width: 8),
                      Text(
                        position,
                        key: const Key('viewer-toolbar-position'),
                        style: teaTextStyle(
                          context,
                          fontSize: 12,
                          color: tea.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              ViewerIconButton(
                label: detailsOpen ? '隐藏信息面板' : '显示信息面板',
                icon: detailsOpen ? Icons.info : Icons.info_outline,
                selected: detailsOpen,
                onPressed: onToggleDetails,
              ),
              ViewerIconButton(
                label: immersive ? '退出全屏浏览' : '全屏浏览',
                icon: immersive
                    ? Icons.fullscreen_exit
                    : Icons.fullscreen,
                onPressed: onToggleImmersive,
              ),
              ViewerIconButton(
                label: '关闭查看器',
                icon: Icons.close,
                onPressed: onClose,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
