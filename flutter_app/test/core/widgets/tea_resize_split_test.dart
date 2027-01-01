import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsData;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'widget_test_support.dart';

void main() {
  Widget buildSplit(
    TeaThemeCase tc, {
    required TeaSplitDirection direction,
    required double initialSize,
    required double minSize,
    required double maxSize,
    required double endMinSize,
    required ValueChanged<double> onResize,
  }) {
    return TeaResizeSplit(
      direction: direction,
      initialSize: initialSize,
      minSize: minSize,
      maxSize: maxSize,
      endMinSize: endMinSize,
      dividerKey: const ValueKey<String>('split-divider'),
      onResize: onResize,
      start: Container(
        key: const ValueKey<String>('split-start'),
        color: tc.tokens.surface,
        alignment: Alignment.center,
        child: const Text('主区'),
      ),
      end: Container(
        key: const ValueKey<String>('split-end'),
        color: tc.tokens.bg,
        alignment: Alignment.center,
        child: const Text('侧栏'),
      ),
    );
  }

  for (final TeaThemeCase tc in teaThemeCases) {
    group('TeaResizeSplit ${tc.name}', () {
      testWidgets('横向拖拽在 min/max 边界 clamp，不可拖过', (tester) async {
        final List<double> sizes = <double>[];
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          center: false,
          child: buildSplit(
            tc,
            direction: TeaSplitDirection.horizontal,
            initialSize: 240,
            minSize: 160,
            maxSize: 320,
            endMinSize: 160,
            onResize: sizes.add,
          ),
        );
        expect(
          tester
              .getSize(find.byKey(const ValueKey<String>('split-start')))
              .width,
          240,
        );
        await tester.drag(
          find.byKey(const ValueKey<String>('split-divider')),
          const Offset(500, 0),
        );
        await tester.pump();
        expect(
          tester
              .getSize(find.byKey(const ValueKey<String>('split-start')))
              .width,
          320,
        );
        expect(sizes.last, 320);
        final int callsAtMax = sizes.length;
        await tester.drag(
          find.byKey(const ValueKey<String>('split-divider')),
          const Offset(120, 0),
        );
        await tester.pump();
        expect(
          tester
              .getSize(find.byKey(const ValueKey<String>('split-start')))
              .width,
          320,
        );
        expect(sizes.length, callsAtMax);
        await tester.drag(
          find.byKey(const ValueKey<String>('split-divider')),
          const Offset(-1000, 0),
        );
        await tester.pump();
        expect(
          tester
              .getSize(find.byKey(const ValueKey<String>('split-start')))
              .width,
          160,
        );
        expect(sizes.last, 160);
        final int callsAtMin = sizes.length;
        await tester.drag(
          find.byKey(const ValueKey<String>('split-divider')),
          const Offset(-120, 0),
        );
        await tester.pump();
        expect(
          tester
              .getSize(find.byKey(const ValueKey<String>('split-start')))
              .width,
          160,
        );
        expect(sizes.length, callsAtMin);
        expect(
          tester.getSize(find.byKey(const ValueKey<String>('split-end'))).width,
          632,
        );
      });

      testWidgets('纵向拖拽在 min/max 边界 clamp，不可拖过', (tester) async {
        final List<double> sizes = <double>[];
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          center: false,
          child: buildSplit(
            tc,
            direction: TeaSplitDirection.vertical,
            initialSize: 200,
            minSize: 120,
            maxSize: 280,
            endMinSize: 100,
            onResize: sizes.add,
          ),
        );
        expect(
          tester
              .getSize(find.byKey(const ValueKey<String>('split-start')))
              .height,
          200,
        );
        await tester.drag(
          find.byKey(const ValueKey<String>('split-divider')),
          const Offset(0, 500),
        );
        await tester.pump();
        expect(
          tester
              .getSize(find.byKey(const ValueKey<String>('split-start')))
              .height,
          280,
        );
        expect(sizes.last, 280);
        final int callsAtMax = sizes.length;
        await tester.drag(
          find.byKey(const ValueKey<String>('split-divider')),
          const Offset(0, 120),
        );
        await tester.pump();
        expect(
          tester
              .getSize(find.byKey(const ValueKey<String>('split-start')))
              .height,
          280,
        );
        expect(sizes.length, callsAtMax);
        await tester.drag(
          find.byKey(const ValueKey<String>('split-divider')),
          const Offset(0, -1000),
        );
        await tester.pump();
        expect(
          tester
              .getSize(find.byKey(const ValueKey<String>('split-start')))
              .height,
          120,
        );
        expect(sizes.last, 120);
        final int callsAtMin = sizes.length;
        await tester.drag(
          find.byKey(const ValueKey<String>('split-divider')),
          const Offset(0, -120),
        );
        await tester.pump();
        expect(
          tester
              .getSize(find.byKey(const ValueKey<String>('split-start')))
              .height,
          120,
        );
        expect(sizes.length, callsAtMin);
        expect(
          tester
              .getSize(find.byKey(const ValueKey<String>('split-end')))
              .height,
          472,
        );
      });

      testWidgets('分隔条可聚焦并显示焦点环，方向键步进调整尺寸并带语义', (tester) async {
        final SemanticsHandle handle = tester.ensureSemantics();
        final List<double> sizes = <double>[];
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          center: false,
          child: buildSplit(
            tc,
            direction: TeaSplitDirection.horizontal,
            initialSize: 240,
            minSize: 160,
            maxSize: 320,
            endMinSize: 160,
            onResize: sizes.add,
          ),
        );
        await pressTeaKey(tester, LogicalKeyboardKey.tab);
        expect(
          hasAccentFocusRing(
            tester,
            find.byKey(const ValueKey<String>('split-divider')),
            tc.tokens.accent,
          ),
          isTrue,
        );
        final SemanticsData data = semanticsOf(
          tester,
          find.byKey(const ValueKey<String>('split-divider')),
        );
        expect(data.label, '调整左右面板宽度');
        expect(data.value, '240');
        expect(data.hasAction(SemanticsAction.increase), isTrue);
        expect(data.hasAction(SemanticsAction.decrease), isTrue);
        await pressTeaKey(tester, LogicalKeyboardKey.arrowRight);
        expect(
          tester
              .getSize(find.byKey(const ValueKey<String>('split-start')))
              .width,
          256,
        );
        expect(sizes.last, 256);
        await pressTeaKey(tester, LogicalKeyboardKey.arrowLeft);
        expect(
          tester
              .getSize(find.byKey(const ValueKey<String>('split-start')))
              .width,
          240,
        );
        expect(sizes.last, 240);
        handle.dispose();
      });

      testWidgets('纵向分隔条可聚焦并显示焦点环，ArrowUp/ArrowDown 步进调整并带语义', (tester) async {
        final SemanticsHandle handle = tester.ensureSemantics();
        final List<double> sizes = <double>[];
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          center: false,
          child: buildSplit(
            tc,
            direction: TeaSplitDirection.vertical,
            initialSize: 200,
            minSize: 120,
            maxSize: 280,
            endMinSize: 100,
            onResize: sizes.add,
          ),
        );
        await pressTeaKey(tester, LogicalKeyboardKey.tab);
        expect(
          hasAccentFocusRing(
            tester,
            find.byKey(const ValueKey<String>('split-divider')),
            tc.tokens.accent,
          ),
          isTrue,
        );
        final SemanticsData data = semanticsOf(
          tester,
          find.byKey(const ValueKey<String>('split-divider')),
        );
        expect(data.label, '调整上下区域高度');
        expect(data.value, '200');
        expect(data.hasAction(SemanticsAction.increase), isTrue);
        expect(data.hasAction(SemanticsAction.decrease), isTrue);
        await pressTeaKey(tester, LogicalKeyboardKey.arrowUp);
        expect(
          tester
              .getSize(find.byKey(const ValueKey<String>('split-start')))
              .height,
          184,
        );
        expect(sizes.last, 184);
        await pressTeaKey(tester, LogicalKeyboardKey.arrowDown);
        expect(
          tester
              .getSize(find.byKey(const ValueKey<String>('split-start')))
              .height,
          200,
        );
        expect(sizes.last, 200);
        handle.dispose();
      });
    });
  }
}
