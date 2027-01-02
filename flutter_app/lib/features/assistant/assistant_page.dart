import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/contracts/platform_capabilities.dart';
import 'package:teacell_ai_media_manager/core/state/platform_capabilities_provider.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'chat/assistant_models.dart';
import 'chat/assistant_providers.dart';
import 'chat/widgets/assistant_shell.dart';

/// 供外层 `app_shell` / W3-B 右栏复用的助手共享契约。
///
/// 右栏面板通过 [assistantSessionContractProvider] /
/// [assistantRightPanelSlotContextProvider] 与助手共享会话状态与动作，
/// 不持有独立副本；[AssistantPage.rightPanelBuilder] 接收
/// [AssistantRightPanelSlotContext] 渲染右栏内容。
export 'chat/assistant_providers.dart'
    show
        AssistantConversationsNotifier,
        AssistantConversationsState,
        AssistantGateway,
        AssistantRightPanelBuilder,
        AssistantRightPanelSlotContext,
        AssistantSessionContract,
        AssistantSessionState,
        AgentHostAvailability,
        agentHostAvailabilityProvider,
        assistantActiveConversationProvider,
        assistantActiveConversationRefProvider,
        assistantConversationsProvider,
        assistantGatewayProvider,
        assistantRetryDelayProvider,
        assistantRightPanelSlotContextProvider,
        assistantSessionContractProvider,
        assistantSessionProvider;

/// B3a W3-A 助手页：Codex 左/中栏、流式 Markdown、精确停止门、权限选择、
/// 会话恢复，并在最右侧预留 [AssistantRightPanelSlot] 给 W3-B 工作台。
///
/// 平台能力默认读 `platformCapabilitiesProvider`；若外层已持有
/// [PlatformCapabilities]（`app_shell` 传入），可直接传 [capabilities]，页面
/// 不再重复 watch。非 Windows（`agentHost=false`）显式禁用 Agent Host 并给出
/// 清晰说明，不调用任何 Agent Host 命令。
class AssistantPage extends ConsumerWidget {
  const AssistantPage({super.key, this.capabilities, this.rightPanelBuilder});

  final PlatformCapabilities? capabilities;
  final AssistantRightPanelBuilder? rightPanelBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final PlatformCapabilities? provided = capabilities;
    if (provided != null) {
      return AssistantShell(
        agentHostAvailable: provided.agentHost,
        platformLabel: provided.osLabel,
        rightPanelBuilder: rightPanelBuilder,
      );
    }
    final AsyncValue<PlatformCapabilities> capabilitiesAsync = ref.watch(
      platformCapabilitiesProvider,
    );
    return capabilitiesAsync.when(
      data: (PlatformCapabilities value) => AssistantShell(
        agentHostAvailable: value.agentHost,
        platformLabel: value.osLabel,
        rightPanelBuilder: rightPanelBuilder,
      ),
      loading: () => const _AssistantPageLoading(),
      error: (Object error, StackTrace stackTrace) =>
          _AssistantPageCapabilitiesError(error: error),
    );
  }
}

class _AssistantPageLoading extends StatelessWidget {
  const _AssistantPageLoading();

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Scaffold(
      key: const Key('assistant-page-loading'),
      backgroundColor: tea.bg,
      body: Center(
        child: Text(
          '正在检查平台能力…',
          style: teaTextStyle(
            context,
            fontSize: 12.5,
            color: tea.textSecondary,
          ),
        ),
      ),
    );
  }
}

class _AssistantPageCapabilitiesError extends StatelessWidget {
  const _AssistantPageCapabilitiesError({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Scaffold(
      key: const Key('assistant-page-error'),
      backgroundColor: tea.bg,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: TeaBanner(
              title: '平台能力读取失败',
              message: '无法确认本机助手能力：${assistantErrorMessage(error)}',
              tone: TeaBannerTone.danger,
              icon: Icons.error_outline,
            ),
          ),
        ),
      ),
    );
  }
}
