import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import '../import_models.dart';

/// Dense, theme-token pending checklist for the import workbench.
///
/// The list is a projection of fixed backend plans; removing an item asks the
/// notifier to re-prepare the plan (the backend stays the rename/identity
/// source of truth).
class ImportPendingList extends StatelessWidget {
  const ImportPendingList({
    super.key,
    required this.items,
    required this.busy,
    required this.onRemove,
  });

  final List<PendingImportItem> items;
  final bool busy;
  final ValueChanged<PendingImportItem> onRemove;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    Widget headerCell(String label) => Text(
      label,
      style: teaTextStyle(
        context,
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: tea.textSecondary,
        height: 1.2,
      ),
    );

    return Container(
      key: const ValueKey<String>('import-pending-list'),
      decoration: BoxDecoration(
        color: tea.surfaceRaised,
        borderRadius: BorderRadius.circular(tea.radiusCard),
        border: Border.all(color: tea.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              children: <Widget>[
                Expanded(flex: 5, child: headerCell('文件')),
                SizedBox(width: 70, child: headerCell('大小')),
                SizedBox(width: 44, child: headerCell('类型')),
                Expanded(flex: 4, child: headerCell('改名后')),
                const SizedBox(width: 52),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: tea.hairline),
          for (int index = 0; index < items.length; index++) ...<Widget>[
            if (index > 0)
              Divider(height: 1, thickness: 1, color: tea.hairline),
            _PendingRow(
              pending: items[index],
              busy: busy,
              onRemove: () => onRemove(items[index]),
            ),
          ],
        ],
      ),
    );
  }
}

class _PendingRow extends StatelessWidget {
  const _PendingRow({
    required this.pending,
    required this.busy,
    required this.onRemove,
  });

  final PendingImportItem pending;
  final bool busy;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final ImportPlanItem item = pending.item;
    final String kindLabel = item.isVideo ? '视频' : '图片';
    final String rename = item.renamePreview.trim().isEmpty
        ? '不改名'
        : item.renamePreview;
    final String tooltip = <String>[
      if (pending.path.trim().isNotEmpty) pending.path,
      if (item.previewMessage != null && item.previewMessage!.trim().isNotEmpty)
        item.previewMessage!,
    ].join('\n');

    final Widget row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            flex: 5,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      item.isVideo
                          ? Icons.movie_outlined
                          : Icons.image_outlined,
                      size: 14,
                      color: tea.textTertiary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        item.displayName,
                        key: ValueKey<String>(
                          'import-item-name-${item.itemRef}',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: teaTextStyle(
                          context,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: item.isUnsupported
                              ? tea.textSecondary
                              : tea.text,
                          height: 1.3,
                        ),
                      ),
                    ),
                    if (item.isUnsupported) ...<Widget>[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: tea.danger.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: tea.danger.withValues(alpha: 0.35),
                            width: 1,
                          ),
                        ),
                        child: Text(
                          '无法入库',
                          style: teaTextStyle(
                            context,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: tea.danger,
                            height: 1.1,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (pending.path.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Padding(
                    padding: const EdgeInsets.only(left: 20),
                    child: Text(
                      pending.path,
                      key: ValueKey<String>('import-item-path-${item.itemRef}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: teaTextStyle(
                        context,
                        fontSize: 10.5,
                        color: tea.textTertiary,
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          SizedBox(
            width: 70,
            child: Text(
              formatImportSize(item.size),
              maxLines: 1,
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                color: tea.textSecondary,
                height: 1.3,
              ),
            ),
          ),
          SizedBox(
            width: 44,
            child: Text(
              kindLabel,
              maxLines: 1,
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                color: tea.textSecondary,
                height: 1.3,
              ),
            ),
          ),
          Expanded(
            flex: 4,
            child: Text(
              rename,
              key: ValueKey<String>('import-rename-preview-${item.itemRef}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                color: item.renamePreview.trim().isEmpty
                    ? tea.textTertiary
                    : tea.text,
                height: 1.3,
              ),
            ),
          ),
          SizedBox(
            width: 52,
            child: Align(
              alignment: Alignment.centerRight,
              child: TeaButton(
                key: ValueKey<String>('import-remove-${item.itemRef}'),
                label: '移除',
                variant: TeaButtonVariant.ghost,
                size: TeaButtonSize.small,
                onPressed: busy ? null : onRemove,
                tooltip: '从待入库清单移除',
              ),
            ),
          ),
        ],
      ),
    );

    if (tooltip.isEmpty) return row;
    return Tooltip(message: tooltip, child: row);
  }
}
