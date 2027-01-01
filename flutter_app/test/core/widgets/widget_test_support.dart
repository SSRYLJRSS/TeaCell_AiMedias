import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/semantics.dart' show SemanticsData;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';

typedef TeaThemeCase = ({
  String name,
  ThemeData theme,
  TeaThemeExtension tokens,
});

/// 浅色与深色两套真实主题，供每个组件循环验证关键路径。
final List<TeaThemeCase> teaThemeCases = <TeaThemeCase>[
  (
    name: 'light',
    theme: TeaTheme.light(platform: TargetPlatform.windows),
    tokens: TeaThemeExtension.light,
  ),
  (
    name: 'dark',
    theme: TeaTheme.dark(platform: TargetPlatform.windows),
    tokens: TeaThemeExtension.dark,
  ),
];

Future<void> pumpTeaHost(
  WidgetTester tester, {
  required TeaThemeCase themeCase,
  required WidgetBuilder builder,
  Size size = const Size(800, 600),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: themeCase.theme,
      home: Builder(builder: builder),
    ),
  );
  await tester.pump();
}

Future<void> pumpTeaPanel(
  WidgetTester tester, {
  required TeaThemeCase themeCase,
  required Widget child,
  Size size = const Size(800, 600),
  bool center = true,
}) {
  return pumpTeaHost(
    tester,
    themeCase: themeCase,
    size: size,
    builder: (BuildContext context) => Scaffold(
      backgroundColor: themeCase.tokens.bg,
      body: center ? Center(child: child) : child,
    ),
  );
}

Iterable<BoxDecoration> boxDecorationsUnder(
  WidgetTester tester,
  Finder root,
) sync* {
  final Finder finder = find.descendant(
    of: root,
    matching: find.byWidgetPredicate(
      (Widget widget) =>
          widget is Container ||
          widget is DecoratedBox ||
          widget is AnimatedContainer,
    ),
    matchRoot: true,
  );
  for (final Widget widget in tester.widgetList(finder)) {
    if (widget is Container && widget.decoration is BoxDecoration) {
      yield widget.decoration! as BoxDecoration;
    } else if (widget is AnimatedContainer &&
        widget.decoration is BoxDecoration) {
      yield widget.decoration! as BoxDecoration;
    } else if (widget is DecoratedBox && widget.decoration is BoxDecoration) {
      yield widget.decoration as BoxDecoration;
    }
  }
}

/// 焦点环由 accent 外扩阴影绘制；忽略选中态 1px 描边（spread < 1.5）。
bool hasAccentFocusRing(WidgetTester tester, Finder root, Color accent) {
  for (final BoxDecoration decoration in boxDecorationsUnder(tester, root)) {
    final List<BoxShadow>? shadows = decoration.boxShadow;
    if (shadows == null) continue;
    for (final BoxShadow shadow in shadows) {
      if (shadow.color == accent && shadow.spreadRadius >= 1.5) {
        return true;
      }
    }
  }
  return false;
}

SemanticsData semanticsOf(WidgetTester tester, Finder finder) =>
    tester.getSemantics(finder).getSemanticsData();

Future<void> pressTeaKey(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}
