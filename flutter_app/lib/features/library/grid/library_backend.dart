import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';

import 'library_filter.dart';
import 'library_models.dart';

/// 素材库使用的桥接域集合。
///
/// Widget 不直接 import `frb_generated.dart`；它们经 Riverpod 读取
/// [libraryBackendProvider]，后者只调用 [AssetsBridge] / [TagsBridge] /
/// [SelectionsBridge] / [ImportBridge] 这些核心域适配器。
class LibraryBridges {
  LibraryBridges({
    required this.assets,
    required this.tags,
    required this.selections,
    required this.imports,
  });

  /// 从 F2 的 [BridgeClient] 复用同一组域适配器实例。
  factory LibraryBridges.fromClient(BridgeClient client) {
    return LibraryBridges(
      assets: client.assetsBridge,
      tags: client.tagsBridge,
      selections: client.selectionsBridge,
      imports: client.importBridge,
    );
  }

  final AssetsBridge assets;
  final TagsBridge tags;
  final SelectionsBridge selections;
  final ImportBridge imports;
}

/// 生产实现从核心 [bridgeClientProvider] 解析 [BridgeClientAdapter] 并复用其
/// 域实例；测试通过覆盖 [libraryBackendProvider] 或 [libraryBridgesProvider]
/// 注入替身。
final Provider<LibraryBridges> libraryBridgesProvider =
    Provider<LibraryBridges>((Ref ref) {
      final BridgeClientApi api = ref.watch(bridgeClientProvider);
      if (api is BridgeClientAdapter) {
        return LibraryBridges.fromClient(api.client);
      }
      throw StateError(
        'libraryBridgesProvider 需要 bridgeClientProvider 为 '
        'BridgeClientAdapter；测试请覆盖 libraryBackendProvider。',
      );
    });

final Provider<LibraryBackend> libraryBackendProvider =
    Provider<LibraryBackend>((Ref ref) {
      return BridgeLibraryBackend.fromBridges(
        ref.watch(libraryBridgesProvider),
      );
    });

/// 素材库领域仓库抽象：Widget 与控制器只依赖该接口；测试注入内存替身，
/// 生产由 [BridgeLibraryBackend] 调用核心域适配器。
///
/// 所有失败保持 `BridgeFailure.code` 不变（由调用方转成 `TeaAppError`）。
abstract interface class LibraryBackend {
  Future<LibraryAssetPage> listAssets(
    LibraryFilter filter, {
    required int offset,
    required int limit,
  });

  Future<List<int>> listAssetIds(LibraryFilter filter);

  Future<List<LibraryTagNode>> listTags();

  Future<List<LibraryTagFacet>> listTagFacets();

  Future<void> assignTags({
    required List<int> assetIds,
    required List<int> tagIds,
  });

  Future<void> removeTags({
    required List<int> assetIds,
    required List<int> tagIds,
  });

  Future<LibraryTag> createCanonicalTag({
    required String name,
    required String facetKey,
    int? parentId,
  });

  Future<int> setRating({required List<int> ids, required int rating});

  Future<int> setFavorite({required List<int> ids, required bool favorite});

  Future<String?> getThumbnail({
    required int assetId,
    String kind = 'hd',
    int? size,
  });

  Future<List<String>> getAssetUrls(List<int> ids);

  Future<void> revealInFolder(String path);

  Future<void> openFileExternal(String path);

  Future<LibraryDirectoryGrant?> pickExportDirectory();

  Future<LibraryExportTask> exportLocalFiles({
    required List<int> assetIds,
    required String directoryRef,
    required String layout,
  });

  Future<LibraryExportReport> exportReport(int taskId);

  Future<String> exportCsvManifest({
    required List<int> assetIds,
    required String directoryRef,
  });

  Future<List<LibraryMoveTarget>> listMoveTargets();

  Future<LibraryMoveReport> moveAssets({
    required List<int> assetIds,
    required String collectionRef,
  });

  Future<int> undoTagBatch(int batchId);

  Future<List<LibraryTagOp>> recentTagOps({int limit = 100});
}

/// 生产实现：调用核心域适配器并把 JSON 结果解析为强类型模型。
///
/// 所有失败保持 `BridgeFailure.code` 不变（由调用方转成 `TeaAppError`）。
class BridgeLibraryBackend implements LibraryBackend {
  BridgeLibraryBackend({
    required AssetsBridge assets,
    required TagsBridge tags,
    required SelectionsBridge selections,
    required ImportBridge imports,
  }) : _assets = assets,
       _tags = tags,
       _selections = selections,
       _imports = imports;

