import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_api.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

/// Real [BridgeClientApi] backed by the F2 [BridgeClient].
///
/// This adapter is the only place the state layer touches the concrete bridge;
/// it never changes the bridge signatures or generated bindings.
class BridgeClientAdapter implements BridgeClientApi {
  BridgeClientAdapter(this.client);

  final BridgeClient client;

  @override
  Future<String> getDataDir() async {
    final Object? result = await client.settingsBridge.getDataDir();
    if (result is String && result.isNotEmpty) {
      return result;
    }
    throw BridgeFailure(
      code: TeaErrorCodes.invalidResponse,
      message: 'getDataDir 返回了非字符串或空路径: $result',
    );
  }

  @override
  Future<Map<String, Object?>> getPlatformCapabilities() async {
    final Object? result =
        await client.bootstrapBridge.getPlatformCapabilities();
    if (result is Map) {
      return <String, Object?>{
        for (final MapEntry<Object?, Object?> entry in result.entries)
          if (entry.key is String) entry.key as String: entry.value,
      };
    }
    throw const BridgeFailure(
      code: TeaErrorCodes.invalidResponse,
      message: 'getPlatformCapabilities 返回了非对象结果',
    );
  }

  @override
  Future<void> logFrontend(Map<String, Object?> args) async {
    await client.bootstrapBridge.logFrontend(args);
  }

  @override
  BridgeEventSubscription watchEvents({int? subscriptionId}) {
    return client.eventsBridge.watch(subscriptionId: subscriptionId);
  }

  @override
  List<String> get eventChannels => client.bootstrapInfo.eventChannels;

  @override
  Future<Object?> resetAppData(Map<String, Object?> args) {
    return client.settingsBridge.resetAppData(args);
  }

  @override
  Future<void> shutdown() => client.shutdown();
}
