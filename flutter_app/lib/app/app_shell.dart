import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/bridge/bridge.dart' show BridgeEvent;
import '../core/contracts/platform_capabilities.dart';
import '../core/state/event_bus.dart' show EventChannels;
import '../core/state/event_bus_providers.dart'
    show EventBusState, eventBusStateProvider;
import '../core/theme/tea_theme.dart';
import '../features/ai_tagging/ai_tagging_page.dart';
import '../features/assistant/assistant_page.dart'
    show
        AssistantConversationsNotifier,
        AssistantRightPanelSlotContext,
        AssistantSessionContract,
        assistantActiveConversationRefProvider,
        assistantConversationsProvider,
        assistantRightPanelSlotContextProvider,
        assistantSessionContractProvider;
import '../features/assistant/panel/panel.dart'
    show panelPendingPlansProvider;
import '../features/floating_assistant/floating_assistant.dart';
import '../features/import/import_page.dart';
import '../features/library/grid/library_controller.dart';
import '../features/library/handoff/handoff.dart'
    show
        SelectionResultTarget,
        describeHandoffQuery,
        selectionResultProvider;
import '../features/library/library_page.dart';
import '../features/maintenance/maintenance_banner.dart';
import '../features/maintenance/maintenance_gateway.dart';
import '../features/onboarding/onboarding_wizard.dart';
import '../features/super_search/super_search_controller.dart';
import '../features/treasure/treasure.dart';
import '../features/viewer/viewer.dart'
    show
        ViewerOpenRequest,
        ViewerPage,
        viewerLauncherProvider,
        viewerOpenRequestProvider;
import 'app_navigation.dart';
import 'assistant_workspace.dart';
import 'pages/settings_page.dart';
import 'pages/super_search_entry_page.dart';
import 'tea_bottom_bar.dart';
import 'tea_title_bar.dart';
import 'window_chrome.dart';

class _OpenSuperSearchIntent extends Intent {
  const _OpenSuperSearchIntent();
}

class _DismissOverlayIntent extends Intent {
  const _DismissOverlayIntent();
}

class _OpenFloatingAssistantIntent extends Intent {
  const _OpenFloatingAssistantIntent();
}

/// 导航壳：顶栏 + 页面容器 + 五项文字底栏 + 快捷键 + 窗口缩放热区 +
/// 常驻悬浮助手与查看器叠层。
class TeaShell extends ConsumerStatefulWidget {
  const TeaShell({
    super.key,
    required this.capabilities,
    required this.windowChrome,
    required this.onThemeModeChanged,
    this.initialTab = TeaTab.library,
    this.showOnboarding = false,
  });

  final PlatformCapabilities capabilities;
  final WindowChromeController windowChrome;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final TeaTab initialTab;

  /// 首次启动且 `tutorialPromptHandled == false` 时为 true，渲染可跳过引导向导。
  final bool showOnboarding;

  @override
  ConsumerState<TeaShell> createState() => _TeaShellState();
}

class _TeaShellState extends ConsumerState<TeaShell> {
  late TeaTab _tab = widget.initialTab;
  bool _settingsOpen = false;
  bool _superSearchOpen = false;
  late bool _showOnboarding = widget.showOnboarding;
  bool _settingsReturnToSuperSearch = false;
  bool _returnToAiConnections = false;
  // 输入区聚焦请求号只增不归零：归零后再次从 1 计数会与工作区已处理
  // 的请求号撞值，导致下一次显式导航的聚焦请求被静默丢弃（B1）。
  int _assistantFocusToken = 0;
  int _lastHandledAssistantToken = 0;
  String? _focusPlanId;
  // 计划定位请求号同样只增不归零，作为面板重挂与重新揭示的单调键（B2）。
  int _focusPlanToken = 0;
  int _floatingFocusToken = 0;
  bool _pendingPlansRefreshQueued = false;
  final FocusNode _rootFocusNode = FocusNode(debugLabel: 'tea-shell-root');
  final FocusNode _assistantPanelFocusNode = FocusNode(
    debugLabel: 'assistant-right-panel-host',
  );

  @override
  void dispose() {
    _rootFocusNode.dispose();
    _assistantPanelFocusNode.dispose();
    super.dispose();
  }

