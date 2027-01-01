import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/features/import/widgets/rename_builder.dart';

import '../../helpers/pump_tea_app.dart';

class _ControlledRename extends StatelessWidget {
  const _ControlledRename({
    required this.value,
    this.collection = '旅行',
    this.sampleStem = 'a',
    this.sampleExt = 'jpg',
    this.disabled = false,
    this.preview,
    this.onChanged,
  });

  final ValueNotifier<String> value;
  final String collection;
  final String sampleStem;
  final String sampleExt;
  final bool disabled;
  final Future<String> Function(String, String, String)? preview;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: value,
      builder: (BuildContext context, String current, Widget? child) {
        return RenameBuilder(
          value: current,
          onChange: (String next) {
            value.value = next;
            onChanged?.call(next);
          },
          collection: collection,
          sampleStem: sampleStem,
          sampleExt: sampleExt,
          disabled: disabled,
          preview: preview,
        );
      },
    );
  }
}

Future<ValueNotifier<String>> _pumpRename(
  WidgetTester tester, {
  String initial = '',
  String collection = '旅行',
  String sampleStem = 'a',
  String sampleExt = 'jpg',
  bool disabled = false,
  Future<String> Function(String, String, String)? preview,
  ValueChanged<String>? onChanged,
}) async {
  final ValueNotifier<String> value = ValueNotifier<String>(initial);
  addTearDown(value.dispose);
  await pumpTeaPage(
    tester,
    page: Scaffold(
      body: Center(
        child: SizedBox(
          width: 340,
          child: _ControlledRename(
            value: value,
            collection: collection,
            sampleStem: sampleStem,
            sampleExt: sampleExt,
            disabled: disabled,
            preview: preview,
            onChanged: onChanged,
          ),
        ),
      ),
    ),
  );
  return value;
}

void main() {
  testWidgets('tokens assemble in click order and join with underscores', (
    WidgetTester tester,
  ) async {
    final ValueNotifier<String> value = await _pumpRename(tester);
    await tester.tap(find.byKey(const ValueKey<String>('rename-token-{原名}')));
    await tester.pumpAndSettle();
    expect(value.value, '{原名}');
    await tester.tap(find.byKey(const ValueKey<String>('rename-token-{日期}')));
    await tester.pumpAndSettle();
    expect(value.value, '{原名}_{日期}');
    await tester.tap(find.byKey(const ValueKey<String>('rename-token-{分库}')));
    await tester.pumpAndSettle();
    expect(value.value, '{原名}_{日期}_{分库}');
    expect(
      find.byKey(const ValueKey<String>('rename-pattern-template')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('rename-token-{原名}')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('rename-token-{日期}')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('rename-token-{分库}')),
        matching: find.text('3'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('toggling a token off renumbers remaining tokens', (
    WidgetTester tester,
  ) async {
    final ValueNotifier<String> value = await _pumpRename(tester);
    await tester.tap(find.byKey(const ValueKey<String>('rename-token-{原名}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('rename-token-{日期}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('rename-token-{分库}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('rename-token-{日期}')));
    await tester.pumpAndSettle();
    expect(value.value, '{原名}_{分库}');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('rename-token-{原名}')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('rename-token-{分库}')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('rename-token-{日期}')),
        matching: find.text('2'),
      ),
      findsNothing,
    );
  });

  testWidgets('SEQ exposes a 1-9 digit input expanded as {序号:N}', (
    WidgetTester tester,
  ) async {
    final ValueNotifier<String> value = await _pumpRename(tester);
    await tester.tap(find.byKey(const ValueKey<String>('rename-token-SEQ')));
    await tester.pumpAndSettle();
    expect(value.value, '{序号:3}');
    expect(
      find.byKey(const ValueKey<String>('rename-seq-digits')),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('rename-seq-digits')),
      '5',
    );
    await tester.pumpAndSettle();
    expect(value.value, '{序号:5}');
    await tester.tap(find.byKey(const ValueKey<String>('rename-token-{分库}')));
    await tester.pumpAndSettle();
    expect(value.value, '{序号:5}_{分库}');
    // Only a single digit in 1-9 is accepted.
    await tester.enterText(
      find.byKey(const ValueKey<String>('rename-seq-digits')),
      '12',
    );
    await tester.pumpAndSettle();
    expect(value.value, '{序号:1}_{分库}');
    await tester.enterText(
      find.byKey(const ValueKey<String>('rename-seq-digits')),
      '0',
    );
    await tester.pumpAndSettle();
    expect(value.value, '{序号}_{分库}');
  });

  testWidgets(
    'preview uses the backend callback with template, collection and stem',
    (WidgetTester tester) async {
      final List<({String template, String collection, String stem})> calls =
          <({String template, String collection, String stem})>[];
      final ValueNotifier<String> value = await _pumpRename(
        tester,
        preview: (String template, String collection, String stem) async {
          calls.add((template: template, collection: collection, stem: stem));
          return '${collection}_${stem}_003';
        },
      );
      await tester.tap(find.byKey(const ValueKey<String>('rename-token-{分库}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('rename-token-{原名}')));
      await tester.pumpAndSettle();
      expect(calls, isNotEmpty);
      expect(calls.last.template, '{分库}_{原名}');
      expect(calls.last.collection, '旅行');
      expect(calls.last.stem, 'a');
      expect(
        find.byKey(const ValueKey<String>('rename-preview')),
        findsOneWidget,
      );
      expect(find.text('预览：旅行_a_003.jpg'), findsOneWidget);
      expect(value.value, '{分库}_{原名}');
    },
  );

  testWidgets('preview errors clear preview text without crashing', (
    WidgetTester tester,
  ) async {
    await _pumpRename(
      tester,
      preview: (String template, String collection, String stem) async {
        throw StateError('backend unavailable');
      },
    );
    await tester.tap(find.byKey(const ValueKey<String>('rename-token-{日期}')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey<String>('rename-preview')), findsNothing);
  });

  testWidgets('clear button empties the template and hides selection UI', (
    WidgetTester tester,
  ) async {
    final ValueNotifier<String> value = await _pumpRename(
      tester,
      initial: '{分库}_{日期}',
      preview: (String template, String collection, String stem) async =>
          'preview',
    );
    expect(
      find.byKey(const ValueKey<String>('rename-clear-button')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey<String>('rename-clear-button')));
    await tester.pumpAndSettle();
    expect(value.value, '');
    expect(
      find.byKey(const ValueKey<String>('rename-clear-button')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('rename-pattern-template')),
      findsNothing,
    );
  });

  testWidgets('controlled value updates selection, order and seq digits', (
    WidgetTester tester,
  ) async {
    final ValueNotifier<String> value = await _pumpRename(
      tester,
      initial: '{分库}_{原名}',
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('rename-token-{分库}')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    value.value = '{日期}_{序号:4}';
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('rename-seq-digits')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('rename-token-{日期}')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    expect(find.text('{日期}_{序号:4}'), findsOneWidget);
    value.value = '';
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('rename-pattern-template')),
      findsNothing,
    );
  });

  testWidgets('disabled builder ignores taps and input', (
    WidgetTester tester,
  ) async {
    final ValueNotifier<String> value = await _pumpRename(
      tester,
      initial: '{分库}',
      disabled: true,
    );
    await tester.tap(find.byKey(const ValueKey<String>('rename-token-{日期}')));
    await tester.pumpAndSettle();
    expect(value.value, '{分库}');
    await tester.tap(find.byKey(const ValueKey<String>('rename-clear-button')));
    await tester.pumpAndSettle();
    expect(value.value, '{分库}');
  });
}
