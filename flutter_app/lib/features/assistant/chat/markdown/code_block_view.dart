import 'dart:async';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:material_ui/material_ui.dart';
import 'package:re_highlight/languages/all.dart';
import 'package:re_highlight/re_highlight.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

/// 代码块折叠阈值：超过 20 行的代码块默认折叠。
const int assistantCodeCollapseLines = 20;

const Map<String, String> _languageAliases = <String, String>{
  'ts': 'typescript',
  'js': 'javascript',
  'jsx': 'javascript',
  'tsx': 'typescript',
  'sh': 'bash',
  'shell': 'bash',
  'zsh': 'bash',
  'py': 'python',
  'rs': 'rust',
  'yml': 'yaml',
  'md': 'markdown',
  'text': 'plaintext',
  'txt': 'plaintext',
};

Highlight? _sharedHighlight;

Highlight get _highlight {
  final Highlight? existing = _sharedHighlight;
  if (existing != null) return existing;
  final Highlight created = Highlight()
    ..registerLanguages(builtinAllLanguages);
  _sharedHighlight = created;
  return created;
}

/// 常见别名 → re_highlight 语言名；未知/纯文本返回 null（由调用方降级纯文本）。
String? normalizeAssistantCodeLanguage(String? language) {
  final String raw = (language ?? '').trim().toLowerCase();
  if (raw.isEmpty) return null;
  final String name = _languageAliases[raw] ?? raw;
  if (name == 'plaintext') return null;
  if (name == 'mermaid') return null;
  if (_highlight.getLanguage(name) == null) return null;
  return name;
}

/// 用主题 token 推导的语法高亮配色（零硬编码颜色）。
Map<String, TextStyle> assistantHighlightTheme(TeaThemeExtension tea) {
  return <String, TextStyle>{
    'root': TextStyle(color: tea.text),
    'comment': TextStyle(color: tea.textTertiary, fontStyle: FontStyle.italic),
    'quote': TextStyle(color: tea.textTertiary, fontStyle: FontStyle.italic),
    'keyword': TextStyle(color: tea.status, fontWeight: FontWeight.w600),
    'formula': TextStyle(color: tea.status),
    'selector-tag': TextStyle(color: tea.status),
    'keyword-': TextStyle(color: tea.status),
    'string': TextStyle(color: tea.success),
    'regexp': TextStyle(color: tea.success),
    'meta-string': TextStyle(color: tea.success),
    'addition': TextStyle(color: tea.success),
    'attribute': TextStyle(color: tea.success),
    'number': TextStyle(color: tea.status),
    'literal': TextStyle(color: tea.status),
    'built_in': TextStyle(color: tea.status),
    'attr': TextStyle(color: tea.status),
    'variable': TextStyle(color: tea.textSecondary),
    'template-variable': TextStyle(color: tea.textSecondary),
    'type': TextStyle(color: tea.textSecondary),
    'title': TextStyle(color: tea.text),
    'name': TextStyle(color: tea.text),
    'section': TextStyle(color: tea.text),
    'meta': TextStyle(color: tea.textSecondary),
    'symbol': TextStyle(color: tea.status),
    'bullet': TextStyle(color: tea.status),
    'link': TextStyle(color: tea.status),
    'deletion': TextStyle(color: tea.danger),
    'error': TextStyle(color: tea.danger),
    'emphasis': const TextStyle(fontStyle: FontStyle.italic),
    'strong': const TextStyle(fontWeight: FontWeight.bold),
  };
}

/// 高亮失败/未知语言一律降级为纯文本，绝不抛出。
TextSpan highlightAssistantCode({
  required String code,
  required String? language,
  required TextStyle baseStyle,
  required TeaThemeExtension tea,
}) {
  final String? normalized = normalizeAssistantCodeLanguage(language);
  if (normalized == null) return TextSpan(text: code, style: baseStyle);
  try {
    final HighlightResult result = _highlight.highlight(
      code: code,
      language: normalized,
    );
    if (result.errorRaised != null) {
      return TextSpan(text: code, style: baseStyle);
    }
    final TextSpanRenderer renderer = TextSpanRenderer(
      baseStyle,
      assistantHighlightTheme(tea),
    );
    result.render(renderer);
    final TextSpan? span = renderer.span;
    if (span == null) return TextSpan(text: code, style: baseStyle);
    return span;
  } catch (_) {
    return TextSpan(text: code, style: baseStyle);
  }
}

