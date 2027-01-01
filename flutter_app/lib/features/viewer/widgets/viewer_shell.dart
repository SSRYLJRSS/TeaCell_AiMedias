import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tea_theme.dart';
import '../../../core/widgets/tea_resize_split.dart';

/// 查看器外壳布局：
///
/// 普通模式 = 工具栏(40) → [左侧可拖拽属性栏(240–380, 默认 280) | 舞台 + 标签栏] → 胶片条(80)。
/// 沉浸模式 = 只保留舞台（工具栏/侧栏/标签栏/胶片条全部卸载）。
class ViewerShell extends StatelessWidget {
  const ViewerShell({
    super.key,
    required this.immersive,
    required this.stage,
    this.toolbar,
    this.sidebar,
    this.tagBar,
    this.filmstrip,
  });

  final bool immersive;
  final Widget stage;
  final Widget? toolbar;
  final Widget? sidebar;
  final Widget? tagBar;
  final Widget? filmstrip;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    if (immersive) {
      return ColoredBox(
        key: const Key('viewer-shell'),
        color: tea.bg,
        child: stage,
      );
    }
    final Widget stageColumn = Column(
      children: <Widget>[
        Expanded(child: stage),
        if (tagBar != null) tagBar!,
      ],
    );
    final Widget body = sidebar == null
        ? stageColumn
        : TeaResizeSplit(
            initialSize: 280,
            minSize: 240,
            maxSize: 380,
            endMinSize: 320,
            semanticLabel: '调整查看器侧栏宽度',
            dividerKey: const Key('viewer-sidebar-divider'),
            start: DecoratedBox(
              decoration: BoxDecoration(
                color: tea.bg,
                border: Border(right: BorderSide(color: tea.border)),
              ),
              child: sidebar!,
            ),
            end: stageColumn,
          );
    return ColoredBox(
      key: const Key('viewer-shell'),
      color: tea.bg,
      child: Column(
        children: <Widget>[
          if (toolbar != null) toolbar!,
          Expanded(child: body),
          if (filmstrip != null) filmstrip!,
        ],
      ),
    );
  }
}
