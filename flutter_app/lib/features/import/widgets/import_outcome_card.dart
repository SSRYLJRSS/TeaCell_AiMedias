import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import '../import_models.dart';

String operationStatusTitle(String state) {
  switch (state) {
    case 'queued':
      return '已排队';
    case 'running':
      return '正在入库';
    case 'succeeded':
      return '入库完成';
    case 'partially_succeeded':
      return '部分完成';
    case 'failed':
      return '入库失败';
    case 'cancelled':
      return '已取消';
    case 'interrupted':
      return '已中断';
    case 'outcome_unknown':
      return '结果待核对';
    default:
      return '入库状态未知';
  }
}

String operationStatusSubtitle(String state) {
  switch (state) {
    case 'queued':
      return '等待前面的任务结束后开始。';
    case 'running':
      return '详细阶段和当前进度见底部进度条。';
    case 'succeeded':
      return '文件已写入素材库。';
    case 'partially_succeeded':
      return '部分文件没有入库，请查看下面的明细。';
    case 'failed':
      return '本次没有文件成功入库，请查看下面的明细。';
    case 'cancelled':
      return '已取消；还没处理的文件不会继续。';
    case 'interrupted':
      return '上次入库被中断，未完成的项可以继续。';
    case 'outcome_unknown':
      return '上一次执行结果未确认，请核对后再决定是否继续。';
    default:
      return '请刷新操作状态后重试。';
  }
}

IconData operationStatusIcon(String state) {
  switch (state) {
    case 'queued':
    case 'running':
      return Icons.hourglass_top_outlined;
    case 'succeeded':
      return Icons.check_circle_outline;
    case 'failed':
      return Icons.error_outline;
    case 'partially_succeeded':
    case 'interrupted':
    case 'outcome_unknown':
      return Icons.warning_amber_outlined;
    default:
      return Icons.block_outlined;
  }
}

/// Result card for one exact import operation. Counts are shown only when the
/// backend returned an [ImportResultView]; nothing is synthesized before that.
class ImportOutcomeCard extends StatelessWidget {
  const ImportOutcomeCard({
    super.key,
    required this.operation,
    required this.result,
    required this.resultError,
    required this.resultLoading,
    required this.collection,
    required this.libraryRoot,
    required this.onRetryResult,
    required this.onResume,
    required this.onCancel,
    required this.onHandoff,
    this.onOpenLibrary,
    this.compact = false,
    this.keyPrefix = 'import-outcome',
  });

  final OperationSnapshot operation;
  final ImportResultView? result;
  final String? resultError;
  final bool resultLoading;
  final String collection;
  final String libraryRoot;
  final VoidCallback onRetryResult;
  final VoidCallback onResume;
  final VoidCallback onCancel;
  final VoidCallback onHandoff;
  final VoidCallback? onOpenLibrary;
  final bool compact;
  final String keyPrefix;

