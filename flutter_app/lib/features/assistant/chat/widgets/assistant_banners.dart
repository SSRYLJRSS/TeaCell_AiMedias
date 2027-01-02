import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import '../assistant_models.dart';

/// Host 生命周期横幅：interrupted 给「恢复 Agent 服务」，error 给「重试」，
/// starting / unavailable 只给提示；ready 时不渲染。
class AssistantHostInterventionBanner extends StatelessWidget {
  const AssistantHostInterventionBanner({
    super.key,
    required this.host,
    required this.onRecover,
    required this.onRetry,
  });

  final AgentHostView host;
  final Future<void> Function() onRecover;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    switch (host.state) {
      case AgentHostState.idle:
        return const SizedBox.shrink();
      case AgentHostState.ready:
        return const SizedBox.shrink();
      case AgentHostState.starting:
        return const TeaBanner(
          key: Key('assistant-host-banner'),
          title: '正在启动 Agent 服务',
          message: '首次启动或恢复需要一点时间，请稍候…',
          tone: TeaBannerTone.info,
          icon: Icons.hourglass_top_outlined,
        );
      case AgentHostState.interrupted:
        return TeaBanner(
          key: const Key('assistant-host-banner'),
          title: 'Agent 服务已中断',
          message: host.error ?? agentHostInterruptedEmptyText,
          tone: TeaBannerTone.status,
          icon: Icons.restart_alt,
          actionLabel: '恢复 Agent 服务',
          onAction: () => unawaited(onRecover()),
        );
      case AgentHostState.unavailable:
        return TeaBanner(
          key: const Key('assistant-host-banner'),
          title: 'Agent 不可用',
          message: host.error ?? agentHostUnavailableEmptyText,
          tone: TeaBannerTone.danger,
          icon: Icons.error_outline,
        );
      case AgentHostState.error:
        return TeaBanner(
          key: const Key('assistant-host-banner'),
          title: 'Agent 启动失败',
          message: host.error ?? agentHostErrorEmptyText,
          tone: TeaBannerTone.danger,
          icon: Icons.error_outline,
          actionLabel: '重试',
          onAction: () => unawaited(onRetry()),
        );
    }
  }
}

/// 重要异常横幅（HOST_INTERRUPTED / OUTCOME_UNKNOWN / 帧 error / 迟到帧）。
class AssistantAnomalyBanners extends StatelessWidget {
  const AssistantAnomalyBanners({
    super.key,
    required this.anomalies,
    required this.onDismiss,
  });

  final List<AgentAnomaly> anomalies;
  final void Function(String id) onDismiss;

  @override
  Widget build(BuildContext context) {
    if (anomalies.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final AgentAnomaly anomaly in anomalies)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: TeaBanner(
              key: Key('assistant-anomaly-${anomaly.id}'),
              title: _anomalyTitle(anomaly.code),
              message: anomaly.message,
              tone: anomaly.code == 'STALE_HOST_INSTANCE'
                  ? TeaBannerTone.info
                  : TeaBannerTone.danger,
              icon: anomaly.code == 'OUTCOME_UNKNOWN'
                  ? Icons.help_outline
                  : Icons.warning_amber_outlined,
              onDismiss: () => onDismiss(anomaly.id),
              dismissSemanticLabel: '关闭异常提示',
            ),
          ),
      ],
    );
  }

  String _anomalyTitle(String code) {
    switch (code) {
      case 'HOST_INTERRUPTED':
        return '回答已中断';
      case 'OUTCOME_UNKNOWN':
        return '发送结果未知';
      case 'STALE_HOST_INSTANCE':
        return '已忽略迟到的 Host 事件';
      default:
        return '本轮未能完成';
    }
  }
}

/// hydrate 失败提示：只提示部分内容读取失败，已有卡片与消息不清空；可重试。
class AssistantHydrateErrorBanner extends StatelessWidget {
  const AssistantHydrateErrorBanner({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return TeaBanner(
      key: const Key('assistant-hydrate-error'),
      title: '部分内容读取失败',
      message: message,
      tone: TeaBannerTone.danger,
      icon: Icons.sync_problem_outlined,
      actionLabel: '重试',
      onAction: () => unawaited(onRetry()),
    );
  }
}
