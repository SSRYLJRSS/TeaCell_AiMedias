import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/contracts/platform_capabilities.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_api.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart';
import 'package:teacell_ai_media_manager/core/state/request_id.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

/// Backend-declared platform capabilities (`PlatformCapabilities` DTO).
///
/// UI branches on the parsed [PlatformCapabilities] fields only; no
/// `Platform.isWindows/isMacOS/isLinux` probes are allowed in business code.
class PlatformCapabilitiesNotifier extends AsyncNotifier<PlatformCapabilities> {
  @override
  Future<PlatformCapabilities> build() async {
    final BridgeClientApi client = ref.watch(bridgeClientProvider);
    final String requestId = RequestId.next('platform-capabilities');
    final Stopwatch stopwatch = Stopwatch()..start();
    try {
      final Map<String, Object?> json = await client.getPlatformCapabilities();
      stopwatch.stop();
      return PlatformCapabilities.fromBridgeJson(
        Map<String, dynamic>.from(json),
      );
    } catch (error, stackTrace) {
      stopwatch.stop();
      throw TeaAppError.from(
        error,
        requestId: requestId,
        durationMs: stopwatch.elapsedMilliseconds,
        stackTrace: stackTrace,
      );
    }
  }

  /// Re-query the backend and replace the current value/error.
  Future<void> reload() async {
    ref.invalidateSelf();
    await future;
  }
}

final AsyncNotifierProvider<PlatformCapabilitiesNotifier, PlatformCapabilities>
platformCapabilitiesProvider =
    AsyncNotifierProvider<PlatformCapabilitiesNotifier, PlatformCapabilities>(
      PlatformCapabilitiesNotifier.new,
    );
