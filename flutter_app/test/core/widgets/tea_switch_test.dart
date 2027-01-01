import 'package:flutter/semantics.dart' show SemanticsData;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'widget_test_support.dart';

void main() {
  for (final TeaThemeCase tc in teaThemeCases) {
    group('TeaSwitch ${tc.name}', () {
      testWidgets('点击切换并同步 toggled 语义与轨道 token', (tester) async {
        final SemanticsHandle handle = tester.ensureSemantics();
        var value = false;
        const Key switchKey = ValueKey<String>('tea-switch');
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: StatefulBuilder(
            builder: (BuildContext context, StateSetter setState) {
              return TeaSwitch(
                key: switchKey,
                value: value,
                semanticLabel: '自动打标',
                onChanged: (bool next) => setState(() => value = next),
              );
            },
          ),
        );
        final SemanticsData offData = semanticsOf(
          tester,
          find.byKey(switchKey),
        );
        expect(offData.label, '自动打标');
        expect(offData.flagsCollection.isToggled.toBoolOrNull(), isFalse);
        await tester.tap(find.byKey(switchKey));
        await tester.pumpAndSettle();
        expect(value, isTrue);
        final SemanticsData onData = semanticsOf(tester, find.byKey(switchKey));
        expect(onData.flagsCollection.isToggled.toBoolOrNull(), isTrue);
        expect(
          boxDecorationsUnder(
            tester,
            find.byKey(switchKey),
          ).any((BoxDecoration d) => d.color == tc.tokens.accent),
          isTrue,
        );
        handle.dispose();
      });

      testWidgets('Tab 聚焦显示焦点环，Space/Enter 切换', (tester) async {
        var value = false;
        const Key switchKey = ValueKey<String>('keyboard-switch');
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: StatefulBuilder(
            builder: (BuildContext context, StateSetter setState) {
              return TeaSwitch(
                key: switchKey,
                value: value,
                onChanged: (bool next) => setState(() => value = next),
              );
            },
          ),
        );
        await pressTeaKey(tester, LogicalKeyboardKey.tab);
        expect(
          hasAccentFocusRing(tester, find.byKey(switchKey), tc.tokens.accent),
          isTrue,
        );
        await pressTeaKey(tester, LogicalKeyboardKey.space);
        expect(value, isTrue);
        await pressTeaKey(tester, LogicalKeyboardKey.enter);
        expect(value, isFalse);
      });
    });
  }
}