  Color _toneColor(TeaThemeExtension tea) {
    switch (operation.state) {
      case 'succeeded':
        return tea.success;
      case 'failed':
        return tea.danger;
      case 'partially_succeeded':
      case 'interrupted':
      case 'outcome_unknown':
        return tea.status;
      case 'queued':
      case 'running':
        return tea.textSecondary;
      default:
        return tea.textTertiary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final bool running = operation.isRunning;
    final Color tone = _toneColor(tea);
    final bool hasImported = result != null && result!.imported > 0;
    final String target = collection.trim().isEmpty
        ? libraryRoot.trim()
        : '${libraryRoot.trim()} / ${collection.trim()}';
    final String suffix = compact ? '-${operation.operationId}' : '';

    return Container(
      key: ValueKey<String>('$keyPrefix-${operation.operationId}'),
      padding: EdgeInsets.fromLTRB(
        14,
        compact ? 10 : 12,
        14,
        compact ? 10 : 12,
      ),
      decoration: BoxDecoration(
        color: tea.surfaceRaised,
        borderRadius: BorderRadius.circular(tea.radiusCard),
        border: Border.all(color: tea.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  operationStatusIcon(operation.state),
                  size: compact ? 16 : 18,
                  color: tone,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          operationStatusTitle(operation.state),
                          key: ValueKey<String>('$keyPrefix-title$suffix'),
                          style: teaTextStyle(
                            context,
                            fontSize: compact ? 12 : 13.5,
                            fontWeight: FontWeight.w600,
                            color: tea.text,
                            height: 1.3,
                          ),
                        ),
                        Text(
                          '已处理 ${operation.completed}/${operation.total ?? '?'} · 失败 ${operation.failed}',
                          style: teaTextStyle(
                            context,
                            fontSize: 11,
                            color: tea.textTertiary,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      operationStatusSubtitle(operation.state),
                      style: teaTextStyle(
                        context,
                        fontSize: 11.5,
                        color: tea.textSecondary,
                        height: 1.45,
                      ),
                    ),
                    if (!running && result != null) ...<Widget>[
                      const SizedBox(height: 8),
                      Text(
                        '新入库 ${result!.imported} · 重复 ${result!.duplicates} · 失败 ${result!.failed}',
                        key: ValueKey<String>('$keyPrefix-counts$suffix'),
                        style: teaTextStyle(
                          context,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: tea.text,
                          height: 1.3,
                        ),
                      ),
                    ],
                    if (!running && result == null) ...<Widget>[
                      const SizedBox(height: 6),
                      Text(
                        resultLoading
                            ? '正在读取结果…'
                            : (resultError != null
                                  ? '结果明细读取失败：$resultError'
                                  : '结果明细尚未返回。'),
                        key: ValueKey<String>('$keyPrefix-result-note$suffix'),
                        style: teaTextStyle(
                          context,
                          fontSize: 11.5,
                          color: resultError != null
                              ? tea.status
                              : tea.textTertiary,
                          height: 1.4,
                        ),
                      ),
                    ],
                    if (hasImported &&
                        !compact &&
                        target.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        '入库位置：$target',
                        style: teaTextStyle(
                          context,
                          fontSize: 11,
                          color: tea.textTertiary,
                          height: 1.4,
                        ),
                      ),
                    ],
                    if (!running &&
                        (resultError != null || result == null) &&
                        !compact) ...<Widget>[
                      const SizedBox(height: 6),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TeaButton(
                          key: ValueKey<String>('$keyPrefix-retry-result'),
                          label: resultLoading ? '正在读取结果…' : '重试读取结果',
                          variant: TeaButtonVariant.ghost,
                          size: TeaButtonSize.small,
                          onPressed: resultLoading ? null : onRetryResult,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (!running &&
              !compact &&
              result != null &&
              result!.duplicateItems.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            _DetailList(
              key: const ValueKey<String>('import-duplicates'),
              title: '重复项（${result!.duplicateItems.length}）',
              color: tea.textSecondary,
              children: <Widget>[
                for (final ImportDuplicateView item in result!.duplicateItems)
                  Text(
                    item.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: teaTextStyle(
                      context,
                      fontSize: 11.5,
                      color: tea.textSecondary,
                      height: 1.45,
                    ),
                  ),
              ],
            ),
          ],
          if (!running &&
              !compact &&
              result != null &&
              result!.failures.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            _DetailList(
              key: const ValueKey<String>('import-failures'),
              title: '异常明细（${result!.failures.length}）',
              color: tea.status,
              children: <Widget>[
                for (final ImportFailureView failure in result!.failures)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      '${failure.displayName} · '
                      '${failure.isOutcomeUnknown ? '结果未知' : '失败'} · '
                      '${describeImportFailureCode(failure.errorCode)}',
                      key: ValueKey<String>(
                        'import-failure-${failure.itemRef}',
                      ),
                      style: teaTextStyle(
                        context,
                        fontSize: 11.5,
                        color: tea.status,
                        height: 1.45,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (operation.isOutcomeUnknown && !compact) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              '结果待核对：不能直接继续，请先核对受理结果。',
              key: const ValueKey<String>('import-outcome-unknown-note'),
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: tea.status,
                height: 1.4,
              ),
            ),
          ],
          if (!running || compact) ...<Widget>[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                if (operation.canResume && !operation.isOutcomeUnknown)
                  TeaButton(
                    key: ValueKey<String>(
                      compact
                          ? '$keyPrefix-resume-${operation.operationId}'
                          : '$keyPrefix-resume',
                    ),
                    label: '继续入库',
                    variant: TeaButtonVariant.ghost,
                    size: TeaButtonSize.small,
                    icon: Icons.refresh,
                    onPressed: onResume,
                  ),
                if (operation.canCancel)
                  TeaButton(
                    key: ValueKey<String>(
                      compact
                          ? '$keyPrefix-cancel-${operation.operationId}'
                          : '$keyPrefix-cancel',
                    ),
                    label: '取消入库',
                    variant: TeaButtonVariant.ghost,
                    size: TeaButtonSize.small,
                    onPressed: onCancel,
                  ),
                if (hasImported && onOpenLibrary != null && !compact)
                  TeaButton(
                    key: ValueKey<String>('$keyPrefix-open-library'),
                    label: '打开素材库',
                    variant: TeaButtonVariant.ghost,
                    size: TeaButtonSize.small,
                    icon: Icons.folder_open_outlined,
                    onPressed: onOpenLibrary,
                  ),
                if (!compact || operation.isTerminal)
                  TeaButton(
                    key: ValueKey<String>(
                      compact
                          ? '$keyPrefix-handoff-${operation.operationId}'
                          : '$keyPrefix-handoff',
                    ),
                    label: compact ? '交给助手（已受理）' : '交给助手',
                    variant: TeaButtonVariant.ghost,
                    size: TeaButtonSize.small,
                    onPressed: onHandoff,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _DetailList extends StatelessWidget {
  const _DetailList({
    super.key,
    required this.title,
    required this.color,
    required this.children,
  });

  final String title;
  final Color color;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          title,
          style: teaTextStyle(
            context,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: color,
            height: 1.3,
          ),
        ),
        const SizedBox(height: 4),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 132),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ],
    );
  }
}
