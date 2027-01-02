import 'dart:async';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_identity.dart';
import '../../core/contracts/platform_capabilities.dart';
import '../../core/theme/tea_theme.dart';
import '../../core/widgets/tea_banner.dart';
import '../../core/widgets/tea_button.dart';
import '../floating_assistant/floating_assistant.dart';
import '../onboarding/onboarding_gateway.dart';
import 'settings_gateway.dart';
import 'settings_models.dart';
import 'settings_widgets.dart';
import 'widgets/ai_connections_section.dart';
import 'widgets/appearance_section.dart';
import 'widgets/backup_reset_section.dart';
import 'widgets/mcp_section.dart';
import 'widgets/migration_section.dart';
import 'widgets/ollama_section.dart';
import 'widgets/tags_section.dart';

/// 设置页七区：外观、总仓迁移、AI 连接与代理、Ollama 托管（仅
/// `PlatformCapabilities.managedOllama`）、标签治理、MCP 配对、备份与重置；
/// 末尾保留平台能力与关于（由后端能力驱动显隐）。
///
/// 维护门（I-51）：`writesLocked` 只取 `libraryMaintenanceStatus.active`
/// （以及状态未知时保守锁定），不根据迁移阶段自行推断；活跃时所有写入口
/// 置灰并说明“只挡写入，浏览与读取照常可用”。状态未成功读取前不假装可写。
class SettingsView extends ConsumerStatefulWidget {
  const SettingsView({
    super.key,
    required this.capabilities,
    required this.isDark,
    required this.onThemeModeChanged,
    this.focusAiConnections = false,
  });

  final PlatformCapabilities capabilities;
  final bool isDark;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  /// 传入 true 时把「AI 连接与代理」区滚入视野、高亮并取得键盘焦点
  /// （打标页缺少服务时经 `onOpenSettings` 进入设置使用）。
  final bool focusAiConnections;

  @override
  ConsumerState<SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends ConsumerState<SettingsView> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _aiSectionKey = GlobalKey(
    debugLabel: 'settings-ai-section-anchor',
  );
  final FocusNode _aiSectionFocusNode = FocusNode(
    debugLabel: 'settings-ai-section-focus',
  );
  LibraryMaintenanceStatus? _status;
  MigrationTaskImpact? _impact;
  bool _maintenanceLoading = true;
  Object? _maintenanceError;
  String _maintenanceErrorTitle = '读取维护状态失败';
  int _dataEpoch = 0;
  bool _aiHighlighted = false;
  bool _aiFocusScheduled = false;
  bool _aiFocusRevealed = false;
  bool _helpBusy = false;
  String? _helpError;
  String _helpUrl = '';
  bool _helpCopied = false;

  /// 状态未知（尚未读到或读取失败且无历史值）时保守锁定写操作；
  /// 读到 `active == true` 时锁定，直到后端自行释放（reconcile_startup
  /// 或迁移收尾完成），界面绝不根据 phase 自行解锁。
  bool get _writesLocked => _status == null || _status!.active;

  @override
  void initState() {
    super.initState();
    unawaited(_loadMaintenance());
    if (widget.focusAiConnections) {
      _scheduleAiFocusReveal();
    }
  }

  @override
  void didUpdateWidget(covariant SettingsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.focusAiConnections && widget.focusAiConnections) {
      _aiFocusRevealed = false;
      _scheduleAiFocusReveal();
    } else if (oldWidget.focusAiConnections && !widget.focusAiConnections) {
      _aiFocusRevealed = false;
      if (_aiHighlighted) {
        setState(() => _aiHighlighted = false);
      }
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _aiSectionFocusNode.dispose();
    super.dispose();
  }

