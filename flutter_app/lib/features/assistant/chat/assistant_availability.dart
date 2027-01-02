import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/contracts/platform_capabilities.dart';
import 'package:teacell_ai_media_manager/core/state/platform_capabilities_provider.dart';

/// 本机 Agent Host 的可用性：只消费后端平台能力，不自行探测操作系统。
enum AgentHostAvailability { available, unsupported, loading }

final Provider<AgentHostAvailability> agentHostAvailabilityProvider =
    Provider<AgentHostAvailability>((Ref ref) {
      final AsyncValue<PlatformCapabilities> capabilities = ref.watch(
        platformCapabilitiesProvider,
      );
      return capabilities.when(
        data: (PlatformCapabilities value) => value.agentHost
            ? AgentHostAvailability.available
            : AgentHostAvailability.unsupported,
        loading: () => AgentHostAvailability.loading,
        // 能力未知时按不支持处理：不向不可确认的环境发送 Agent Host 命令。
        error: (Object error, StackTrace stackTrace) =>
            AgentHostAvailability.unsupported,
      );
    });

/// `AGENT_HOST_STARTING` 重试间隔（20 次）；测试可 override 为 [Duration.zero]。
final Provider<Duration> assistantRetryDelayProvider =
    Provider<Duration>((Ref ref) => const Duration(milliseconds: 300));
