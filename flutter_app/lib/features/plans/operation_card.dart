import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';

import 'plan_card.dart';

const Map<String, String> _operationPhaseLabels = <String, String>{
  'ready': '准备执行',
  'executing': '执行中',
  'waiting_review': '等待审核',
  'waiting_tags': '等待打标',
  'cancelling': '取消中',
  'reconciling': '核对中',
  'complete': '已结束',
};

String operationPhaseLabel(String phase) {
  return _operationPhaseLabels[phase] ?? phase;
}

/// Terminal means the task will not change on its own anymore.
bool operationIsTerminal(OperationSnapshot snapshot) {
  return snapshot.state != 'queued' && snapshot.state != 'running';
}

/// Wording for the replay/idempotent path (QA I-28).
const String operationReplayNotice = '这次是重新查看同一份计划，没有新建任务';

/// Shown while `outcome_unknown`: the only safe next step is to continue
/// reconciling, never to replay a write (QA I-50).
const String operationOutcomeUnknownNotice =
    '部分结果需要核实：请先核对恢复摘要，不要重复提交同一任务。';

enum _OperationBusy { start, cancel, resume }

/// Task card: real operation snapshot plus separate start / cancel / resume
/// actions. None of these actions is inferred locally; each one is delegated
/// to the injected contract callback and only a returned snapshot replaces the
/// displayed state.
class OperationCard extends StatefulWidget {
  const OperationCard({
    super.key,
    required this.operation,
    this.ownershipLabel,
    this.onStart,
    this.onCancel,
    this.onResume,
    this.onSaveAsWorkflow,
    this.replayed = false,
  });

  final OperationSnapshot operation;
  final String? ownershipLabel;

  /// Injected from [AssistantSessionContract.startOperationCard].
  final Future<OperationSnapshot> Function(String operationRef)? onStart;

  /// Injected from [AssistantSessionContract.cancelOperationCard].
  final Future<OperationSnapshot> Function(String operationRef)? onCancel;

  /// Injected from [AssistantSessionContract.resumeOperationCard].
  final Future<OperationSnapshot> Function(String operationRef)? onResume;

  /// Save understood business steps as a reusable workflow draft.
  final Future<void> Function(String operationId)? onSaveAsWorkflow;

  /// True when the backend reported an idempotent replay for this task.
  final bool replayed;

  @override
  State<OperationCard> createState() => _OperationCardState();
}

