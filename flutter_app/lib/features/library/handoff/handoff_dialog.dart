import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/contracts/selection_contract.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'handoff_gateway.dart';
import 'handoff_models.dart';

/// 交接确认弹窗（A3-08）。
///
/// 交接必须先让用户看清交的是什么：条数、是否截断，以及截断时只包含已加载
/// 的那一部分。它不会隐式扩展集合，真正的固定集合由 Rust `snapshot_selection`
/// 落定；任何执行仍需用户在任务卡上确认。
class HandoffDialog extends ConsumerStatefulWidget {
  const HandoffDialog({
    super.key,
    required this.snapshot,
    required this.onClose,
    required this.onHandedOff,
    this.query = '',
    this.activeConversationRef,
    this.activeConversationArchived = false,
  });

  /// 当前素材库多选快照（只读使用，不修改共享选择）。
  final SelectionSnapshot snapshot;

  /// 打开时的搜索框原始内容，用于保存可读来源名。
  final String query;

  /// 取消 / 关闭。
  final VoidCallback onClose;

  /// 交接成功回调；结果一次带全后端与标题口径，页面不再自行拼装。
  final ValueChanged<HandoffResult> onHandedOff;

  /// 当前活动会话；为空、空串或已归档时新建「素材库交接」会话。
  final String? activeConversationRef;

  /// 当前活动会话是否已归档（归档会话不能承接交接）。
  final bool activeConversationArchived;

  @override
  ConsumerState<HandoffDialog> createState() => _HandoffDialogState();
}

class _HandoffDialogState extends ConsumerState<HandoffDialog> {
  bool _busy = false;
  TeaAppError? _error;

  int get _count => widget.snapshot.count;

  int get _snapshotTotal =>
      widget.snapshot.truncated ? widget.snapshot.selectionTotal : _count;

  Future<void> _cancel() async {
    if (_busy) return;
    setState(() {
      _error = null;
    });
    widget.onClose();
  }

  Future<void> _confirm() async {
    if (_busy || _count == 0) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final HandoffGateway gateway = ref.read(handoffGatewayProvider);
    try {
      final HandoffResult result = await teaGuard<HandoffResult>(() async {
        final String description = describeHandoffQuery(widget.query);
        final SelectionView view = await gateway.snapshotSelection(
          query: description,
          assetIds: widget.snapshot.selected.toList(growable: false),
          total: _snapshotTotal,
        );
        final String? activeRef = widget.activeConversationRef;
        final bool reuseActive =
            activeRef != null &&
            activeRef.isNotEmpty &&
            !widget.activeConversationArchived;
        final String conversationRef = reuseActive
            ? activeRef
            : await gateway.createConversation('素材库交接');
        await gateway.linkConversation(
          conversationRef: conversationRef,
          kind: 'selection',
          reference: view.selectionRef,
        );
        // 标题/条数一律用真正进入快照的项数（= 已加载的选中数），不是截断前
        // 的匹配总数，否则会写成「交接的 9000 项」却只有 200 项。
        return HandoffResult(
          conversationRef: conversationRef,
          selectionRef: view.selectionRef,
          query: description,
          snapshot: _count,
        );
      }, operation: 'handoff');
      if (!mounted) return;
      setState(() {
        _busy = false;
      });
      widget.onHandedOff(result);
    } catch (error, stackTrace) {
      final TeaAppError appError = error is TeaAppError
          ? error
          : TeaAppError.from(
              error,
              requestId: RequestId.next('handoff'),
              durationMs: 0,
              stackTrace: stackTrace,
            );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = appError;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final int count = _count;
    final bool truncated = widget.snapshot.truncated;
    final int selectionTotal = widget.snapshot.selectionTotal;
    final TeaAppError? error = _error;
    return TeaDialog(
      key: const ValueKey<String>('handoff-dialog'),
      title: '交给助手',
      maxWidth: 460,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '将把 $count 项素材交给助手。交接是固定快照：之后你在素材库里改选、'
            '换筛选，都不会改变这份集合。',
            style: teaTextStyle(
              context,
              fontSize: 13,
              color: tea.textSecondary,
              height: 1.5,
            ),
          ),
          if (truncated) ...<Widget>[
            const SizedBox(height: 10),
            TeaBanner(
              key: const ValueKey<String>('handoff-truncated'),
              tone: TeaBannerTone.status,
              message:
                  '当前条件共匹配 $selectionTotal 项，但只加载了 $count 项。'
                  '这次交接只包含这 $count 项；需要其余素材时请先收窄条件再次交接。',
            ),
          ],
          const SizedBox(height: 10),
          Text(
            '交接不会移动、导出或删除任何文件，也不会自动开始打标。'
            '助手拿到的是这些素材的引用；任何执行仍需要你在任务卡上确认。',
            style: teaTextStyle(
              context,
              fontSize: 11.5,
              color: tea.textTertiary,
              height: 1.5,
            ),
          ),
          if (error != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              '交接失败：${handoffErrorText(error)}',
              key: const ValueKey<String>('handoff-error'),
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.danger,
                height: 1.45,
              ),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        TeaButton(
          key: const ValueKey<String>('handoff-cancel'),
          label: '取消',
          onPressed: _busy ? null : () => unawaited(_cancel()),
        ),
        TeaButton(
          key: const ValueKey<String>('handoff-confirm'),
          label: _busy ? '正在固定集合…' : '交给助手',
          variant: TeaButtonVariant.primary,
          autofocus: count > 0,
          loading: _busy,
          onPressed: _busy || count == 0 ? null : () => unawaited(_confirm()),
        ),
      ],
    );
  }
}

/// 打开交接确认弹窗，返回用户确认的交接结果；取消返回 null。
Future<HandoffResult?> showHandoffDialog({
  required BuildContext context,
  required SelectionSnapshot snapshot,
  String query = '',
  String? activeConversationRef,
  bool activeConversationArchived = false,
  bool barrierDismissible = true,
}) {
  return showTeaDialog<HandoffResult>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (BuildContext dialogContext) {
      return HandoffDialog(
        snapshot: snapshot,
        query: query,
        activeConversationRef: activeConversationRef,
        activeConversationArchived: activeConversationArchived,
        onClose: () => Navigator.of(dialogContext).pop(),
        onHandedOff: (HandoffResult result) =>
            Navigator.of(dialogContext).pop(result),
      );
    },
  );
}
