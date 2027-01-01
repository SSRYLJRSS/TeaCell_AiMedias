import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';

import 'handoff_models.dart';

/// 交接功能使用的桥接域集合。
///
/// Widget 不直接调用 `BridgeClient` 或 `src/rust/**`；生产实现经
/// [handoffGatewayProvider] 复用 F2 `BridgeClient` 的 domain adapter，
/// 测试通过覆盖 [handoffGatewayProvider] 注入 fake。
abstract interface class HandoffGateway {
  Future<SelectionView> snapshotSelection({
    required String query,
    required List<int> assetIds,
    required int total,
  });

  Future<SelectionSummary> summarySelection(String selectionRef);

  Future<SelectionPage> pageSelection({
    required String selectionRef,
    required int offset,
    required int limit,
  });

  Future<String> createConversation(String title);

  Future<void> linkConversation({
    required String conversationRef,
    required String kind,
    required String reference,
  });
}

/// 生产实现：只调用 `selections` 与 `conversations` 域的 bridge adapter。
class BridgeHandoffGateway implements HandoffGateway {
  BridgeHandoffGateway(this._client);

  final BridgeClient _client;

  @override
  Future<SelectionView> snapshotSelection({
    required String query,
    required List<int> assetIds,
    required int total,
  }) async {
    final Object? raw = await _client.selectionsBridge.snapshotSelection(
      <String, Object?>{
        'query': query,
        'assetIds': assetIds,
        'total': total,
      },
    );
    return SelectionView.fromJson(raw);
  }

  @override
  Future<SelectionSummary> summarySelection(String selectionRef) async {
    final Object? raw = await _client.selectionsBridge.summarySelection(
      <String, Object?>{'selectionRef': selectionRef},
    );
    return SelectionSummary.fromJson(raw);
  }

  @override
  Future<SelectionPage> pageSelection({
    required String selectionRef,
    required int offset,
    required int limit,
  }) async {
    final Object? raw = await _client.selectionsBridge.pageSelection(
      <String, Object?>{
        'selectionRef': selectionRef,
        'offset': offset,
        'limit': limit,
      },
    );
    return SelectionPage.fromJson(raw);
  }

  @override
  Future<String> createConversation(String title) async {
    final Object? raw = await _client.conversationsBridge.createConversation(
      <String, Object?>{'title': title},
    );
    if (raw is String && raw.isNotEmpty) return raw;
    if (raw is Map) {
      final Object? ref = raw['conversationRef'];
      if (ref is String && ref.isNotEmpty) return ref;
    }
    throw BridgeFailure(
      code: TeaErrorCodes.invalidResponse,
      message: 'createConversation 返回了缺少 conversationRef 的结果: $raw',
    );
  }

  @override
  Future<void> linkConversation({
    required String conversationRef,
    required String kind,
    required String reference,
  }) async {
    await _client.conversationsBridge.linkConversation(<String, Object?>{
      'conversationRef': conversationRef,
      'kind': kind,
      'reference': reference,
    });
  }
}

/// 生产 gateway：从注入的 [BridgeClientApi] 解析 F2 适配器并复用其域实例。
final Provider<HandoffGateway> handoffGatewayProvider =
    Provider<HandoffGateway>((Ref ref) {
      final BridgeClientApi api = ref.watch(bridgeClientProvider);
      if (api is BridgeClientAdapter) {
        return BridgeHandoffGateway(api.client);
      }
      throw StateError(
        'handoffGatewayProvider 需要 bridgeClientProvider 为 '
        'BridgeClientAdapter；测试请覆盖 handoffGatewayProvider。',
      );
    });
