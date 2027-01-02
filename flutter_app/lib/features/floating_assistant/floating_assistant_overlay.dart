import 'dart:async';

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/services.dart'
    show KeyDownEvent, KeyEvent, LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/contracts/platform_capabilities.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs.dart';
import 'package:teacell_ai_media_manager/core/state/platform_capabilities_provider.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_banner.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_button.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/features/assistant/assistant_page.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';

import 'floating_assistant_geometry.dart';
import 'floating_assistant_models.dart';
import 'floating_assistant_providers.dart';

const double _dragThreshold = 2;
const String _defaultConversationTitle = '新对话';
const String _noConversationNotice = '还没有对话，点「新建对话」开始。';

/// 应用内悬浮助手浮层（A3-09 / W3-BF）。
///
/// 挂载在 W3-B2 的 `app_shell` 全窗口 `Stack` 顶层；空区域不拦截指针事件。
/// 只承载入口 Logo 与快捷卡片：会话/计划状态全部读取 W3-A 的公共 Provider，
/// 不复制消息，不创建 AI Notifier，也不发起任何审批/执行调用。
class FloatingAssistantOverlay extends ConsumerStatefulWidget {
  const FloatingAssistantOverlay({
    super.key,
    this.capabilities,
    this.onOpenAssistant,
    this.onNewConversation,
    this.onViewPlan,
    this.onEscape,
    this.titleBarHeight = kFloatingAssistantTitleBarHeight,
    this.bottomBarHeight = kFloatingAssistantBottomBarHeight,
    this.focusRequestToken = 0,
  });

  /// 外层已持有的平台能力；为空时面板打开后读取 `platformCapabilitiesProvider`。
  final PlatformCapabilities? capabilities;

  /// 跳到完整助手页（或“查看并确认”的兜底入口）。
  final VoidCallback? onOpenAssistant;

  /// 新建对话成功后的通知（外层可切到助手页）。
  final VoidCallback? onNewConversation;

  /// 待确认计划的「查看并确认」回调；悬浮层自身绝不审批/取消/执行。
  final ValueChanged<String>? onViewPlan;

  /// 浮层面板内按 Esc 时的协调回调（W3-B2 用于统一 Esc 优先级）。
  final VoidCallback? onEscape;

  final double titleBarHeight;
  final double bottomBarHeight;

  /// 全局快捷键请求聚焦序号（只增）：变化且已打开时把焦点交给面板。
  final int focusRequestToken;

  @override
  ConsumerState<FloatingAssistantOverlay> createState() =>
      _FloatingAssistantOverlayState();
}

