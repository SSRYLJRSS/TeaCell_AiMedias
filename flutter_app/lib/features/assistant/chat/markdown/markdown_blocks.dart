import 'package:flutter/foundation.dart' show immutable;

/// 把一段 Markdown 拆成「块」，供流式渲染复用。
///
/// 目标：流式增量时只有最后一块在变，其余块可以按文本跳过重建，
/// 避免整篇文档每个 delta 都重新解析与重排。
///
/// 规则：按空行分段，但围栏代码块（``` / ~~~）内部不拆，保证表格与代码块完整。
/// 只做「渲染分块」，不改原文语义；不完整代码块（流式中途）会被当成一块继续渲染。
List<String> splitMarkdownBlocks(String text) {
  if (text.isEmpty) return const <String>[];
  final List<String> lines = text.split(RegExp(r'\r?\n'));
  final List<String> blocks = <String>[];
  final List<String> buffer = <String>[];
  String? fence;
  final RegExp fencePattern = RegExp(r'^\s{0,3}(`{3,}|~{3,})');

  void flush() {
    if (buffer.isEmpty) return;
    final String joined = buffer.join('\n');
    if (joined.trim().isNotEmpty) blocks.add(joined);
    buffer.clear();
  }

  for (final String line in lines) {
    final RegExpMatch? fenceMatch = fencePattern.firstMatch(line);
    if (fence != null) {
      buffer.add(line);
      // 只有同字符、长度足够的闭合围栏才结束代码块，避免 ``` 里的 ``` 误判。
      if (fenceMatch != null && line.trimLeft().startsWith(fence)) {
        fence = null;
        flush();
      }
      continue;
    }
    if (fenceMatch != null) {
      flush();
      fence = fenceMatch.group(1);
      buffer.add(line);
      continue;
    }
    if (line.trim().isEmpty) {
      flush();
      continue;
    }
    buffer.add(line);
  }
  flush();
  return blocks;
}

@immutable
class MarkdownBlockUpdate {
  const MarkdownBlockUpdate({
    required this.blocks,
    required this.changedIndexes,
    required this.removed,
  });

  final List<String> blocks;

  /// 与上次相比内容变化或新增的块下标；未列出的块应复用旧 Widget 实例。
  final List<int> changedIndexes;
  final bool removed;
}

/// 块级缓存：同一段正文再次 update 不标记任何块；追加到末块只标记末块。
class MarkdownBlockCache {
  List<String> _blocks = const <String>[];
  String _source = '';

  List<String> get blocks => _blocks;

  MarkdownBlockUpdate update(String text) {
    if (text == _source) {
      return MarkdownBlockUpdate(
        blocks: _blocks,
        changedIndexes: const <int>[],
        removed: false,
      );
    }
    final List<String> next = splitMarkdownBlocks(text);
    final List<int> changed = <int>[];
    for (int index = 0; index < next.length; index++) {
      if (index >= _blocks.length || _blocks[index] != next[index]) {
        changed.add(index);
      }
    }
    final bool removed = next.length < _blocks.length;
    _blocks = List<String>.unmodifiable(next);
    _source = text;
    return MarkdownBlockUpdate(
      blocks: _blocks,
      changedIndexes: List<int>.unmodifiable(changed),
      removed: removed,
    );
  }

  void reset() {
    _blocks = const <String>[];
    _source = '';
  }
}
