import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/contracts/platform_capabilities.dart';
import '../core/theme/tea_theme.dart';
import '../features/import/import_page.dart';
import '../features/library/grid/library_controller.dart';
import '../features/library/library_page.dart';
import '../features/super_search/super_search_controller.dart';
import '../features/treasure/treasure.dart';
import '../features/viewer/viewer.dart'
    show ViewerOpenRequest, ViewerPage, viewerLauncherProvider, viewerOpenRequestProvider;
import 'app_navigation.dart';
import 'pages/placeholder_page.dart';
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

/// 导航壳：顶栏 + 页面容器 + 五项文字底栏 + 快捷键 + 窗口缩放热区。
class TeaShell extends ConsumerStatefulWidget {
  const TeaShell({
    super.key,
    required this.capabilities,
    required this.windowChrome,
    required this.onThemeModeChanged,
    this.initialTab = TeaTab.library,
  });

  final PlatformCapabilities capabilities;
  final WindowChromeController windowChrome;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final TeaTab initialTab;

  @override
  ConsumerState<TeaShell> createState() => _TeaShellState();
}

class _TeaShellState extends ConsumerState<TeaShell> {
  late TeaTab _tab = widget.initialTab;
  bool _settingsOpen = false;
  bool _superSearchOpen = false;
  bool _settingsReturnToSuperSearch = false;

  bool get _usesMeta =>
      widget.capabilities.primaryModifier == PrimaryModifier.meta;

  void _selectTab(TeaTab tab) {
    setState(() {
      _tab = tab;
      _settingsOpen = false;
      _superSearchOpen = false;
      _settingsReturnToSuperSearch = false;
    });
  }

  void _openSuperSearchFromLibrary() {
    if (ref.read(viewerOpenRequestProvider) != null) return;
    setState(() {
      _tab = TeaTab.library;
      _settingsOpen = false;
      _superSearchOpen = true;
      _settingsReturnToSuperSearch = false;
    });
  }

  void _openSuperSearch() {
    if (ref.read(viewerOpenRequestProvider) != null) return;
    if (_superSearchOpen) return;
    setState(() {
      _settingsOpen = false;
      _superSearchOpen = true;
      _settingsReturnToSuperSearch = false;
    });
  }

  void _openSettings() {
    if (_settingsOpen) return;
    setState(() {
      _settingsReturnToSuperSearch = _superSearchOpen;
      _superSearchOpen = false;
      _settingsOpen = true;
    });
  }

  void _closeSettings() {
    setState(() {
      final bool backToSuperSearch = _settingsReturnToSuperSearch;
      _settingsReturnToSuperSearch = false;
      _settingsOpen = false;
      if (backToSuperSearch) {
        _superSearchOpen = true;
      }
    });
  }

  void _dismissOverlay() {
    if (ref.read(viewerOpenRequestProvider) != null) {
      unawaited(ref.read(viewerLauncherProvider).close());
      return;
    }
    if (_superSearchOpen) {
      setState(() => _superSearchOpen = false);
      return;
    }
    if (_settingsOpen) {
      _closeSettings();
    }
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
  }

  void _toggleTheme() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    widget.onThemeModeChanged(isDark ? ThemeMode.light : ThemeMode.dark);
  }

  Map<ShortcutActivator, Intent> get _shortcuts => <ShortcutActivator, Intent>{
        SingleActivator(
          LogicalKeyboardKey.keyF,
          shift: true,
          control: !_usesMeta,
          meta: _usesMeta,
        ): const _OpenSuperSearchIntent(),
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
        ),
      TeaTab.assistant => TeaPlaceholderPage(
          key: const ValueKey<String>('page-assistant'),
          icon: Icons.auto_awesome_outlined,
          title: '助手',
          subtitle: capabilities.agentHost
              ? 'Codex 式克制对话 · 本机 AI 助手在当前平台可用。'
              : 'Codex 式克制对话 · 当前平台不提供本机 AI 助手。',
          caption: capabilities.agentHost
              ? '本机 Agent Host 可用；对话流式 Markdown、审批与计划将在后续批次接入。'
              : '本机 Agent Host 按平台能力禁用并给出提示；云端 / 自建兼容 AI 仍可使用。',
        ),
      TeaTab.tagging => const TeaPlaceholderPage(
          key: ValueKey<String>('page-tagging'),
          icon: Icons.local_offer_outlined,
          title: '打标',
          subtitle: '先预览、再审批；审批与启动分离，逐项审核后再确认。',
          caption: 'AI 打标批次、前 N 张进度与迟到事件隔离将在后续批次接入。',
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
    ref.listen<ViewerOpenRequest?>(viewerOpenRequestProvider, (
      ViewerOpenRequest? previous,
      ViewerOpenRequest? next,
    ) {
      if (previous != null && next == null) {
        _refreshAfterViewerClose();
      }
    });
    return Shortcuts(
      shortcuts: _shortcuts,
      child: Actions(
        actions: <Type, Action<Intent>>{
          _OpenSuperSearchIntent:
              CallbackAction<_OpenSuperSearchIntent>(onInvoke: (_) {
            _openSuperSearch();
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
          autofocus: true,
          child: Scaffold(
            backgroundColor: tea.bg,
            body: Stack(
              children: <Widget>[
                // 查看器叠层期间主界面保持挂载（Offstage），返回时网格滚动、
                // 选择、超级搜索结果与条件等上下文原样保留（D-11 / F-12）。
                Positioned.fill(
                  child: Offstage(
                    offstage: viewerRequest != null,
                    child: Column(
                      children: <Widget>[
                        TeaTitleBar(
                          chrome: widget.windowChrome,
                          isDark: isDark,
                          onToggleTheme: _toggleTheme,
                          onOpenSettings: _openSettings,
                        ),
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