class _FloatingAssistantOverlayState
    extends ConsumerState<FloatingAssistantOverlay> {
  final FocusNode _logoFocusNode = FocusNode(
    debugLabel: 'floating-assistant-logo',
  );
  final FocusNode _panelFocusNode = FocusNode(
    debugLabel: 'floating-assistant-panel',
  );

  FloatingAssistantGeometry? _geometry;
  FloatingAssistantPos? _localPosition;
  String? _positionError;

  int? _dragPointer;
  Offset? _dragStartGlobal;
  double _dragStartX = 0;
  double _dragStartY = 0;
  bool _dragMoved = false;

  @override
  void dispose() {
    _logoFocusNode.dispose();
    _panelFocusNode.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant FloatingAssistantOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusRequestToken != oldWidget.focusRequestToken &&
        ref.read(floatingAssistantOpenProvider)) {
      _schedulePanelFocus();
    }
  }

  void _schedulePanelFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!ref.read(floatingAssistantOpenProvider)) return;
      if (_panelFocusNode.context == null) return;
      _panelFocusNode.requestFocus();
    });
  }

  void _scheduleLogoFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_logoFocusNode.context == null) return;
      _logoFocusNode.requestFocus();
    });
  }

  void _handleLogoActivate() {
    // 拖动结束后紧跟着的 click/tap 不能把面板误开合。
    if (_dragMoved) return;
    ref.read(floatingAssistantOpenProvider.notifier).toggle();
  }

  /// 面板内收起/Esc：先关面板，再把键盘焦点还给 Logo。
  void _dismissFromPanel() {
    ref.read(floatingAssistantOpenProvider.notifier).close();
    _scheduleLogoFocus();
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (_dragPointer != null) return;
    if (event.buttons != 0 && (event.buttons & kPrimaryButton) == 0) return;
    final FloatingAssistantGeometry? geometry = _geometry;
    if (geometry == null) return;
    final FloatingAssistantPos persisted = ref.read(
      floatingAssistantPosProvider,
    );
    final FloatingAssistantPlacement placement = geometry.resolve(
      _localPosition ?? persisted,
    );
    _dragPointer = event.pointer;
    _dragStartGlobal = event.position;
    _dragStartX = placement.x;
    _dragStartY = placement.y;
    _dragMoved = false;
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (event.pointer != _dragPointer) return;
    final FloatingAssistantGeometry? geometry = _geometry;
    final Offset? start = _dragStartGlobal;
    if (geometry == null || start == null) return;
    final Offset delta = event.position - start;
    if (!_dragMoved && delta.distance <= _dragThreshold) return;
    _dragMoved = true;
    final FloatingAssistantPos next = geometry.positionFromAbsolute(
      _dragStartX + delta.dx,
      _dragStartY + delta.dy,
    );
    if (next == _localPosition) return;
    setState(() => _localPosition = next);
  }

  Future<void> _endDrag(PointerEvent event) async {
    if (event.pointer != _dragPointer) return;
    final Offset? start = _dragStartGlobal;
    _dragPointer = null;
    _dragStartGlobal = null;
    if (!_dragMoved) return;
    final FloatingAssistantGeometry? geometry = _geometry;
    if (geometry == null) return;
    FloatingAssistantPos raw = _localPosition ?? FloatingAssistantPos.initial;
    if (start != null) {
      // 以指针抬起处的真实坐标为准，避免最后一帧未送达的 move 造成落点偏移。
      final Offset delta = event.position - start;
      raw = geometry.positionFromAbsolute(
        _dragStartX + delta.dx,
        _dragStartY + delta.dy,
      );
    }
    final FloatingAssistantPos snapped = geometry.snapPosition(raw);
    setState(() {
      _localPosition = snapped;
      _positionError = null;
    });
    await _persistPosition(snapped);
  }

  Future<void> _persistPosition(FloatingAssistantPos snapped) async {
    final FloatingAssistantPersistPosition persist = ref.read(
      floatingAssistantPersistPositionProvider,
    );
    try {
      await persist(snapped);
      if (!mounted) return;
      final FloatingAssistantPos providerPosition = ref.read(
        floatingAssistantPosProvider,
      );
      setState(() {
        _positionError = null;
        if (providerPosition == snapped &&
            (_localPosition == null || _localPosition == snapped)) {
          _localPosition = null;
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _localPosition = snapped;
        _positionError = floatingAssistantErrorText(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool enabled = ref.watch(floatingAssistantEnabledProvider);
    final FloatingAssistantPos persisted = ref.watch(
      floatingAssistantPosProvider,
    );
    final bool open = ref.watch(floatingAssistantOpenProvider);

    ref.listen<bool>(floatingAssistantOpenProvider, (
      bool? previous,
      bool next,
    ) {
      if (next == (previous ?? false)) return;
      if (next) {
        _schedulePanelFocus();
      } else if (_panelFocusNode.hasFocus) {
        // 仅当焦点原本在浮层内时归还 Logo，外部关窗不能抢主页面焦点。
        _scheduleLogoFocus();
      }
    });

    if (!enabled) {
      return const SizedBox.shrink(key: FloatingAssistantKeys.disabled);
    }

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double width = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : 0;
        final double height = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : 0;
        final FloatingAssistantGeometry geometry = FloatingAssistantGeometry(
          viewportWidth: width,
          viewportHeight: height,
          titleBarHeight: widget.titleBarHeight,
          bottomBarHeight: widget.bottomBarHeight,
        );
        _geometry = geometry;
        final FloatingAssistantPlacement placement = geometry.resolve(
          _localPosition ?? persisted,
        );
        final Rect panelRect = geometry.panelRect(placement);
        final TeaThemeExtension tea = context.tea;

        return SizedBox(
          width: width,
          height: height,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              if (open)
                Positioned.fromRect(
                  rect: panelRect,
                  child: _FloatingAssistantPanel(
                    key: FloatingAssistantKeys.panel,
                    capabilities: widget.capabilities,
                    onOpenAssistant: widget.onOpenAssistant,
                    onNewConversation: widget.onNewConversation,
                    onViewPlan: widget.onViewPlan,
                    onEscape: widget.onEscape,
                    onClose: _dismissFromPanel,
                    focusNode: _panelFocusNode,
                    externalError: _positionError,
                  ),
                ),
              Positioned(
                left: placement.x,
                top: placement.y,
                width: FloatingAssistantGeometry.logoSize,
                height: FloatingAssistantGeometry.logoSize,
                child: _buildLogo(context, tea, open),
              ),
              if (!open && _positionError != null)
                _buildClosedErrorPill(context, tea, geometry, placement),
            ],
          ),
        );
      },
    );
  }

  Widget _buildLogo(
    BuildContext context,
    TeaThemeExtension tea,
    bool open,
  ) {
    final Widget pressable = TeaPressable(
      focusNode: _logoFocusNode,
      onActivate: _handleLogoActivate,
      builder: (BuildContext context, TeaPressableState state) {
        final Color borderColor = state.focused
            ? tea.accent
            : state.hovered
            ? tea.borderStrong
            : tea.border;
        final Color background = state.hovered || state.pressed
            ? tea.surfaceHover
            : tea.surface;
        return Container(
          width: FloatingAssistantGeometry.logoSize,
          height: FloatingAssistantGeometry.logoSize,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: background,
            shape: BoxShape.circle,
            border: Border.all(color: borderColor, width: 1),
            boxShadow: state.focused
                ? teaFocusRing(tea)
                : <BoxShadow>[
                    BoxShadow(
                      color: tea.overlay.withValues(alpha: 0.18),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
          ),
          child: Text(
            '茶',
            style: teaTextStyle(
              context,
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: tea.text,
            ),
          ),
        );
      },
    );

    return Semantics(
      key: FloatingAssistantKeys.logo,
      button: true,
      enabled: true,
      label: '打开助手浮窗',
      onTap: _handleLogoActivate,
      excludeSemantics: true,
      child: Tooltip(
        message: '快捷对话：拖动可吸附边缘',
        excludeFromSemantics: true,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _handlePointerDown,
          onPointerMove: _handlePointerMove,
          onPointerUp: _endDrag,
          onPointerCancel: _endDrag,
          child: pressable,
        ),
      ),
    );
  }

  Widget _buildClosedErrorPill(
    BuildContext context,
    TeaThemeExtension tea,
    FloatingAssistantGeometry geometry,
    FloatingAssistantPlacement placement,
  ) {
    const double pillWidth = 240;
    final double maxLeft = (geometry.viewportWidth - pillWidth - 16).clamp(
      0.0,
      double.infinity,
    );
    final double left = (placement.x + 24 - pillWidth / 2)
        .clamp(0.0, maxLeft)
        .toDouble();
    double top = placement.y - 56;
    if (top < geometry.minLogoY) {
      top = placement.y + 56;
    }
    final double maxTop = (geometry.usableBottomY - 52).clamp(
      0.0,
      double.infinity,
    );
    top = top.clamp(0.0, maxTop).toDouble();
    return Positioned(
      left: left,
      top: top,
      width: pillWidth,
      child: IgnorePointer(
        child: Semantics(
          liveRegion: true,
          child: Container(
            key: FloatingAssistantKeys.error,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: tea.danger.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(tea.radiusControl),
              border: Border.all(color: tea.danger.withValues(alpha: 0.35)),
            ),
            child: Text(
              _positionError!,
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                color: tea.danger,
                height: 1.4,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FloatingAssistantEscapeIntent extends Intent {
  const _FloatingAssistantEscapeIntent();
}

const Map<ShortcutActivator, Intent> _panelShortcuts =
    <ShortcutActivator, Intent>{
      SingleActivator(LogicalKeyboardKey.escape):
          _FloatingAssistantEscapeIntent(),
    };

class _FloatingAssistantPanel extends ConsumerStatefulWidget {
  const _FloatingAssistantPanel({
    super.key,
    required this.capabilities,
    required this.onOpenAssistant,
    required this.onNewConversation,
    required this.onViewPlan,
    required this.onEscape,
    required this.onClose,
    required this.focusNode,
    required this.externalError,
  });

  final PlatformCapabilities? capabilities;
  final VoidCallback? onOpenAssistant;
  final VoidCallback? onNewConversation;
  final ValueChanged<String>? onViewPlan;
  final VoidCallback? onEscape;
  final VoidCallback onClose;
  final FocusNode focusNode;
  final String? externalError;

  @override
  ConsumerState<_FloatingAssistantPanel> createState() =>
      _FloatingAssistantPanelState();
}

class _FloatingAssistantPanelState
    extends ConsumerState<_FloatingAssistantPanel> {
  String? _actionError;
  String? _notice;
  bool _busy = false;
  bool _prepareRequested = false;

  void _schedulePrepare() {
    if (_prepareRequested) return;
    _prepareRequested = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_prepare());
    });
  }

  String? _recentConversationRef(AssistantConversationsState state) {
    final String? activeRef = state.activeRef;
    if (activeRef != null && activeRef.isNotEmpty) {
      final bool archived = state.conversations.any(
        (ConversationSummary item) =>
            item.conversationRef == activeRef && item.isArchived,
      );
      if (!archived) return activeRef;
    }
    final List<ConversationSummary> active =
        sortConversations(<ConversationSummary>[
          for (final ConversationSummary item in state.conversations)
            if (!item.isArchived) item,
        ]);
    if (active.isEmpty) return null;
    return active.first.conversationRef;
  }

  /// 打开面板时只做「准备」：刷新会话列表（未初始化时）、选中最近非归档会话、
  /// 回读会话与工作；不启动 Agent Host。
  Future<void> _prepare() async {
    try {
      final AssistantConversationsNotifier conversations = ref.read(
        assistantConversationsProvider.notifier,
      );
      AssistantConversationsState state = ref.read(
        assistantConversationsProvider,
      );
      if (!state.initialized) {
        await conversations.refresh();
        if (!mounted) return;
        state = ref.read(assistantConversationsProvider);
        final String? listError = state.error;
        if (listError != null && listError.isNotEmpty) {
          setState(() => _actionError = listError);
        }
      }
      final String? target = _recentConversationRef(state);
      if (target == null) return;
      if (state.activeRef != target) {
        await conversations.select(target);
        if (!mounted) return;
      }
      final AssistantSessionContract contract = ref.read(
        assistantSessionContractProvider,
      );
      await contract.hydrate(target);
      if (!mounted) return;
      final String? hydrateError = ref
          .read(assistantSessionProvider)
          .runtimeOf(target)
          .hydrateError;
      if (hydrateError != null &&
          hydrateError.isNotEmpty &&
          _actionError == null) {
        setState(() => _actionError = hydrateError);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _actionError = floatingAssistantErrorText(error));
    }
  }

  Future<void> _continueRecent() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _actionError = null;
      _notice = null;
    });
    try {
      final AssistantConversationsNotifier conversations = ref.read(
        assistantConversationsProvider.notifier,
      );
      AssistantConversationsState state = ref.read(
        assistantConversationsProvider,
      );
      if (!state.initialized) {
        await conversations.refresh();
        if (!mounted) return;
        state = ref.read(assistantConversationsProvider);
      }
      final String? target = _recentConversationRef(state);
      if (target == null) {
        final String? listError = state.error;
        setState(() {
          if (listError != null && listError.isNotEmpty) {
            _actionError = listError;
          } else {
            _notice = _noConversationNotice;
          }
        });
        return;
      }
      if (state.activeRef != target) {
        await conversations.select(target);
        if (!mounted) return;
      }
      final AssistantSessionContract contract = ref.read(
        assistantSessionContractProvider,
      );
      await contract.hydrate(target);
      if (!mounted) return;
      await contract.open(target);
      if (!mounted) return;
      widget.onOpenAssistant?.call();
    } catch (error) {
      if (!mounted) return;
      setState(() => _actionError = floatingAssistantErrorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startNewConversation() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _actionError = null;
      _notice = null;
    });
    try {
      final AssistantConversationsNotifier conversations = ref.read(
        assistantConversationsProvider.notifier,
      );
      final String createdRef = await conversations.create(
        _defaultConversationTitle,
      );
      if (!mounted) return;
      await conversations.select(createdRef);
      if (!mounted) return;
      final AssistantSessionContract contract = ref.read(
        assistantSessionContractProvider,
      );
      await contract.open(createdRef, mode: AgentOpenMode.fresh);
      if (!mounted) return;
      widget.onNewConversation?.call();
    } catch (error) {
      if (!mounted) return;
      setState(() => _actionError = floatingAssistantErrorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _handleEscape() {
    widget.onEscape?.call();
    widget.onClose();
  }

  void _handleClose() {
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;

    bool supported = false;
    bool capabilitiesLoading = false;
    String? capabilitiesError;
    final PlatformCapabilities? provided = widget.capabilities;
    if (provided != null) {
      supported = provided.agentHost;
    } else {
      ref
          .watch(platformCapabilitiesProvider)
          .when(
            data: (PlatformCapabilities value) {
              supported = value.agentHost;
            },
            loading: () {
              capabilitiesLoading = true;
            },
            error: (Object error, StackTrace stackTrace) {
              capabilitiesError = floatingAssistantErrorText(error);
            },
          );
    }

    // 非 Windows / 能力未知时不触碰任何助手网关，也不做打开前准备。
    if (supported) _schedulePrepare();

    final AssistantRightPanelSlotContext slot = ref.watch(
      assistantRightPanelSlotContextProvider,
    );
    final List<PlanPreview> pendingPlans = slot.pendingPlans;
    final String title =
        slot.activeConversation?.title ??
        slot.conversations.active?.title ??
        '助手';
    final String? error =
        _actionError ?? capabilitiesError ?? widget.externalError;
    final bool entriesEnabled = supported && !_busy;

    final Widget body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (!supported && !capabilitiesLoading && capabilitiesError == null)
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: _PanelUnsupportedHint(key: FloatingAssistantKeys.unsupported),
          ),
        if (capabilitiesLoading && !supported)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              '正在检查本机助手能力…',
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                color: tea.textTertiary,
              ),
            ),
          ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: TeaBanner(
              key: FloatingAssistantKeys.error,
              message: error,
              tone: TeaBannerTone.danger,
            ),
          ),
        TeaButton(
          key: FloatingAssistantKeys.continueRecent,
          label: '继续最近对话',
          variant: TeaButtonVariant.primary,
          expand: true,
          onPressed: entriesEnabled ? _continueRecent : null,
        ),
        const SizedBox(height: 8),
        TeaButton(
          key: FloatingAssistantKeys.newConversation,
          label: '新建对话',
          expand: true,
          onPressed: entriesEnabled ? _startNewConversation : null,
        ),
        const SizedBox(height: 8),
        TeaButton(
          key: FloatingAssistantKeys.openFull,
          label: '打开完整助手',
          variant: TeaButtonVariant.ghost,
          expand: true,
          onPressed: widget.onOpenAssistant,
        ),
        if (_notice != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              _notice!,
              key: FloatingAssistantKeys.notice,
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                color: tea.textSecondary,
                height: 1.45,
              ),
            ),
          ),
        if (pendingPlans.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Container(height: 1, color: tea.hairline),
          const SizedBox(height: 10),
          _PendingPlansSection(
            key: FloatingAssistantKeys.plans,
            plans: pendingPlans,
            onViewPlan: (String planId) {
              final ValueChanged<String>? handler = widget.onViewPlan;
              if (handler != null) {
                handler(planId);
              } else {
                widget.onOpenAssistant?.call();
              }
            },
          ),
        ],
      ],
    );

    return Semantics(
      container: true,
      label: '悬浮助手',
      child: Shortcuts(
        shortcuts: _panelShortcuts,
        child: Actions(
          actions: <Type, Action<Intent>>{
            _FloatingAssistantEscapeIntent: CallbackAction<
              _FloatingAssistantEscapeIntent
            >(
              onInvoke: (_FloatingAssistantEscapeIntent intent) {
                _handleEscape();
                return null;
              },
            ),
          },
          child: Focus(
            focusNode: widget.focusNode,
            onKeyEvent: (FocusNode node, KeyEvent event) {
              if (event is KeyDownEvent &&
                  event.logicalKey == LogicalKeyboardKey.escape) {
                _handleEscape();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Container(
              decoration: BoxDecoration(
                color: tea.bg,
                borderRadius: BorderRadius.circular(tea.radiusControl),
                border: Border.all(color: tea.border, width: 1),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: tea.overlay.withValues(alpha: 0.2),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: tea.border, width: 1),
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: pendingPlans.isNotEmpty
                                ? tea.status
                                : tea.textTertiary,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: teaTextStyle(
                              context,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: tea.text,
                            ),
                          ),
                        ),
                        _PanelIconButton(
                          key: FloatingAssistantKeys.close,
                          icon: Icons.close,
                          semanticLabel: '收起悬浮助手',
                          tooltip: '收起',
                          onPressed: _handleClose,
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                      child: body,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PanelUnsupportedHint extends StatelessWidget {
  const _PanelUnsupportedHint({super.key});

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: tea.statusSoft,
        borderRadius: BorderRadius.circular(tea.radiusControl),
        border: Border.all(color: tea.status.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            agentHostUnsupportedTitle,
            style: teaTextStyle(
              context,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: tea.text,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            agentHostUnsupportedMessage,
            style: teaTextStyle(
              context,
              fontSize: 11.5,
              color: tea.textSecondary,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _PendingPlansSection extends StatelessWidget {
  const _PendingPlansSection({
    super.key,
    required this.plans,
    required this.onViewPlan,
  });

  final List<PlanPreview> plans;
  final ValueChanged<String> onViewPlan;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Semantics(
      container: true,
      label: '待确认计划',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            '待确认计划',
            style: teaTextStyle(
              context,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: tea.textTertiary,
            ),
          ),
          const SizedBox(height: 6),
          for (final PlanPreview plan in plans)
            Padding(
              key: ValueKey<String>('floating-assistant-plan-${plan.planId}'),
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '${planCapabilityLabel(plan.capability)} · '
                    '${plan.itemCount} 项 · ${plan.summary}',
                    style: teaTextStyle(
                      context,
                      fontSize: 11.5,
                      color: tea.textSecondary,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 5),
                  TeaButton(
                    key: FloatingAssistantKeys.planView(plan.planId),
                    label: '查看并确认',
                    size: TeaButtonSize.small,
                    onPressed: () => onViewPlan(plan.planId),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _PanelIconButton extends StatelessWidget {
  const _PanelIconButton({
    super.key,
    required this.icon,
    required this.semanticLabel,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String semanticLabel;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: semanticLabel,
      onTap: onPressed,
      excludeSemantics: true,
      child: Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: TeaPressable(
          onActivate: onPressed,
          enabled: onPressed != null,
          builder: (BuildContext context, TeaPressableState state) {
            return Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: state.hovered || state.pressed
                    ? tea.surfaceHover
                    : null,
                borderRadius: BorderRadius.circular(tea.radiusControl),
                boxShadow: state.focused ? teaFocusRing(tea) : null,
              ),
              child: Icon(
                icon,
                size: 14,
                color: state.hovered || state.pressed
                    ? tea.text
                    : tea.textTertiary,
              ),
            );
          },
        ),
      ),
    );
  }
}
