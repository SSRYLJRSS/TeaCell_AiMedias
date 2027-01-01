import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsData;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'widget_test_support.dart';

void main() {
  for (final TeaThemeCase tc in teaThemeCases) {
    group('TeaButton ${tc.name}', () {
      testWidgets('点击触发回调，主按钮底色取自 accent token', (tester) async {
        var taps = 0;
        const Key buttonKey = ValueKey<String>('primary-button');
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: TeaButton(
            key: buttonKey,
            label: '保存',
            variant: TeaButtonVariant.primary,
            onPressed: () => taps++,
          ),
        );
        expect(
          boxDecorationsUnder(
            tester,
            find.byKey(buttonKey),
          ).any((BoxDecoration d) => d.color == tc.tokens.accent),
          isTrue,
        );
        await tester.tap(find.byKey(buttonKey));
        await tester.pump();
        expect(taps, 1);
      });

      testWidgets('Tab 聚焦显示焦点环，Enter/Space 激活', (tester) async {
        var first = 0;
        var second = 0;
        const Key firstKey = ValueKey<String>('first-button');
        const Key secondKey = ValueKey<String>('second-button');
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TeaButton(key: firstKey, label: '取消', onPressed: () => first++),
              const SizedBox(height: 8),
              TeaButton(
                key: secondKey,
                label: '确认',
                variant: TeaButtonVariant.primary,
                onPressed: () => second++,
              ),
            ],
          ),
        );
        expect(
          hasAccentFocusRing(tester, find.byKey(firstKey), tc.tokens.accent),
          isFalse,
        );
        await pressTeaKey(tester, LogicalKeyboardKey.tab);
        expect(
          hasAccentFocusRing(tester, find.byKey(firstKey), tc.tokens.accent),
          isTrue,
        );
        await pressTeaKey(tester, LogicalKeyboardKey.enter);
        expect(first, 1);
        await pressTeaKey(tester, LogicalKeyboardKey.tab);
        expect(
          hasAccentFocusRing(tester, find.byKey(secondKey), tc.tokens.accent),
          isTrue,
        );
        await pressTeaKey(tester, LogicalKeyboardKey.space);
        expect(second, 1);
      });

      testWidgets('禁用态不触发回调且无障碍标记禁用', (tester) async {
        final SemanticsHandle handle = tester.ensureSemantics();
        const Key buttonKey = ValueKey<String>('disabled-button');
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: const TeaButton(
            key: buttonKey,
            label: '删除',
            variant: TeaButtonVariant.danger,
            onPressed: null,
          ),
        );
        await tester.tap(find.byKey(buttonKey));
        await tester.pump();
        final SemanticsData data = semanticsOf(tester, find.byKey(buttonKey));
        expect(data.label, '删除');
        expect(data.flagsCollection.isButton, isTrue);
        expect(data.flagsCollection.isEnabled.toBoolOrNull(), isFalse);
        expect(data.hasAction(SemanticsAction.tap), isFalse);
        handle.dispose();
      });

      testWidgets('语义标签可覆盖可见文案', (tester) async {
        final SemanticsHandle handle = tester.ensureSemantics();
        const Key buttonKey = ValueKey<String>('labeled-button');
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: TeaButton(
            key: buttonKey,
            label: '确认',
            semanticLabel: '确认删除素材',
            onPressed: () {},
          ),
        );
        final SemanticsData data = semanticsOf(tester, find.byKey(buttonKey));
        expect(data.label, '确认删除素材');
        expect(data.flagsCollection.isButton, isTrue);
        expect(data.flagsCollection.isEnabled.toBoolOrNull(), isTrue);
        expect(data.hasAction(SemanticsAction.tap), isTrue);
        handle.dispose();
      });
    });
  }
}