/// 助手代码块：语法高亮 + 复制反馈 + 长代码折叠 + Mermaid v1 源码块。
///
/// Mermaid v1 不画图：只渲染带复制按钮的源码块，避免三端 WebView 差异。
class AssistantCodeBlock extends StatefulWidget {
  const AssistantCodeBlock({
    super.key,
    required this.code,
    this.language,
    this.closed = true,
  });

  final String code;
  final String? language;

  /// 代码围栏是否已闭合（流式中途可能未闭合，展示仍按源码处理）。
  final bool closed;

  @override
  State<AssistantCodeBlock> createState() => _AssistantCodeBlockState();
}

class _AssistantCodeBlockState extends State<AssistantCodeBlock> {
  bool _expanded = false;
  bool _copied = false;
  Timer? _copyResetTimer;

  @override
  void dispose() {
    _copyResetTimer?.cancel();
    super.dispose();
  }

  bool get _isMermaid =>
      (widget.language ?? '').trim().toLowerCase() == 'mermaid';

  List<String> get _lines => widget.code.split('\n');

  bool get _collapsible => _lines.length > assistantCodeCollapseLines;

  String get _visibleCode {
    if (!_collapsible || _expanded) return widget.code;
    return _lines.take(assistantCodeCollapseLines).join('\n');
  }

  String get _languageLabel {
    final String raw = (widget.language ?? '').trim();
    if (_isMermaid) return 'mermaid · 仅源码（v1 不渲染图表）';
    if (raw.isEmpty) return 'text';
    return raw;
  }

  Future<void> _copy() async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.code));
    } catch (_) {
      return;
    }
    if (!mounted) return;
    setState(() => _copied = true);
    _copyResetTimer?.cancel();
    _copyResetTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final TextStyle baseStyle = teaTextStyle(
      context,
      fontSize: 12.5,
      color: tea.text,
      height: 1.5,
    ).copyWith(fontFamily: 'monospace');
    final TextSpan codeSpan = highlightAssistantCode(
      code: _visibleCode,
      language: widget.language,
      baseStyle: baseStyle,
      tea: tea,
    );
    return Container(
      decoration: BoxDecoration(
        color: tea.surface,
        borderRadius: BorderRadius.circular(tea.radiusControl),
        border: Border.all(color: tea.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: tea.hairline)),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Semantics(
                    label: '代码语言：$_languageLabel',
                    child: Text(
                      _languageLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: teaTextStyle(
                        context,
                        fontSize: 11,
                        color: tea.textSecondary,
                      ),
                    ),
                  ),
                ),
                TeaButton(
                  key: const Key('assistant-code-copy'),
                  label: _copied ? '已复制' : '复制代码',
                  tooltip: _copied ? '已复制' : '复制代码',
                  semanticLabel: _copied ? '已复制代码' : '复制代码',
                  icon: _copied ? Icons.check : Icons.copy_outlined,
                  variant: TeaButtonVariant.ghost,
                  size: TeaButtonSize.small,
                  onPressed: _copy,
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: Text.rich(
              codeSpan,
              key: const Key('assistant-code-text'),
              softWrap: false,
              style: baseStyle,
            ),
          ),
          if (_collapsible)
            Container(
              padding: const EdgeInsets.fromLTRB(4, 2, 4, 4),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: tea.hairline)),
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TeaButton(
                  key: const Key('assistant-code-toggle'),
                  label: _expanded
                      ? '收起代码'
                      : '展开全部（${_lines.length} 行）',
                  semanticLabel: _expanded
                      ? '收起代码'
                      : '展开全部代码（${_lines.length} 行）',
                  variant: TeaButtonVariant.ghost,
                  size: TeaButtonSize.small,
                  onPressed: () => setState(() => _expanded = !_expanded),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
