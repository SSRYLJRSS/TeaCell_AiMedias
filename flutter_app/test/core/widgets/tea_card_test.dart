import 'package:flutter/semantics.dart' show SemanticsData;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'widget_test_support.dart';

void main() {
  for (final TeaThemeCase tc in teaThemeCases) {
    group('TeaCard ${tc.name}', () {
      testWidgets('点击与键盘激活，选中边框与焦点环来自 token', (tester) async {
        final SemanticsHandle handle = tester.ensureSemantics();
        var taps = 0;
        const Key cardKey = ValueKey<String>('media-card');
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: SizedBox(
            width: 240,
            child: TeaCard(
              key: cardKey,
              semanticLabel: '雾林',
              selected: true,
              onTap: () => taps++,
              child: const Text('雾林.jpg'),
            ),
          ),
        );
        expect(find.text('雾林.jpg'), findsOneWidget);
        final List<BoxDecoration> decorations = boxDecorationsUnder(
          tester,
          find.byKey(cardKey),
        ).toList();
        expect(
          decorations.any(
            (BoxDecoration d) => d.color == tc.tokens.surfaceRaised,
          ),
          isTrue,
        );
        expect(
          decorations.any(
            (BoxDecoration d) =>
                d.border is Border &&
                (d.border! as Border).top.color == tc.tokens.accent,
          ),
          isTrue,
        );
        expect(
          hasAccentFocusRing(tester, find.byKey(cardKey), tc.tokens.accent),
          isFalse,
        );
        await tester.tap(find.byKey(cardKey));
        await tester.pump();
        expect(taps, 1);
        await pressTeaKey(tester, LogicalKeyboardKey.tab);
        expect(
          hasAccentFocusRing(tester, find.byKey(cardKey), tc.tokens.accent),
          isTrue,
        );
        await pressTeaKey(tester, LogicalKeyboardKey.enter);
        expect(taps, 2);
        final SemanticsData data = semanticsOf(tester, find.byKey(cardKey));
        expect(data.label, '雾林');
        expect(data.flagsCollection.isButton, isTrue);
        expect(data.flagsCollection.isSelected.toBoolOrNull(), isTrue);
        handle.dispose();
      });

      testWidgets('非交互卡片仅展示内容，不暴露按钮语义', (tester) async {
        final SemanticsHandle handle = tester.ensureSemantics();
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: const SizedBox(
            width: 260,
            child: TeaCard(
              key: ValueKey<String>('static-card'),
              child: Text('计划摘要'),
            ),
          ),
        );
        expect(find.text('计划摘要'), findsOneWidget);
        final SemanticsData data = semanticsOf(
          tester,
          find.byKey(const ValueKey<String>('static-card')),
        );
        expect(data.flagsCollection.isButton, isFalse);
        handle.dispose();
      });
    });
  }
}