class _OperationCardState extends State<OperationCard> {
  late OperationSnapshot _current;
  _OperationBusy? _busy;
  bool _savingWorkflow = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _current = widget.operation;
  }

  @override
  void didUpdateWidget(covariant OperationCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.operation.operationId != widget.operation.operationId) {
      _current = widget.operation;
      _busy = null;
      _savingWorkflow = false;
      _error = null;
      return;
    }
    // Snapshots merge monotonically by revision; an older widget snapshot must
    // never overwrite what an action or hydrate just returned.
    if (widget.operation.revision >= _current.revision) {
      _current = widget.operation;
    }
  }

  Future<void> _run(_OperationBusy kind) async {
    if (_busy != null) return;
    final Future<OperationSnapshot> Function(String)? callback = switch (kind) {
      _OperationBusy.start => widget.onStart,
      _OperationBusy.cancel => widget.onCancel,
      _OperationBusy.resume => widget.onResume,
    };
    if (callback == null) return;
    setState(() {
      _busy = kind;
      _error = null;
    });
    try {
      final OperationSnapshot next = await callback(_current.operationId);
      if (!mounted) return;
      // Only the authoritative response replaces the snapshot.
      setState(() {
        _current = next;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = planActionErrorText(error);
      });
    } finally {
      if (mounted) {
        setState(() {
          _busy = null;
        });
      }
    }
  }

  Future<void> _saveAsWorkflow() async {
    if (_savingWorkflow) return;
    final callback = widget.onSaveAsWorkflow;
    if (callback == null) return;
    setState(() {
      _savingWorkflow = true;
      _error = null;
    });
    try {
      await callback(_current.operationId);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = planActionErrorText(error);
      });
    } finally {
      if (mounted) {
        setState(() {
          _savingWorkflow = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final OperationSnapshot snapshot = _current;
    final bool done = operationIsTerminal(snapshot);
    final bool pendingStart = snapshot.state == 'queued';
    final int? total = snapshot.total;
    final double value;
    if (done) {
      value = snapshot.state == 'succeeded'
          ? 1
          : (total != null && total > 0)
          ? (snapshot.completed / total).clamp(0, 1).toDouble()
          : 0;
    } else {
      value = (total != null && total > 0)
          ? (snapshot.completed / total).clamp(0, 1).toDouble()
          : 0;
    }
    final String? failureText = snapshot.errorCode == null
        ? null
        : () {
            final String mapped = planErrorCodeText(snapshot.errorCode!);
            return mapped.isNotEmpty ? mapped : snapshot.errorCode!;
          }();

    return Semantics(
      container: true,
      label: '任务：${operationStateLabel(snapshot.state)}',
      child: Container(
        key: Key('operation-card-${snapshot.operationId}'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: tea.surfaceRaised,
          borderRadius: BorderRadius.circular(tea.radiusControl),
          border: Border.all(color: tea.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Text(
                    '任务 · ${operationStateLabel(snapshot.state)}',
                    style: teaTextStyle(
                      context,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: tea.text,
                      height: 1.35,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  operationPhaseLabel(snapshot.phase),
                  key: Key('operation-phase-${snapshot.operationId}'),
                  style: teaTextStyle(
                    context,
                    fontSize: 11,
                    color: tea.textTertiary,
                    height: 1.35,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              '任务 ID：${snapshot.operationId}',
              key: Key('operation-id-${snapshot.operationId}'),
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.textTertiary,
                height: 1.35,
              ),
            ),
            if (widget.ownershipLabel != null)
              Text(
                '归属：${widget.ownershipLabel}',
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.textTertiary,
                  height: 1.35,
                ),
              ),
            const SizedBox(height: 4),
            Text(
              '已完成 ${snapshot.completed}'
              '${total != null ? ' / $total' : ''}'
              '${snapshot.failed > 0 ? ' · 失败 ${snapshot.failed}' : ''}',
              key: Key('operation-progress-${snapshot.operationId}'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 6),
            if (pendingStart)
              Text(
                '已提交，等待你开始执行。点「开始执行」后才会真正修改文件。',
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.textSecondary,
                  height: 1.4,
                ),
              )
            else
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: SizedBox(
                  height: 4,
                  child: Stack(
                    children: <Widget>[
                      Container(color: tea.hairline),
                      FractionallySizedBox(
                        widthFactor: value,
                        child: Container(color: tea.accent),
                      ),
                    ],
                  ),
                ),
              ),
            if (widget.replayed) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                operationReplayNotice,
                key: Key('operation-replay-${snapshot.operationId}'),
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.status,
                  height: 1.4,
                ),
              ),
            ],
            if (failureText != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                failureText,
                key: Key('operation-error-${snapshot.operationId}'),
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.danger,
                  height: 1.4,
                ),
              ),
            ],
            if (snapshot.state == 'outcome_unknown') ...<Widget>[
              const SizedBox(height: 6),
              Text(
                operationOutcomeUnknownNotice,
                key: Key('operation-outcome-unknown-${snapshot.operationId}'),
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.status,
                  height: 1.4,
                ),
              ),
            ],
            if (snapshot.resultSelectionRef != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                '结果收据：${snapshot.resultSelectionRef}'
                '（重新连接后按同一条任务与收据读回，不会重放写入）',
                key: Key('operation-receipt-${snapshot.operationId}'),
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.textTertiary,
                  height: 1.4,
                ),
              ),
            ],
            if (_error != null) ...<Widget>[
              const SizedBox(height: 6),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  key: Key('operation-error-message-${snapshot.operationId}'),
                  style: teaTextStyle(
                    context,
                    fontSize: 11,
                    color: tea.danger,
                    height: 1.4,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                if (pendingStart && widget.onStart != null)
                  TeaButton(
                    key: Key('operation-start-${snapshot.operationId}'),
                    label: _busy == _OperationBusy.start
                        ? '正在执行…'
                        : '开始执行',
                    variant: TeaButtonVariant.primary,
                    size: TeaButtonSize.small,
                    onPressed: _busy != null
                        ? null
                        : () => _run(_OperationBusy.start),
                  ),
                if (snapshot.canCancel && widget.onCancel != null)
                  TeaButton(
                    key: Key('operation-cancel-${snapshot.operationId}'),
                    label: _busy == _OperationBusy.cancel
                        ? '正在取消…'
                        : '取消任务',
                    variant: TeaButtonVariant.secondary,
                    size: TeaButtonSize.small,
                    onPressed: _busy != null
                        ? null
                        : () => _run(_OperationBusy.cancel),
                  ),
                if (snapshot.canResume && widget.onResume != null)
                  TeaButton(
                    key: Key('operation-resume-${snapshot.operationId}'),
                    label: _busy == _OperationBusy.resume
                        ? '正在继续…'
                        : '继续任务',
                    variant: TeaButtonVariant.primary,
                    size: TeaButtonSize.small,
                    onPressed: _busy != null
                        ? null
                        : () => _run(_OperationBusy.resume),
                  ),
                if (done && !snapshot.canResume)
                  Text(
                    '任务已结束',
                    style: teaTextStyle(
                      context,
                      fontSize: 11,
                      color: tea.textTertiary,
                      height: 1.35,
                    ),
                  ),
                if (done && widget.onSaveAsWorkflow != null)
                  TeaButton(
                    key: Key('operation-save-workflow-${snapshot.operationId}'),
                    label: _savingWorkflow ? '正在生成草稿…' : '保存为常用流程',
                    variant: TeaButtonVariant.ghost,
                    size: TeaButtonSize.small,
                    onPressed: _savingWorkflow || _busy != null
                        ? null
                        : _saveAsWorkflow,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