  factory BridgeLibraryBackend.fromBridges(LibraryBridges bridges) {
    return BridgeLibraryBackend(
      assets: bridges.assets,
      tags: bridges.tags,
      selections: bridges.selections,
      imports: bridges.imports,
    );
  }

  final AssetsBridge _assets;
  final TagsBridge _tags;
  final SelectionsBridge _selections;
  final ImportBridge _imports;

  @override
  Future<LibraryAssetPage> listAssets(
    LibraryFilter filter, {
    required int offset,
    required int limit,
  }) async {
    final Object? raw = await _assets.listAssets(<String, Object?>{
      'filter': filter.toApiJson(offset: offset, limit: limit),
    });
    return LibraryAssetPage.fromJson(libraryMap(raw, what: 'listAssets'));
  }

  @override
  Future<List<int>> listAssetIds(LibraryFilter filter) async {
    final Object? raw = await _assets.listAssetIds(
      libraryFilterApiArgs(filter),
    );
    final List<Object?> list = libraryList(raw, what: 'listAssetIds');
    return List<int>.unmodifiable(
      list.map((Object? item) {
        if (item is num) return item.toInt();
        if (item is String) {
          final int? parsed = int.tryParse(item);
          if (parsed != null) return parsed;
        }
        throw BridgeFailure(
          code: TeaErrorCodes.invalidResponse,
          message: 'listAssetIds 返回了非整数 id: $item',
        );
      }),
    );
  }

  @override
  Future<List<LibraryTagNode>> listTags() async {
    final Object? raw = await _tags.listTags();
    final List<Object?> list = libraryList(raw, what: 'listTags');
    return List<LibraryTagNode>.unmodifiable(
      list.map(
        (Object? item) =>
            LibraryTagNode.fromJson(libraryMap(item, what: 'listTags.item')),
      ),
    );
  }

  @override
  Future<List<LibraryTagFacet>> listTagFacets() async {
    final Object? raw = await _tags.listTagFacets();
    final List<Object?> list = libraryList(raw, what: 'listTagFacets');
    return List<LibraryTagFacet>.unmodifiable(
      list.map(
        (Object? item) => LibraryTagFacet.fromJson(
          libraryMap(item, what: 'listTagFacets.item'),
        ),
      ),
    );
  }

  @override
  Future<void> assignTags({
    required List<int> assetIds,
    required List<int> tagIds,
  }) async {
    await _tags.assignTags(<String, Object?>{
      'assetIds': assetIds,
      'tagIds': tagIds,
    });
  }

  @override
  Future<void> removeTags({
    required List<int> assetIds,
    required List<int> tagIds,
  }) async {
    await _tags.removeTags(<String, Object?>{
      'assetIds': assetIds,
      'tagIds': tagIds,
    });
  }

  @override
  Future<LibraryTag> createCanonicalTag({
    required String name,
    required String facetKey,
    int? parentId,
  }) async {
    final Object? raw = await _tags.createCanonicalTag(<String, Object?>{
      'name': name,
      'facetKey': facetKey,
      'parentId': parentId,
    });
    return LibraryTag.fromJson(libraryMap(raw, what: 'createCanonicalTag'));
  }

  @override
  Future<int> setRating({required List<int> ids, required int rating}) async {
    final Object? raw = await _assets.setRating(<String, Object?>{
      'ids': ids,
      'rating': rating,
    });
    return raw is num ? raw.toInt() : 0;
  }

  @override
  Future<int> setFavorite({
    required List<int> ids,
    required bool favorite,
  }) async {
    final Object? raw = await _assets.setFavorite(<String, Object?>{
      'ids': ids,
      'favorite': favorite,
    });
    return raw is num ? raw.toInt() : 0;
  }

  @override
  Future<String?> getThumbnail({
    required int assetId,
    String kind = 'hd',
    int? size,
  }) async {
    final Object? raw = await _assets.getThumbnail(<String, Object?>{
      'assetId': assetId,
      'kind': kind,
      if (size != null) 'size': size,
    });
    if (raw == null) return null;
    if (raw is String) return raw;
    throw BridgeFailure(
      code: TeaErrorCodes.invalidResponse,
      message: 'getThumbnail 返回了非字符串结果: $raw',
    );
  }

