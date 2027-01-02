import 'package:flutter/foundation.dart' show Key, ValueKey, immutable;
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';

/// 悬浮助手固定组件键，供 W3-B2 挂载层与回归测试定位。
abstract final class FloatingAssistantKeys {
  static const Key logo = ValueKey<String>('floating-assistant-logo');
  static const Key panel = ValueKey<String>('floating-assistant-panel');
  static const Key continueRecent = ValueKey<String>('floating-assistant-continue');
  static const Key newConversation = ValueKey<String>('floating-assistant-new');
  static const Key close = ValueKey<String>('floating-assistant-close');
  static const Key openFull = ValueKey<String>('floating-assistant-open-full');
  static const Key plans = ValueKey<String>('floating-assistant-plans');
  static const Key error = ValueKey<String>('floating-assistant-error');
  static const Key unsupported = ValueKey<String>('floating-assistant-unsupported');
  static const Key notice = ValueKey<String>('floating-assistant-notice');
  static const Key settingsSwitch = ValueKey<String>(
    'floating-assistant-settings-switch',
  );
  static const Key settingsError = ValueKey<String>(
    'floating-assistant-settings-error',
  );
  static const Key disabled = ValueKey<String>('floating-assistant-disabled');

  static Key planView(String planId) =>
      ValueKey<String>('floating-assistant-plan-view-$planId');
}

/// 悬浮助手专属的可读错误文案：只按 [TeaAppError.code] 判别，不匹配后端原文。
const Map<String, String> floatingAssistantErrorMessages = <String, String>{
  'NOT_FOUND': '找不到对应的对话或记录，请刷新后重试。',
  'CONFLICT': '当前状态与操作冲突，请稍后重试。',
  'TIMEOUT': '操作超时，请稍后重试。',
  'UNSUPPORTED': '当前平台或版本不支持此操作。',
  'INVALID_ARG': '请求参数有误，请检查后重试。',
  'PREFS_IO': '位置记忆写入失败；本次拖动只在当前窗口生效。',
  'INVALID_RESPONSE': '服务返回了无法解析的数据，请稍后重试。',
  'UNEXPECTED': '操作未完成，请稍后重试。',
};

/// 把任意错误映射为界面可读文案。Host/绑定类码与协议码复用助手域固定码表，
/// 其余核心码走悬浮助手自己的码表，未知码才回落到 error.message。
String floatingAssistantErrorText(Object? error) {
  if (error is TeaAppError) {
    final String code = error.code;
    if (hostOrBindingErrorText.containsKey(code) || isAgentErrorCode(code)) {
      return readableAssistantError(error);
    }
    final String? known = floatingAssistantErrorMessages[code];
    if (known != null) return known;
    final String message = error.message.trim();
    if (message.isNotEmpty) return message;
    return floatingAssistantErrorMessages['UNEXPECTED']!;
  }
  if (error == null) return floatingAssistantErrorMessages['UNEXPECTED']!;
  final String message = assistantErrorMessage(error).trim();
  if (message.isEmpty) return floatingAssistantErrorMessages['UNEXPECTED']!;
  return message;
}

/// 悬浮助手设置开关的展示/恢复状态：布尔值由 `floatingAssistantEnabledProvider`
/// 持有，最近一次可读错误单独存放，避免把设置状态复制进页面组件。
@immutable
class FloatingAssistantSettingsState {
  const FloatingAssistantSettingsState({
    this.enabled = true,
    this.error,
  });

  final bool enabled;
  final String? error;
}
