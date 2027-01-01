import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';

import 'trash_models.dart';

/// 回收站与删除功能使用的桥接域集合。
///
/// 生产实现经 [trashGatewayProvider] 复用 F2 `BridgeClient` 的 `selections`
/// 与 `assets` 域适配器；测试覆盖 [trashGatewayProvider] 注入 fake。
abstract interface class TrashGateway {
  Future<List<TrashEntry>> listTrash();

  Future<List<TrashEntry>> trashRetention(List<int> ids);

  Future<RestoreReport> restoreAssets(List<int> assetIds);

  Future<EmptyReport> emptyTrash(List<int> assetIds);

  Future<DeleteResult> deleteAssets(List<int> ids, DeleteStrategy strategy);
}

/// 生产实现：只调用 `selections` / `assets` 域 bridge adapter。
class BridgeTrashGateway implements TrashGateway {
  BridgeTrashGateway(this._client);

  final BridgeClient _client;

  @override
  Future<List<TrashEntry>> listTrash() async {
    final Object? raw = await _client.selectionsBridge.listTrash();
    return _entryList(raw, 'listTrash');
  }

  @override
  Future<List<TrashEntry>> trashRetention(List<int> ids) async {
    final Object? raw = await _client.selectionsBridge.trashRetention(
      <String, Object?>{'ids': ids},
    );
    return _entryList(raw, 'trashRetention');
  }

  @override
  Future<RestoreReport> restoreAssets(List<int> assetIds) async {
    final Object? raw = await _client.selectionsBridge.restoreAssets(
      <String, Object?>{'assetIds': assetIds},
    );
    return RestoreReport.fromJson(raw);
  }

  @override
  Future<EmptyReport> emptyTrash(List<int> assetIds) async {
    final Object? raw = await _client.selectionsBridge.emptyTrash(
      <String, Object?>{'assetIds': assetIds},
    );
    return EmptyReport.fromJson(raw);
  }

  @override
  Future<DeleteResult> deleteAssets(List<int> ids, DeleteStrategy strategy) async {
    final Object? raw = await _client.assetsBridge.deleteAssets(
      <String, Object?>{
        'ids': ids,
        'strategy': strategy.wireValue,
      },
    );
    return DeleteResult.fromJson(raw);
  }
}

List<TrashEntry> _entryList(Object? raw, String command) {
  if (raw is List) {
    return List<TrashEntry>.unmodifiable(raw.map(TrashEntry.fromJson));
  }
  throw BridgeFailure(
    code: TeaErrorCodes.invalidResponse,
    message: '$command 返回了非数组结果: $raw',
  );
}

/// 生产 gateway：从注入的 [BridgeClientApi] 解析 F2 适配器并复用其域实例。
final Provider<TrashGateway> trashGatewayProvider =
    Provider<TrashGateway>((Ref ref) {
      final BridgeClientApi api = ref.watch(bridgeClientProvider);
      if (api is BridgeClientAdapter) {
        return BridgeTrashGateway(api.client);
      }
      throw StateError(
        'trashGatewayProvider 需要 bridgeClientProvider 为 '
        'BridgeClientAdapter；测试请覆盖 trashGatewayProvider。',
      );
    });
