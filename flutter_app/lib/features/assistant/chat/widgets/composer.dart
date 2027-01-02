import 'dart:async';

import 'package:flutter/services.dart'
    show
        HardwareKeyboard,
        KeyDownEvent,
        KeyRepeatEvent,
        LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import '../assistant_models.dart';

/// 输入区：草稿自动保存（600ms）、Enter 发送 / Shift+Enter 换行、UTF-8 4096
/// 字节上限、发送失败保留草稿、回答中显示「停止回答 / 停止中…」。
///
/// 发送前门控由会话 notifier 负责；这里只做同步提交防抖（`_submitting`）与
/// 失败展示。草稿写入在切换会话 / 卸载前 flush，避免丢字。
class AssistantComposer extends StatefulWidget {
  const AssistantComposer({
    super.key,
    required this.conversationRef,
    required this.draftText,
    required this.enabled,
    required this.busy,
    required this.showStop,
    required this.canStop,
    required this.stopping,
    required this.onSend,
    required this.onStop,
    required this.onSaveDraft,
    required this.onTouchActivity,
    this.externalError,
    this.permissionPicker,
  });

  final String conversationRef;

  /// 来自会话 notifier 的已落盘/内存草稿文本（按会话分桶）。
  final String draftText;

  /// 平台支持 Agent Host 时为 true；不支持时输入区只读且禁用。
  final bool enabled;

  /// 回答中 / 发送门在途 / 会话正在打开时禁止发送。
  final bool busy;
  final bool showStop;
  final bool canStop;
  final bool stopping;
  final Future<void> Function(String text) onSend;
  final Future<void> Function() onStop;
  final Future<void> Function(String conversationRef, String text) onSaveDraft;
  final Future<void> Function(String conversationRef) onTouchActivity;

  /// 会话运行时的错误（发送失败、open 失败、帧 error 等）。
  final String? externalError;

  /// 权限选择器（工具行左侧；由聊天列组装并注入）。
  final Widget? permissionPicker;

  @override
  State<AssistantComposer> createState() => _AssistantComposerState();
}

