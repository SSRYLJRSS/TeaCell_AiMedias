import 'dart:async';

import 'package:flutter/services.dart'
    show KeyDownEvent, KeyEvent, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../theme/tea_theme.dart';
import 'tea_focus.dart';

/// 打开茶馆模态对话框：带主题化 barrier、Esc 关闭与闭环焦点限制。
Future<T?> showTeaDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
  String? barrierLabel,
}) {
  final tea = context.tea;
  return showDialog<T>(
    context: context,
    builder: builder,
    barrierDismissible: barrierDismissible,
    barrierColor: tea.overlay.withValues(alpha: 0.42),
    barrierLabel: barrierLabel,
    useRootNavigator: useRootNavigator,
    traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
  );
}

/// 茶馆对话框面板：标题、说明、内容区与右对齐操作区。
///
/// 内部自带 Esc 关闭（`Navigator.maybePop`）与闭环焦点域；
/// 通常通过 [showTeaDialog] 打开。
class TeaDialog extends StatelessWidget {
  const TeaDialog({
    super.key,
    required this.title,
    this.description,
    this.child,
    this.actions = const <Widget>[],
    this.icon,
    this.maxWidth = 440,
  });

  final String title;
  final String? description;
  final Widget? child;
  final List<Widget> actions;
  final IconData? icon;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final hasDescription = description != null && description!.isNotEmpty;
    final hasBody = hasDescription || child != null;
    return FocusScope(
      autofocus: true,
      onKeyEvent: (FocusNode node, KeyEvent event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          unawaited(Navigator.of(context).maybePop());
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Dialog(
        backgroundColor: tea.surfaceRaised,
        surfaceTintColor: tea.surfaceRaised,
        shadowColor: tea.overlay.withValues(alpha: 0.45),
        elevation: 8,
        insetPadding: const EdgeInsets.all(24),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tea.radiusCard),
          side: BorderSide(color: tea.border, width: 1),
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (icon != null) ...<Widget>[
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(icon, size: 18, color: tea.textSecondary),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          title,
                          style: teaTextStyle(
                            context,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: tea.text,
                            height: 1.3,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (hasBody)
                Flexible(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      18,
                      10,
                      18,
                      actions.isEmpty ? 16 : 0,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        if (hasDescription)
                          Text(
                            description!,
                            style: teaTextStyle(
                              context,
                              fontSize: 12.5,
                              color: tea.textSecondary,
                              height: 1.55,
                            ),
                          ),
                        if (hasDescription && child != null)
                          const SizedBox(height: 10),
                        if (child != null) child!,
                      ],
                    ),
                  ),
                )
              else if (actions.isEmpty)
                const SizedBox(height: 16),
              if (actions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                  child: Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: actions,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