  @override
  Future<List<String>> getAssetUrls(List<int> ids) async {
    final Object? raw = await _assets.getAssetUrls(<String, Object?>{
      'ids': ids,
    });
    final List<Object?> list = libraryList(raw, what: 'getAssetUrls');
    return List<String>.unmodifiable(list.whereType<String>());
  }

  @override
  Future<void> revealInFolder(String path) async {
    await _assets.revealInFolder(<String, Object?>{'path': path});
  }

  @override
  Future<void> openFileExternal(String path) async {
    await _imports.openFileExternal(<String, Object?>{'path': path});
  }

  @override
  Future<LibraryDirectoryGrant?> pickExportDirectory() async {
    final Object? raw = await _imports.pickDirectoryGrant(<String, Object?>{
      'purpose': 'export_destination',
      'remembered': false,
    });
    if (raw == null) return null;
    return LibraryDirectoryGrant.fromJson(
      libraryMap(raw, what: 'pickDirectoryGrant'),
    );
  }

  @override
  Future<LibraryExportTask> exportLocalFiles({
    required List<int> assetIds,
    required String directoryRef,
    required String layout,
  }) async {
    final Object? raw = await _selections.exportLocalFiles(<String, Object?>{
      'assetIds': assetIds,
      'directoryRef': directoryRef,
      'mode': 'copy',
      'layout': layout,
    });
    return LibraryExportTask.fromJson(
      libraryMap(raw, what: 'exportLocalFiles'),
    );
  }

  @override
  Future<LibraryExportReport> exportReport(int taskId) async {
    final Object? raw = await _selections.exportReport(<String, Object?>{
      'taskId': taskId,
    });
    return LibraryExportReport.fromJson(libraryMap(raw, what: 'exportReport'));
  }

  @override
  Future<String> exportCsvManifest({
    required List<int> assetIds,
    required String directoryRef,
  }) async {
    final Object? raw = await _selections.exportCsvManifest(<String, Object?>{
      'assetIds': assetIds,
      'directoryRef': directoryRef,
    });
    if (raw is String) return raw;
    throw BridgeFailure(
      code: TeaErrorCodes.invalidResponse,
      message: 'exportCsvManifest 返回了非字符串结果: $raw',
    );
  }

  @override
  Future<List<LibraryMoveTarget>> listMoveTargets() async {
    final Object? raw = await _selections.listMoveTargets();
    final List<Object?> list = libraryList(raw, what: 'listMoveTargets');
    return List<LibraryMoveTarget>.unmodifiable(
      list.map(
        (Object? item) => LibraryMoveTarget.fromJson(
          libraryMap(item, what: 'listMoveTargets.item'),
        ),
      ),
    );
  }

  @override
  Future<LibraryMoveReport> moveAssets({
    required List<int> assetIds,
    required String collectionRef,
  }) async {
    final Object? raw = await _selections.moveAssets(<String, Object?>{
      'assetIds': assetIds,
      'collectionRef': collectionRef,
    });
    return LibraryMoveReport.fromJson(libraryMap(raw, what: 'moveAssets'));
  }

  @override
  Future<int> undoTagBatch(int batchId) async {
    final Object? raw = await _tags.tagUndoBatch(<String, Object?>{
      'batchId': batchId,
    });
    return raw is num ? raw.toInt() : 0;
  }

  @override
  Future<List<LibraryTagOp>> recentTagOps({int limit = 100}) async {
    final Object? raw = await _tags.tagRecentOps(<String, Object?>{
      'limit': limit,
    });
    final List<Object?> list = libraryList(raw, what: 'tagRecentOps');
    return List<LibraryTagOp>.unmodifiable(
      list.map(
        (Object? item) =>
            LibraryTagOp.fromJson(libraryMap(item, what: 'tagRecentOps.item')),
      ),
    );
  }
}

/// 用 [TeaAppError.code] 给出面向用户的提示，不匹配本地化消息文本。
String libraryErrorHint(TeaAppError error) {
  switch (error.code) {
    case TeaErrorCodes.maintenanceActive:
      return '总仓正在维护，素材库暂时只读。';
    case TeaErrorCodes.grantRevoked:
      return '目录授权已失效，请重新选择目录。';
    case TeaErrorCodes.invalidResponse:
      return '后端返回了无法识别的数据。';
    case TeaErrorCodes.unsupported:
      return error.message.isEmpty ? '当前平台不支持该操作。' : error.message;
    case TeaErrorCodes.cancelled:
      return '操作已取消。';
    default:
      return error.message.isEmpty ? '操作失败（${error.code}）。' : error.message;
  }
}
