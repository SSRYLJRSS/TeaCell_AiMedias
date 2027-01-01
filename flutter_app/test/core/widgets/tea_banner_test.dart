import 'package:flutter/semantics.dart' show SemanticsData;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'widget_test_support.dart';

void main() {
  for (final TeaThemeCase tc in teaThemeCases) {
    group('TeaBanner ${tc.name}', () {
      testWidgets('status 语气使用 statusSoft 底，操作与关闭按钮可点击', (tester) async {
        final SemanticsHandle handle = tester.ensureSemantics();
        var actions = 0;
        var dismisses = 0;
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: SizedBox(
            width: 460,
            child: TeaBanner(
              key: const ValueKey<String>('banner'),
              title: '维护中',
              message: '素材库迁移进行中，写入已暂停',
              tone: TeaBannerTone.status,
              actionLabel: '查看详情',
              onAction: () => actions++,
              onDismiss: () => dismisses++,
            ),
          ),
        );
        expect(find.text('维护中'), findsOneWidget);
        expect(find.text('素材库迁移进行中，写入已暂停'), findsOneWidget);
        expect(
          boxDecorationsUnder(
            tester,
            find.byKey(const ValueKey<String>('banner')),
          ).any((BoxDecoration d) => d.color == tc.tokens.statusSoft),
          isTrue,
        );
        final SemanticsData banner = semanticsOf(
          tester,
          find.byKey(const ValueKey<String>('banner')),
        );
        expect(banner.flagsCollection.isLiveRegion, isTrue);
        final SemanticsData dismiss = semanticsOf(
          tester,
          find.byIcon(Icons.close),
        );
        expect(dismiss.label, '关闭提示');
        expect(dismiss.flagsCollection.isButton, isTrue);
        await tester.tap(find.text('查看详情'));
        await tester.pump();
        expect(actions, 1);
        await tester.tap(find.byIcon(Icons.close));
        await tester.pump();
        expect(dismisses, 1);
        handle.dispose();
      });

      testWidgets('Tab 依次聚焦操作与关闭按钮并可键盘激活', (tester) async {
        var actions = 0;
        var dismisses = 0;
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: SizedBox(
            width: 460,
            child: TeaBanner(
              message: '素材库迁移进行中',
              tone: TeaBannerTone.status,
              actionLabel: '查看详情',
              onAction: () => actions++,
              onDismiss: () => dismisses++,
            ),
          ),
        );
        await pressTeaKey(tester, LogicalKeyboardKey.tab);
        expect(
          hasAccentFocusRing(tester, find.byType(TeaButton), tc.tokens.accent),
          isTrue,
        );
        await pressTeaKey(tester, LogicalKeyboardKey.enter);
        expect(actions, 1);
        await pressTeaKey(tester, LogicalKeyboardKey.tab);
        expect(
          hasAccentFocusRing(tester, find.byType(TeaBanner), tc.tokens.accent),
          isTrue,
        );
        await pressTeaKey(tester, LogicalKeyboardKey.enter);
        expect(dismisses, 1);
      });

      testWidgets('danger 与 success 语气使用各自 token 着色', (tester) async {
        await pumpTeaPanel(
          tester,
          themeCase: tc,
          child: const SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TeaBanner(
                  key: ValueKey<String>('danger-banner'),
                  message: '删除失败',
                  tone: TeaBannerTone.danger,
                ),
                SizedBox(height: 8),
                TeaBanner(
                  key: ValueKey<String>('success-banner'),
                  message: '导入完成',
                  tone: TeaBannerTone.success,
                ),
              ],
            ),
          ),
        );
        expect(
          boxDecorationsUnder(
            tester,
            find.byKey(const ValueKey<String>('danger-banner')),
          ).any(
            (BoxDecoration d) =>
                d.color == tc.tokens.danger.withValues(alpha: 0.12),
          ),
          isTrue,
        );
        expect(
          boxDecorationsUnder(
            tester,
            find.byKey(const ValueKey<String>('success-banner')),
          ).any(
            (BoxDecoration d) =>
                d.color == tc.tokens.success.withValues(alpha: 0.12),
          ),
          isTrue,
        );
      });
    });
  }
}
