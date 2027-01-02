import 'package:flutter/services.dart' show KeyDownEvent, LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import '../assistant_models.dart';

/// 会话权限选择器（契约 §6.2）：非模态 popover、无焦点陷阱、升「完全权限」
/// 需在菜单内二次确认；Esc 关闭并把焦点还给触发器。
///
/// W3-A 只负责选择器交互；实际切换走 [onSelect]（由会话 notifier 完成
/// close → open('resume')，本组件不直接调用任何桥接命令）。
class AssistantPermissionPicker extends StatefulWidget {
  const AssistantPermissionPicker({
    super.key,
    required this.permission,
    required this.onSelect,
    this.locked = false,
    this.lockReason,
    this.enabled = true,
  });

  final AgentPermission permission;
  final Future<void> Function(AgentPermission permission) onSelect;

  /// 忙时禁用切换（回答进行中），tooltip 显示 [lockReason]。
  final bool locked;
  final String? lockReason;
  final bool enabled;

  @override
  State<AssistantPermissionPicker> createState() =>
      _AssistantPermissionPickerState();
}

class _AssistantPermissionPickerState extends State<AssistantPermissionPicker> {
  final OverlayPortalController _portal = OverlayPortalController();
  final LayerLink _link = LayerLink();
  final FocusNode _triggerFocus = FocusNode(
    debugLabel: 'assistant-permission-trigger',
  );
  final FocusNode _panelFocus = FocusNode(
    debugLabel: 'assistant-permission-panel',
  );
  final FocusNode _cancelFocus = FocusNode(
    debugLabel: 'assistant-permission-confirm-cancel',
  );
  final Object _tapGroup = Object();

  bool _confirmingFull = false;
  bool _applying = false;
  String? _error;

  @override
  void dispose() {
    _triggerFocus.dispose();
    _panelFocus.dispose();
    _cancelFocus.dispose();
    super.dispose();
  }

  bool get _interactive => widget.enabled && !widget.locked;

