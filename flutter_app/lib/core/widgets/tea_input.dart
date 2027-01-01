import 'package:flutter/services.dart'
    show TextInputAction, TextInputType, TextInputFormatter;
import 'package:material_ui/material_ui.dart';

import '../theme/tea_theme.dart';
import 'tea_focus.dart';

/// 茶馆单/多行输入框：标签、占位符、错误文案与焦点边框均取自主题 token。
///
/// 未提供 [controller] 时，[initialValue] 会创建并接管内部默认控制器；
/// 两者互斥，同时提供会触发断言。
class TeaInput extends StatefulWidget {
  const TeaInput({
    super.key,
    this.controller,
    this.focusNode,
    this.initialValue,
    this.label,
    this.hintText,
    this.helperText,
    this.errorText,
    this.prefixIcon,
    this.suffix,
    this.enabled = true,
    this.readOnly = false,
    this.obscureText = false,
    this.autofocus = false,
    this.maxLines = 1,
    this.minLines,
    this.maxLength,
    this.keyboardType,
    this.textInputAction,
    this.inputFormatters,
    this.onChanged,
    this.onSubmitted,
    this.onTap,
    this.semanticLabel,
  }) : assert(
         controller == null || initialValue == null,
         'controller 与 initialValue 不能同时提供',
       );

  final TextEditingController? controller;
  final FocusNode? focusNode;
  final String? initialValue;
  final String? label;
  final String? hintText;
  final String? helperText;
  final String? errorText;
  final Widget? prefixIcon;
  final Widget? suffix;
  final bool enabled;
  final bool readOnly;
  final bool obscureText;
  final bool autofocus;
  final int? maxLines;
  final int? minLines;
  final int? maxLength;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final List<TextInputFormatter>? inputFormatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final GestureTapCallback? onTap;
  final String? semanticLabel;

  @override
  State<TeaInput> createState() => _TeaInputState();
}

class _TeaInputState extends State<TeaInput> {
  TextEditingController? _ownedController;

  @override
  void initState() {
    super.initState();
    _ownedController = _buildOwnedController();
  }

  TextEditingController? _buildOwnedController() {
    if (widget.controller != null || widget.initialValue == null) return null;
    return TextEditingController(text: widget.initialValue);
  }

  @override
  void didUpdateWidget(covariant TeaInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      if (widget.controller != null) {
        _ownedController?.dispose();
        _ownedController = null;
      } else {
        _ownedController ??= _buildOwnedController();
      }
      return;
    }
    if (widget.controller == null &&
        oldWidget.initialValue != widget.initialValue) {
      final String next = widget.initialValue ?? '';
      final TextEditingController? owned = _ownedController;
      if (owned == null) {
        if (widget.initialValue != null) {
          _ownedController = TextEditingController(text: next);
        }
      } else if (owned.text != next) {
        owned.text = next;
      }
    }
  }

  @override
  void dispose() {
    _ownedController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final TextEditingController? controller =
        widget.controller ?? _ownedController;
    final bool enabled = widget.enabled;
    final bool hasError =
        widget.errorText != null && widget.errorText!.isNotEmpty;
    final radius = BorderRadius.circular(tea.radiusControl);
    final normalBorder = OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(
        color: hasError ? tea.danger : tea.border,
        width: 1,
      ),
    );
    final focusedBorder = OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(
        color: hasError ? tea.danger : tea.accent,
        width: 1.8,
      ),
    );
    final disabledBorder = OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: tea.border, width: 1),
    );
    final textStyle = teaTextStyle(
      context,
      fontSize: 13,
      color: enabled ? tea.text : tea.textTertiary,
      height: 1.3,
    );
    final multiline = (widget.maxLines ?? 1) != 1;

    final Widget field = TextField(
      controller: controller,
      focusNode: widget.focusNode,
      enabled: enabled,
      readOnly: widget.readOnly,
      obscureText: widget.obscureText,
      autofocus: widget.autofocus,
      maxLines: widget.maxLines,
      minLines: widget.minLines,
      maxLength: widget.maxLength,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      inputFormatters: widget.inputFormatters,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      onTap: widget.onTap,
      style: textStyle,
      cursorColor: tea.accent,
      cursorWidth: 1.5,
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: enabled
            ? (widget.readOnly ? tea.surface : tea.surfaceRaised)
            : tea.surface,
        hintText: widget.hintText,
        hintStyle: textStyle.copyWith(color: tea.textTertiary),
        prefixIcon: widget.prefixIcon == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(left: 9, right: 2),
                child: IconTheme.merge(
                  data: IconThemeData(color: tea.textTertiary, size: 15),
                  child: widget.prefixIcon!,
                ),
              ),
        prefixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        suffixIcon: widget.suffix,
        suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        contentPadding: EdgeInsets.symmetric(
          horizontal: 10,
          vertical: multiline ? 8 : 9,
        ),
        counterText: widget.maxLength == null ? null : '',
        counterStyle: teaTextStyle(
          context,
          fontSize: 11,
          color: tea.textTertiary,
        ),
        border: normalBorder,
        enabledBorder: normalBorder,
        focusedBorder: focusedBorder,
        disabledBorder: disabledBorder,
        errorBorder: normalBorder,
        focusedErrorBorder: focusedBorder,
      ),
    );

    final fieldWidget = widget.semanticLabel == null
        ? field
        : Semantics(label: widget.semanticLabel, child: field);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (widget.label != null && widget.label!.isNotEmpty) ...<Widget>[
          Text(
            widget.label!,
            style: teaTextStyle(
              context,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: enabled
                  ? tea.textTertiary
                  : tea.textTertiary.withValues(alpha: 0.7),
              height: 1.2,
            ),
          ),
          const SizedBox(height: 4),
        ],
        fieldWidget,
        if (hasError ||
            (widget.helperText != null && widget.helperText!.isNotEmpty))
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              hasError ? widget.errorText! : widget.helperText!,
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: hasError ? tea.danger : tea.textTertiary,
                height: 1.3,
              ),
            ),
          ),
      ],
    );
  }
}