  bool get _usesMeta =>
      widget.capabilities.primaryModifier == PrimaryModifier.meta;

  void _resetAssistantFocusRequest() {
    _focusPlanId = null;
  }

  void _selectTab(TeaTab tab) {
    setState(() {
      _tab = tab;
      _settingsOpen = false;
      _superSearchOpen = false;
      _settingsReturnToSuperSearch = false;
      _returnToAiConnections = false;
      if (tab != TeaTab.assistant) {
        _resetAssistantFocusRequest();
      }
    });
  }

  /// 切到助手 tab；[focusComposer] 为 true 时让输入区拿焦点（无会话则聚焦
  /// 侧栏新建入口）。显式导航入口关闭浮层，避免浮层挡住完整助手。
  void _openAssistant({bool focusComposer = false}) {
    ref.read(floatingAssistantDismissProvider).dismiss();
    _rootFocusNode.requestFocus();
    setState(() {
      _tab = TeaTab.assistant;
      _settingsOpen = false;
      _superSearchOpen = false;
      _settingsReturnToSuperSearch = false;
      _returnToAiConnections = false;
      _resetAssistantFocusRequest();
      if (focusComposer) _assistantFocusToken += 1;
    });
  }

  void _handleAssistantFocusHandled(int token) {
    if (token > _lastHandledAssistantToken) {
      _lastHandledAssistantToken = token;
    }
  }

  /// 浮层「查看并确认」：切到助手 tab，聚焦并高亮目标待审计划。
  ///
  /// 右栏宿主负责把计划滚入视野与高亮；面板自身读取共享待审/会话状态。
  void _openPlanFromFloating(String planId) {
    ref.read(floatingAssistantDismissProvider).dismiss();
    _rootFocusNode.requestFocus();
    setState(() {
      _tab = TeaTab.assistant;
      _settingsOpen = false;
      _superSearchOpen = false;
      _settingsReturnToSuperSearch = false;
      _returnToAiConnections = false;
      _focusPlanId = planId;
      _focusPlanToken += 1;
    });
    _refreshPendingPlans();
    _hydrateActiveConversation();
  }

  /// 素材库「交给助手」成功后切换会话页；只读结果视图仍由素材库的
  /// `selectionResultProvider` 单槽承载，切回素材库即可继续查看。
  Future<void> _openAssistantForConversation(String conversationRef) async {
    _openAssistant();
    if (!widget.capabilities.agentHost) return;
    try {
      final AssistantConversationsNotifier conversations = ref.read(
        assistantConversationsProvider.notifier,
      );
      await conversations.refresh();
      if (!mounted) return;
      await conversations.select(conversationRef);
      if (!mounted) return;
      final AssistantSessionContract session = ref.read(
        assistantSessionContractProvider,
      );
      await session.open(conversationRef);
      if (!mounted) return;
      _refreshPendingPlans();
    } catch (_) {
      // 交接后的会话恢复失败由助手页横幅展示；壳层不回滚结果视图。
    }
  }

  /// 右栏/浮层「查看本次结果」：只读打开素材库既有结果视图
  /// （`SelectionResultView`），不写审批、不修改会话或选择快照。
  Future<void> _openSelectionResult(String selectionRef) async {
    final AssistantRightPanelSlotContext slot = ref.read(
      assistantRightPanelSlotContextProvider,
    );
    ref.read(selectionResultProvider.notifier).open(
          SelectionResultTarget(
            selectionRef: selectionRef,
            title: '交接的选择结果',
            query: describeHandoffQuery(''),
            conversationRef: slot.conversationRef,
          ),
        );
    setState(() {
      _tab = TeaTab.library;
      _settingsOpen = false;
      _superSearchOpen = false;
      _settingsReturnToSuperSearch = false;
      _returnToAiConnections = false;
      _resetAssistantFocusRequest();
    });
    _rootFocusNode.requestFocus();
  }

  /// 回读活动会话的工作/链接（不启动 Host、不触发 Agent 运行）。
  void _hydrateActiveConversation() {
    if (!widget.capabilities.agentHost) return;
    final String? activeRef = ref.read(assistantActiveConversationRefProvider);
    if (activeRef == null || activeRef.isEmpty) return;
    unawaited(ref.read(assistantSessionContractProvider).hydrate(activeRef));
  }

