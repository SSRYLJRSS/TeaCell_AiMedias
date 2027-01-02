import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

/// Read-only card for a handed-off selection snapshot.
///
/// It never loads asset rows, never mutates the library filter/selection and
/// never rematerialises a selection. "查看本次结果" is only a delegated callback
/// so the library page owns opening the temporary result view.
class SelectionCard extends StatelessWidget {
  const SelectionCard({
    super.key,
    required this.selectionRef,
    this.ownershipLabel,
    this.onOpenResult,
  });

  final String selectionRef;
  final String? ownershipLabel;
  final Future<void> Function(String selectionRef)? onOpenResult;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    return Semantics(
      container: true,
      label: '选择卡：已交接的素材集合（只读）',
      child: Container(
        key: Key('selection-card-$selectionRef'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: tea.surfaceRaised,
          borderRadius: BorderRadius.circular(tea.radiusControl),
          border: Border.all(color: tea.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '选择卡 · 已交接的素材集合',
              style: teaTextStyle(
                context,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: tea.text,
                height: 1.35,
              ),
            ),
            if (ownershipLabel != null) ...<Widget>[
              const SizedBox(height: 2),
              Text(
                '归属：$ownershipLabel',
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.textTertiary,
                  height: 1.35,
                ),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              '集合引用：$selectionRef',
              key: Key('selection-ref-$selectionRef'),
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.textSecondary,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '只读预览：这里不加载素材行，也不会改写素材库的筛选与选择。'
              '集合在交接时固定，之后改选不会改写它。',
              key: Key('selection-readonly-note-$selectionRef'),
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.textTertiary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 8),
            if (onOpenResult != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TeaButton(
                  key: Key('selection-open-result-$selectionRef'),
                  label: '查看本次结果',
                  variant: TeaButtonVariant.ghost,
                  size: TeaButtonSize.small,
                  onPressed: () => onOpenResult!(selectionRef),
                ),
              )
            else
              Text(
                '“查看本次结果”由素材库页的临时结果视图打开，本面板不内嵌它。',
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.textTertiary,
                  height: 1.4,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
