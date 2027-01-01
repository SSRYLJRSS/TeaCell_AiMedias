import 'package:flutter/semantics.dart' show SemanticsData;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'widget_test_support.dart';

void main() {
  for (final TeaThemeCase tc in teaThemeCases) {
    group('TeaTabs ${tc.name}', () {
      testWidgets('点击切换标签，选中项显示 accent 下划线与选中语义', (tester) async {
        final SemanticsHandle handle = tester.ensureSemantics();
        var selected = 0;
        final List<int> changes = <int>[];
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: StatefulBuilder(
            builder: (BuildContext context, StateSetter setState) {
              return TeaTabs(
                tabs: const <TeaTabItem>[
                  TeaTabItem(
                    label: '概览',
                    badge: '3',
                    key: ValueKey<String>('tab-0'),
                  ),
                  TeaTabItem(label: '待审', key: ValueKey<String>('tab-1')),
                  TeaTabItem(label: '已完成', key: ValueKey<String>('tab-2')),
                ],
                selectedIndex: selected,
                onChanged: (int index) {
                  changes.add(index);
                  setState(() => selected = index);
                },
              );
            },
          ),
        );
        expect(find.text('概览'), findsOneWidget);
        expect(find.text('3'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey<String>('tab-1')));
        await tester.pumpAndSettle();
        expect(changes, <int>[1]);
        expect(selected, 1);
        expect(
          boxDecorationsUnder(
            tester,
            find.byKey(const ValueKey<String>('tab-1')),
          ).any((BoxDecoration d) => d.color == tc.tokens.accent),
          isTrue,
        );
        final SemanticsData firstTab = semanticsOf(
          tester,
          find.byKey(const ValueKey<String>('tab-0')),
        );
        final SemanticsData secondTab = semanticsOf(
          tester,
          find.byKey(const ValueKey<String>('tab-1')),
        );
        expect(firstTab.flagsCollection.isSelected.toBoolOrNull(), isFalse);
        expect(secondTab.flagsCollection.isSelected.toBoolOrNull(), isTrue);
        expect(secondTab.flagsCollection.isButton, isTrue);
        expect(secondTab.label, '待审');
        handle.dispose();
      });

      testWidgets('Tab 聚焦当前标签，方向键切换并把焦点环移到新标签', (tester) async {
        var selected = 0;
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: StatefulBuilder(
            builder: (BuildContext context, StateSetter setState) {
              return TeaTabs(
                tabs: const <TeaTabItem>[
                  TeaTabItem(label: '概览', key: ValueKey<String>('tab-0')),
                  TeaTabItem(label: '待审', key: ValueKey<String>('tab-1')),
                  TeaTabItem(label: '已完成', key: ValueKey<String>('tab-2')),
                ],
                selectedIndex: selected,
                onChanged: (int index) => setState(() => selected = index),
              );
            },
          ),
        );
        await pressTeaKey(tester, LogicalKeyboardKey.tab);
        expect(
          hasAccentFocusRing(
            tester,
            find.byKey(const ValueKey<String>('tab-0')),
            tc.tokens.accent,
          ),
          isTrue,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(selected, 1);
        expect(
          hasAccentFocusRing(
            tester,
            find.byKey(const ValueKey<String>('tab-1')),
            tc.tokens.accent,
          ),
          isTrue,
        );
        expect(
          hasAccentFocusRing(
            tester,
            find.byKey(const ValueKey<String>('tab-0')),
            tc.tokens.accent,
          ),
          isFalse,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.end);
        await tester.pumpAndSettle();
        expect(selected, 2);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pumpAndSettle();
        expect(selected, 0);
      });
    });
  }
}