  void _refreshPendingPlans() {
    if (!widget.capabilities.agentHost) return;
    unawaited(ref.read(panelPendingPlansProvider.notifier).refresh());
  }

  /// 事件/会话切换可能在同一帧多次到达：微任务合并成一次刷新。
  void _schedulePendingPlansRefresh() {
    if (!widget.capabilities.agentHost) return;
    if (_pendingPlansRefreshQueued) return;
    _pendingPlansRefreshQueued = true;
    scheduleMicrotask(() {
      _pendingPlansRefreshQueued = false;
      if (!mounted) return;
      _refreshPendingPlans();
    });
  }

  void _openSuperSearchFromLibrary() {
    if (ref.read(viewerOpenRequestProvider) != null) return;
    setState(() {
      _tab = TeaTab.library;
      _settingsOpen = false;
      _superSearchOpen = true;
      _settingsReturnToSuperSearch = false;
      _returnToAiConnections = false;
      _resetAssistantFocusRequest();
    });
    _rootFocusNode.requestFocus();
  }

  void _openSuperSearch() {
    if (ref.read(viewerOpenRequestProvider) != null) return;
    if (_superSearchOpen) return;
    setState(() {
      _settingsOpen = false;
      _superSearchOpen = true;
      _settingsReturnToSuperSearch = false;
      _returnToAiConnections = false;
      _resetAssistantFocusRequest();
    });
    _rootFocusNode.requestFocus();
  }

  void _openSettings({bool focusAiConnections = false}) {
    if (_settingsOpen && !focusAiConnections) return;
    setState(() {
      _settingsReturnToSuperSearch = _superSearchOpen;
      _returnToAiConnections = focusAiConnections;
      _superSearchOpen = false;
      _settingsOpen = true;
    });
    _rootFocusNode.requestFocus();
  }

  void _openAiConnectionsFromTagging() {
    _openSettings(focusAiConnections: true);
  }

  void _closeSettings() {
    setState(() {
      final bool backToSuperSearch = _settingsReturnToSuperSearch;
      _settingsReturnToSuperSearch = false;
      _returnToAiConnections = false;
      _settingsOpen = false;
      if (backToSuperSearch) {
        _superSearchOpen = true;
      }
    });
    // 设置里的 MCP 配对改名/撤销等写操作没有独立事件通道；离开设置时
    // 刷新全局待审，保证回到助手页的归属标签与 badge 都是最新的。
    _schedulePendingPlansRefresh();
    // 维护状态无独立事件通道：设置里可能完成了迁移/恢复，离开设置时重新读一次。
    if (ref.read(maintenanceGatewayProvider) is! UnavailableMaintenanceGateway) {
      unawaited(ref.read(maintenanceStatusProvider.notifier).refresh());
    }
    _rootFocusNode.requestFocus();
  }

  /// 壳层统一 Esc 链：对话框/弹窗层由路由与组件自理（`Navigator.canPop`
  /// 时不抢）→ 查看器 → 超级搜索 → 设置（返回原处）→ 浮层（`dismiss()`
  /// 返回 true 才算消费）→ 其他。每次只消费最上层一步，不误关下层。
  void _dismissOverlay() {
    final NavigatorState? navigator = Navigator.maybeOf(context);
    if (navigator != null && navigator.canPop()) return;
    // 首次引导是启动模态：Esc 不静默跳过，必须由用户点「跳过引导」等按钮
    // 走写回/失败提示路径。
    if (_showOnboarding) return;
    if (ref.read(viewerOpenRequestProvider) != null) {
      unawaited(ref.read(viewerLauncherProvider).close());
      return;
    }
    if (_superSearchOpen) {
      setState(() => _superSearchOpen = false);
      _rootFocusNode.requestFocus();
      return;
    }
    if (_settingsOpen) {
      _closeSettings();
      return;
    }
    final bool consumed = ref.read(floatingAssistantDismissProvider).dismiss();
    if (consumed) return;
    _rootFocusNode.requestFocus();
  }

