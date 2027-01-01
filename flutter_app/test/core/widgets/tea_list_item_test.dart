import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsData;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'widget_test_support.dart';

void main() {
  for (final TeaThemeCase tc in teaThemeCases) {
    group('TeaListItem ${tc.name}', () {
      testWidgets('点击与键盘激活行，选中底色与焦点环使用 token', (tester) async {
        final SemanticsHandle handle = tester.ensureSemantics();
        var taps = 0;
        const Key rowKey = ValueKey<String>('list-row');
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: SizedBox(
            width: 260,
            child: TeaListItem(
              key: rowKey,
              title: '全部素材',
              subtitle: '共 199 项',
              leading: const Icon(Icons.folder_outlined),
              trailing: const Text('199'),
              selected: true,
              semanticLabel: '全部素材，199',
              onTap: () => taps++,
            ),
          ),
        );
        expect(find.text('全部素材'), findsOneWidget);
        expect(find.text('199'), findsOneWidget);
        expect(
          boxDecorationsUnder(
            tester,
            find.byKey(rowKey),
          ).any((BoxDecoration d) => d.color == tc.tokens.surfaceHover),
          isTrue,
        );
        await tester.tap(find.byKey(rowKey));
        await tester.pump();
        expect(taps, 1);
        await pressTeaKey(tester, LogicalKeyboardKey.tab);
        expect(
          hasAccentFocusRing(tester, find.byKey(rowKey), tc.tokens.accent),
          isTrue,
        );
        await pressTeaKey(tester, LogicalKeyboardKey.enter);
        expect(taps, 2);
        final SemanticsData data = semanticsOf(tester, find.byKey(rowKey));
        expect(data.label, '全部素材，199');
        expect(data.flagsCollection.isButton, isTrue);
        expect(data.flagsCollection.isSelected.toBoolOrNull(), isTrue);
        expect(data.hasAction(SemanticsAction.tap), isTrue);
        handle.dispose();
      });

      testWidgets('禁用行不触发点击', (tester) async {
        var taps = 0;
        const Key rowKey = ValueKey<String>('disabled-row');
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: SizedBox(
            width: 260,
            child: TeaListItem(
              key: rowKey,
              title: '只读素材',
              onTap: () => taps++,
              enabled: false,
            ),
          ),
        );
        await tester.tap(find.byKey(rowKey));
        await tester.pump();
        expect(taps, 0);
      });
    });
  }
}
