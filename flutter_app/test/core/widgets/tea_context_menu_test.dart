import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'widget_test_support.dart';

void main() {
  for (final TeaThemeCase tc in teaThemeCases) {
    group('TeaContextMenu ${tc.name}', () {
      testWidgets('键盘上下跳过禁用项，Enter 选择并关闭', (tester) async {
        Future<TeaMenuItem?>? selector;
        var opened = 0;
        var disabled = 0;
        var deleted = 0;
        final List<TeaMenuEntry> entries = <TeaMenuEntry>[
          TeaMenuItem(label: '打开', onSelected: () => opened++),
          TeaMenuItem(
            label: '禁用项',
            enabled: false,
            onSelected: () => disabled++,
          ),
          const TeaMenuDivider(),
          TeaMenuItem(
            label: '删除',
            danger: true,
            shortcut: 'Del',
            onSelected: () => deleted++,
          ),
        ];
        await pumpTeaHost(
          tester,
          themeCase: tc,
          builder: (BuildContext context) {
            return Scaffold(
              body: Stack(
                children: <Widget>[
                  Positioned(
                    left: 40,
                    top: 40,
                    child: TeaButton(
                      key: const ValueKey<String>('open-menu'),
                      label: '打开菜单',
                      onPressed: () {
                        selector = TeaContextMenu.show(
                          context: context,
                          globalPosition: const Offset(120, 120),
                          semanticLabel: '素材操作',
                          entries: entries,
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
        await tester.tap(find.byKey(const ValueKey<String>('open-menu')));
        await tester.pump();
        await tester.pump();
        expect(find.text('打开'), findsOneWidget);
        expect(find.text('禁用项'), findsOneWidget);
        expect(find.text('删除'), findsOneWidget);
        final Iterable<Container> ancestors = tester.widgetList<Container>(
          find.ancestor(of: find.text('打开'), matching: find.byType(Container)),
        );
        expect(
          ancestors.any(
            (Container c) =>
                c.decoration is BoxDecoration &&
                (c.decoration! as BoxDecoration).color ==
                    tc.tokens.surfaceRaised,
          ),
          isTrue,
        );
        // 初始高亮首个可用项“打开”。
        bool isHighlighted(String label) {
          final Iterable<Container> items = tester.widgetList<Container>(
            find.ancestor(
              of: find.text(label),
              matching: find.byType(Container),
            ),
          );
          return items.any(
            (Container c) =>
                c.decoration is BoxDecoration &&
                (c.decoration! as BoxDecoration).border is Border &&
                ((c.decoration! as BoxDecoration).border! as Border)
                        .top
                        .color ==
                    tc.tokens.accent,
          );
        }

        expect(isHighlighted('打开'), isTrue);
        expect(isHighlighted('删除'), isFalse);
        await pressTeaKey(tester, LogicalKeyboardKey.arrowDown);
        expect(isHighlighted('打开'), isFalse);
        expect(isHighlighted('删除'), isTrue);
        await pressTeaKey(tester, LogicalKeyboardKey.arrowDown);
        expect(isHighlighted('打开'), isTrue);
        await pressTeaKey(tester, LogicalKeyboardKey.arrowUp);
        expect(isHighlighted('删除'), isTrue);
        await pressTeaKey(tester, LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.text('删除'), findsNothing);
        final TeaMenuItem? picked = await selector!;
        expect(picked?.label, '删除');
        expect(deleted, 1);
        expect(opened, 0);
        expect(disabled, 0);
      });

      testWidgets('Esc 与点击外部关闭并返回 null；点击条目选中', (tester) async {
        Future<TeaMenuItem?>? selector;
        var opened = 0;
        final List<TeaMenuEntry> entries = <TeaMenuEntry>[
          TeaMenuItem(label: '打开', onSelected: () => opened++),
        ];
        await pumpTeaHost(
          tester,
          themeCase: tc,
          builder: (BuildContext context) {
            return Scaffold(
              body: Stack(
                children: <Widget>[
                  Positioned(
                    left: 40,
                    top: 40,
                    child: TeaButton(
                      key: const ValueKey<String>('open-menu'),
                      label: '打开菜单',
                      onPressed: () {
                        selector = TeaContextMenu.show(
                          context: context,
                          globalPosition: const Offset(120, 120),
                          entries: entries,
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
        // Esc 关闭。
        await tester.tap(find.byKey(const ValueKey<String>('open-menu')));
        await tester.pump();
        await tester.pump();
        expect(find.text('打开'), findsOneWidget);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('打开'), findsNothing);
        expect(await selector!, isNull);
        expect(opened, 0);
        // 点击外部关闭。
        await tester.tap(find.byKey(const ValueKey<String>('open-menu')));
        await tester.pump();
        await tester.pump();
        expect(find.text('打开'), findsOneWidget);
        await tester.tapAt(const Offset(500, 400));
        await tester.pumpAndSettle();
        expect(find.text('打开'), findsNothing);
        expect(await selector!, isNull);
        expect(opened, 0);
        // 点击条目选中并关闭。
        await tester.tap(find.byKey(const ValueKey<String>('open-menu')));
        await tester.pump();
        await tester.pump();
        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();
        expect(find.text('打开'), findsNothing);
        expect((await selector!)?.label, '打开');
        expect(opened, 1);
      });

      testWidgets('旧菜单未关闭时再次 show，旧 Future 以 null 完成且新菜单正常', (tester) async {
        Future<TeaMenuItem?>? firstSelector;
        Future<TeaMenuItem?>? secondSelector;
        BuildContext? hostContext;
        var firstSelected = 0;
        var secondSelected = 0;
        await pumpTeaHost(
          tester,
          themeCase: tc,
          builder: (BuildContext context) {
            hostContext = context;
            return Scaffold(
              body: Stack(
                children: <Widget>[
                  Positioned(
                    left: 40,
                    top: 40,
                    child: TeaButton(
                      key: const ValueKey<String>('open-first'),
                      label: '打开首个菜单',
                      onPressed: () {
                        firstSelector = TeaContextMenu.show(
                          context: context,
                          globalPosition: const Offset(120, 120),
                          entries: <TeaMenuEntry>[
                            TeaMenuItem(
                              label: '第一项',
                              onSelected: () => firstSelected++,
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
        await tester.tap(find.byKey(const ValueKey<String>('open-first')));
        await tester.pump();
        await tester.pump();
        expect(find.text('第一项'), findsOneWidget);
        expect(firstSelector, isNotNull);
        // 首个菜单仍打开时再次调用 show：旧菜单应取消，旧 Future 以 null 完成。
        secondSelector = TeaContextMenu.show(
          context: hostContext!,
          globalPosition: const Offset(360, 120),
          entries: <TeaMenuEntry>[
            TeaMenuItem(label: '第二项', onSelected: () => secondSelected++),
          ],
        );
        await tester.pump();
        await tester.pump();
        expect(await firstSelector!, isNull);
        expect(find.text('第一项'), findsNothing);
        expect(find.text('第二项'), findsOneWidget);
        await tester.tap(find.text('第二项'));
        await tester.pumpAndSettle();
        expect(find.text('第二项'), findsNothing);
        expect((await secondSelector)?.label, '第二项');
        expect(secondSelected, 1);
        expect(firstSelected, 0);
      });
    });
  }
}
