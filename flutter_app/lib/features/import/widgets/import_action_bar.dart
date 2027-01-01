import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import '../import_models.dart';

/// Bottom bar of the import workbench: compact progress on the left, exact
/// cancellation / clear / start actions on the right.
class ImportActionBar extends StatelessWidget {
  const ImportActionBar({
    super.key,
    required this.count,
    required this.preparing,
    required this.submitting,
    required this.activeOperation,
    required this.submissionUncertain,
    required this.canClear,
    required this.canStart,
    required this.onStart,
    required this.onClear,
    required this.onCancelPrepare,
    required this.onCancelOperation,
    required this.onRetryUncertain,
  });

  final int count;
  final bool preparing;
  final bool submitting;
  final OperationSnapshot? activeOperation;
  final bool submissionUncertain;
  final bool canClear;
  final bool canStart;
  final VoidCallback onStart;
  final VoidCallback onClear;
  final VoidCallback onCancelPrepare;
  final VoidCallback onCancelOperation;
  final VoidCallback onRetryUncertain;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final OperationSnapshot? operation = activeOperation;
    final bool runningOperation = operation != null && operation.isRunning;
    final double? progressValue =
        runningOperation && operation.total != null && operation.total! > 0
        ? (operation.completed / operation.total!).clamp(0.0, 1.0)
        : null;

    Widget left;
    if (preparing) {
      left = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '正在准备…',
            key: const ValueKey<String>('import-progress-label'),
            style: teaTextStyle(
              context,
              fontSize: 12,
              color: tea.textSecondary,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 5),
          SizedBox(
            width: 160,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(1),
              child: LinearProgressIndicator(
                minHeight: 2,
                color: tea.accent,
                backgroundColor: tea.surfaceHover,
              ),
            ),
          ),
        ],
      );
    } else if (runningOperation) {
      final String label = operation.state == 'queued' ? '已排队' : '正在入库';
      left = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '$label · 已处理 ${operation.completed} / ${operation.total ?? '?'} · 失败 ${operation.failed}',
            key: const ValueKey<String>('import-progress-label'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: teaTextStyle(
              context,
              fontSize: 12,
              color: tea.textSecondary,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 5),
          SizedBox(
            width: 160,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(1),
              child: LinearProgressIndicator(
                value: progressValue,
                minHeight: 2,
                color: tea.accent,
                backgroundColor: tea.surfaceHover,
              ),
            ),
          ),
        ],
      );
    } else {
      left = Text(
        count == 0 ? '等待添加文件' : '待入库 · $count 项',
        key: const ValueKey<String>('import-progress-label'),
        style: teaTextStyle(
          context,
          fontSize: 12,
          color: count == 0 ? tea.textTertiary : tea.textSecondary,
          height: 1.3,
        ),
      );
    }

    final List<Widget> actions = <Widget>[];
    if (submissionUncertain) {
      actions.add(
        TeaButton(
          key: const ValueKey<String>('import-retry-uncertain'),
          label: '重试并核对受理',
          loading: submitting,
          onPressed: submitting ? null : onRetryUncertain,
        ),
      );
    }
    if (preparing) {
      actions.add(
        TeaButton(
          key: const ValueKey<String>('import-cancel-preparing'),
          label: '取消准备',
          onPressed: onCancelPrepare,
        ),
      );
    } else if (runningOperation && operation.canCancel) {
      actions.add(
        TeaButton(
          key: const ValueKey<String>('import-cancel-operation'),
          label: '取消入库',
          onPressed: onCancelOperation,
        ),
      );
    } else if (!runningOperation) {
      actions.addAll(<Widget>[
        TeaButton(
          key: const ValueKey<String>('import-clear-button'),
          label: '清空清单',
          onPressed: canClear ? onClear : null,
        ),
        TeaButton(
          key: const ValueKey<String>('import-start-button'),
          label: '开始入库（$count）',
          variant: TeaButtonVariant.primary,
          onPressed: canStart ? onStart : null,
        ),
      ]);
    }

    return Container(
      key: const ValueKey<String>('import-action-bar'),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: tea.surface,
        border: Border(top: BorderSide(color: tea.border, width: 1)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(child: left),
          const SizedBox(width: 10),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (int index = 0; index < actions.length; index++) ...<Widget>[
                if (index > 0) const SizedBox(width: 8),
                actions[index],
              ],
            ],
          ),
        ],
      ),
    );
  }
}
