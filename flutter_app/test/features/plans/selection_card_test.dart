import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/features/plans/plans.dart';

import '../../helpers/pump_tea_app.dart';

void main() {
  testWidgets('selection card is read-only and never opens rows by itself', (
    tester,
  ) async {
    await pumpTeaPage(
      tester,
      page: const Scaffold(
        body: SelectionCard(
          selectionRef: 'sel-77',
          ownershipLabel: '本对话',
        ),
      ),
    );
    expect(find.byKey(const Key('selection-card-sel-77')), findsOneWidget);
    expect(find.text('选择卡 · 已交接的素材集合'), findsOneWidget);
    expect(find.text('归属：本对话'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('selection-ref-sel-77'))).data,
      '集合引用：sel-77',
    );
    expect(
      tester
          .widget<Text>(
            find.byKey(const Key('selection-readonly-note-sel-77')),
          )
          .data,
      contains('这里不加载素材行，也不会改写素材库的筛选与选择'),
    );
    // No delegate => no open button; only the explanatory note.
    expect(
      find.byKey(const Key('selection-open-result-sel-77')),
      findsNothing,
    );
    expect(find.textContaining('由素材库页的临时结果视图打开'), findsOneWidget);
  });

  testWidgets('open result is delegated with the exact selectionRef', (
    tester,
  ) async {
    final List<String> opened = <String>[];
    await pumpTeaPage(
      tester,
      page: Scaffold(
        body: SelectionCard(
          selectionRef: 'sel-88',
          onOpenResult: (String selectionRef) async {
            opened.add(selectionRef);
          },
        ),
      ),
    );
    await tester.tap(
      find.byKey(const Key('selection-open-result-sel-88')),
    );
    await tester.pumpAndSettle();
    expect(opened, <String>['sel-88']);
    expect(find.text('查看本次结果'), findsOneWidget);
  });
}
