import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'widget_test_support.dart';

void main() {
  test('TeaInput controller 与 initialValue 互斥断言', () {
    final TextEditingController controller = TextEditingController();
    addTearDown(controller.dispose);
    expect(
      () => TeaInput(controller: controller, initialValue: '默认值'),
      throwsAssertionError,
    );
  });

  for (final TeaThemeCase tc in teaThemeCases) {
    group('TeaInput ${tc.name}', () {
      testWidgets('输入触发 onChanged，焦点边框与底色取自 token', (tester) async {
        final TextEditingController controller = TextEditingController();
        addTearDown(controller.dispose);
        final List<String> changes = <String>[];
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: SizedBox(
            width: 320,
            child: TeaInput(
              key: const ValueKey<String>('name-input'),
              controller: controller,
              label: '名称',
              hintText: '输入名称',
              onChanged: changes.add,
            ),
          ),
        );
        expect(find.text('名称'), findsOneWidget);
        await tester.enterText(find.byType(TextField), '茶馆');
        await tester.pump();
        expect(controller.text, '茶馆');
        expect(changes, <String>['茶馆']);
        final TextField field = tester.widget<TextField>(
          find.byType(TextField),
        );
        final InputDecoration decoration = field.decoration!;
        expect(decoration.fillColor, tc.tokens.surfaceRaised);
        expect(
          (decoration.enabledBorder! as OutlineInputBorder).borderSide.color,
          tc.tokens.border,
        );
        expect(
          (decoration.focusedBorder! as OutlineInputBorder).borderSide.color,
          tc.tokens.accent,
        );
        expect(field.style!.color, tc.tokens.text);
      });

      testWidgets('错误态文案与边框使用 danger token', (tester) async {
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: const SizedBox(
            width: 320,
            child: TeaInput(
              key: ValueKey<String>('error-input'),
              label: '名称',
              errorText: '名称不能为空',
            ),
          ),
        );
        final Text error = tester.widget<Text>(find.text('名称不能为空'));
        expect(error.style!.color, tc.tokens.danger);
        final TextField field = tester.widget<TextField>(
          find.byType(TextField),
        );
        expect(
          (field.decoration!.enabledBorder! as OutlineInputBorder)
              .borderSide
              .color,
          tc.tokens.danger,
        );
        expect(
          (field.decoration!.focusedBorder! as OutlineInputBorder)
              .borderSide
              .color,
          tc.tokens.danger,
        );
      });

      testWidgets('initialValue 作为默认文本生效且可继续编辑', (tester) async {
        final List<String> changes = <String>[];
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: SizedBox(
            width: 320,
            child: TeaInput(
              key: const ValueKey<String>('initial-input'),
              initialValue: '默认名称',
              onChanged: changes.add,
            ),
          ),
        );
        TextField field = tester.widget<TextField>(find.byType(TextField));
        expect(field.controller, isNotNull);
        expect(field.controller!.text, '默认名称');
        expect(find.text('默认名称'), findsOneWidget);
        await tester.enterText(find.byType(TextField), '新名称');
        await tester.pump();
        field = tester.widget<TextField>(find.byType(TextField));
        expect(field.controller!.text, '新名称');
        expect(changes, <String>['新名称']);
      });
    });

    group('SearchInput ${tc.name}', () {
      testWidgets('输入后显示清空按钮，点击清空并回调空串', (tester) async {
        final List<String> changes = <String>[];
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: SizedBox(
            width: 360,
            child: SearchInput(
              key: const ValueKey<String>('search-input'),
              shortcutHint: 'Ctrl K',
              onChanged: changes.add,
            ),
          ),
        );
        expect(find.text('Ctrl K'), findsOneWidget);
        expect(find.byIcon(Icons.search), findsOneWidget);
        await tester.enterText(find.byType(TextField), '海边');
        await tester.pump();
        expect(changes, <String>['海边']);
        expect(find.text('Ctrl K'), findsNothing);
        expect(find.byIcon(Icons.close), findsOneWidget);
        await tester.tap(find.byIcon(Icons.close));
        await tester.pump();
        expect(changes.last, '');
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          isEmpty,
        );
        expect(find.text('Ctrl K'), findsOneWidget);
        expect(
          tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
          isTrue,
        );
      });

      testWidgets('Tab 聚焦清空按钮后 Enter 清空并保持文本焦点', (tester) async {
        final TextEditingController controller = TextEditingController(
          text: '海边',
        );
        addTearDown(controller.dispose);
        final List<String> changes = <String>[];
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: SizedBox(
            width: 360,
            child: SearchInput(controller: controller, onChanged: changes.add),
          ),
        );
        await tester.tap(find.byType(TextField));
        await tester.pump();
        await pressTeaKey(tester, LogicalKeyboardKey.tab);
        await pressTeaKey(tester, LogicalKeyboardKey.enter);
        expect(controller.text, isEmpty);
        expect(changes.last, '');
        await tester.pump();
        expect(
          tester.widget<TextField>(find.byType(TextField)).focusNode!.hasFocus,
          isTrue,
        );
      });
    });
  }
}
