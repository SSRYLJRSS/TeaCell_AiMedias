import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/markdown/code_block_view.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/markdown/math_view.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/markdown/streaming_markdown.dart';

import '../../../helpers/pump_tea_app.dart';

String _visibleText(WidgetTester tester) {
  final Iterable<RichText> rich = tester.widgetList<RichText>(
    find.byType(RichText),
  );
  return rich.map((RichText item) => item.text.toPlainText()).join('\n');
}

Future<void> _pumpChild(WidgetTester tester, Widget child) async {
  await pumpTeaPage(
    tester,
    page: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    ),
  );
}

List<Color> _spanColors(TextSpan root) {
  final List<Color> colors = <Color>[];
  void visit(InlineSpan span) {
    if (span is TextSpan) {
      final Color? color = span.style?.color;
      if (color != null) colors.add(color);
      final List<InlineSpan>? children = span.children;
      if (children != null) {
        for (final InlineSpan child in children) {
          visit(child);
        }
      }
    }
  }

  visit(root);
  return colors;
}

void main() {
  group('StreamingMarkdown 分块与复用', () {
    testWidgets('只重建发生变化的块，同文本不重建，空文本不渲染块', (WidgetTester tester) async {
      final List<int> built = <int>[];
      String text = '第一段\n\n第二段';
      late StateSetter setHostState;
      await pumpTeaPage(
        tester,
        page: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) {
                setHostState = setState;
                return StreamingMarkdown(text: text, onBlockBuilt: built.add);
              },
            ),
          ),
        ),
      );
      expect(built, <int>[0, 1]);
      expect(find.byType(AssistantMarkdownBlock), findsNWidgets(2));
      expect(_visibleText(tester), contains('第一段'));
      expect(_visibleText(tester), contains('第二段'));

      built.clear();
      text = '第一段\n\n第二段更长了一点';
      setHostState(() {});
      await tester.pump();
      expect(built, <int>[1]);
      expect(_visibleText(tester), contains('第二段更长了一点'));

      built.clear();
      setHostState(() {});
      await tester.pump();
      expect(built, isEmpty);

      built.clear();
      text = '第一段\n\n第二段更长了一点\n\n第三段';
      setHostState(() {});
      await tester.pump();
      expect(built, <int>[2]);
      expect(find.byType(AssistantMarkdownBlock), findsNWidgets(3));
      expect(_visibleText(tester), contains('第三段'));

      built.clear();
      text = '';
      setHostState(() {});
      await tester.pump();
      expect(find.byType(AssistantMarkdownBlock), findsNothing);
      expect(built, isEmpty);
    });
  });

  group('HTML 禁用与数学公式', () {
    testWidgets('原始 HTML 按纯文本显示，不报错也不被解析', (WidgetTester tester) async {
      await _pumpChild(
        tester,
        const StreamingMarkdown(
          text: '<b>加粗</b> 和 <script>alert(1)</script>',
        ),
      );
      expect(tester.takeException(), isNull);
      final String text = _visibleText(tester);
      expect(text, contains('<b>加粗</b>'));
      expect(text, contains('<script>alert(1)</script>'));
    });

    testWidgets('合法公式正常渲染，非法公式降级为源码文本且不抛错', (WidgetTester tester) async {
      await _pumpChild(tester, const StreamingMarkdown(text: r'结果 $x+1$ 结束'));
      expect(tester.takeException(), isNull);
      expect(find.byType(MathSourceFallback), findsNothing);

      await _pumpChild(tester, const StreamingMarkdown(text: r'错误 $\frac{1}{$ 结束'));
      expect(tester.takeException(), isNull);
      expect(find.byType(MathSourceFallback), findsOneWidget);
      expect(_visibleText(tester), contains(r'\frac{1}{'));
    });
  });

  group('代码块', () {
    test('语言归一化：别名映射、未知与 mermaid 返回 null 走纯文本', () {
      expect(normalizeAssistantCodeLanguage('py'), 'python');
      expect(normalizeAssistantCodeLanguage('JS'), 'javascript');
      expect(normalizeAssistantCodeLanguage('sh'), 'bash');
      expect(normalizeAssistantCodeLanguage('plaintext'), isNull);
      expect(normalizeAssistantCodeLanguage('text'), isNull);
      expect(normalizeAssistantCodeLanguage('mermaid'), isNull);
      expect(normalizeAssistantCodeLanguage('frobnicate'), isNull);
      expect(normalizeAssistantCodeLanguage(''), isNull);
      expect(normalizeAssistantCodeLanguage(null), isNull);
    });

    testWidgets('未知语言代码块降级纯文本并可复制，不抛错', (WidgetTester tester) async {
      await _pumpChild(
        tester,
        const AssistantMarkdownBlock(
          text: '```frobnicate\nhello world\n```',
        ),
      );
      expect(tester.takeException(), isNull);
      expect(_visibleText(tester), contains('hello world'));
      expect(_visibleText(tester), contains('frobnicate'));
      expect(find.byKey(const Key('assistant-code-copy')), findsOneWidget);
      expect(find.byKey(const Key('assistant-code-text')), findsOneWidget);
    });

    testWidgets('已知语言按主题 token 高亮（keyword/string 使用语义色）', (WidgetTester tester) async {
      await _pumpChild(
        tester,
        const AssistantCodeBlock(
          code: "def greet(name):\n    return 'hi' # 注释\n",
          language: 'py',
        ),
      );
      final BuildContext context = tester.element(
        find.byKey(const Key('assistant-code-text')),
      );
      final TeaThemeExtension tea = Theme.of(context).extension<TeaThemeExtension>()!;
      final Text codeText = tester.widget<Text>(
        find.byKey(const Key('assistant-code-text')),
      );
      final InlineSpan? span = codeText.textSpan;
      expect(span, isNotNull);
      final List<Color> colors = _spanColors(span! as TextSpan);
      final Set<Color> allowed = <Color>{
        tea.text,
        tea.textSecondary,
        tea.textTertiary,
        tea.status,
        tea.success,
        tea.danger,
      };
      expect(colors, isNotEmpty);
      expect(allowed.containsAll(colors), isTrue);
      expect(colors, contains(tea.status)); // keyword / literal
      expect(colors, contains(tea.success)); // string
    });

    testWidgets('超过 20 行折叠，展开/收起切换可见行数与按钮文案', (WidgetTester tester) async {
      final String code = <String>[
        for (int i = 1; i <= 25; i++) 'line $i: value = $i',
      ].join('\n');
      await _pumpChild(
        tester,
        AssistantCodeBlock(code: code, language: 'text'),
      );
      expect(_visibleText(tester), contains('line 20'));
      expect(_visibleText(tester), isNot(contains('line 21')));
      expect(find.text('展开全部（25 行）'), findsOneWidget);
      expect(assistantCodeCollapseLines, 20);

      await tester.tap(find.byKey(const Key('assistant-code-toggle')));
      await tester.pump();
      expect(_visibleText(tester), contains('line 25'));
      expect(find.text('收起代码'), findsOneWidget);

      await tester.tap(find.byKey(const Key('assistant-code-toggle')));
      await tester.pump();
      expect(_visibleText(tester), isNot(contains('line 25')));
      expect(find.text('展开全部（25 行）'), findsOneWidget);
    });

    testWidgets('复制按钮写入剪贴板并显示已复制，2 秒后恢复', (WidgetTester tester) async {
      final List<MethodCall> clipCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (
            MethodCall call,
          ) async {
            clipCalls.add(call);
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await _pumpChild(
        tester,
        const AssistantCodeBlock(code: 'copy me 123', language: 'text'),
      );
      expect(find.text('复制代码'), findsOneWidget);
      await tester.tap(find.byKey(const Key('assistant-code-copy')));
      await tester.pump();
      expect(
        clipCalls.any(
          (MethodCall call) =>
              call.method == 'Clipboard.setData' &&
              (call.arguments as Map<Object?, Object?>)['text'] == 'copy me 123',
        ),
        isTrue,
      );
      expect(find.text('已复制'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('复制代码'), findsOneWidget);
      expect(find.text('已复制'), findsNothing);
    });

    testWidgets('Mermaid 代码块只显示源码标签与文本，不渲染图表', (WidgetTester tester) async {
      await _pumpChild(
        tester,
        const AssistantCodeBlock(
          code: 'graph TD\n  A-->B',
          language: 'mermaid',
        ),
      );
      expect(tester.takeException(), isNull);
      expect(_visibleText(tester), contains('mermaid · 仅源码（v1 不渲染图表）'));
      expect(_visibleText(tester), contains('graph TD'));
      expect(find.byKey(const Key('assistant-code-copy')), findsOneWidget);
    });

    testWidgets('AssistantMarkdownBlock 内嵌 Mermaid 围栏走仅源码分支', (WidgetTester tester) async {
      await _pumpChild(
        tester,
        const AssistantMarkdownBlock(
          text: '```mermaid\ngraph LR\n  X-->Y\n```',
        ),
      );
      expect(tester.takeException(), isNull);
      expect(_visibleText(tester), contains('mermaid · 仅源码（v1 不渲染图表）'));
      expect(_visibleText(tester), contains('graph LR'));
    });
  });
}
