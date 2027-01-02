import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/contracts/platform_capabilities.dart';
import '../core/theme/tea_theme.dart';
import '../core/widgets/tea_focus.dart';
import '../features/assistant/assistant_page.dart';
import '../features/assistant/chat/assistant_models.dart'
    show ConversationView, PlanPreview;
import '../features/assistant/panel/panel.dart';

/// 在 [Element] 子树中按 key 查找；找不到返回 null。
Element? findKeyedElement(Element root, Key key) {
  if (root.widget.key == key) return root;
  Element? found;
  root.visitChildElements((Element child) {
    if (found != null) return;
    found = findKeyedElement(child, key);
  });
  return found;
}

FocusNode? _firstRequestableFocusNode(Element root) {
  FocusNode? found;
  void visit(Element element) {
    if (found != null) return;
    final Widget widget = element.widget;
    if (widget is Focus) {
      final FocusNode? node = widget.focusNode;
      if (node != null && node.canRequestFocus && node.context != null) {
        found = node;
        return;
      }
    }
    element.visitChildElements(visit);
  }

  visit(root);
  return found;
}

/// 尝试把键盘焦点放到 [key] 对应的控件（输入框优先用其自己的 focusNode，
/// 其余控件取子树里第一个可获得焦点的节点）。
bool focusKeyedControl(Element root, Key key) {
  final Element? target = findKeyedElement(root, key);
  if (target == null) return false;
  final Widget widget = target.widget;
  if (widget is TextField) {
    final FocusNode? node = widget.focusNode;
    if (node != null &&
        node.canRequestFocus &&
        node.context != null &&
        widget.enabled != false) {
      node.requestFocus();
      return true;
    }
  }
  final FocusNode? node = _firstRequestableFocusNode(target);
  if (node != null) {
    node.requestFocus();
    return true;
  }
  return false;
}

Element? _firstWidgetOfType<T extends Widget>(Element root) {
  Element? found;
  root.visitChildElements((Element child) {
    if (found != null) return;
    if (child.widget is T) {
      found = child;
      return;
    }
    found = _firstWidgetOfType<T>(child);
  });
  return found;
}

/// 助手工作区壳：在 [AssistantPage] 外层协调“打开完整助手后聚焦输入区”。
///
/// 输入区/侧栏新建按钮由 W3-A 页面内部持有；壳层只通过元素树定位既有控件
/// 并请求焦点，不复制任何会话状态。没有会话时回退聚焦侧栏「新建对话」。
class AssistantWorkspace extends ConsumerStatefulWidget {
  const AssistantWorkspace({
    super.key,
    required this.capabilities,
    required this.rightPanelBuilder,
    required this.focusComposerToken,
    this.handledComposerToken = 0,
    this.onFocusHandled,
  });

  final PlatformCapabilities capabilities;
  final AssistantRightPanelBuilder rightPanelBuilder;

  /// 每次显式“打开助手/新建对话”递增；壳层只增不归零，0 表示从未请求。
  final int focusComposerToken;

  /// 壳层记录的最新已处理请求号；工作区重新挂载（如普通切回助手 tab）
  /// 时据此区分“有新请求”与“只是重新进入”，避免无请求时抢焦点。
  final int handledComposerToken;

  /// 聚焦请求已落地后回调，让壳层记录最新已处理的请求号。
  final ValueChanged<int>? onFocusHandled;

  @override
  ConsumerState<AssistantWorkspace> createState() => _AssistantWorkspaceState();
}

class _AssistantWorkspaceState extends ConsumerState<AssistantWorkspace> {
  int _handledToken = 0;
  bool _focusScheduled = false;

  bool get _focusPending =>
      widget.focusComposerToken > _handledToken;

  @override
  void initState() {
    super.initState();
    _handledToken = widget.handledComposerToken;
    _scheduleComposerFocus();
  }

