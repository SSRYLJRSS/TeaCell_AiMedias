import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';

/// Plan / operation / selection card helpers (W3-B).
///
/// All labels here are display-only projections of real DTO snapshots; none of
/// them invent a path, approval reference or origin name. Approval actions only
/// forward `planId + reviewRef` to the injected session contract callback and
/// never mutate the plan optimistically.

const Map<String, String> _cardCapabilityLabels = <String, String>{
  'assets.search': '搜索素材',
  'imports.prepare': '准备导入',
  'imports.submit': '执行导入',
  'tagging.prepare': '准备打标',
  'tagging.submit': '执行打标',
  'exports.prepare': '准备复制导出',
  'exports.submit': '复制导出',
  'assets.move.prepare': '准备移动',
  'assets.move.submit': '执行移动',
  'assets.trash.prepare': '准备移入回收站',
  'assets.trash.submit': '移入回收站',
  'assets.restore.prepare': '准备恢复',
  'assets.restore.submit': '执行恢复',
  'trash.empty.prepare': '准备清空回收站',
  'trash.empty.submit': '清空回收站',
  'operations.get': '查看任务',
  'operations.cancel': '取消任务',
  'operations.resume': '恢复任务',
  'plans.approve': '批准计划',
  'workflows.load': '读取流程',
  'workflows.prepare': '准备流程',
  'workflows.submit': '执行流程',
};

/// Old Tauri wording is kept here on purpose: `exports` must say "复制导出"
/// rather than "执行导出" so reviewers never mistake a copy for a move.
String planCardCapabilityLabel(String capability) {
  return _cardCapabilityLabels[capability] ?? planCapabilityLabel(capability);
}

/// Origin label shown on the plan card. External MCP plans carry the pairing
/// name as it exists *now*; if the pairing is gone the backend omits it and we
/// say so instead of showing a stale name.
String planOriginDisplayLabel(PlanPreview plan) {
  final String? raw = plan.originLabel?.trim();
  final bool hasLabel = raw != null && raw.isNotEmpty;
  final String normalized = plan.originKind
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '');
  switch (normalized) {
    case 'mcp':
      return hasLabel ? '外部客户端：$raw' : '外部客户端（已不在配对列表中）';
    case 'pi':
      return hasLabel ? raw : '内置助手';
    case 'gui':
      return hasLabel ? raw : '本机界面';
    default:
      return hasLabel ? raw : plan.originKind;
  }
}

/// Target line differs per capability; a `targetRef` is an opaque token, so
/// the readable path stays in the backend summary and is never fabricated.
String planTargetDisplayLabel(String capability) {
  if (capability.startsWith('exports.')) return '复制到：已授权目录';
  if (capability.startsWith('imports.')) return '入库到：目标分库';
  if (capability.startsWith('assets.move.')) return '移动到：库内目标位置';
  return '目标：已授权范围';
}

bool planIsExpired(PlanPreview plan, {int? nowUnixSeconds}) {
  final int now = nowUnixSeconds ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
  return plan.expiresAtUnixSeconds <= now;
}

String planExpiryText(int expiresAtUnixSeconds, {required int nowUnixSeconds}) {
  final int remainMs = (expiresAtUnixSeconds - nowUnixSeconds) * 1000;
  if (remainMs <= 0) return '已过期';
  final int minutes = (remainMs / 60000).ceil();
  if (minutes < 60) return '$minutes 分钟后过期';
  return '${(minutes / 60).ceil()} 小时后过期';
}

String planMoneyLimitText(MoneyLimit limit) {
  return '${(limit.amountMicrounits / 1000000).toStringAsFixed(2)} '
      '${limit.currency}';
}

/// Readable error copy keyed on `TeaAppError.code`; the raw backend message is
/// only used when a code has no dedicated wording.
String planErrorCodeText(String code, {bool workflow = false}) {
  switch (code) {
    case TeaErrorCodes.planChanged:
      return workflow ? '流程内容已变化，请重新准备。' : '计划内容已变化，请重新准备。';
    case TeaErrorCodes.grantRevoked:
      return '目录授权已被撤销，请重新选择并授权目录后再试。';
    case TeaErrorCodes.unauthorized:
      return '当前操作未获授权，请在可信界面重新确认。';
    case TeaErrorCodes.maintenanceActive:
      return '总仓维护中，维护结束后再试。';
    case 'PLAN_EXPIRED':
    case 'APPROVAL_EXPIRED':
    case 'REFERENCE_EXPIRED':
      return '计划已过期，请重新准备。';
    case 'APPROVAL_REQUIRED':
      return '该计划尚未获得批准。';
    case 'WORKFLOW_ARCHIVED':
      return '这个常用流程已停用，不能再产生新计划；历史版本仍可查看。';
    case 'IDEMPOTENCY_CONFLICT':
      return '这次请求与之前的任务冲突，请刷新后核对结果。';
    default:
      return '';
  }
}

