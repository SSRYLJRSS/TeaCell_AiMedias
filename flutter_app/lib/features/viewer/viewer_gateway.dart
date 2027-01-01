import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/bridge/bridge.dart';
import '../../core/state/state.dart';
import 'viewer_models.dart';

/// 查看器与后端之间的唯一数据入口（widget 不直接碰 BridgeClient）。
///
/// 业务方法把后端参数名（camelCase）与 JSON→模型解析收在一处；错误经
/// [teaGuard] 统一映射为 [TeaAppError]（保留后端 code/message）。
abstract interface class ViewerGateway {
  Future<ViewerAsset> getAsset(int id);

  Future<ViewerAssetPage> listAssets({int offset = 0, int limit = 200});

  /// 返回高清缩略图的本地路径（供 `Image.file` 直接读取）。
  Future<String> getHdThumbnailPath(int assetId, {int size = 1920});

  /// 生成/获取兼容视频代理；[variant] 由调用方按
  /// `PlatformCapabilities.preferredVideoProxy` 决定（`h264_mp4` / `vp8_webm`）。
  Future<ViewerVideoProxy> ensureVideoProxy(
    int assetId, {
    required String variant,
  });

  Future<void> cancelVideoProxy(int assetId, {required String variant});

  Future<int> setRating(List<int> ids, int rating);

  Future<int> setFavorite(List<int> ids, bool favorite);

  Future<void> assignTags(List<int> assetIds, List<int> tagIds);

  Future<void> removeTags(List<int> assetIds, List<int> tagIds);

  /// 展开标签树为扁平列表（供标签选择器搜索/分组）。
  Future<List<ViewerTag>> listTags();

  Future<List<ViewerTagFacet>> listTagFacets();

  Future<ViewerTag> createCanonicalTag({
    required String name,
    required String facetKey,
  });

  /// 重新读取当前素材的媒体属性与色板，返回刷新后的素材。
  Future<ViewerAsset> rescanMetadataAndPalette(int assetId);
}

/// 真实桥接实现：只在生产 Provider 中从 [BridgeClientAdapter] 解析。
class BridgeViewerGateway implements ViewerGateway {
  BridgeViewerGateway({required AssetsBridge assets, required TagsBridge tags})
    : _assets = assets,
      _tags = tags;

  /// 从 [BridgeClientApi] 构造；仅 [BridgeClientAdapter] 携带真实领域桥。
  factory BridgeViewerGateway.fromApi(BridgeClientApi api) {
    if (api is BridgeClientAdapter) {
      return BridgeViewerGateway(
        assets: api.client.assetsBridge,
        tags: api.client.tagsBridge,
      );
    }
    throw StateError(
      'viewerGatewayProvider 需要 BridgeClientAdapter（真实 BridgeClient）；'
      '测试请覆盖 viewerGatewayProvider 注入 FakeViewerGateway。',
    );
  }

  final AssetsBridge _assets;
  final TagsBridge _tags;

  Map<String, Object?> _map(Object? raw, String command) {
    return viewerJsonMap(raw, command);
  }

  @override
  Future<ViewerAsset> getAsset(int id) {
    return teaGuard<ViewerAsset>(() async {
      final Object? raw = await _assets.getAsset(<String, Object?>{'id': id});
      return ViewerAsset.fromJson(_map(raw, 'assets.getAsset'));
    }, operation: 'viewer.getAsset');
  }

  @override
  Future<ViewerAssetPage> listAssets({int offset = 0, int limit = 200}) {
    return teaGuard<ViewerAssetPage>(() async {
      final Object? raw = await _assets.listAssets(<String, Object?>{
        'filter': <String, Object?>{'offset': offset, 'limit': limit},
      });
      return ViewerAssetPage.fromJson(_map(raw, 'assets.listAssets'));
    }, operation: 'viewer.listAssets');
  }

