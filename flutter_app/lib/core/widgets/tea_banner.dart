import 'package:material_ui/material_ui.dart';

import '../theme/tea_theme.dart';
import 'tea_focus.dart';
import 'tea_button.dart';

/// 横幅语气：info 中性、status 琥珀留意、success 成功、danger 危险/错误。
enum TeaBannerTone { info, status, success, danger }

/// 页内提示横幅：可带标题、操作按钮与关闭按钮，颜色全部来自主题 token。
class TeaBanner extends StatelessWidget {
  const TeaBanner({
    super.key,
    required this.message,
    this.title,
    this.tone = TeaBannerTone.info,
    this.icon,
    this.actionLabel,
    this.onAction,
    this.onDismiss,
    this.dismissSemanticLabel = '关闭提示',
  }) : assert(
         actionLabel == null || onAction != null,
         '提供 actionLabel 时必须提供 onAction',
       );

  final String message;
  final String? title;
  final TeaBannerTone tone;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onDismiss;
  final String dismissSemanticLabel;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final Color accent;
    final Color background;
    final Color borderColor;
    final IconData defaultIcon;
    switch (tone) {
      case TeaBannerTone.info:
        accent = tea.textSecondary;
        background = tea.surface;
        borderColor = tea.border;
        defaultIcon = Icons.info_outline;
      case TeaBannerTone.status:
        accent = tea.status;
        background = tea.statusSoft;
        borderColor = tea.status.withValues(alpha: 0.35);
        defaultIcon = Icons.schedule;
      case TeaBannerTone.success:
        accent = tea.success;
        background = tea.success.withValues(alpha: 0.12);
        borderColor = tea.success.withValues(alpha: 0.35);
        defaultIcon = Icons.check_circle_outline;
      case TeaBannerTone.danger:
        accent = tea.danger;
        background = tea.danger.withValues(alpha: 0.12);
        borderColor = tea.danger.withValues(alpha: 0.35);
        defaultIcon = Icons.error_outline;
    }

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(tea.radiusControl),
          border: Border.all(color: borderColor, width: 1),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon ?? defaultIcon, size: 16, color: accent),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (title != null && title!.isNotEmpty) ...<Widget>[
                    Text(
                      title!,
                      style: teaTextStyle(
                        context,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: tea.text,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 2),
                  ],
                  Text(
                    message,
                    style: teaTextStyle(
                      context,
                      fontSize: 12,
                      color: tea.textSecondary,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
            if (actionLabel != null && onAction != null) ...<Widget>[
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: TeaButton(
                  label: actionLabel!,
                  onPressed: onAction,
                  variant: TeaButtonVariant.secondary,
                  size: TeaButtonSize.small,
                ),
              ),
            ],
            if (onDismiss != null) ...<Widget>[
              const SizedBox(width: 6),
              Semantics(
                container: true,
                button: true,
                label: dismissSemanticLabel,
                onTap: onDismiss,
                excludeSemantics: true,
                child: TeaPressable(
                  enabled: true,
                  onActivate: onDismiss,
                  builder: (BuildContext context, TeaPressableState state) {
                    return Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: state.hovered || state.pressed
                            ? tea.surfaceHover
                            : null,
                        // 紧凑关闭按钮圆角取控件圆角的 3/4：radiusControl * 0.75。
                        borderRadius: BorderRadius.circular(
                          tea.radiusControl * 0.75,
                        ),
                        boxShadow: state.focused
                            ? teaFocusRing(tea, spread: 1.5)
                            : null,
                      ),
                      child: Icon(
                        Icons.close,
                        size: 14,
                        color: state.hovered ? tea.text : tea.textTertiary,
                      ),
                    );
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
