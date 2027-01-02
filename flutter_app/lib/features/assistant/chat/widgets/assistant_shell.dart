import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import '../assistant_models.dart';
import '../assistant_providers.dart';
import 'assistant_banners.dart';
import 'chat_message_list.dart';
import 'composer.dart';
import 'conversation_sidebar.dart';
import 'permission_picker.dart';
import 'right_panel_slot.dart';

/// Codex 风格三栏根壳：左栏对话列表 / 中栏对话与输入区 / 右栏预留 slot。
///
/// 挂载后首帧立渲染外壳，后台刷新会话列表、确保 Agent Host 就绪并恢复最近
/// 一个活动会话（select + open('resume')）；非 Windows 只刷新列表，绝不调用
/// 任何 Agent Host 命令，中栏显示明确的显式禁用说明。
class AssistantShell extends ConsumerStatefulWidget {
  const AssistantShell({
    super.key,
    required this.agentHostAvailable,
    required this.rightPanelBuilder,
    this.platformLabel,
  });

  final bool agentHostAvailable;
  final AssistantRightPanelBuilder? rightPanelBuilder;
  final String? platformLabel;

  @override
  ConsumerState<AssistantShell> createState() => _AssistantShellState();
}

class _AssistantShellState extends ConsumerState<AssistantShell> {
  bool _bootstrapped = false;

  @override
  void initState() {
    super.initState();
    if (!_bootstrapped) {
      _bootstrapped = true;
      // 首帧先渲染外壳；列表刷新/启动 Host 等 provider 写入放到帧后，
      // 不能在 build/initState 同步修改 Riverpod 状态。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_bootstrap());
      });
    }
  }

  Future<void> _bootstrap() async {
    if (!mounted) return;
    final AssistantConversationsNotifier conversations = ref.read(
      assistantConversationsProvider.notifier,
    );
    await conversations.refresh();
    if (!mounted || !widget.agentHostAvailable) return;
    final AssistantSessionNotifier session = ref.read(
      assistantSessionProvider.notifier,
    );
    try {
      await session.ensureHost();
    } catch (_) {
      // Host 状态/错误已写入会话状态；横幅提供恢复或重试入口。
      return;
    }
    if (!mounted) return;
    final AssistantConversationsState current = ref.read(
      assistantConversationsProvider,
    );
    String? target = current.activeRef;
    if (target == null) {
      for (final ConversationSummary item in current.conversations) {
        if (!item.isArchived) {
          target = item.conversationRef;
          break;
        }
      }
    }
    if (target == null) return;
    try {
      await conversations.select(target);
      if (!mounted) return;
      await session.open(target);
    } catch (_) {
      // 恢复失败保留外壳与已选会话；错误由会话运行时与横幅展示。
    }
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Scaffold(
      key: const Key('assistant-shell'),
      backgroundColor: tea.bg,
      body: SafeArea(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AssistantConversationSidebar(
              enabled: widget.agentHostAvailable,
            ),
            Expanded(
              child: AssistantChatColumn(
                agentHostAvailable: widget.agentHostAvailable,
                platformLabel: widget.platformLabel,
              ),
            ),
            AssistantRightPanelSlot(builder: widget.rightPanelBuilder),
          ],
        ),
      ),
    );
  }
}

class AssistantChatColumn extends ConsumerStatefulWidget {
  const AssistantChatColumn({
    super.key,
    required this.agentHostAvailable,
    this.platformLabel,
  });

  final bool agentHostAvailable;
  final String? platformLabel;

  @override
  ConsumerState<AssistantChatColumn> createState() => _AssistantChatColumnState();
}

class _AssistantChatColumnState extends ConsumerState<AssistantChatColumn> {
  String? _emptyError;
  bool _creating = false;

  String _errorText(Object error) {
    if (error is TeaAppError) return readableAssistantError(error);
    return assistantErrorMessage(error);
  }

