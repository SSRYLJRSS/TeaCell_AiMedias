import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flutter_spike/ime_guard.dart';
import 'package:flutter_spike/main.dart';

void main() {
  test('shouldSubmitIme only accepts collapsed non-empty edits', () {
    const TextEditingValue composing = TextEditingValue(
      text: 'shi',
      selection: TextSelection.collapsed(offset: 3),
      composing: TextRange(start: 0, end: 3),
    );
    const TextEditingValue committed = TextEditingValue(
      text: '是',
      selection: TextSelection.collapsed(offset: 1),
      composing: TextRange.empty,
    );
    const TextEditingValue empty = TextEditingValue(
      text: '   ',
      selection: TextSelection.collapsed(offset: 3),
      composing: TextRange.empty,
    );

    expect(isImeComposing(composing), isTrue);
    expect(shouldSubmitIme(composing), isFalse);
    expect(isImeComposing(committed), isFalse);
    expect(shouldSubmitIme(committed), isTrue);
    expect(shouldSubmitIme(empty), isFalse);
  });

  testWidgets('组词中的回车不提交，提交态回车才写入', (WidgetTester tester) async {
    await tester.pumpWidget(const SpikeApp());
    await tester.pump();
    final Finder input = find.byKey(const Key('ime_input'));
    expect(input, findsOneWidget);

    final EditableText editable = tester.widget<EditableText>(
      find.descendant(of: input, matching: find.byType(EditableText)),
    );
    final TextEditingController controller = editable.controller;

    controller.value = const TextEditingValue(
      text: 'shi',
      selection: TextSelection.collapsed(offset: 3),
      composing: TextRange(start: 0, end: 3),
    );
    tester.testTextInput.updateEditingValue(controller.value);
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    // Composing Enter must be ignored: no submitted chip, text kept.
    expect(find.text('已提交：'), findsOneWidget);
    expect(controller.text, 'shi');
    expect(find.textContaining('忽略组词回车次数：1'), findsOneWidget);

    controller.value = const TextEditingValue(
      text: '是',
      selection: TextSelection.collapsed(offset: 1),
      composing: TextRange.empty,
    );
    tester.testTextInput.updateEditingValue(controller.value);
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();

    expect(find.widgetWithText(Chip, '是'), findsOneWidget);
    expect(controller.text, isEmpty);
  });
}
