import 'dart:async';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_button.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_input.dart';

import '../settings/settings_models.dart' show AiConnection, settingsJsonString;
import 'onboarding_gateway.dart';

const int _stepCount = 3;

/// 首次引导三步向导（总库位置 / AI 服务 / 基本操作）。
///
/// 任意一步都可跳过；未配置 AI 不阻断手动流程；AI 读取失败显式提示但不阻断；
/// 持久化失败如实报错并允许「继续使用」（下次启动仍会邀请）。
class OnboardingWizard extends ConsumerStatefulWidget {
  const OnboardingWizard({
    super.key,
    required this.onDismiss,
    required this.onOpenSettings,
  });

  /// 完成/跳过且写回成功，或用户选择「继续使用」后关闭引导。
  final VoidCallback onDismiss;

  /// 「前往设置配置服务」：由壳层关闭引导并跳到设置页。
  final VoidCallback onOpenSettings;

  @override
  ConsumerState<OnboardingWizard> createState() => _OnboardingWizardState();
}

class _OnboardingWizardState extends ConsumerState<OnboardingWizard> {
  int _step = 0;
  String _libraryRoot = '';
  bool _picking = false;
  String? _localError;

  bool _bindingLoaded = false;
  List<AiConnection> _connections = const <AiConnection>[];
  String? _agentBinding;
  String? _connectionError;

  bool _busy = false;
  String? _persistError;

