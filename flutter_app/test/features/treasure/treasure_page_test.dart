import 'package:flutter/semantics.dart' show SemanticsAction, SemanticsData;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/treasure/treasure.dart';

import '../../helpers/pump_tea_app.dart';

const ValueKey<String> _pageKey = ValueKey<String>('treasure-page');
const ValueKey<String> _titleKey = ValueKey<String>('treasure-title');
const ValueKey<String> _titleSemanticsKey = ValueKey<String>(
  'treasure-title-semantics',
);
const ValueKey<String> _cardKey = ValueKey<String>('treasure-card');
const ValueKey<String> _badgeKey = ValueKey<String>('treasure-badge');
const ValueKey<String> _headingKey = ValueKey<String>('treasure-heading');
const ValueKey<String> _headingSemanticsKey = ValueKey<String>(
  'treasure-heading-semantics',
);
const ValueKey<String> _leadKey = ValueKey<String>('treasure-lead');
const ValueKey<String> _noteKey = ValueKey<String>('treasure-note');
const ValueKey<String> _openSettingsKey = ValueKey<String>(
  'treasure-open-settings',
);

Widget _scaffold({VoidCallback? onOpenSettings}) {
  return Scaffold(
    body: TreasurePage(onOpenSettings: onOpenSettings),
  );
}