class _AssistantComposerState extends State<AssistantComposer> {
  late final TextEditingController _controller;
  final FocusNode _inputFocus = FocusNode(debugLabel: 'assistant-composer-input');
  Timer? _draftTimer;
  String _persistedText = '';
  bool _submitting = false;
  String? _localError;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.draftText);
    _persistedText = widget.draftText;
  }

  @override
  void didUpdateWidget(covariant AssistantComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversationRef != widget.conversationRef) {
      _draftTimer?.cancel();
      _draftTimer = null;
      // 先 flush 上一个会话未落盘的草稿，再载入新会话草稿。
      final String oldText = _controller.text;
      if (oldText != _persistedText) {
        _persistInBackground(oldWidget.conversationRef, oldText);
      }
      _persistedText = widget.draftText;
      _controller.value = TextEditingValue(
        text: widget.draftText,
        selection: TextSelection.collapsed(offset: widget.draftText.length),
      );
      _localError = null;
      _submitting = false;
      return;
    }
    // 同一会话：仅当外部草稿变化且当前输入框并不脏时同步（例如回读/恢复）。
    if (widget.draftText != oldWidget.draftText &&
        widget.draftText != _persistedText &&
        _controller.text == _persistedText) {
      _persistedText = widget.draftText;
      _controller.value = TextEditingValue(
        text: widget.draftText,
        selection: TextSelection.collapsed(offset: widget.draftText.length),
      );
    }
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    final String text = _controller.text;
    if (text != _persistedText) {
      final String conversationRef = widget.conversationRef;
      final Future<void> Function(String, String) save = widget.onSaveDraft;
      // 卸载前 flush：用微任务避免在 dispose 里同步触碰父级 ref。
      Future<void>.microtask(() async {
        try {
          await save(conversationRef, text);
        } catch (_) {
          // 容器可能已销毁；草稿丢失不阻塞卸载。
        }
      });
    }
    _controller.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  void _persistInBackground(String conversationRef, String text) {
    final Future<void> Function(String, String) save = widget.onSaveDraft;
    Future<void>.microtask(() async {
      try {
        await save(conversationRef, text);
      } catch (_) {
        // 切换会话时的草稿 flush 失败不影响新会话载入。
      }
    });
  }

  bool get _tooLong => isAgentPromptTooLong(_controller.text);

  bool get _canSend {
    return widget.enabled &&
        !widget.busy &&
        !_submitting &&
        _controller.text.trim().isNotEmpty &&
        !_tooLong;
  }

  void _handleChanged(String value) {
    setState(() {});
    _draftTimer?.cancel();
    _draftTimer = null;
    if (value != _persistedText) {
      _draftTimer = Timer(
        const Duration(milliseconds: agentDraftSaveDelayMs),
        () => unawaited(_flushDraft()),
      );
    }
  }

  Future<void> _flushDraft() async {
    _draftTimer?.cancel();
    _draftTimer = null;
    final String text = _controller.text;
    if (text == _persistedText) return;
    final String conversationRef = widget.conversationRef;
    try {
      await widget.onSaveDraft(conversationRef, text);
      if (!mounted) return;
      if (widget.conversationRef == conversationRef &&
          _controller.text == text) {
        _persistedText = text;
      }
    } catch (_) {
      // 草稿保存失败保留脏标记，下次输入/切换/卸载会再尝试。
    }
  }

  Future<void> _persistEmptyDraft(String conversationRef) async {
    try {
      await widget.onSaveDraft(conversationRef, '');
      if (mounted &&
          widget.conversationRef == conversationRef &&
          _controller.text.isEmpty) {
        _persistedText = '';
      }
    } catch (_) {
      // 空草稿保存失败不撤回已发出的消息；旧草稿文本仍可恢复。
    }
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final String raw = _controller.text;
    if (raw.trim().isEmpty || isAgentPromptTooLong(raw) || !_canSend) return;
    _draftTimer?.cancel();
    _draftTimer = null;
    setState(() {
      _submitting = true;
      _localError = null;
    });
    final String conversationRef = widget.conversationRef;
    try {
      await widget.onSend(raw);
      if (!mounted || widget.conversationRef != conversationRef) return;
      // 发送成功：清空输入并落盘空草稿；活动时间写入失败不影响发送链路。
      _controller.clear();
      _draftTimer?.cancel();
      _draftTimer = null;
      setState(() {});
      unawaited(_persistEmptyDraft(conversationRef));
      unawaited(widget.onTouchActivity(conversationRef));
    } catch (error) {
      if (!mounted) return;
      // 发送失败保留草稿，错误展示在输入区。
      setState(() => _localError = assistantErrorMessage(error));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _stop() async {
    if (!widget.canStop) return;
    try {
      await widget.onStop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _localError = assistantErrorMessage(error));
    }
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey != LogicalKeyboardKey.enter &&
        event.logicalKey != LogicalKeyboardKey.numpadEnter) {
      return KeyEventResult.ignored;
    }
    // IME 组词中的 Enter 用于上屏，不误发。
    if (_controller.value.composing.isValid) return KeyEventResult.ignored;
    // Shift+Enter 交给文本域自身换行（不发送）。
    if (HardwareKeyboard.instance.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    if (!_canSend) return KeyEventResult.ignored;
    unawaited(_submit());
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final bool tooLong = _tooLong;
    final String? error = _localError ?? widget.externalError;
    final String hint;
    if (tooLong) {
      hint = '已超出长度上限，请缩短后再发送';
    } else if (widget.busy) {
      hint = '回答进行中，请先停止或等待完成。';
    } else {
      hint = 'Enter 发送 · Shift+Enter 换行';
    }
    final String sendTooltip;
    if (tooLong) {
      sendTooltip = '已超出长度上限，请缩短后再发送';
    } else if (_canSend || _submitting) {
      sendTooltip = '发送（Enter）';
    } else if (widget.busy) {
      sendTooltip = '回答进行中，请先停止或等待完成。';
    } else {
      sendTooltip = '输入消息后发送';
    }
    return Container(
      decoration: BoxDecoration(
        color: tea.surface,
        border: Border(top: BorderSide(color: tea.border)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (error != null && error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Semantics(
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(Icons.error_outline, size: 14, color: tea.danger),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        error,
                        key: const Key('assistant-composer-error'),
                        style: teaTextStyle(
                          context,
                          fontSize: 12,
                          color: tea.danger,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _onKeyEvent,
            child: Semantics(
              label: '输入消息',
              child: TextField(
                key: const Key('assistant-composer-input'),
                controller: _controller,
                focusNode: _inputFocus,
                enabled: widget.enabled,
                readOnly: !widget.enabled,
                maxLines: 6,
                minLines: 1,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                style: teaTextStyle(
                  context,
                  fontSize: 13,
                  color: tea.text,
                  height: 1.5,
                ),
                cursorColor: tea.text,
                onChanged: _handleChanged,
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: tea.surfaceRaised,
                  hintText: '输入消息…',
                  hintStyle: teaTextStyle(
                    context,
                    fontSize: 13,
                    color: tea.textTertiary,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(tea.radiusControl),
                    borderSide: BorderSide(color: tea.border),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(tea.radiusControl),
                    borderSide: BorderSide(color: tea.status),
                  ),
                  disabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(tea.radiusControl),
                    borderSide: BorderSide(color: tea.border),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              if (widget.permissionPicker != null) widget.permissionPicker!,
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  hint,
                  key: const Key('assistant-composer-hint'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: teaTextStyle(
                    context,
                    fontSize: 11,
                    color: tooLong ? tea.danger : tea.textTertiary,
                  ),
                ),
              ),
              if (widget.showStop) ...<Widget>[
                TeaButton(
                  key: const Key('assistant-composer-stop'),
                  label: widget.stopping ? '停止中…' : '停止回答',
                  icon: Icons.stop_circle_outlined,
                  variant: TeaButtonVariant.secondary,
                  size: TeaButtonSize.small,
                  tooltip: widget.canStop
                      ? '停止当前回答'
                      : (widget.stopping ? '正在停止…' : '本轮无法停止'),
                  semanticLabel: widget.stopping ? '停止中' : '停止回答',
                  onPressed: widget.canStop && !_submitting ? _stop : null,
                ),
                const SizedBox(width: 6),
              ],
              TeaButton(
                key: const Key('assistant-composer-send'),
                label: '发送',
                icon: Icons.send_outlined,
                variant: TeaButtonVariant.primary,
                size: TeaButtonSize.small,
                loading: _submitting,
                tooltip: sendTooltip,
                semanticLabel: '发送',
                onPressed: _canSend ? _submit : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