  void _handleOverlayEscape() {
    // 面板内 Esc 由 FloatingAssistantOverlay 自己消化并收起并归还 Logo
    // 焦点；壳层只记录外部 dismiss 消耗，避免重复关闭或误碰下层。
    ref.read(floatingAssistantDismissProvider).dismiss();
  }

  /// 查看器关闭后的统一刷新：素材库网格与标签在任何入口（网格 / 超级搜索 /
  /// 其他页）下都回写查看器里的评级、收藏与打标；超搜打开时同时刷新其结果
  /// 卡片（rating / favorite）。
  void _refreshAfterViewerClose() {
    final LibraryController library = ref.read(
      libraryControllerProvider.notifier,
    );
    unawaited(library.refresh());
    unawaited(library.reloadTags());
    if (_superSearchOpen) {
      unawaited(ref.read(superSearchControllerProvider.notifier).refresh());
    }
    // 查看器关闭后把键盘焦点交还壳层根节点，保证下一次 Esc 仍按
    // 查看器 → 超搜 → 设置 → 浮层 的优先级继续消费。
    _rootFocusNode.requestFocus();
  }

  void _toggleTheme() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    widget.onThemeModeChanged(isDark ? ThemeMode.light : ThemeMode.dark);
  }

  /// Ctrl/⌘+J：打开悬浮助手并聚焦；已打开时只聚焦不重开。
  /// 模态路由/首次引导/查看器/助手页/悬浮助手关闭时不抢焦点。
  void _openFloatingAssistantByShortcut() {
    final NavigatorState? navigator = Navigator.maybeOf(context);
    if (navigator != null && navigator.canPop()) return;
    final ModalRoute<dynamic>? route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    if (_showOnboarding) return;
    if (ref.read(viewerOpenRequestProvider) != null) return;
    if (_tab == TeaTab.assistant) return;
    if (!ref.read(floatingAssistantEnabledProvider)) return;
    ref.read(floatingAssistantOpenProvider.notifier).open();
    setState(() => _floatingFocusToken += 1);
  }

  Map<ShortcutActivator, Intent> get _shortcuts => <ShortcutActivator, Intent>{
        SingleActivator(
          LogicalKeyboardKey.keyF,
          shift: true,
          control: !_usesMeta,
          meta: _usesMeta,
        ): const _OpenSuperSearchIntent(),
        SingleActivator(
          LogicalKeyboardKey.keyJ,
          control: !_usesMeta,
          meta: _usesMeta,
        ): const _OpenFloatingAssistantIntent(),
        const SingleActivator(LogicalKeyboardKey.escape):
            const _DismissOverlayIntent(),
      };

  Widget _buildPage(BuildContext context, bool isDark) {
    final capabilities = widget.capabilities;
    if (_settingsOpen) {
      return SettingsPage(
        key: const ValueKey<String>('page-settings'),
        capabilities: capabilities,
        isDark: isDark,
        onThemeModeChanged: widget.onThemeModeChanged,
        onBack: _closeSettings,
        focusAiConnections: _returnToAiConnections,
      );
    }
    final Widget tabPage = switch (_tab) {
      TeaTab.import => ImportPage(
          key: const ValueKey<String>('page-import'),
          onOpenLibrary: () => _selectTab(TeaTab.library),
          onOpenSettings: _openSettings,
        ),
      TeaTab.library => LibraryPage(
          key: const ValueKey<String>('page-library'),
          onOpenImport: () => _selectTab(TeaTab.import),
          onOpenSuperSearch: _openSuperSearch,
          onOpenAssistant: (String conversationRef) =>
              unawaited(_openAssistantForConversation(conversationRef)),
        ),
      TeaTab.assistant => AssistantWorkspace(
          key: const ValueKey<String>('assistant-workspace'),
          capabilities: capabilities,
          focusComposerToken: _assistantFocusToken,
          handledComposerToken: _lastHandledAssistantToken,
          onFocusHandled: _handleAssistantFocusHandled,
          rightPanelBuilder: (
            BuildContext context,
            AssistantRightPanelSlotContext slot,
          ) {
            return AssistantRightPanelHost(
              slot: slot,
              focusNode: _assistantPanelFocusNode,
              onOpenSelectionResult: _openSelectionResult,
              focusPlanId: _focusPlanId,
              focusToken: _focusPlanToken,
            );
          },
        ),
      TeaTab.tagging => AiTaggingPage(
          key: const ValueKey<String>('page-tagging'),
          onOpenSettings: _openAiConnectionsFromTagging,
          onOpenLibrary: () => _selectTab(TeaTab.library),
        ),
      TeaTab.treasure => TreasurePage(
          key: const ValueKey<String>('page-treasure'),
          onOpenSettings: _openSettings,
        ),
    };
    // 始终保持「当前页 + 超搜叠层」这棵稳定结构，避免超搜开关时切换树形导致
    // 当前页被卸载重建；超搜打开时只把当前页 Offstage，返回后滚动、选择与
    // 查看器关闭后的刷新都能延续（D-11 / F-12）。
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: Offstage(offstage: _superSearchOpen, child: tabPage),
        ),
        if (_superSearchOpen)
          Positioned.fill(
            child: SuperSearchEntryPage(
              key: const ValueKey<String>('page-super-search'),
              capabilities: capabilities,
              onBack: () => setState(() => _superSearchOpen = false),
              onOpenSettings: _openSettings,
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ViewerOpenRequest? viewerRequest = ref.watch(
      viewerOpenRequestProvider,
    );
    final bool viewerOpen = viewerRequest != null;
    ref.listen<ViewerOpenRequest?>(viewerOpenRequestProvider, (
      ViewerOpenRequest? previous,
      ViewerOpenRequest? next,
    ) {
      if (previous != null && next == null) {
        _refreshAfterViewerClose();
      }
    });
    // 对话切换（含首帧恢复选中）后刷新右栏全局待审 badge。
    ref.listen<String?>(
      assistantActiveConversationRefProvider,
      (String? previous, String? next) {
        if (previous != next) _schedulePendingPlansRefresh();
      },
    );
    // 外部计划/配对事件：agent-host-event 或未识别的未来通道到达时刷新；
    // 高频进度通道（import/ai/ollama 等）不触发。
    ref.listen<Map<String, BridgeEvent>>(
      eventBusStateProvider.select(
        (EventBusState state) => state.lastEventByChannel,
      ),
      (Map<String, BridgeEvent>? previous, Map<String, BridgeEvent> next) {
        if (previous == next) return;
        for (final MapEntry<String, BridgeEvent> entry in next.entries) {
          final BridgeEvent event = entry.value;
          if (identical(previous?[entry.key], event)) continue;
          if (entry.key == EventChannels.agentHostEvent ||
              !EventChannels.isKnown(entry.key)) {
            _schedulePendingPlansRefresh();
            break;
          }
        }
      },
    );
    return Shortcuts(
      shortcuts: _shortcuts,
      child: Actions(
        actions: <Type, Action<Intent>>{
          _OpenSuperSearchIntent:
              CallbackAction<_OpenSuperSearchIntent>(onInvoke: (_) {
            _openSuperSearch();
            return null;
          }),
          _OpenFloatingAssistantIntent:
              CallbackAction<_OpenFloatingAssistantIntent>(onInvoke: (_) {
            _openFloatingAssistantByShortcut();
            return null;
          }),
          _DismissOverlayIntent: CallbackAction<_DismissOverlayIntent>(
            onInvoke: (_) {
              _dismissOverlay();
              return null;
            },
          ),
        },
        child: Focus(
          focusNode: _rootFocusNode,
          autofocus: true,
          child: Scaffold(
            backgroundColor: tea.bg,
            body: Stack(
              children: <Widget>[
                // 查看器叠层期间主界面保持挂载（Offstage），返回时网格滚动、
                // 选择、超级搜索结果与条件等上下文原样保留（D-11 / F-12）。
                Positioned.fill(
                  child: Offstage(
                    offstage: viewerOpen,
                    child: Column(
                      children: <Widget>[
                        TeaTitleBar(
                          chrome: widget.windowChrome,
                          isDark: isDark,
                          onToggleTheme: _toggleTheme,
                          onOpenSettings: _openSettings,
                        ),
                        const MaintenanceBanner(),
                        Expanded(child: _buildPage(context, isDark)),
                        TeaBottomBar(
                          activeTab: _tab,
                          onSelect: _selectTab,
                          onLibraryDoubleTap: _openSuperSearchFromLibrary,
                        ),
                      ],
                    ),
                  ),
                ),
                // 悬浮助手常驻根 Stack：页面切换、设置、超搜都不卸载它，
                // 打开态与位置保留；查看器叠层期间只 Offstage + 排除焦点，
                // 不与查看器遮罩抢焦点，关闭查看器后原样恢复（含打开态）。
                Positioned.fill(
                  child: Offstage(
                    offstage: viewerOpen,
                    child: ExcludeFocus(
                      excluding: viewerOpen,
                      child: FloatingAssistantOverlay(
                        capabilities: widget.capabilities,
                        focusRequestToken: _floatingFocusToken,
                        onOpenAssistant: () =>
                            _openAssistant(focusComposer: true),
                        onNewConversation: () =>
                            _openAssistant(focusComposer: true),
                        onViewPlan: _openPlanFromFloating,
                        onEscape: _handleOverlayEscape,
                      ),
                    ),
                  ),
                ),
                if (viewerRequest != null)
                  Positioned.fill(
                    child: ViewerPage(
                      key: const ValueKey<String>('viewer-overlay'),
                      request: viewerRequest,
                      onClose: () =>
                          unawaited(ref.read(viewerLauncherProvider).close()),
                    ),
                  ),
                _WindowResizeHandles(chrome: widget.windowChrome),
                if (_showOnboarding)
                  Positioned.fill(
                    child: OnboardingWizard(
                      onDismiss: () {
                        if (mounted) {
                          setState(() => _showOnboarding = false);
                        }
                      },
                      onOpenSettings: () {
                        setState(() => _showOnboarding = false);
                        _openSettings();
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WindowResizeHandles extends StatelessWidget {
  const _WindowResizeHandles({required this.chrome});

  final WindowChromeController chrome;
  static const double _edge = 6;

  @override
  Widget build(BuildContext context) {
    if (!chrome.supportsResizeHandles) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final horizontalSpan = math.max(0.0, width - _edge * 2);
        final verticalSpan = math.max(0.0, height - _edge * 2);

        Widget handle(
          WindowResizeEdge edge,
          MouseCursor cursor, {
          double? left,
          double? top,
          double? right,
          double? bottom,
          double? w,
          double? h,
        }) {
          return Positioned(
            left: left,
            top: top,
            right: right,
            bottom: bottom,
            width: w,
            height: h,
            child: MouseRegion(
              cursor: cursor,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) => unawaited(chrome.startResizing(edge)),
              ),
            ),
          );
        }

        return Stack(
          children: <Widget>[
            handle(
              WindowResizeEdge.topLeft,
              SystemMouseCursors.resizeUpLeft,
              left: 0,
              top: 0,
              w: _edge,
              h: _edge,
            ),
            handle(
              WindowResizeEdge.top,
              SystemMouseCursors.resizeUpDown,
              left: _edge,
              top: 0,
              w: horizontalSpan,
              h: _edge,
            ),
            handle(
              WindowResizeEdge.topRight,
              SystemMouseCursors.resizeUpRight,
              right: 0,
              top: 0,
              w: _edge,
              h: _edge,
            ),
            handle(
              WindowResizeEdge.left,
              SystemMouseCursors.resizeLeftRight,
              left: 0,
              top: _edge,
              w: _edge,
              h: verticalSpan,
            ),
            handle(
              WindowResizeEdge.right,
              SystemMouseCursors.resizeLeftRight,
              right: 0,
              top: _edge,
              w: _edge,
              h: verticalSpan,
            ),
            handle(
              WindowResizeEdge.bottomLeft,
              SystemMouseCursors.resizeDownLeft,
              left: 0,
              bottom: 0,
              w: _edge,
              h: _edge,
            ),
            handle(
              WindowResizeEdge.bottom,
              SystemMouseCursors.resizeUpDown,
              left: _edge,
              bottom: 0,
              w: horizontalSpan,
              h: _edge,
            ),
            handle(
              WindowResizeEdge.bottomRight,
              SystemMouseCursors.resizeDownRight,
              right: 0,
              bottom: 0,
              w: _edge,
              h: _edge,
            ),
          ],
        );
      },
    );
  }
}