  /// 把 AI 连接与代理区滚入视野（靠上 8% 处）、高亮并请求键盘焦点。
  ///
  /// 维护状态异步返回后可能在顶部插入维护横幅改变布局，因此加载完成时
  /// 会再对齐一次（不再重复抢焦点）。
  void _scheduleAiFocusReveal({bool takeFocus = true}) {
    if (!widget.focusAiConnections || _aiFocusScheduled) return;
    _aiFocusScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _aiFocusScheduled = false;
      if (!mounted || !widget.focusAiConnections) return;
      final BuildContext? anchor = _aiSectionKey.currentContext;
      if (anchor == null) return;
      if (!_aiHighlighted) {
        setState(() => _aiHighlighted = true);
      }
      if (takeFocus) {
        final FocusNode node = _aiSectionFocusNode;
        if (node.context != null && node.canRequestFocus && !node.hasFocus) {
          node.requestFocus();
        }
      }
      unawaited(
        Scrollable.ensureVisible(
          anchor,
          alignment: 0.08,
          duration: Duration.zero,
        ),
      );
      _aiFocusRevealed = true;
    });
  }

  Future<void> _loadMaintenance() async {
    if (mounted) setState(() => _maintenanceLoading = true);
    final SettingsGateway gateway = ref.read(settingsGatewayProvider);
    LibraryMaintenanceStatus? nextStatus;
    MigrationTaskImpact? nextImpact;
    Object? statusError;
    Object? impactError;
    try {
      nextStatus = await gateway.libraryMaintenanceStatus();
    } catch (error) {
      statusError = error;
    }
    try {
      nextImpact = await gateway.libraryTaskImpact();
    } catch (error) {
      impactError = error;
    }
    if (!mounted) return;
    setState(() {
      _maintenanceLoading = false;
      // 读取失败时保持上一次已知维护态，不假装「没有维护」。
      if (nextStatus != null) _status = nextStatus;
      if (nextImpact != null) _impact = nextImpact;
      _maintenanceError = statusError ?? impactError;
      _maintenanceErrorTitle = statusError != null ? '读取维护状态失败' : '读取任务影响失败';
    });
    if (widget.focusAiConnections && _aiFocusRevealed) {
      // 维护横幅/错误横幅可能在顶部出现，布局变化后重新对齐 AI 区。
      _scheduleAiFocusReveal(takeFocus: false);
    }
  }

  Future<void> _openHelp() async {
    if (_helpBusy) return;
    setState(() {
      _helpBusy = true;
      _helpError = null;
      _helpUrl = '';
      _helpCopied = false;
    });
    final OnboardingGateway gateway = ref.read(onboardingGatewayProvider);
    try {
      await gateway.openHelpPage();
      if (!mounted) return;
      setState(() => _helpBusy = false);
    } catch (error) {
      if (!mounted) return;
      String message = '无法自动打开使用帮助：${onboardingErrorText(error)}';
      String url = '';
      try {
        url = await gateway.getHelpPageUrl();
      } catch (_) {
        message = '无法自动打开使用帮助，也无法读取文档地址。请稍后在浏览器中手动打开。';
      }
      if (!mounted) return;
      setState(() {
        _helpBusy = false;
        _helpError = message;
        _helpUrl = url;
      });
    }
  }

  Future<void> _copyHelpUrl() async {
    if (_helpUrl.isEmpty) return;
    try {
      await Clipboard.setData(ClipboardData(text: _helpUrl));
      if (!mounted) return;
      setState(() => _helpCopied = true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _helpError = '自动复制失败。请选中上方完整地址并复制到浏览器地址栏打开。';
      });
    }
  }

  Future<void> _onDataChanged() async {
    if (mounted) setState(() => _dataEpoch += 1);
    await _loadMaintenance();
  }

  @override
  Widget build(BuildContext context) {
    final PlatformCapabilities capabilities = widget.capabilities;
    final SettingsGateway gateway = ref.watch(settingsGatewayProvider);
    final bool locked = _writesLocked;
    final LibraryMaintenanceStatus? status = _status;
    return SingleChildScrollView(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _buildMaintenanceArea(context, status),
              AppearanceSection(
                isDark: widget.isDark,
                onThemeModeChanged: widget.onThemeModeChanged,
              ),
              SettingsSection(
                key: const ValueKey<String>(
                  'settings-floating-assistant-section',
                ),
                title: '悬浮助手',
                child: FloatingAssistantSettingsSwitch(enabled: !locked),
              ),
              MigrationSection(
                gateway: gateway,
                status: status,
                impact: _impact,
                writesLocked: locked,
                onRefreshMaintenance: _loadMaintenance,
              ),
              _wrapAiSection(
                context,
                AiConnectionsSection(
                  gateway: gateway,
                  writesLocked: locked,
                  agentHostAvailable: capabilities.agentHost,
                  dataEpoch: _dataEpoch,
                  onRefreshMaintenance: _loadMaintenance,
                ),
              ),
              if (capabilities.managedOllama)
                OllamaSection(
                  gateway: gateway,
                  managedOllama: capabilities.managedOllama,
                  dataEpoch: _dataEpoch,
                ),
              TagsSection(
                gateway: gateway,
                writesLocked: locked,
                dataEpoch: _dataEpoch,
                onRefreshMaintenance: _loadMaintenance,
              ),
              McpSection(
                gateway: gateway,
                writesLocked: locked,
                dataEpoch: _dataEpoch,
                onRefreshMaintenance: _loadMaintenance,
              ),
              BackupResetSection(
                gateway: gateway,
                writesLocked: locked,
                onDataChanged: _onDataChanged,
              ),
              _buildCapabilitiesSection(context, capabilities),
              _buildAboutSection(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _wrapAiSection(BuildContext context, Widget child) {
    final TeaThemeExtension tea = context.tea;
    Widget wrapped = child;
    if (_aiHighlighted) {
      wrapped = DecoratedBox(
        key: const ValueKey<String>('settings-ai-focus-highlight'),
        decoration: BoxDecoration(
          border: Border.all(color: tea.accent, width: 2),
          borderRadius: BorderRadius.circular(tea.radiusCard),
        ),
        child: wrapped,
      );
    }
    return KeyedSubtree(
      key: _aiSectionKey,
      child: Focus(
        focusNode: _aiSectionFocusNode,
        canRequestFocus: true,
        child: wrapped,
      ),
    );
  }

  Widget _buildMaintenanceArea(
    BuildContext context,
    LibraryMaintenanceStatus? status,
  ) {
    final TeaThemeExtension tea = context.tea;
    final List<Widget> banners = <Widget>[];
    if (_maintenanceError != null) {
      banners.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SettingsErrorBanner(
            key: const ValueKey<String>('maintenance-error-banner'),
            error: _maintenanceError!,
            title: _maintenanceErrorTitle,
            onRetry: _loadMaintenance,
            retryLabel: '重新检查维护状态',
          ),
        ),
      );
    }
    if (status != null && status.active) {
      banners.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TeaBanner(
            key: const ValueKey<String>('maintenance-active-banner'),
            tone: TeaBannerTone.status,
            title: '总仓维护进行中：${status.reasonLabel}',
            message:
                '维护期间只挡写入：迁移检查/开始、AI 连接与用途绑定、标签说明与合并、MCP 配对、'
                '备份/恢复与重置数据已停用；浏览、搜索与读取照常可用。'
                '维护门只在后端完成 reconcile_startup 或迁移收尾后释放，界面不会自行解除。',
            actionLabel: '重新检查维护状态',
            onAction: () {
              unawaited(_loadMaintenance());
            },
          ),
        ),
      );
    }
    if (banners.isEmpty && _maintenanceLoading && status == null) {
      banners.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: tea.surface,
              borderRadius: BorderRadius.circular(tea.radiusControl),
              border: Border.all(color: tea.border),
            ),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: SettingsHint('正在确认总仓维护状态…'),
            ),
          ),
        ),
      );
    }
    if (banners.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: banners,
    );
  }

  Widget _buildCapabilitiesSection(
    BuildContext context,
    PlatformCapabilities capabilities,
  ) {
    final TeaThemeExtension tea = context.tea;
    final List<Widget> rows = <Widget>[
      SettingsRow(label: '当前平台', trailing: capabilities.osLabel),
      SettingsRow(label: '主修饰键', trailing: capabilities.primaryModifierLabel),
      SettingsRow(label: '首选视频代理', trailing: capabilities.videoProxyLabel),
      if (capabilities.managedOllama)
        SettingsRow(
          key: const ValueKey<String>('capability-managed-ollama'),
          label: '托管 Ollama',
          trailing: '可用',
          trailingColor: tea.success,
        ),
      if (capabilities.agentHost)
        SettingsRow(
          key: const ValueKey<String>('capability-agent-host-enabled'),
          label: '本机 AI 助手',
          trailing: '可用',
          trailingColor: tea.success,
        )
      else
        const SettingsRow(
          key: ValueKey<String>('capability-agent-host-disabled'),
          label: '本机 AI 助手',
          trailing: '当前平台不可用',
        ),
    ];
    return SettingsSection(
      key: const ValueKey<String>('settings-capabilities-section'),
      title: '平台能力',
      child: SettingsCard(
        padding: EdgeInsets.zero,
        child: SettingsRows(rows: rows),
      ),
    );
  }

  Widget _buildAboutSection(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return SettingsSection(
      key: const ValueKey<String>('settings-about-section'),
      title: '关于',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SettingsCard(
            padding: EdgeInsets.zero,
            child: SettingsRows(
              rows: <Widget>[
                const SettingsRow(
                  label: '名称',
                  trailing: AppIdentity.displayName,
                ),
                const SettingsRow(label: '版本', trailing: AppIdentity.version),
                const SettingsRow(
                  label: '可执行文件',
                  trailing: AppIdentity.binaryName,
                ),
                const SettingsRow(
                  label: '应用标识',
                  trailing: AppIdentity.bundleIdentifier,
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '使用帮助',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: tea.text,
                            height: 1.3,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      TeaButton(
                        key: const ValueKey<String>('settings-help-button'),
                        label: _helpBusy ? '正在打开…' : '打开使用帮助',
                        size: TeaButtonSize.small,
                        onPressed: _helpBusy ? null : _openHelp,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_helpError != null || _helpUrl.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            if (_helpError != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  _helpError!,
                  key: const ValueKey<String>('settings-help-error'),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tea.danger,
                    height: 1.45,
                  ),
                ),
              ),
            if (_helpUrl.isNotEmpty) ...<Widget>[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: tea.surface,
                  border: Border.all(color: tea.border),
                  borderRadius: BorderRadius.circular(tea.radiusControl),
                ),
                child: SelectableText(
                  _helpUrl,
                  key: const ValueKey<String>('settings-help-url'),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tea.text,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: TeaButton(
                  key: const ValueKey<String>('settings-help-copy'),
                  label: _helpCopied ? '已复制文档地址' : '复制文档地址',
                  size: TeaButtonSize.small,
                  onPressed: _copyHelpUrl,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