  @override
  void didUpdateWidget(covariant AssistantWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusComposerToken > oldWidget.focusComposerToken) {
      _scheduleComposerFocus();
    }
  }

  void _completeFocus(int token) {
    if (token > _handledToken) {
      _handledToken = token;
    }
    widget.onFocusHandled?.call(token);
  }

  bool _focusComposer(Element root) {
    if (!focusKeyedControl(root, const Key('assistant-composer-input'))) {
      return false;
    }
    // 显式导航关闭浮层时，浮层收尾可能把焦点还给 Logo；下一帧再确认一次
    // 输入区仍持有焦点，避免“打开完整助手并聚焦输入区”被抢走。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.capabilities.agentHost) return;
      final Element? composer = findKeyedElement(
        context as Element,
        const Key('assistant-composer-input'),
      );
      if (composer == null) return;
      final Widget widgetAt = composer.widget;
      if (widgetAt is TextField && (widgetAt.focusNode?.hasFocus ?? false)) {
        return;
      }
      focusKeyedControl(
        context as Element,
        const Key('assistant-composer-input'),
      );
    });
    return true;
  }

  void _scheduleComposerFocus() {
    if (!_focusPending || _focusScheduled) return;
    _focusScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusScheduled = false;
      if (!mounted || !_focusPending) return;
      final int token = widget.focusComposerToken;
      if (!widget.capabilities.agentHost) {
        _completeFocus(token);
        return;
      }
      final Element root = context as Element;
      if (_focusComposer(root)) {
        _completeFocus(token);
        return;
      }
      // 只有会话列表已加载且确实没有任何会话时才回退到侧栏新建入口，
      // 避免在首帧（自动恢复最近会话尚未完成）抢跑。
      final AssistantConversationsState conversations = ref.read(
        assistantConversationsProvider,
      );
      if (conversations.initialized &&
          conversations.active == null &&
          conversations.conversations.isEmpty &&
          focusKeyedControl(root, const Key('assistant-new-conversation'))) {
        _completeFocus(token);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<ConversationView?>(
      assistantActiveConversationProvider,
      (ConversationView? previous, ConversationView? next) {
        if (_focusPending && next != null) _scheduleComposerFocus();
      },
    );
    ref.listen<AssistantConversationsState>(
      assistantConversationsProvider,
      (AssistantConversationsState? previous, AssistantConversationsState next) {
        if (!_focusPending) return;
        if (next.active != null ||
            (next.initialized &&
                next.active == null &&
                next.conversations.isEmpty)) {
          _scheduleComposerFocus();
        }
      },
    );
    return AssistantPage(
      key: const ValueKey<String>('page-assistant'),
      capabilities: widget.capabilities,
      rightPanelBuilder: widget.rightPanelBuilder,
    );
  }
}

/// W3-B1 右栏面板的壳层宿主：交给 `buildAssistantRightPanel` 渲染，并负责
/// 1) 透传只读“查看本次结果”回调；2) 在 `onViewPlan(planId)` 后把目标待审
/// 计划滚入视野、高亮并让右栏获得键盘焦点（不改 W3-B1 面板内部状态）。
class AssistantRightPanelHost extends ConsumerStatefulWidget {
  const AssistantRightPanelHost({
    super.key,
    required this.slot,
    required this.focusNode,
    required this.onOpenSelectionResult,
    this.focusPlanId,
    this.focusToken = 0,
  });

  final AssistantRightPanelSlotContext slot;

  /// 右栏宿主焦点节点；定位待审计划后请求焦点落在此节点上。
  final FocusNode focusNode;

  final Future<void> Function(String selectionRef) onOpenSelectionResult;

  /// 需要定位的待审计划；null 表示不定位。
  final String? focusPlanId;

  /// 每次 `onViewPlan` 递增，用于区分重复定位同一计划。
  final int focusToken;

  @override
  ConsumerState<AssistantRightPanelHost> createState() =>
      _AssistantRightPanelHostState();
}