String planActionErrorText(Object error, {String operation = 'plan-action'}) {
  final TeaAppError tea = assistantErrorFrom(error, operation: operation);
  final String mapped = planErrorCodeText(tea.code);
  if (mapped.isNotEmpty) return mapped;
  return tea.message.trim().isNotEmpty ? tea.message : error.toString();
}

String workflowActionErrorText(
  Object error, {
  String operation = 'workflow-action',
}) {
  final TeaAppError tea = assistantErrorFrom(error, operation: operation);
  final String mapped = planErrorCodeText(tea.code, workflow: true);
  if (mapped.isNotEmpty) return mapped;
  return tea.message.trim().isNotEmpty ? tea.message : error.toString();
}

enum _PlanBusy { approve, reject }

/// Plan card: the first line names the origin so reviewers see external
/// requests immediately; permanent-trash plans are read-only and never offer
/// approve/reject here.
class PlanCard extends StatefulWidget {
  const PlanCard({
    super.key,
    required this.plan,
    this.ownershipLabel,
    this.onApprove,
    this.onReject,
    this.nowUnixSeconds,
    this.highlighted = false,
  });

  final PlanPreview plan;

  /// Which conversation (or global pending list) owns this card; display only.
  final String? ownershipLabel;

  /// Injected from [AssistantSessionContract.approvePlanCard] by the panel.
  final Future<ApprovalResult> Function(String planId, String reviewRef)?
      onApprove;

  /// Injected from [AssistantSessionContract.rejectPlanCard] by the panel.
  final Future<ApprovalResult> Function(String planId, String reviewRef)?
      onReject;

  /// Test seam for the expiry countdown; defaults to real wall clock.
  final int Function()? nowUnixSeconds;
  final bool highlighted;

  @override
  State<PlanCard> createState() => _PlanCardState();
}

class _PlanCardState extends State<PlanCard> {
  _PlanBusy? _busy;
  String? _error;
  ApprovalResult? _decision;

  int get _now {
    return widget.nowUnixSeconds?.call() ??
        DateTime.now().millisecondsSinceEpoch ~/ 1000;
  }

