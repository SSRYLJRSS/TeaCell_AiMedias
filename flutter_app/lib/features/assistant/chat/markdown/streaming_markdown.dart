import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';

import 'code_block_view.dart';
import 'markdown_blocks.dart';
import 'math_view.dart';

/// 单个 Markdown 块的渲染单元。
///
/// - 禁原始 HTML（`html: false`）：模型输出的原始 HTML 一律按纯文本显示；
/// - 公式走 flutter_math_fork（失败降级源码）；代码块走高亮 + 复制 + 折叠；
/// - 每个块独立成 Widget，上游文本未变时由 [StreamingMarkdown] 复用同一实例，
///   避免流式期间整篇重解析。
class AssistantMarkdownBlock extends StatelessWidget {
  const AssistantMarkdownBlock({
    super.key,
    required this.text,
    this.onBuilt,
  });

  final String text;

  /// 仅用于测试观察块级重建；生产不传。
  final VoidCallback? onBuilt;

  @override
  Widget build(BuildContext context) {
    onBuilt?.call();
    final TeaThemeExtension tea = context.tea;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GptMarkdown(
        text,
        style: teaTextStyle(
          context,
          fontSize: 13.5,
          color: tea.text,
          height: 1.6,
        ),
        html: false,
        useDollarSignsForLatex: true,
        isStreaming: false,
        animation: GptMarkdownAnimation.none,
        blockAnimation: GptMarkdownBlockAnimation.none,
        codeBuilder:
            (
              BuildContext context,
              String name,
              String code,
              bool closed,
            ) => AssistantCodeBlock(
              code: code,
              language: name,
              closed: closed,
            ),
        inlineLatexBuilder: (InlineLatexBuildDetails details) =>
            buildAssistantInlineMath(
              details.context,
              tex: details.tex,
              source: details.source,
            ),
        blockLatexBuilder: (BlockLatexBuildDetails details) =>
            buildAssistantBlockMath(
              details.context,
              tex: details.tex,
              source: details.source,
            ),
      ),
    );
  }
}

/// 流式 Markdown：把文本拆块后逐块渲染，只重建发生变化的块。
///
/// 已完成块的 Widget 实例会被直接复用，Flutter 的 `updateChild` 看到同一实例
/// 时不会重建对应 Element；因此流式追加正文只重绘末块。
class StreamingMarkdown extends StatefulWidget {
  const StreamingMarkdown({
    super.key,
    required this.text,
    this.onBlockBuilt,
  });

  final String text;

  /// 仅用于测试观察块级重建；生产不传。
  final void Function(int index)? onBlockBuilt;

  @override
  State<StreamingMarkdown> createState() => _StreamingMarkdownState();
}

class _StreamingMarkdownState extends State<StreamingMarkdown> {
  final MarkdownBlockCache _cache = MarkdownBlockCache();
  List<Widget> _blockWidgets = const <Widget>[];

  @override
  void initState() {
    super.initState();
    _syncBlocks();
  }

  @override
  void didUpdateWidget(covariant StreamingMarkdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _syncBlocks();
    }
  }

  Widget _buildBlock(int index, String text) {
    final void Function(int index)? observer = widget.onBlockBuilt;
    return AssistantMarkdownBlock(
      key: ValueKey<int>(index),
      text: text,
      onBuilt: observer == null ? null : () => observer(index),
    );
  }

  void _syncBlocks() {
    final MarkdownBlockUpdate update = _cache.update(widget.text);
    final List<Widget> previous = _blockWidgets;
    final List<Widget> next = <Widget>[];
    for (int index = 0; index < update.blocks.length; index++) {
      final bool changed = update.changedIndexes.contains(index);
      if (!changed && index < previous.length) {
        next.add(previous[index]);
      } else {
        next.add(_buildBlock(index, update.blocks[index]));
      }
    }
    _blockWidgets = next;
  }

  @override
  Widget build(BuildContext context) {
    if (_blockWidgets.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: _blockWidgets,
    );
  }
}