class _AssistantRightPanelHostState
    extends ConsumerState<AssistantRightPanelHost> {
  final GlobalKey _stackKey = GlobalKey(debugLabel: 'assistant-right-panel-host');
  int _panelScopeToken = 0;
  int _revealedToken = 0;
  int _searchAttempts = 0;
  String? _highlightPlanId;
  Rect? _highlightRect;
  bool _revealScheduled = false;

  @override
  void initState() {
    super.initState();
    _panelScopeToken = widget.focusToken;
    _scheduleReveal();
  }

  @override
  void didUpdateWidget(covariant AssistantRightPanelHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusToken > _panelScopeToken) {
      // 新的定位请求会让面板从「待审」页签重新开始（仅显式 onViewPlan 时）。
      _panelScopeToken = widget.focusToken;
      _searchAttempts = 0;
      _highlightPlanId = null;
      _highlightRect = null;
    }
    if (oldWidget.slot.conversationRef != widget.slot.conversationRef) {
      _highlightPlanId = null;
      _highlightRect = null;
      _searchAttempts = 0;
      // 会话切换后不再为旧请求重复高亮；新的 onViewPlan 会递增 token。
      _revealedToken = widget.focusToken;
    } else if (widget.focusPlanId == null) {
      _highlightPlanId = null;
      _highlightRect = null;
    }
  }

  bool get _revealPending {
    final String? planId = widget.focusPlanId;
    return planId != null &&
        planId.isNotEmpty &&
        widget.focusToken > _revealedToken;
  }

  void _scheduleReveal() {
    if (!_revealPending || _revealScheduled) return;
    _revealScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _revealScheduled = false;
      if (!mounted) return;
      _tryReveal();
    });
  }

  ScrollableState? _plansScrollable(Element root) {
    final Element? listRoot = findKeyedElement(
      root,
      const Key('panel-tab-content-plans'),
    );
    if (listRoot == null) return null;
    final Element? scrollableElement =
        _firstWidgetOfType<Scrollable>(listRoot);
    if (scrollableElement is StatefulElement) {
      final State<StatefulWidget>? state = scrollableElement.state;
      if (state is ScrollableState) return state;
    }
    return null;
  }

  void _tryReveal() {
    final String? planId = widget.focusPlanId;
    if (planId == null || planId.isEmpty || !_revealPending) return;
    final Element root = context as Element;
    final Element? card = findKeyedElement(root, Key('plan-card-$planId'));
    if (card == null) {
      final PanelPendingPlansState pending = ref.read(
        panelPendingPlansProvider,
      );
      final bool waitingForPending =
          pending.loading && widget.slot.pendingPlans.isEmpty;
      if (waitingForPending) return;
      final bool known = pending.plans.any(
            (PlanPreview plan) => plan.planId == planId,
          ) ||
          widget.slot.pendingPlans.any(
            (PlanPreview plan) => plan.planId == planId,
          );
      if (!pending.loading && !known) {
        // 全局待审与会话待审均已加载且不含目标：放弃，避免无效滚动。
        _revealedToken = widget.focusToken;
        return;
      }
      final ScrollableState? scrollable = _plansScrollable(root);
      if (scrollable == null ||
          !scrollable.position.hasContentDimensions ||
          scrollable.position.maxScrollExtent <= 0) {
        // 目标卡片可能尚未由会话回读并入；等下一次 build 再试。
        return;
      }
      final ScrollPosition position = scrollable.position;
      // 新的定位请求先从列表顶部重新扫描，避免上次停留在底部时漏掉
      // 上方新插入或尚未实例化的目标卡片（O7）。
      if (_searchAttempts == 0 && position.pixels > 0) {
        position.jumpTo(0);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _tryReveal();
        });
        return;
      }
      if (position.pixels < position.maxScrollExtent &&
          _searchAttempts < 24) {
        _searchAttempts += 1;
        final double step = math.max(
          scrollable.position.viewportDimension * 0.75,
          48,
        );
        position.jumpTo(
          math.min(position.maxScrollExtent, position.pixels + step),
        );
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _tryReveal();
        });
        return;
      }
      if (_searchAttempts >= 24) {
        if (pending.loading) {
          // 全局待审仍在加载：待加载完成后的 build 重新从顶部扫描，
          // 不提前放弃目标（O7）。
          _searchAttempts = 0;
          return;
        }
        // 已扫到列表底部仍找不到：放弃定位，避免无限滚动。
        _revealedToken = widget.focusToken;
      }
      return;
    }

    _searchAttempts = 0;
    _revealedToken = widget.focusToken;
    unawaited(
      Scrollable.ensureVisible(
        card,
        alignment: 0.12,
        duration: Duration.zero,
      ),
    );
    final FocusNode node = widget.focusNode;
    if (node.context != null && node.canRequestFocus) {
      node.requestFocus();
    }
    final String targetPlanId = planId;
    // 先安排下一帧布局（setState）让 ensureVisible 的滚动偏移生效，再在
    // 该帧末尾按卡片新位置计算高亮矩形，避免用滚动前的旧坐标。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _computeHighlightRect(targetPlanId);
    });
    setState(() {
      _highlightPlanId = targetPlanId;
      _highlightRect = null;
    });
  }

  void _computeHighlightRect(String planId) {
    if (!mounted || _revealedToken != widget.focusToken) return;
    final String? current = widget.focusPlanId;
    if (current == null || current.isEmpty || current != planId) return;
    final Element? again = findKeyedElement(
      context as Element,
      Key('plan-card-$current'),
    );
    if (again == null) return;
    final RenderObject? cardRender = again.renderObject;
    final RenderObject? hostRender =
        _stackKey.currentContext?.findRenderObject();
    Rect? rect;
    if (cardRender is RenderBox &&
        hostRender is RenderBox &&
        cardRender.attached &&
        hostRender.attached) {
      final Offset topLeft = hostRender.globalToLocal(
        cardRender.localToGlobal(Offset.zero),
      );
      rect = topLeft & cardRender.size;
    }
    setState(() => _highlightRect = rect);
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    // 待审列表更新（加载完成/刷新）或会话上下文变更时重建，继续定位重试。
    ref.watch(panelPendingPlansProvider);
    if (_revealPending) {
      _scheduleReveal();
    } else if (widget.focusPlanId == null &&
        _highlightPlanId != null) {
      _highlightPlanId = null;
      _highlightRect = null;
    }
    return Stack(
      key: _stackKey,
      fit: StackFit.expand,
      children: <Widget>[
        Focus(
          key: const ValueKey<String>('assistant-panel-focus-host'),
          focusNode: widget.focusNode,
          child: KeyedSubtree(
            key: ValueKey<int>(_panelScopeToken),
            child: buildAssistantRightPanel(
              context,
              widget.slot,
              onOpenSelectionResult: widget.onOpenSelectionResult,
            ),
          ),
        ),
        if (_highlightRect != null && _highlightPlanId != null)
          Positioned.fromRect(
            rect: _highlightRect!,
            child: IgnorePointer(
              child: DecoratedBox(
                key: Key('assistant-plan-highlight-$_highlightPlanId'),
                decoration: BoxDecoration(
                  border: Border.all(color: tea.status, width: 2),
                  borderRadius: BorderRadius.circular(tea.radiusCard),
                  boxShadow: teaFocusRing(tea, spread: 1),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
