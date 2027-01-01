import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'widget_test_support.dart';

void main() {
  for (final TeaThemeCase tc in teaThemeCases) {
    group('TeaDialog ${tc.name}', () {
      testWidgets('模态 barrier、Esc 关闭并返回 null', (tester) async {
        String? result = 'unset';
        await pumpTeaHost(
          tester,
          themeCase: tc,
          builder: (BuildContext context) {
            return Scaffold(
              body: Center(
                child: TeaButton(
                  key: const ValueKey<String>('open-dialog'),
                  label: '打开',
                  onPressed: () async {
                    result = await showTeaDialog<String>(
                      context: context,
                      builder: (BuildContext dialogContext) => TeaDialog(
                        title: '删除素材',
                        description: '删除后不可恢复',
                        icon: Icons.warning_amber_rounded,
                        actions: <Widget>[
                          TeaButton(
                            label: '取消',
                            onPressed: () =>
                                Navigator.of(dialogContext).pop('cancel'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            );
          },
        );
        await tester.tap(find.byKey(const ValueKey<String>('open-dialog')));
        await tester.pumpAndSettle();
        expect(find.byType(TeaDialog), findsOneWidget);
        expect(find.text('删除素材'), findsOneWidget);
        expect(find.text('删除后不可恢复'), findsOneWidget);
        expect(
          boxDecorationsUnder(
            tester,
            find.byType(TeaDialog),
          ).any((BoxDecoration d) => d.color == tc.tokens.surfaceRaised),
          isTrue,
        );
        final Iterable<ModalBarrier> barriers = tester.widgetList<ModalBarrier>(
          find.byType(ModalBarrier),
        );
        expect(
          barriers.any(
            (ModalBarrier b) =>
                b.color == tc.tokens.overlay.withValues(alpha: 0.42),
          ),
          isTrue,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(TeaDialog), findsNothing);
        expect(result, isNull);
      });

      testWidgets('Tab 焦点闭环限制在对话框内，不会逃到背景', (tester) async {
        final FocusNode backgroundNode = FocusNode();
        final FocusNode cancelNode = FocusNode();
        final FocusNode confirmNode = FocusNode();
        addTearDown(backgroundNode.dispose);
        addTearDown(cancelNode.dispose);
        addTearDown(confirmNode.dispose);
        await pumpTeaHost(
          tester,
          themeCase: tc,
          builder: (BuildContext context) {
            return Scaffold(
              body: Center(
                child: TeaButton(
                  key: const ValueKey<String>('background-button'),
                  focusNode: backgroundNode,
                  label: '背景按钮',
                  onPressed: () async {
                    await showTeaDialog<void>(
                      context: context,
                      builder: (BuildContext dialogContext) => TeaDialog(
                        title: '确认删除',
                        description: '删除后不可恢复，是否继续？',
                        actions: <Widget>[
                          TeaButton(
                            focusNode: cancelNode,
                            label: '取消',
                            onPressed: () => Navigator.of(dialogContext).pop(),
                          ),
                          TeaButton(
                            focusNode: confirmNode,
                            label: '删除',
                            variant: TeaButtonVariant.danger,
                            onPressed: () => Navigator.of(dialogContext).pop(),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            );
          },
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('background-button')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(TeaDialog), findsOneWidget);
        final Set<String> visited = <String>{};
        for (var step = 0; step < 6; step++) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          final FocusNode? primary = FocusManager.instance.primaryFocus;
          expect(primary, isNotNull);
          expect(
            primary!.context?.findAncestorWidgetOfExactType<TeaDialog>(),
            isNotNull,
            reason: '第 ${step + 1} 次 Tab 后焦点仍在对话框内',
          );
          expect(backgroundNode.hasFocus, isFalse);
          if (cancelNode.hasFocus) visited.add('cancel');
          if (confirmNode.hasFocus) visited.add('confirm');
        }
        expect(visited, containsAll(<String>['cancel', 'confirm']));
      });

      testWidgets('操作按钮返回结果，barrier 点击关闭返回 null', (tester) async {
        String? result = 'unset';
        await pumpTeaHost(
          tester,
          themeCase: tc,
          builder: (BuildContext context) {
            return Scaffold(
              body: Center(
                child: TeaButton(
                  key: const ValueKey<String>('open'),
                  label: '打开',
                  onPressed: () async {
                    result = await showTeaDialog<String>(
                      context: context,
                      builder: (BuildContext dialogContext) => TeaDialog(
                        title: '导出设置',
                        description: '选择导出方式',
                        actions: <Widget>[
                          TeaButton(
                            key: const ValueKey<String>('dialog-cancel'),
                            label: '取消',
                            onPressed: () =>
                                Navigator.of(dialogContext).pop('cancel'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            );
          },
        );
        await tester.tap(find.byKey(const ValueKey<String>('open')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('dialog-cancel')));
        await tester.pumpAndSettle();
        expect(find.byType(TeaDialog), findsNothing);
        expect(result, 'cancel');
        result = 'unset';
        await tester.tap(find.byKey(const ValueKey<String>('open')));
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(8, 8));
        await tester.pumpAndSettle();
        expect(find.byType(TeaDialog), findsNothing);
        expect(result, isNull);
      });

      testWidgets('barrierDismissible 为 false 时 Esc 仍关闭对话框', (tester) async {
        String? result = 'unset';
        await pumpTeaHost(
          tester,
          themeCase: tc,
          builder: (BuildContext context) {
            return Scaffold(
              body: Center(
                child: TeaButton(
                  key: const ValueKey<String>('open-modal'),
                  label: '打开',
                  onPressed: () async {
                    result = await showTeaDialog<String>(
                      context: context,
                      barrierDismissible: false,
                      builder: (BuildContext dialogContext) => TeaDialog(
                        title: '只读提示',
                        actions: <Widget>[
                          TeaButton(
                            label: '知道了',
                            onPressed: () =>
                                Navigator.of(dialogContext).pop('ok'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            );
          },
        );
        await tester.tap(find.byKey(const ValueKey<String>('open-modal')));
        await tester.pumpAndSettle();
        expect(find.byType(TeaDialog), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(TeaDialog), findsNothing);
        expect(result, isNull);
      });
    });
  }
}