  Future<void> _createNew() async {
    if (_creating) return;
    final AssistantSessionState sessionState = ref.read(
      assistantSessionProvider,
    );
    if (sessionState.hostRunBusy) {
      setState(() {
        _emptyError = '另一个对话正在回答，请先停止或等待完成后再新建对话。';
      });
      return;
    }
    setState(() {
      _creating = true;
      _emptyError = null;
    });
    try {
      final AssistantConversationsNotifier conversations = ref.read(
        assistantConversationsProvider.notifier,
      );
      final AssistantSessionNotifier session = ref.read(
        assistantSessionProvider.notifier,
      );
      final String conversationRef = await conversations.create('新对话');
      await conversations.select(conversationRef);
      if (!mounted) return;
      await session.open(conversationRef, mode: AgentOpenMode.fresh);
    } catch (error) {
      if (!mounted) return;
      setState(() => _emptyError = _errorText(error));
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _recoverHost() async {
    setState(() => _emptyError = null);
    try {
      await ref.read(assistantSessionProvider.notifier).recoverHost();
    } catch (_) {
      // 恢复失败时 host.state 保留 interrupted；横幅继续可重试。
      return;
    }
    await _afterHostReady();
  }

  Future<void> _retryHostStart() async {
    setState(() => _emptyError = null);
    try {
      await ref
          .read(assistantSessionProvider.notifier)
          .ensureHost(recover: false);
    } catch (_) {
      return;
    }
    await _afterHostReady();
  }

  Future<void> _afterHostReady() async {
    if (!mounted) return;
    final AssistantConversationsState conversations = ref.read(
      assistantConversationsProvider,
    );
    final String? activeRef = conversations.activeRef;
    if (activeRef != null) {
      try {
        await ref.read(assistantSessionProvider.notifier).open(activeRef);
      } catch (error) {
        if (mounted) setState(() => _emptyError = _errorText(error));
      }
      return;
    }
    await _restoreRecentIfNeeded();
  }

  Future<void> _restoreRecentIfNeeded() async {
    if (!mounted) return;
    String? target;
    for (final ConversationSummary item
        in ref.read(assistantConversationsProvider).conversations) {
      if (!item.isArchived) {
        target = item.conversationRef;
        break;
      }
    }
    if (target == null) return;
    try {
      await ref
          .read(assistantConversationsProvider.notifier)
          .select(target);
      if (!mounted) return;
      await ref.read(assistantSessionProvider.notifier).open(target);
    } catch (error) {
      if (mounted) setState(() => _emptyError = _errorText(error));
    }
  }

  String _hostStateLabel(AgentHostState state) {
    switch (state) {
      case AgentHostState.idle:
        return '未连接';
      case AgentHostState.starting:
        return '正在启动…';
      case AgentHostState.ready:
        return '就绪';
      case AgentHostState.interrupted:
        return 'Agent 已中断';
      case AgentHostState.unavailable:
        return 'Agent 不可用';
      case AgentHostState.error:
        return 'Agent 启动失败';
    }
  }

  String _headerSubtitle(
    AgentHostView host,
    ConversationView? active,
    ConversationRuntime runtime,
  ) {
    if (active == null) return _hostStateLabel(host.state);
    switch (runtime.status) {
      case AgentRuntimeStatus.opening:
        return '正在打开会话…';
      case AgentRuntimeStatus.streaming:
        return '正在回答';
      case AgentRuntimeStatus.unknown:
        return '结果待核实';
      case AgentRuntimeStatus.ready:
      case AgentRuntimeStatus.idle:
        return _hostStateLabel(host.state);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AssistantConversationsState conversations = ref.watch(
      assistantConversationsProvider,
    );
    final AssistantSessionState sessionState = ref.watch(
      assistantSessionProvider,
    );
    final ConversationView? active = conversations.active;
    final String? activeRef = conversations.activeRef;
    final ConversationRuntime runtime = activeRef == null
        ? ConversationRuntime.empty
        : sessionState.runtimeOf(activeRef);
    final AgentHostView host = sessionState.host;
    final bool available = widget.agentHostAvailable;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildHeader(
          context,
          host,
          active,
          runtime,
          active?.title ?? '对话',
        ),
        Expanded(
          child: available
              ? _buildChatBody(
                  context,
                  conversations,
                  sessionState,
                  active,
                  runtime,
                  host,
                )
              : _UnsupportedPlatformView(
                  platformLabel: widget.platformLabel,
                ),
        ),
      ],
    );
  }

  Widget _buildHeader(
    BuildContext context,
    AgentHostView host,
    ConversationView? active,
    ConversationRuntime runtime,
    String title,
  ) {
    final TeaThemeExtension tea = context.tea;
    return Container(
      key: const Key('assistant-chat-header'),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: tea.bg,
        border: Border(bottom: BorderSide(color: tea.border)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  title,
                  key: const Key('assistant-chat-title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: teaTextStyle(
                    context,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: tea.text,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  _headerSubtitle(host, active, runtime),
                  key: const Key('assistant-chat-subtitle'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: teaTextStyle(
                    context,
                    fontSize: 11,
                    color: tea.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChatBody(
    BuildContext context,
    AssistantConversationsState conversations,
    AssistantSessionState sessionState,
    ConversationView? active,
    ConversationRuntime runtime,
    AgentHostView host,
  ) {
    final Widget hostBanner = AssistantHostInterventionBanner(
      host: host,
      onRecover: _recoverHost,
      onRetry: _retryHostStart,
    );
    if (active == null) {
      final bool hostBusy = sessionState.hostRunBusy;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (host.state != AgentHostState.ready &&
              host.state != AgentHostState.idle ||
              _emptyError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  hostBanner,
                  if (_emptyError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: TeaBanner(
                        key: const Key('assistant-empty-error'),
                        title: '无法开始对话',
                        message: _emptyError!,
                        tone: TeaBannerTone.danger,
                        icon: Icons.error_outline,
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: _buildEmptyState(context, host, hostBusy),
          ),
        ],
      );
    }
    final String conversationRef = active.conversationRef;
    final List<AgentAnomaly> anomalies = sessionState
        .anomaliesForConversation(conversationRef);
    final bool hostBannerVisible =
        host.state != AgentHostState.ready && host.state != AgentHostState.idle;
    final String? hydrateError = runtime.hydrateError;
    final bool hasBanners =
        hostBannerVisible || hydrateError != null || anomalies.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (hasBanners)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (hostBannerVisible) hostBanner,
                if (hydrateError != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: AssistantHydrateErrorBanner(
                      message: hydrateError,
                      onRetry: () => ref
                          .read(assistantSessionProvider.notifier)
                          .hydrate(conversationRef),
                    ),
                  ),
                AssistantAnomalyBanners(
                  anomalies: anomalies,
                  onDismiss: (String id) =>
                      ref.read(assistantSessionProvider.notifier).dismissAnomaly(id),
                ),
              ],
            ),
          ),
        Expanded(
          child: AssistantChatMessageList(
            messages: runtime.messages,
            runtimeStatus: runtime.status,
          ),
        ),
        _buildComposer(
          context,
          conversations,
          sessionState,
          active,
          runtime,
        ),
      ],
    );
  }

  Widget _buildEmptyState(
    BuildContext context,
    AgentHostView host,
    bool hostBusy,
  ) {
    final TeaThemeExtension tea = context.tea;
    final String message;
    if (host.state == AgentHostState.starting) {
      message = 'Agent 服务正在启动，请稍候…';
    } else if (host.state == AgentHostState.interrupted) {
      message = agentHostInterruptedEmptyText;
    } else if (host.state == AgentHostState.unavailable) {
      message = agentHostUnavailableEmptyText;
    } else if (host.state == AgentHostState.error) {
      message = agentHostErrorEmptyText;
    } else {
      message = agentNoConversationText;
    }
    final bool canCreate =
        host.state == AgentHostState.ready || host.state == AgentHostState.idle;
    return Center(
      key: const Key('assistant-empty'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: tea.statusSoft,
                borderRadius: BorderRadius.circular(tea.radiusCard),
                border: Border.all(color: tea.border),
              ),
              child: Icon(Icons.chat_bubble_outline, size: 20, color: tea.status),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                message,
                key: const Key('assistant-empty-message'),
                textAlign: TextAlign.center,
                style: teaTextStyle(
                  context,
                  fontSize: 12.5,
                  color: tea.textSecondary,
                  height: 1.55,
                ),
              ),
            ),
            if (canCreate) ...<Widget>[
              const SizedBox(height: 12),
              TeaButton(
                key: const Key('assistant-empty-new'),
                label: '新建对话',
                icon: Icons.add,
                variant: TeaButtonVariant.primary,
                size: TeaButtonSize.small,
                loading: _creating,
                onPressed: hostBusy || _creating
                    ? null
                    : () => unawaited(_createNew()),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildComposer(
    BuildContext context,
    AssistantConversationsState conversations,
    AssistantSessionState sessionState,
    ConversationView active,
    ConversationRuntime runtime,
  ) {
    final String conversationRef = active.conversationRef;
    final bool anyRuntimeBusy =
        sessionState.hostSendInFlight != null ||
        sessionState.runtimes.values.any(
          (ConversationRuntime item) =>
              item.activeRunId != null ||
              item.status == AgentRuntimeStatus.opening ||
              item.status == AgentRuntimeStatus.streaming ||
              item.status == AgentRuntimeStatus.unknown,
        );
    final bool busy =
        runtime.status == AgentRuntimeStatus.opening ||
        runtime.status == AgentRuntimeStatus.streaming ||
        runtime.status == AgentRuntimeStatus.unknown ||
        runtime.activeRunId != null ||
        sessionState.hostSendInFlight != null;
    final bool showStop =
        runtime.activeRunId != null ||
        runtime.status == AgentRuntimeStatus.streaming ||
        runtime.status == AgentRuntimeStatus.unknown;
    final bool canStop =
        runtime.activeRunId != null && runtime.stoppingRunId == null;
    final bool stopping = runtime.stoppingRunId != null;
    final AssistantSessionNotifier session = ref.read(
      assistantSessionProvider.notifier,
    );
    final AssistantConversationsNotifier conversationsNotifier = ref.read(
      assistantConversationsProvider.notifier,
    );
    return AssistantComposer(
      key: ValueKey<String>('composer-$conversationRef'),
      conversationRef: conversationRef,
      draftText: conversations.assistantDraftText(conversationRef),
      enabled: true,
      busy: busy,
      showStop: showStop,
      canStop: canStop,
      stopping: stopping,
      externalError: runtime.error,
      onSend: (String text) => session.send(conversationRef, text),
      onStop: () => session.stop(conversationRef),
      onSaveDraft: (String ref, String text) =>
          conversationsNotifier.saveAssistantDraft(ref, text),
      onTouchActivity: (String ref) =>
          conversationsNotifier.touchActivity(ref),
      permissionPicker: AssistantPermissionPicker(
        key: ValueKey<String>('permission-$conversationRef'),
        permission: sessionState.permissionOf(conversationRef),
        locked: anyRuntimeBusy,
        lockReason: agentPermissionBusyMessage,
        onSelect: (AgentPermission permission) =>
            session.setPermission(conversationRef, permission),
      ),
    );
  }
}

class _UnsupportedPlatformView extends StatelessWidget {
  const _UnsupportedPlatformView({this.platformLabel});

  final String? platformLabel;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final String? label = platformLabel;
    return Center(
      key: const Key('assistant-unsupported'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: tea.surfaceRaised,
                  borderRadius: BorderRadius.circular(tea.radiusCard),
                  border: Border.all(color: tea.border),
                ),
                child: Icon(
                  Icons.desktop_access_disabled_outlined,
                  size: 24,
                  color: tea.textTertiary,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                agentHostUnsupportedTitle,
                textAlign: TextAlign.center,
                style: teaTextStyle(
                  context,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: tea.text,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                agentHostUnsupportedMessage,
                key: const Key('assistant-unsupported-message'),
                textAlign: TextAlign.center,
                style: teaTextStyle(
                  context,
                  fontSize: 12.5,
                  color: tea.textSecondary,
                  height: 1.6,
                ),
              ),
              if (label != null && label.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  '当前平台：$label',
                  textAlign: TextAlign.center,
                  style: teaTextStyle(
                    context,
                    fontSize: 11,
                    color: tea.textTertiary,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