  @override
  void didUpdateWidget(covariant PlanCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.plan.planId != widget.plan.planId) {
      // Different plan (or a different conversation's card): never carry an
      // old error or decision into the new card.
      _busy = null;
      _error = null;
      _decision = null;
    }
  }

  Future<void> _decide({required bool approve}) async {
    if (_busy != null) return;
    final Future<ApprovalResult> Function(String, String)? callback =
        approve ? widget.onApprove : widget.onReject;
    if (callback == null) return;
    setState(() {
      _busy = approve ? _PlanBusy.approve : _PlanBusy.reject;
      _error = null;
    });
    try {
      final ApprovalResult result = await callback(
        widget.plan.planId,
        widget.plan.reviewRef,
      );
      if (!mounted) return;
      // Only a successful backend response changes the displayed status.
      setState(() {
        _decision = result;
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

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final PlanPreview plan = widget.plan;
    final bool expired = plan.isPending && planIsExpired(plan, nowUnixSeconds: _now);
    final String effectiveStatus =
        _decision?.reviewStatus ?? plan.reviewStatus;
    final bool pending = plan.isPending &&
        effectiveStatus == 'pending' &&
        _decision == null &&
        !plan.isPermanentTrash;
    final bool showActions = pending &&
        (widget.onApprove != null || widget.onReject != null);

    final List<Widget> meta = <Widget>[
      if (plan.scope.selectionRef != null)
        _metaLine(context, '范围：已选素材集合（已冻结）'),
      if (plan.scope.sourceRef != null)
        _metaLine(context, '来源：已授权目录'),
      if (plan.scope.targetRef != null)
        _metaLine(context, planTargetDisplayLabel(plan.capability)),
      if (plan.scope.model != null)
        _metaLine(context, '模型：${plan.scope.model}'),
      _metaLine(
        context,
        '冻结范围：${plan.itemCount} 项（批准后新导入的素材不在本计划内）',
      ),
      _metaLine(context, '预算上限：${plan.budget.maxItems} 项'),
      if (plan.budget.maxRequests > 0)
        _metaLine(context, '请求上限：${plan.budget.maxRequests}'),
      if (plan.budget.maxTokens > 0)
        _metaLine(context, 'Token 上限：${plan.budget.maxTokens}'),
      if (plan.budget.maxSeconds > 0)
        _metaLine(context, '时长上限：${plan.budget.maxSeconds} 秒'),
      if (plan.budget.monetaryLimit != null)
        _metaLine(
          context,
          '费用上限：${planMoneyLimitText(plan.budget.monetaryLimit!)}',
        ),
    ];

    return Semantics(
      container: true,
      label: '计划：${planCardCapabilityLabel(plan.capability)}',
      child: Container(
        key: Key('plan-card-${plan.planId}'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: tea.surfaceRaised,
          borderRadius: BorderRadius.circular(tea.radiusControl),
          border: Border.all(
            color: widget.highlighted ? tea.status : tea.border,
            width: widget.highlighted ? 2 : 1,
          ),
          boxShadow:
              widget.highlighted ? teaFocusRing(tea, spread: 1) : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // QA I-35: the very first line of the card names who started it.
            Text(
              '发起方：${planOriginDisplayLabel(plan)}',
              key: Key('plan-origin-${plan.planId}'),
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.textSecondary,
                height: 1.35,
              ),
            ),
            if (widget.ownershipLabel != null) ...<Widget>[
              const SizedBox(height: 2),
              Text(
                '归属：${widget.ownershipLabel}',
                key: Key('plan-ownership-${plan.planId}'),
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.textTertiary,
                  height: 1.35,
                ),
              ),
            ],
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Text(
                    '${planCardCapabilityLabel(plan.capability)} · '
                    '${plan.itemCount} 项',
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
                  plan.isPending && !plan.isPermanentTrash && _decision == null
                      ? (expired
                            ? '已过期'
                            : planExpiryText(
                                plan.expiresAtUnixSeconds,
                                nowUnixSeconds: _now,
                              ))
                      : planReviewStatusLabel(effectiveStatus),
                  key: Key('plan-status-${plan.planId}'),
                  style: teaTextStyle(
                    context,
                    fontSize: 11,
                    color: expired ? tea.status : tea.textTertiary,
                    height: 1.35,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              plan.summary,
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 6),
            ...meta,
            if (plan.isPermanentTrash) ...<Widget>[
              const SizedBox(height: 8),
              Container(
                key: Key('plan-permanent-readonly-${plan.planId}'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: tea.statusSoft,
                  borderRadius: BorderRadius.circular(tea.radiusControl),
                  border: Border.all(color: tea.status),
                ),
                child: Text(
                  '永久清空回收站计划只读：需要您在回收站界面单独确认，'
                  '这里不能批准或拒绝，也不会创建清空任务。',
                  style: teaTextStyle(
                    context,
                    fontSize: 11,
                    color: tea.textSecondary,
                    height: 1.4,
                  ),
                ),
              ),
            ],
            if (_decision != null) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                _decision!.reviewStatus == 'approved'
                    ? '已批准。执行仍需在任务卡中由你明确开始。'
                    : '已拒绝；该计划已失效，没有创建任何任务。',
                key: Key('plan-decision-${plan.planId}'),
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.textSecondary,
                  height: 1.4,
                ),
              ),
            ] else if (effectiveStatus == 'approved' &&
                !plan.isPermanentTrash) ...<Widget>[
              const SizedBox(height: 8),
              Text(
                '已批准。执行仍需在任务卡中由你明确开始。',
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.textSecondary,
                  height: 1.4,
                ),
              ),
            ],
            if (_error != null) ...<Widget>[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  key: Key('plan-error-${plan.planId}'),
                  style: teaTextStyle(
                    context,
                    fontSize: 11,
                    color: tea.danger,
                    height: 1.4,
                  ),
                ),
              ),
            ],
            if (showActions) ...<Widget>[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  if (widget.onApprove != null)
                    TeaButton(
                      key: Key('plan-approve-${plan.planId}'),
                      label: _busy == _PlanBusy.approve
                          ? '正在确认…'
                          : expired
                          ? '计划已过期'
                          : '确认此计划',
                      variant: TeaButtonVariant.primary,
                      size: TeaButtonSize.small,
                      onPressed: _busy != null || expired
                          ? null
                          : () => _decide(approve: true),
                    ),
                  if (widget.onReject != null)
                    TeaButton(
                      key: Key('plan-reject-${plan.planId}'),
                      label: _busy == _PlanBusy.reject ? '正在拒绝…' : '拒绝',
                      variant: TeaButtonVariant.ghost,
                      size: TeaButtonSize.small,
                      onPressed: _busy != null || expired
                          ? null
                          : () => _decide(approve: false),
                    ),
                  Text(
                    '仅确认范围，不代替执行',
                    style: teaTextStyle(
                      context,
                      fontSize: 11,
                      color: tea.textTertiary,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _metaLine(BuildContext context, String text) {
    final tea = context.tea;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Text(
        text,
        style: teaTextStyle(
          context,
          fontSize: 11,
          color: tea.textTertiary,
          height: 1.35,
        ),
      ),
    );
  }
}
