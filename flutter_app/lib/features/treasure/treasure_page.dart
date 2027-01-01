import 'package:material_ui/material_ui.dart';

import '../../core/theme/tea_theme.dart';
import '../../core/widgets/tea_button.dart';
import '../../core/widgets/tea_focus.dart';

/// 百宝箱 2.0 说明页（R09 / PRD §8.1）。
///
/// 2.0 只确认入口可见、可进入且不提前建立扩展点：不加载插件，不提供安装、
/// 任意 URL 或可执行文件入口。插件列表、安装管理与固定快捷入口属于 2.5。
/// [onOpenSettings] 为空时不渲染「前往设置」，避免出现没有落点的按钮。
class TreasurePage extends StatelessWidget {
  const TreasurePage({super.key, this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    return ColoredBox(
      key: const ValueKey<String>('treasure-page'),
      color: tea.bg,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Semantics(
              key: const ValueKey<String>('treasure-title-semantics'),
              header: true,
              child: Text(
                '百宝箱',
                key: const ValueKey<String>('treasure-title'),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: tea.text,
                  height: 1.25,
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '技能、工作流与扩展工具的集中入口。',
              style: TextStyle(
                fontSize: 12.5,
                color: tea.textSecondary,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  const double bottomPadding = 24;
                  final double minHeight = constraints.maxHeight > bottomPadding
                      ? constraints.maxHeight - bottomPadding
                      : 0;
                  return SingleChildScrollView(
                    padding: const EdgeInsets.only(bottom: bottomPadding),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: minHeight),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: _TreasureNoticeCard(
                            onOpenSettings: onOpenSettings,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TreasureNoticeCard extends StatelessWidget {
  const _TreasureNoticeCard({this.onOpenSettings});

  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    return Container(
      key: const ValueKey<String>('treasure-card'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 22),
      decoration: BoxDecoration(
        color: tea.surfaceRaised,
        border: Border.all(color: tea.border),
        borderRadius: BorderRadius.circular(tea.radiusCard),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            key: const ValueKey<String>('treasure-badge'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: tea.statusSoft,
              borderRadius: BorderRadius.circular(tea.radiusControl),
              border: Border.all(color: tea.status.withValues(alpha: 0.35)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(Icons.schedule, size: 13, color: tea.status),
                const SizedBox(width: 5),
                Text(
                  '尚未开放',
                  style: teaTextStyle(
                    context,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: tea.status,
                    height: 1.2,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Semantics(
            key: const ValueKey<String>('treasure-heading-semantics'),
            header: true,
            child: Text(
              '百宝箱尚未开放',
              key: const ValueKey<String>('treasure-heading'),
              textAlign: TextAlign.center,
              style: teaTextStyle(
                context,
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: tea.text,
                height: 1.3,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '百宝箱将在 2.5 版本接入插件列表、安装管理与固定快捷入口；'
            '固定插件后仍会保留百宝箱这个完整入口。',
            key: const ValueKey<String>('treasure-lead'),
            textAlign: TextAlign.center,
            style: teaTextStyle(
              context,
              fontSize: 12.5,
              color: tea.textSecondary,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '2.0 版本暂不加载任何插件，也不会从网络或本地读取任意 URL 或可执行文件。'
            '你可以在「设置 → 外观与浏览 → 底栏入口」中调整这一入口是否显示；'
            '隐藏它不会删除任何功能或数据。',
            key: const ValueKey<String>('treasure-note'),
            textAlign: TextAlign.center,
            style: teaTextStyle(
              context,
              fontSize: 12,
              color: tea.textTertiary,
              height: 1.6,
            ),
          ),
          if (onOpenSettings != null) ...<Widget>[
            const SizedBox(height: 16),
            TeaButton(
              key: const ValueKey<String>('treasure-open-settings'),
              label: '前往设置',
              onPressed: onOpenSettings,
              variant: TeaButtonVariant.secondary,
            ),
          ],
        ],
      ),
    );
  }
}
