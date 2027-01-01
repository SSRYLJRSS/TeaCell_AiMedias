import 'dart:async';

import 'package:flutter/services.dart'
    show FilteringTextInputFormatter, TextInputFormatter;
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

const List<({String id, String label})> _renameTokens =
    <({String id, String label})>[
      (id: '{分库}', label: '分库'),
      (id: '{日期}', label: '日期'),
      (id: '{原名}', label: '原名'),
      (id: 'SEQ', label: '序号'),
    ];

class _ParsedPattern {
  const _ParsedPattern(this.selected, this.digits);

  final List<String> selected;
  final String digits;
}

/// Batch rename template builder (PRD v2.6): tokens are assembled by clicking
/// in order and joined with `_`. The preview is always computed by the Rust
/// renderer via the injected [preview] callback so template rules have one
/// source of truth.
class RenameBuilder extends StatefulWidget {
  const RenameBuilder({
    super.key,
    required this.value,
    required this.onChange,
    this.disabled = false,
    this.collection = '',
    this.sampleStem = '',
    this.sampleExt = '',
    this.preview,
  });

  final String value;
  final ValueChanged<String> onChange;
  final bool disabled;
  final String collection;
  final String sampleStem;
  final String sampleExt;
  final Future<String> Function(
    String template,
    String collection,
    String origStem,
  )?
  preview;

  @override
  State<RenameBuilder> createState() => _RenameBuilderState();
}

class _RenameBuilderState extends State<RenameBuilder> {
  static const Set<String> _knownTokens = <String>{'{分库}', '{日期}', '{原名}'};
  static final RegExp _seqRe = RegExp(r'^\{序号(?::(\d+))?\}$');

  late final TextEditingController _digitsController;
  String _preview = '';
  int _previewRequest = 0;

  @override
  void initState() {
    super.initState();
    _digitsController = TextEditingController(
      text: _parsePattern(widget.value).digits,
    );
    _schedulePreview();
  }

