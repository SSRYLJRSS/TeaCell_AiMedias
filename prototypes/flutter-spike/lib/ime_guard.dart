import 'package:flutter/services.dart';

/// Returns true only when the IME has committed the composition and the text
/// is non-empty. A composing (preedit) Enter must never submit or clear input.
bool shouldSubmitIme(TextEditingValue value) {
  return value.composing.isCollapsed && value.text.trim().isNotEmpty;
}

/// True while an IME preedit/组词 is still active.
bool isImeComposing(TextEditingValue value) => !value.composing.isCollapsed;

/// Exposed for UI status text so testers can see the composing range.
String describeComposing(TextEditingValue value) {
  if (value.composing.isCollapsed) {
    return 'collapsed';
  }
  return 'active(${value.composing.start}..${value.composing.end})';
}

const List<String> imeChecklistRows = <String>[
  '微软拼音 / 100% DPI / 组词回车不误发',
  '微软拼音 / 150% DPI / 组词回车不误发',
  '搜狗拼音 / 100% DPI / 组词回车不误发',
  '搜狗拼音 / 150% DPI / 组词回车不误发',
];
