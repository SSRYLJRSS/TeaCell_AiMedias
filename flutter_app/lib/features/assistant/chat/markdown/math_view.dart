import 'package:flutter_math_fork/flutter_math.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';

/// 公式错误降级：绝不抛出，只把源码当普通文本展示。
class MathSourceFallback extends StatelessWidget {
  const MathSourceFallback({super.key, required this.source});

  final String source;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Semantics(
      label: '公式无法渲染，已显示源码',
      child: Text(
        source,
        style: teaTextStyle(
          context,
          fontSize: 12.5,
          color: tea.textSecondary,
          height: 1.4,
        ),
      ),
    );
  }
}

/// 行内公式：`\(…\)` 或 `$…$`；解析失败时回落为原始文本。
InlineSpan buildAssistantInlineMath(
  BuildContext context, {
  required String tex,
  required String source,
}) {
  final TeaThemeExtension tea = context.tea;
  return WidgetSpan(
    alignment: PlaceholderAlignment.middle,
    child: Math.tex(
      tex,
      mathStyle: MathStyle.text,
      textStyle: teaTextStyle(context, fontSize: 13, color: tea.text),
      onErrorFallback: (FlutterMathException error) =>
          MathSourceFallback(source: source),
    ),
  );
}

/// 块级公式：`\[…\]` 或 `$$…$$`；解析失败时回落为原始文本。
Widget buildAssistantBlockMath(
  BuildContext context, {
  required String tex,
  required String source,
}) {
  final TeaThemeExtension tea = context.tea;
  return Math.tex(
    tex,
    mathStyle: MathStyle.display,
    textStyle: teaTextStyle(context, fontSize: 14, color: tea.text),
    onErrorFallback: (FlutterMathException error) =>
        MathSourceFallback(source: source),
  );
}