Future<void> _pressKey(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

bool _hasAccentFocusRing(WidgetTester tester, Finder root, Color accent) {
  final Finder containers = find.descendant(
    of: root,
    matching: find.byType(Container),
    matchRoot: true,
  );
  for (final Container container in tester.widgetList<Container>(containers)) {
    final Decoration? decoration = container.decoration;
    if (decoration is! BoxDecoration) continue;
    for (final BoxShadow shadow in decoration.boxShadow ?? const <BoxShadow>[]) {
      if (shadow.color == accent && shadow.spreadRadius >= 1.5) {
        return true;
      }
    }
  }
  return false;
}

void main() {
  group('R09 百宝箱说明页（2.0 无扩展点）', () {
    testWidgets('标题与「尚未开放」说明：2.0 仅说明，2.5 才提供插件列表/安装/固定入口', (
      WidgetTester tester,
    ) async {
      await pumpTeaPage(tester, page: _scaffold());

      expect(find.text('百宝箱'), findsOneWidget);
      expect(find.text('百宝箱尚未开放'), findsOneWidget);
      expect(find.text('尚未开放'), findsOneWidget);
      expect(find.textContaining('技能、工作流与扩展工具的集中入口'), findsOneWidget);
      expect(find.textContaining('2.5 版本接入插件列表、安装管理与固定快捷入口'), findsOneWidget);
      expect(find.textContaining('固定插件后仍会保留百宝箱这个完整入口'), findsOneWidget);
      expect(find.textContaining('2.0 版本暂不加载任何插件'), findsOneWidget);
      expect(find.textContaining('不会从网络或本地读取任意 URL 或可执行文件'), findsOneWidget);
      expect(find.textContaining('隐藏它不会删除任何功能或数据'), findsOneWidget);
      expect(find.byKey(_pageKey), findsOneWidget);
      expect(find.byKey(_cardKey), findsOneWidget);
      expect(find.byKey(_badgeKey), findsOneWidget);
    });

    testWidgets('无扩展点负向断言：无安装按钮、无插件列表、无 URL 输入或外链入口', (
      WidgetTester tester,
    ) async {
      await pumpTeaPage(
        tester,
        page: _scaffold(onOpenSettings: () {}),
      );

      final List<String> buttonLabels = tester
          .widgetList<TeaButton>(find.byType(TeaButton))
          .map((TeaButton button) => button.label)
          .toList(growable: false);
      expect(buttonLabels, <String>['前往设置']);
      for (final String label in buttonLabels) {
        expect(
          RegExp(
            r'安装|插件|URL|url|扩展|浏览|打开|导入|添加|固定|外部|链接',
          ).hasMatch(label),
          isFalse,
          reason: '按钮不得提供安装/插件/URL/外链入口: $label',
        );
      }
      expect(
        tester.widgetList<TeaPressable>(find.byType(TeaPressable)).length,
        1,
      ); // 仅「前往设置」一个交互控件
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(EditableText), findsNothing);
      expect(find.byType(TeaInput), findsNothing);
      expect(find.byType(ListView), findsNothing);
      expect(find.byType(GridView), findsNothing);
      expect(find.byType(ListTile), findsNothing);
      expect(find.byType(IconButton), findsNothing);
      expect(find.byType(InkWell), findsNothing);
      expect(
        find.byWidgetPredicate(
          (Widget widget) =>
              widget is Text && (widget.data ?? '').contains('http'),
        ),
        findsNothing,
      );
    });

    testWidgets('R09 无回调时不渲染任何可点击控件：没有死按钮也没有扩展出口', (
      WidgetTester tester,
    ) async {
      await pumpTeaPage(tester, page: _scaffold());

      expect(find.byType(TeaButton), findsNothing);
      expect(find.byType(TeaPressable), findsNothing);
      expect(find.byKey(_openSettingsKey), findsNothing);
      expect(find.text('前往设置'), findsNothing);
      expect(find.text('百宝箱尚未开放'), findsOneWidget);
    });

    testWidgets('R09 提供回调时渲染「前往设置」且点击只触发一次', (
      WidgetTester tester,
    ) async {
      int calls = 0;
      await pumpTeaPage(
        tester,
        page: _scaffold(onOpenSettings: () => calls++),
      );

      expect(find.byKey(_openSettingsKey), findsOneWidget);
      expect(
        tester.widget<TeaButton>(find.byKey(_openSettingsKey)).label,
        '前往设置',
      );
      await tester.tap(find.byKey(_openSettingsKey));
      await tester.pump();
      expect(calls, 1);
    });

    testWidgets('R09 键盘可达：Tab 聚焦「前往设置」显示焦点环，Enter/Space 激活', (
      WidgetTester tester,
    ) async {
      int calls = 0;
      await pumpTeaPage(
        tester,
        page: _scaffold(onOpenSettings: () => calls++),
        themeMode: ThemeMode.light,
      );
      final Color accent = TeaThemeExtension.light.accent;

      expect(
        _hasAccentFocusRing(tester, find.byKey(_openSettingsKey), accent),
        isFalse,
      );
      await _pressKey(tester, LogicalKeyboardKey.tab);
      expect(
        _hasAccentFocusRing(tester, find.byKey(_openSettingsKey), accent),
        isTrue,
      );
      await _pressKey(tester, LogicalKeyboardKey.enter);
      expect(calls, 1);
      await _pressKey(tester, LogicalKeyboardKey.space);
      expect(calls, 2);
    });

    testWidgets('R09 语义：标题为 header，空态卡片可读，设置按钮带 tap 动作', (
      WidgetTester tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await pumpTeaPage(
        tester,
        page: _scaffold(onOpenSettings: () {}),
      );

      final SemanticsData titleData = tester
          .getSemantics(find.byKey(_titleSemanticsKey))
          .getSemanticsData();
      expect(titleData.label, '百宝箱');
      expect(titleData.flagsCollection.isHeader, isTrue);

      final SemanticsData headingData = tester
          .getSemantics(find.byKey(_headingSemanticsKey))
          .getSemanticsData();
      expect(headingData.label, '百宝箱尚未开放');
      expect(headingData.flagsCollection.isHeader, isTrue);

      final SemanticsData buttonData = tester
          .getSemantics(find.byKey(_openSettingsKey))
          .getSemanticsData();
      expect(buttonData.label, '前往设置');
      expect(buttonData.flagsCollection.isButton, isTrue);
      expect(buttonData.flagsCollection.isEnabled.toBoolOrNull(), isTrue);
      expect(buttonData.hasAction(SemanticsAction.tap), isTrue);
      handle.dispose();
    });

    for (final ({String name, ThemeMode mode, TeaThemeExtension tokens}) tc
        in <({String name, ThemeMode mode, TeaThemeExtension tokens})>[
          (
            name: 'light',
            mode: ThemeMode.light,
            tokens: TeaThemeExtension.light,
          ),
          (
            name: 'dark',
            mode: ThemeMode.dark,
            tokens: TeaThemeExtension.dark,
          ),
        ]) {
      testWidgets('主题 token 浅深色 - ${tc.name}：背景/卡片/徽标/文字均取自 TeaThemeExtension', (
        WidgetTester tester,
      ) async {
        await pumpTeaPage(
          tester,
          page: _scaffold(onOpenSettings: () {}),
          themeMode: tc.mode,
        );
        final TeaThemeExtension tea = tc.tokens;

        expect(tester.widget<ColoredBox>(find.byKey(_pageKey)).color, tea.bg);
        expect(
          tester.widget<Text>(find.byKey(_titleKey)).style?.color,
          tea.text,
        );

        final Container card = tester.widget<Container>(
          find.byKey(_cardKey),
        );
        final BoxDecoration cardDecoration =
            card.decoration! as BoxDecoration;
        expect(cardDecoration.color, tea.surfaceRaised);
        final Border cardBorder = cardDecoration.border! as Border;
        expect(cardBorder.top.color, tea.border);
        expect(cardDecoration.borderRadius, BorderRadius.circular(tea.radiusCard));

        final Container badge = tester.widget<Container>(
          find.byKey(_badgeKey),
        );
        final BoxDecoration badgeDecoration =
            badge.decoration! as BoxDecoration;
        expect(badgeDecoration.color, tea.statusSoft);
        final Border badgeBorder = badgeDecoration.border! as Border;
        expect(badgeBorder.top.color, tea.status.withValues(alpha: 0.35));

        expect(
          tester.widget<Text>(find.byKey(_headingKey)).style?.color,
          tea.text,
        );
        expect(
          tester.widget<Text>(find.byKey(_leadKey)).style?.color,
          tea.textSecondary,
        );
        expect(
          tester.widget<Text>(find.byKey(_noteKey)).style?.color,
          tea.textTertiary,
        );
      });
    }

    testWidgets('浅深色 token 确实不同（避免硬编码单套颜色）', (WidgetTester tester) async {
      await pumpTeaPage(
        tester,
        page: _scaffold(onOpenSettings: () {}),
        themeMode: ThemeMode.light,
      );
      final Color lightBg = tester
          .widget<ColoredBox>(find.byKey(_pageKey))
          .color;
      final Color lightSurface = (tester
                  .widget<Container>(find.byKey(_cardKey))
                  .decoration!
              as BoxDecoration)
          .color!;
      final Color lightText = tester
          .widget<Text>(find.byKey(_headingKey))
          .style!
          .color!;

      await pumpTeaPage(
        tester,
        page: _scaffold(onOpenSettings: () {}),
        themeMode: ThemeMode.dark,
      );
      final Color darkBg = tester
          .widget<ColoredBox>(find.byKey(_pageKey))
          .color;
      final Color darkSurface = (tester
                  .widget<Container>(find.byKey(_cardKey))
                  .decoration!
              as BoxDecoration)
          .color!;
      final Color darkText = tester
          .widget<Text>(find.byKey(_headingKey))
          .style!
          .color!;

      expect(lightBg, isNot(darkBg));
      expect(lightSurface, isNot(darkSurface));
      expect(lightText, isNot(darkText));
      expect(lightBg, TeaThemeExtension.light.bg);
      expect(darkBg, TeaThemeExtension.dark.bg);
    });

    testWidgets('960×640 窄窗口不溢出，全部文案与按钮在可视范围内', (
      WidgetTester tester,
    ) async {
      await pumpTeaPage(
        tester,
        size: TeaTestViewport.compact,
        page: _scaffold(onOpenSettings: () {}),
      );

      expect(tester.takeException(), isNull);
      expect(find.text('百宝箱尚未开放'), findsOneWidget);
      expect(find.byKey(_openSettingsKey), findsOneWidget);

      const Size viewport = TeaTestViewport.compact;
      for (final Key key in <Key>[
        _titleKey,
        _cardKey,
        _headingKey,
        _leadKey,
        _noteKey,
        _openSettingsKey,
      ]) {
        final Rect rect = tester.getRect(find.byKey(key));
        expect(rect.left, greaterThanOrEqualTo(0), reason: '$key 左侧越界');
        expect(rect.top, greaterThanOrEqualTo(0), reason: '$key 顶部越界');
        expect(rect.right, lessThanOrEqualTo(viewport.width), reason: '$key 右侧越界');
        expect(
          rect.bottom,
          lessThanOrEqualTo(viewport.height),
          reason: '$key 底部越界',
        );
      }
    });

    testWidgets('更矮内容区（960×280）可滚动不溢出，设置入口仍可滚动到达', (
      WidgetTester tester,
    ) async {
      await pumpTeaPage(
        tester,
        size: const Size(960, 280),
        page: _scaffold(onOpenSettings: () {}),
      );

      expect(tester.takeException(), isNull);
      final Finder button = find.byKey(_openSettingsKey);
      expect(button.hitTestable(), findsNothing);
      await tester.ensureVisible(button);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(button.hitTestable(), findsOneWidget);
    });
  });
}