  @override
  void didUpdateWidget(covariant RenameBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      final _ParsedPattern parsed = _parsePattern(widget.value);
      if (_digitsController.text != parsed.digits) {
        _digitsController.text = parsed.digits;
      }
    }
    if (oldWidget.value != widget.value ||
        oldWidget.collection != widget.collection ||
        oldWidget.sampleStem != widget.sampleStem ||
        oldWidget.preview != widget.preview) {
      _schedulePreview();
    }
  }

  @override
  void dispose() {
    _digitsController.dispose();
    _previewRequest += 1;
    super.dispose();
  }

  _ParsedPattern _parsePattern(String pattern) {
    if (pattern.trim().isEmpty) {
      return const _ParsedPattern(<String>[], '3');
    }
    final List<String> selected = <String>[];
    String digits = '3';
    for (final String segment in pattern.split('_')) {
      if (_knownTokens.contains(segment)) {
        if (!selected.contains(segment)) selected.add(segment);
        continue;
      }
      final RegExpMatch? match = _seqRe.firstMatch(segment);
      if (match != null) {
        if (!selected.contains('SEQ')) selected.add('SEQ');
        final String? captured = match.group(1);
        if (captured != null && captured.isNotEmpty) digits = captured;
      }
    }
    return _ParsedPattern(selected, digits);
  }

  List<String> _expand(List<String> selected, String digits) {
    final String trimmed = digits.trim();
    return selected
        .map(
          (String id) =>
              id == 'SEQ' ? (trimmed.isEmpty ? '{序号}' : '{序号:$trimmed}') : id,
        )
        .toList(growable: false);
  }

  void _emit(List<String> selected, String digits) {
    widget.onChange(_expand(selected, digits).join('_'));
  }

  void _toggle(String id) {
    if (widget.disabled) return;
    final _ParsedPattern parsed = _parsePattern(widget.value);
    final List<String> next = List<String>.of(parsed.selected);
    if (next.contains(id)) {
      next.remove(id);
    } else {
      next.add(id);
    }
    _emit(next, parsed.digits);
  }

  void _changeDigits(String raw) {
    if (widget.disabled) return;
    final String filtered = raw.replaceAll(RegExp(r'[^1-9]'), '');
    final String digits = filtered.isEmpty ? '' : filtered.substring(0, 1);
    final _ParsedPattern parsed = _parsePattern(widget.value);
    if (!parsed.selected.contains('SEQ')) return;
    _emit(parsed.selected, digits);
  }

  void _clear() {
    if (widget.disabled) return;
    widget.onChange('');
  }

  void _schedulePreview() {
    unawaited(Future<void>.microtask(_runPreview));
  }

  Future<void> _runPreview() async {
    if (!mounted) return;
    final int request = ++_previewRequest;
    final _ParsedPattern parsed = _parsePattern(widget.value);
    final Future<String> Function(String, String, String)? preview =
        widget.preview;
    if (parsed.selected.isEmpty ||
        widget.sampleStem.isEmpty ||
        preview == null) {
      if (_preview.isNotEmpty && mounted) {
        setState(() => _preview = '');
      }
      return;
    }
    final String template = _expand(parsed.selected, parsed.digits).join('_');
    String result;
    try {
      result = await preview(template, widget.collection, widget.sampleStem);
    } catch (_) {
      result = '';
    }
    if (!mounted || request != _previewRequest) return;
    if (result != _preview) {
      setState(() => _preview = result);
    }
  }

  String _tokenTooltip(String id, String digits) {
    if (id == 'SEQ') {
      return digits.trim().isEmpty ? '{序号}' : '{序号:$digits}';
    }
    return id;
  }

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final _ParsedPattern parsed = _parsePattern(widget.value);
    final bool hasSelection = parsed.selected.isNotEmpty;
    final List<String> expanded = _expand(parsed.selected, parsed.digits);

    Widget tokenButton(String id, String label) {
      final bool active = parsed.selected.contains(id);
      final int order = parsed.selected.indexOf(id);
      return Tooltip(
        message: _tokenTooltip(id, parsed.digits),
        child: TeaPressable(
          key: ValueKey<String>('rename-token-$id'),
          enabled: !widget.disabled,
          onActivate: () => _toggle(id),
          builder: (BuildContext context, TeaPressableState state) {
            final Color foreground = widget.disabled
                ? tea.textTertiary
                : active
                ? tea.onAccent
                : state.hovered
                ? tea.text
                : tea.textSecondary;
            final Color background = active
                ? (widget.disabled ? tea.surfaceHover : tea.accent)
                : state.hovered
                ? tea.surfaceHover
                : tea.surfaceRaised;
            final Color borderColor = active
                ? tea.accent
                : state.hovered
                ? tea.textSecondary
                : tea.border;
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(tea.radiusControl),
                border: Border.all(color: borderColor, width: 1),
                boxShadow: state.focused
                    ? teaFocusRing(tea, spread: 1.5)
                    : null,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    label,
                    style: teaTextStyle(
                      context,
                      fontSize: 11.5,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: foreground,
                      height: 1.2,
                    ),
                  ),
                  if (active && parsed.selected.length > 1) ...<Widget>[
                    const SizedBox(width: 4),
                    Container(
                      width: 14,
                      height: 14,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: tea.surfaceRaised,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        '${order + 1}',
                        style: teaTextStyle(
                          context,
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                          color: tea.text,
                          height: 1.0,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '批量改名（点选拼装，留空不改名）',
                style: teaTextStyle(
                  context,
                  fontSize: 11,
                  color: tea.textSecondary,
                  height: 1.3,
                ),
              ),
            ),
            if (hasSelection)
              TeaButton(
                key: const ValueKey<String>('rename-clear-button'),
                label: '清空',
                variant: TeaButtonVariant.ghost,
                size: TeaButtonSize.small,
                onPressed: widget.disabled ? null : _clear,
              ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 5,
          runSpacing: 5,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            for (final ({String id, String label}) token in _renameTokens)
              tokenButton(token.id, token.label),
            if (parsed.selected.contains('SEQ'))
              Tooltip(
                message: '序号位数（1-9）',
                child: SizedBox(
                  width: 48,
                  child: TeaInput(
                    key: const ValueKey<String>('rename-seq-digits'),
                    controller: _digitsController,
                    enabled: !widget.disabled,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.allow(RegExp(r'[1-9]')),
                    ],
                    onChanged: _changeDigits,
                    semanticLabel: '序号位数（1-9）',
                  ),
                ),
              ),
          ],
        ),
        if (hasSelection) ...<Widget>[
          const SizedBox(height: 6),
          Container(
            key: const ValueKey<String>('rename-pattern-template'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: tea.surface,
              borderRadius: BorderRadius.circular(tea.radiusControl),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  expanded.join('_'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: teaTextStyle(
                    context,
                    fontSize: 10.5,
                    color: tea.textSecondary,
                    height: 1.3,
                  ),
                ),
                if (widget.sampleStem.isNotEmpty && _preview.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      widget.sampleExt.isEmpty
                          ? '预览：$_preview'
                          : '预览：$_preview.${widget.sampleExt}',
                      key: const ValueKey<String>('rename-preview'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: teaTextStyle(
                        context,
                        fontSize: 11,
                        color: tea.text,
                        height: 1.3,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
