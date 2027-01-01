import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../core/contracts/platform_capabilities.dart';
import '../core/theme/tea_theme.dart';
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
class TeaShell extends StatefulWidget {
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
  State<TeaShell> createState() => _TeaShellState();
}

class _TeaShellState extends State<TeaShell> {
  late TeaTab _tab = widget.initialTab;
  bool _settingsOpen = false;
  bool _superSearchOpen = false;

  bool get _usesMeta =>
      widget.capabilities.primaryModifier == PrimaryModifier.meta;

  void _selectTab(TeaTab tab) {
    setState(() {
      _tab = tab;
      _settingsOpen = false;
      _superSearchOpen = false;
    });
  }

  void _openSuperSearchFromLibrary() {
    setState(() {
      _tab = TeaTab.library;
      _settingsOpen = false;
      _superSearchOpen = true;
    });
  }

  void _openSuperSearch() {
    if (_superSearchOpen) return;
    setState(() {
      _settingsOpen = false;
      _superSearchOpen = true;
    });
  }

  void _openSettings() {
    if (_settingsOpen) return;
    setState(() {
      _superSearchOpen = false;
      _settingsOpen = true;
    });
  }

  void _dismissOverlay() {
    if (_superSearchOpen) {
      setState(() => _superSearchOpen = false);
      return;
    }
    if (_settingsOpen) {
      setState(() => _settingsOpen = false);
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
    if (_superSearchOpen) {
      return SuperSearchEntryPage(
        key: const ValueKey<String>('page-super-search'),
        capabilities: capabilities,
        onBack: () => setState(() => _superSearchOpen = false),
      );
    }
    if (_settingsOpen) {
      return SettingsPage(
        key: const ValueKey<String>('page-settings'),
        capabilities: capabilities,
        isDark: isDark,
        onThemeModeChanged: widget.onThemeModeChanged,
        onBack: () => setState(() => _settingsOpen = false),
      );
    }
    final shortcut = capabilities.superSearchShortcutLabel;
    switch (_tab) {
      case TeaTab.import:
        return const TeaPlaceholderPage(
          key: ValueKey<String>('page-import'),
          icon: Icons.inbox,
          title: '入库',
          subtitle: '把照片和视频拖到这里，导入后可继续整理和打标。',
          caption: '独立入库工作台：拖入只预检，不自动入库；确认计划后再写入素材总仓。',
        );
      case TeaTab.library:
        return TeaPlaceholderPage(
          key: const ValueKey<String>('page-library'),
          icon: Icons.photo_library_outlined,
          title: '素材库',
          subtitle: '5 列等大网格 · 搜索标题 / 文件名 / 标签…',
          caption: '双击底栏「素材库」或按 $shortcut 进入超级搜索；'
              '网格、筛选与多选将在后续批次接入。',
        );
      case TeaTab.assistant:
        return TeaPlaceholderPage(
          key: const ValueKey<String>('page-assistant'),
          icon: Icons.auto_awesome_outlined,
          title: '助手',
          subtitle: capabilities.agentHost
              ? 'Codex 式克制对话 · 本机 AI 助手在当前平台可用。'
              : 'Codex 式克制对话 · 当前平台不提供本机 AI 助手。',
          caption: capabilities.agentHost
              ? '本机 Agent Host 可用；对话流式 Markdown、审批与计划将在后续批次接入。'
              : '本机 Agent Host 按平台能力禁用并给出提示；云端 / 自建兼容 AI 仍可使用。',
        );
      case TeaTab.tagging:
        return const TeaPlaceholderPage(
          key: ValueKey<String>('page-tagging'),
          icon: Icons.local_offer_outlined,
          title: '打标',
          subtitle: '先预览、再审批；审批与启动分离，逐项审核后再确认。',
          caption: 'AI 打标批次、前 N 张进度与迟到事件隔离将在后续批次接入。',
        );
      case TeaTab.treasure:
        return const TeaPlaceholderPage(
          key: ValueKey<String>('page-treasure'),
          icon: Icons.widgets_outlined,
          title: '百宝箱',
          subtitle: '技能、工作流与扩展工具的集中入口。',
          caption: '百宝箱不提供不受控扩展点；工具与工作流入口将在后续批次接入。',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final isDark = Theme.of(context).brightness == Brightness.dark;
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
                Column(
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