  bool _tutorialBusy = false;
  String? _tutorialError;
  String _tutorialUrl = '';
  bool _tutorialCopied = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSettings());
    unawaited(_loadAiSummary());
  }

  Future<void> _loadSettings() async {
    try {
      final Map<String, Object?> settings = await ref
          .read(onboardingGatewayProvider)
          .loadSettings();
      if (!mounted) return;
      setState(() {
        _libraryRoot = settingsJsonString(settings['libraryRoot']);
      });
    } catch (_) {
      // 总库读取失败不阻断向导：第 1 步仍可稍后在设置里配置。
    }
  }

  Future<void> _loadAiSummary() async {
    try {
      final OnboardingAiSummary summary = await ref
          .read(onboardingGatewayProvider)
          .loadAiSummary();
      if (!mounted) return;
      setState(() {
        _connections = summary.connections;
        _agentBinding = summary.agentBinding;
        _connectionError = null;
        _bindingLoaded = true;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _connectionError = onboardingErrorText(error);
        _bindingLoaded = true;
      });
    }
  }

  Future<void> _chooseLibraryRoot() async {
    if (_picking) return;
    setState(() {
      _picking = true;
      _localError = null;
    });
    try {
      final OnboardingGateway gateway = ref.read(onboardingGatewayProvider);
      final String? dir = await gateway.pickLibraryRoot();
      if (dir == null || dir.trim().isEmpty) return;
      await gateway.saveLibraryRoot(dir);
      if (!mounted) return;
      setState(() => _libraryRoot = dir);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _localError = '保存总库位置失败：${onboardingErrorText(error)}。可以稍后在设置里重试。';
      });
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _finish() async {
    if (_busy || _tutorialBusy) return;
    setState(() {
      _busy = true;
      _persistError = null;
    });
    try {
      await ref.read(onboardingGatewayProvider).markTutorialHandled();
      if (!mounted) return;
      setState(() => _busy = false);
      widget.onDismiss();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _persistError = '无法把「已完成引导」写回设置：${onboardingErrorText(error)}';
      });
    }
  }

  void _continueAnyway() {
    setState(() => _persistError = null);
    widget.onDismiss();
  }

  Future<void> _openTutorial() async {
    if (_tutorialBusy || _busy) return;
    setState(() {
      _tutorialBusy = true;
      _tutorialError = null;
      _tutorialCopied = false;
    });
    final OnboardingGateway gateway = ref.read(onboardingGatewayProvider);
    try {
      await gateway.openHelpPage();
      if (!mounted) return;
      setState(() => _tutorialBusy = false);
      await _finish();
    } catch (error) {
      if (!mounted) return;
      String message = '无法自动打开新手教程：${onboardingErrorText(error)}';
      String? url;
      try {
        url = await gateway.getHelpPageUrl();
      } catch (_) {
        message = '无法自动打开教程，也无法读取文档地址。请稍后在设置中手动打开使用帮助。';
      }
      if (!mounted) return;
      setState(() {
        _tutorialBusy = false;
        _tutorialError = message;
        _tutorialUrl = url ?? '';
      });
    }
  }

  Future<void> _copyTutorialUrl() async {
    if (_tutorialUrl.isEmpty) return;
    try {
      await Clipboard.setData(ClipboardData(text: _tutorialUrl));
      if (!mounted) return;
      setState(() => _tutorialCopied = true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _tutorialError = '自动复制失败。请选中下方完整地址并复制到浏览器地址栏打开。';
      });
    }
  }

  Future<void> _markHandledSilently() async {
    try {
      await ref.read(onboardingGatewayProvider).markTutorialHandled();
    } catch (_) {
      // 旧版行为：前往设置时仍允许继续，写回失败不阻断导航。
    }
  }

  void _openSettings() {
    unawaited(_markHandledSilently());
    widget.onOpenSettings();
  }

  String get _agentServiceLabel {
    if (!_bindingLoaded) return '正在读取…';
    final String? bound = _agentBinding;
    if (bound == null || bound.isEmpty) return '尚未绑定';
    for (final AiConnection connection in _connections) {
      if (connection.id == bound) return connection.name;
    }
    return '已绑定（服务已不存在）';
  }

  List<String> get _serviceIssues {
    final String? bound = _agentBinding;
    if (bound == null || bound.isEmpty) return const <String>[];
    AiConnection? service;
    for (final AiConnection connection in _connections) {
      if (connection.id == bound) {
        service = connection;
        break;
      }
    }
    if (service == null) return const <String>['助手绑定的服务已不存在，请到设置里重新选择。'];
    final List<String> issues = <String>[];
    if (!service.enabled) {
      issues.add('「${service.name}」已停用，入库、素材库和手动标签不受影响，但助手与自动打标会失败。');
    }
    if (service.isCloud && service.credentialStatus != 'configured') {
      issues.add('「${service.name}」尚未配置有效密钥。请在设置里填写密钥，或改用本机模型；手动流程不受影响。');
    }
    return issues;
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final bool isLastStep = _step == _stepCount - 1;
    final bool showPersist = _persistError != null;
    final bool showFooterError = showPersist;
    final String? alertText = _persistError ?? _tutorialError;

    final List<Widget> footerButtons;
    if (!isLastStep && !showFooterError) {
      footerButtons = <Widget>[
        TeaButton(
          key: const ValueKey<String>('onboarding-skip'),
          label: '跳过引导',
          onPressed: _busy || _picking ? null : _finish,
        ),
        const SizedBox(width: 8),
        TeaButton(
          key: const ValueKey<String>('onboarding-next'),
          label: '下一步',
          variant: TeaButtonVariant.primary,
          onPressed: _busy
              ? null
              : () => setState(
                  () => _step = (_step + 1).clamp(0, _stepCount - 1),
                ),
        ),
      ];
    } else if (showPersist) {
      footerButtons = <Widget>[
        TeaButton(
          key: const ValueKey<String>('onboarding-finish'),
          label: '以后再看',
          onPressed: _busy ? null : _finish,
        ),
        const SizedBox(width: 8),
        TeaButton(
          key: const ValueKey<String>('onboarding-continue'),
          label: '继续使用',
          variant: TeaButtonVariant.primary,
          onPressed: _continueAnyway,
        ),
      ];
    } else {
      footerButtons = <Widget>[
        TeaButton(
          key: const ValueKey<String>('onboarding-finish'),
          label: '以后再看',
          onPressed: _busy ? null : _finish,
        ),
        const SizedBox(width: 8),
        if (_tutorialError != null)
          TeaButton(
            key: const ValueKey<String>('onboarding-close'),
            label: _tutorialCopied ? '已复制，关闭' : '关闭',
            variant: TeaButtonVariant.primary,
            onPressed: _busy ? null : _finish,
          )
        else
          TeaButton(
            key: const ValueKey<String>('onboarding-open-tutorial'),
            label: _tutorialBusy ? '正在打开…' : '查看新手教程',
            variant: TeaButtonVariant.primary,
            onPressed: _tutorialBusy ? null : _openTutorial,
          ),
      ];
    }

    return Stack(
      children: <Widget>[
        ModalBarrier(
          dismissible: false,
          color: tea.overlay.withValues(alpha: 0.42),
        ),
        Center(
          child: Semantics(
            scopesRoute: true,
            namesRoute: true,
            explicitChildNodes: true,
            label: '欢迎使用茶馆',
            child: Dialog(
              key: const ValueKey<String>('onboarding-wizard'),
              backgroundColor: tea.surfaceRaised,
              surfaceTintColor: tea.surfaceRaised,
              shadowColor: tea.overlay.withValues(alpha: 0.45),
              elevation: 8,
              insetPadding: const EdgeInsets.all(24),
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(tea.radiusCard),
                side: BorderSide(color: tea.border, width: 1),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: FocusScope(
                  autofocus: true,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Semantics(
                          header: true,
                          child: Text(
                            '欢迎使用茶馆',
                            style: teaTextStyle(
                              context,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: tea.text,
                              height: 1.3,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '第 ${_step + 1} / $_stepCount 步 · 任意一步都可以跳过，之后在设置里补',
                          style: teaTextStyle(
                            context,
                            fontSize: 11.5,
                            color: tea.textTertiary,
                            height: 1.4,
                          ),
                        ),
                        if (alertText != null) ...<Widget>[
                          const SizedBox(height: 10),
                          Semantics(
                            liveRegion: true,
                            child: Container(
                              key: ValueKey<String>(
                                showPersist
                                    ? 'onboarding-persist-error'
                                    : 'onboarding-tutorial-error',
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: tea.danger.withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(
                                  tea.radiusControl,
                                ),
                                border: Border.all(color: tea.danger, width: 1),
                              ),
                              child: Text(
                                alertText,
                                style: teaTextStyle(
                                  context,
                                  fontSize: 12,
                                  color: tea.danger,
                                  height: 1.45,
                                ),
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        if (_step == 0) _buildLibraryStep(context, tea),
                        if (_step == 1) _buildAiStep(context, tea),
                        if (_step == 2) _buildBasicsStep(context, tea),
                        const SizedBox(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: footerButtons,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLibraryStep(BuildContext context, TeaThemeExtension tea) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '总库位置',
          style: teaTextStyle(
            context,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: tea.text,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '茶馆把导入的素材统一复制到「总库」里管理。现在不设置也能浏览已有素材，'
          '但导入前必须先选择总库位置。',
          style: teaTextStyle(
            context,
            fontSize: 12.5,
            color: tea.textSecondary,
            height: 1.55,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: TeaInput(
                key: const ValueKey<String>('onboarding-library-root'),
                initialValue: _libraryRoot.isEmpty ? '未配置' : _libraryRoot,
                readOnly: true,
                semanticLabel: '总库位置',
              ),
            ),
            const SizedBox(width: 8),
            TeaButton(
              key: const ValueKey<String>('onboarding-pick-root'),
              label: _picking ? '选择中…' : '选择…',
              onPressed: _picking ? null : _chooseLibraryRoot,
            ),
          ],
        ),
        if (_libraryRoot.isEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            '还没有配置总库位置。跳过向导后，入库页会提示你先到设置里选择。',
            style: teaTextStyle(
              context,
              fontSize: 11.5,
              color: tea.status,
              height: 1.45,
            ),
          ),
        ],
        if (_localError != null) ...<Widget>[
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(
              _localError!,
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                color: tea.danger,
                height: 1.45,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildAiStep(BuildContext context, TeaThemeExtension tea) {
    final List<String> issues = _serviceIssues;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'AI 服务',
          style: teaTextStyle(
            context,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: tea.text,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'AI 服务用来做自动打标、超级搜索和助手对话。不配置也能用入库、素材库和手动标签；'
          '这些功能不会因为没有 AI 服务而失败。服务在设置里管理，密钥只保存在系统凭据中，界面不会回显。',
          style: teaTextStyle(
            context,
            fontSize: 12.5,
            color: tea.textSecondary,
            height: 1.55,
          ),
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: tea.border),
            borderRadius: BorderRadius.circular(tea.radiusControl),
          ),
          child: Column(
            children: <Widget>[
              _InfoRow(
                label: '已配置服务',
                value: _bindingLoaded ? '${_connections.length} 个' : '正在读取…',
              ),
              Container(height: 1, color: tea.border),
              _InfoRow(label: '助手使用的服务', value: _agentServiceLabel),
            ],
          ),
        ),
        if (_connectionError != null) ...<Widget>[
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(
              '读取 AI 服务失败：$_connectionError（可到设置页重试）',
              key: const ValueKey<String>('onboarding-ai-error'),
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                color: tea.danger,
                height: 1.45,
              ),
            ),
          ),
        ],
        if (_bindingLoaded && issues.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              border: Border.all(color: tea.status),
              borderRadius: BorderRadius.circular(tea.radiusControl),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (final String issue in issues)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      issue,
                      style: teaTextStyle(
                        context,
                        fontSize: 11.5,
                        color: tea.textSecondary,
                        height: 1.5,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 10),
        TeaButton(
          key: const ValueKey<String>('onboarding-open-settings'),
          label: '前往设置配置服务',
          onPressed: _picking ? null : _openSettings,
        ),
      ],
    );
  }

  Widget _buildBasicsStep(BuildContext context, TeaThemeExtension tea) {
    const List<String> bullets = <String>[
      '入库：选择或拖入文件，确认计划后才会复制进总库。',
      '素材库：双击进入大图浏览，右键可打标、导出、移动。',
      '中央 Logo：进入助手。助手只能准备计划，执行必须由你在卡片上确认。',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '基本操作',
          style: teaTextStyle(
            context,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: tea.text,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '欢迎使用茶馆，是否查看使用教程？',
          style: teaTextStyle(
            context,
            fontSize: 12.5,
            color: tea.textSecondary,
            height: 1.55,
          ),
        ),
        const SizedBox(height: 8),
        for (final String bullet in bullets)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 7),
                  child: Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      color: tea.textTertiary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    bullet,
                    style: teaTextStyle(
                      context,
                      fontSize: 11.5,
                      color: tea.textSecondary,
                      height: 1.55,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (_tutorialUrl.isNotEmpty) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            '自动打开失败时，可复制此地址到浏览器：',
            style: teaTextStyle(
              context,
              fontSize: 11.5,
              color: tea.textSecondary,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: tea.surface,
              border: Border.all(color: tea.border),
              borderRadius: BorderRadius.circular(tea.radiusControl),
            ),
            child: SelectableText(
              _tutorialUrl,
              key: const ValueKey<String>('onboarding-tutorial-url'),
              style: teaTextStyle(
                context,
                fontSize: 11.5,
                color: tea.text,
                height: 1.4,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TeaButton(
              key: const ValueKey<String>('onboarding-copy-url'),
              label: _tutorialCopied ? '已复制文档地址' : '复制文档地址',
              onPressed: _copyTutorialUrl,
            ),
          ),
        ],
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Row(
        children: <Widget>[
          Text(
            label,
            style: teaTextStyle(
              context,
              fontSize: 12.5,
              color: tea.textSecondary,
              height: 1.3,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: teaTextStyle(
                context,
                fontSize: 12.5,
                color: tea.text,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