  @override
  Future<String> getHdThumbnailPath(int assetId, {int size = 1920}) {
    return teaGuard<String>(() async {
      final Object? raw = await _assets.getThumbnail(<String, Object?>{
        'assetId': assetId,
        'kind': 'hd',
        'size': size,
      });
      if (raw is String && raw.isNotEmpty) return raw;
      throw const BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: 'get_thumbnail 未返回有效路径',
      );
    }, operation: 'viewer.getHdThumbnail');
  }

  @override
  Future<ViewerVideoProxy> ensureVideoProxy(
    int assetId, {
    required String variant,
  }) {
    return teaGuard<ViewerVideoProxy>(() async {
      final Object? raw = await _assets.ensureVideoProxy(<String, Object?>{
        'assetId': assetId,
        'variant': variant,
      });
      return ViewerVideoProxy.fromJson(_map(raw, 'assets.ensureVideoProxy'));
    }, operation: 'viewer.ensureVideoProxy');
  }

  @override
  Future<void> cancelVideoProxy(int assetId, {required String variant}) {
    return teaGuard<void>(() async {
      await _assets.cancelVideoProxy(<String, Object?>{
        'assetId': assetId,
        'variant': variant,
      });
    }, operation: 'viewer.cancelVideoProxy');
  }

  @override
  Future<int> setRating(List<int> ids, int rating) {
    return teaGuard<int>(() async {
      final Object? raw = await _assets.setRating(<String, Object?>{
        'ids': ids,
        'rating': rating,
      });
      return raw is num ? raw.toInt() : 0;
    }, operation: 'viewer.setRating');
  }

  @override
  Future<int> setFavorite(List<int> ids, bool favorite) {
    return teaGuard<int>(() async {
      final Object? raw = await _assets.setFavorite(<String, Object?>{
        'ids': ids,
        'favorite': favorite,
      });
      return raw is num ? raw.toInt() : 0;
    }, operation: 'viewer.setFavorite');
  }

  @override
  Future<void> assignTags(List<int> assetIds, List<int> tagIds) {
    return teaGuard<void>(() async {
      await _tags.assignTags(<String, Object?>{
        'assetIds': assetIds,
        'tagIds': tagIds,
      });
    }, operation: 'viewer.assignTags');
  }

  @override
  Future<void> removeTags(List<int> assetIds, List<int> tagIds) {
    return teaGuard<void>(() async {
      await _tags.removeTags(<String, Object?>{
        'assetIds': assetIds,
        'tagIds': tagIds,
      });
    }, operation: 'viewer.removeTags');
  }

  @override
  Future<List<ViewerTag>> listTags() {
    return teaGuard<List<ViewerTag>>(() async {
      final Object? raw = await _tags.listTags();
      final List<ViewerTag> out = <ViewerTag>[];
      void visit(Object? node) {
        if (node is! Map) return;
        final Map<String, Object?> map = viewerJsonMap(node, 'tags.listTags');
        final Object? tagRaw = map['tag'];
        if (tagRaw != null) {
          out.add(ViewerTag.fromJson(viewerJsonMap(tagRaw, 'tags.listTags.tag')));
        }
        final Object? children = map['children'];
        if (children is List) {
          children.forEach(visit);
        }
      }

      if (raw is List) raw.forEach(visit);
      return out;
    }, operation: 'viewer.listTags');
  }

  @override
  Future<List<ViewerTagFacet>> listTagFacets() {
    return teaGuard<List<ViewerTagFacet>>(() async {
      final Object? raw = await _tags.listTagFacets();
      if (raw is List) {
        return raw
            .whereType<Map<Object?, Object?>>()
            .map(
              (Map<Object?, Object?> item) => ViewerTagFacet.fromJson(
                viewerJsonMap(item, 'tags.listTagFacets'),
              ),
            )
            .toList(growable: false);
      }
      return const <ViewerTagFacet>[];
    }, operation: 'viewer.listTagFacets');
  }

  @override
  Future<ViewerTag> createCanonicalTag({
    required String name,
    required String facetKey,
  }) {
    return teaGuard<ViewerTag>(() async {
      final Object? raw = await _tags.createCanonicalTag(<String, Object?>{
        'name': name,
        'facetKey': facetKey,
        'parentId': null,
      });
      return ViewerTag.fromJson(_map(raw, 'tags.createCanonicalTag'));
    }, operation: 'viewer.createCanonicalTag');
  }

  @override
  Future<ViewerAsset> rescanMetadataAndPalette(int assetId) {
    return teaGuard<ViewerAsset>(() async {
      await _assets.rescanAssetMetadata(<String, Object?>{
        'ids': <int>[assetId],
        'scope': 'ids',
      });
      await _assets.rescanAssetPalette(<String, Object?>{
        'ids': <int>[assetId],
        'scope': 'ids',
      });
      final Object? raw = await _assets.getAsset(<String, Object?>{'id': assetId});
      return ViewerAsset.fromJson(_map(raw, 'assets.getAsset'));
    }, operation: 'viewer.rescanMetadata');
  }
}

/// 查看器网关 Provider：从注入的 [bridgeClientProvider] 解析真实桥。
final Provider<ViewerGateway> viewerGatewayProvider = Provider<ViewerGateway>((
  Ref ref,
) {
  final BridgeClientApi api = ref.watch(bridgeClientProvider);
  return BridgeViewerGateway.fromApi(api);
});
