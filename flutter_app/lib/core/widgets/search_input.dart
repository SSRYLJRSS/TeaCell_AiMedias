import 'package:material_ui/material_ui.dart';

import '../theme/tea_theme.dart';
import 'tea_focus.dart';
import 'tea_input.dart';

/// 带搜索图标、快捷键提示与清空按钮的搜索输入框。
class SearchInput extends StatefulWidget {
  const SearchInput({
    super.key,
    this.controller,
    this.focusNode,
    this.hintText = '搜索标题 / 文件名 / 标签…',
    this.shortcutHint,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
    this.enabled = true,
    this.clearSemanticLabel = '清空搜索',
    this.semanticLabel,
  });

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String hintText;
  final String? shortcutHint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool autofocus;
  final bool enabled;
  final String clearSemanticLabel;
  final String? semanticLabel;

  @override
  State<SearchInput> createState() => _SearchInputState();
}

class _SearchInputState extends State<SearchInput> {
  TextEditingController? _ownedController;
  FocusNode? _ownedFocusNode;
  bool _hasText = false;

  TextEditingController get _controller =>
      widget.controller ?? (_ownedController ??= TextEditingController());

  FocusNode get _focusNode =>
      widget.focusNode ??
      (_ownedFocusNode ??= FocusNode(debugLabel: 'SearchInput'));

  @override
  void initState() {
    super.initState();
    _hasText = _controller.text.isNotEmpty;
    _controller.addListener(_onTextChanged);
  }

  @override
  void didUpdateWidget(covariant SearchInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      final String currentText =
          oldWidget.controller?.text ?? _ownedController?.text ?? '';
      final previous = oldWidget.controller ?? _ownedController;
      previous?.removeListener(_onTextChanged);
      if (oldWidget.controller == null && widget.controller != null) {
        _ownedController?.dispose();
        _ownedController = null;
      } else if (oldWidget.controller != null && widget.controller == null) {
        _ownedController = TextEditingController(text: currentText);
      }
      _controller.addListener(_onTextChanged);
      _hasText = _controller.text.isNotEmpty;
    }
    if (oldWidget.focusNode != widget.focusNode) {
      if (oldWidget.focusNode == null && widget.focusNode != null) {
        _ownedFocusNode?.dispose();
        _ownedFocusNode = null;
      } else if (oldWidget.focusNode != null && widget.focusNode == null) {
        _ownedFocusNode = FocusNode(debugLabel: 'SearchInput');
      }
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onTextChanged);
    _ownedController?.dispose();
    _ownedFocusNode?.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    final hasText = _controller.text.isNotEmpty;
    if (hasText != _hasText && mounted) {
      setState(() => _hasText = hasText);
    }
  }

  void _clear() {
    if (_controller.text.isEmpty) return;
    _controller.clear();
    widget.onChanged?.call('');
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final Widget suffix;
    if (_hasText && widget.enabled) {
      suffix = Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Semantics(
          container: true,
          button: true,
          label: widget.clearSemanticLabel,
          onTap: _clear,
          excludeSemantics: true,
          child: TeaPressable(
            enabled: true,
            onActivate: _clear,
            builder: (BuildContext context, TeaPressableState state) {
              return Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: state.hovered || state.pressed
                      ? tea.surfaceHover
                      : null,
                  // 紧凑图标按钮圆角取控件圆角的 3/4：radiusControl * 0.75。
                  borderRadius: BorderRadius.circular(tea.radiusControl * 0.75),
                  boxShadow: state.focused
                      ? teaFocusRing(tea, spread: 1.5)
                      : null,
                ),
                child: Icon(
                  Icons.close,
                  size: 14,
                  color: state.hovered ? tea.text : tea.textTertiary,
                ),
              );
            },
          ),
        ),
      );
    } else if (widget.shortcutHint != null && widget.shortcutHint!.isNotEmpty) {
      suffix = Padding(
        padding: const EdgeInsets.only(right: 8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(
            border: Border.all(color: tea.border, width: 1),
            // 快捷键徽章圆角取控件圆角的一半：radiusControl / 2（8 / 2 = 4）。
            borderRadius: BorderRadius.circular(tea.radiusControl / 2),
          ),
          child: Text(
            widget.shortcutHint!,
            style: teaTextStyle(
              context,
              fontSize: 10.5,
              color: tea.textTertiary,
              height: 1.3,
            ),
          ),
        ),
      );
    } else {
      suffix = const SizedBox.shrink();
    }

    return TeaInput(
      controller: _controller,
      focusNode: _focusNode,
      hintText: widget.hintText,
      enabled: widget.enabled,
      autofocus: widget.autofocus,
      prefixIcon: const Icon(Icons.search),
      suffix: suffix,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      semanticLabel: widget.semanticLabel,
    );
  }
}