  void _open() {
    if (_portal.isShowing || !_interactive) return;
    setState(() {
      _confirmingFull = false;
      _error = null;
    });
    _portal.show();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _portal.isShowing && !_confirmingFull) {
        _panelFocus.requestFocus();
      }
    });
  }

  void _close() {
    if (_portal.isShowing) _portal.hide();
    if (!mounted) return;
    setState(() {
      _confirmingFull = false;
      _error = null;
    });
    if (_triggerFocus.context != null) {
      _triggerFocus.requestFocus();
    }
  }

  void _toggle() {
    if (_portal.isShowing) {
      _close();
    } else {
      _open();
    }
  }

  Future<void> _choose(AgentPermissionOption option) async {
    if (_applying) return;
    if (option.value == widget.permission) {
      _close();
      return;
    }
    if (option.value == AgentPermission.full) {
      setState(() {
        _confirmingFull = true;
        _error = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _confirmingFull) _cancelFocus.requestFocus();
      });
      return;
    }
    await _apply(option.value);
  }

  Future<void> _apply(AgentPermission value) async {
    if (_applying) return;
    setState(() {
      _applying = true;
      _error = null;
    });
    try {
      await widget.onSelect(value);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _applying = false;
        _error = assistantErrorMessage(error);
      });
      return;
    }
    if (!mounted) return;
    setState(() => _applying = false);
    _close();
  }

  KeyEventResult _handleWrappedKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape &&
        _portal.isShowing) {
      _close();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final String label = agentPermissionLabel(widget.permission);
    final String tooltip;
    if (widget.locked) {
      tooltip = widget.lockReason ?? agentPermissionBusyMessage;
    } else if (!widget.enabled) {
      tooltip = agentHostUnsupportedTitle;
    } else {
      tooltip = '会话权限';
    }
    return TapRegion(
      groupId: _tapGroup,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: _buildOverlay,
        child: CompositedTransformTarget(
          link: _link,
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _handleWrappedKey,
            child: TeaButton(
              key: const Key('assistant-permission-trigger'),
              label: label,
              icon: Icons.shield_outlined,
              variant: TeaButtonVariant.ghost,
              size: TeaButtonSize.small,
              focusNode: _triggerFocus,
              tooltip: tooltip,
              semanticLabel: '会话权限：$label',
              onPressed: _interactive ? _toggle : null,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOverlay(BuildContext overlayContext) {
    final TeaThemeExtension tea = overlayContext.tea;
    final Widget content = _confirmingFull
        ? _buildConfirm(overlayContext, tea)
        : _buildMenu(overlayContext, tea);
    return Positioned(
      left: 0,
      top: 0,
      child: CompositedTransformFollower(
        link: _link,
        targetAnchor: Alignment.topLeft,
        followerAnchor: Alignment.bottomLeft,
        offset: const Offset(0, -6),
        child: TapRegion(
          groupId: _tapGroup,
          onTapOutside: (PointerDownEvent event) => _close(),
          child: Material(
            color: tea.surfaceRaised,
            elevation: 8,
            borderRadius: BorderRadius.circular(tea.radiusCard),
            child: Container(
              key: const Key('assistant-permission-menu'),
              width: 320,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: tea.surfaceRaised,
                borderRadius: BorderRadius.circular(tea.radiusCard),
                border: Border.all(color: tea.borderStrong),
              ),
              child: Focus(
                focusNode: _panelFocus,
                onKeyEvent: _handleWrappedKey,
                child: Semantics(
                  container: true,
                  explicitChildNodes: true,
                  label: '会话权限',
                  child: content,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMenu(BuildContext context, TeaThemeExtension tea) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 6),
          child: Text(
            '会话权限',
            style: teaTextStyle(
              context,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: tea.textSecondary,
              letterSpacing: 0.4,
            ),
          ),
        ),
        for (final AgentPermissionOption option in agentPermissionOptions)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: _buildOption(context, tea, option),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 2),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                key: const Key('assistant-permission-error'),
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.danger,
                  height: 1.4,
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
          child: Text(
            '切换后本会话会重新打开；无论哪一档，计划都要由你批准。',
            style: teaTextStyle(
              context,
              fontSize: 11,
              color: tea.textTertiary,
              height: 1.45,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOption(
    BuildContext context,
    TeaThemeExtension tea,
    AgentPermissionOption option,
  ) {
    final bool selected = option.value == widget.permission;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: '${option.label}：${option.summary}',
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: Key('assistant-permission-option-${option.value.name}'),
          borderRadius: BorderRadius.circular(tea.radiusControl),
          onTap: _applying ? null : () => _choose(option),
          hoverColor: tea.surfaceHover,
          splashColor: tea.surfaceHover,
          highlightColor: tea.surfaceHover,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(
              color: selected ? tea.statusSoft : null,
              borderRadius: BorderRadius.circular(tea.radiusControl),
              border: Border.all(
                color: selected ? tea.status : tea.border,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        option.label,
                        style: teaTextStyle(
                          context,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: tea.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        option.summary,
                        style: teaTextStyle(
                          context,
                          fontSize: 11.5,
                          color: tea.textSecondary,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  size: 14,
                  color: selected ? tea.status : tea.textTertiary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildConfirm(BuildContext context, TeaThemeExtension tea) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '切换到「完全权限」？',
          style: teaTextStyle(
            context,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: tea.text,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          agentPermissionFullConfirmText,
          style: teaTextStyle(
            context,
            fontSize: 12,
            color: tea.textSecondary,
            height: 1.5,
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                key: const Key('assistant-permission-error'),
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.danger,
                  height: 1.4,
                ),
              ),
            ),
          ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: <Widget>[
            TeaButton(
              key: const Key('assistant-permission-confirm-cancel'),
              label: '取消',
              variant: TeaButtonVariant.secondary,
              size: TeaButtonSize.small,
              focusNode: _cancelFocus,
              onPressed: _applying ? null : _cancelFullConfirm,
            ),
            const SizedBox(width: 8),
            TeaButton(
              key: const Key('assistant-permission-confirm-apply'),
              label: '确认切换',
              variant: TeaButtonVariant.primary,
              size: TeaButtonSize.small,
              loading: _applying,
              onPressed: _applying
                  ? null
                  : () => _apply(AgentPermission.full),
            ),
          ],
        ),
      ],
    );
  }

  void _cancelFullConfirm() {
    setState(() {
      _confirmingFull = false;
      _error = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _panelFocus.requestFocus();
    });
  }
}
