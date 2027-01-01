import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';

import 'super_search_models.dart';

@immutable
class SuperSearchTagFacet {
  const SuperSearchTagFacet({
    required this.key,
    required this.displayName,
    this.sortOrder = 0,
    this.isSystem = false,
    this.status = 'active',
  });

  factory SuperSearchTagFacet.fromJson(Map<String, Object?> map) {
    return SuperSearchTagFacet(
      key: superSearchString(map, 'key'),
      displayName: superSearchString(map, 'displayName', fallback: ''),
      sortOrder: superSearchInt(map, 'sortOrder'),
      isSystem: superSearchBool(map, 'isSystem'),
      status: superSearchString(map, 'status', fallback: 'active'),
    );
  }

  final String key;
  final String displayName;
  final int sortOrder;
  final bool isSystem;
  final String status;

  String get label => displayName.trim().isEmpty ? key : displayName;
}

@immutable
class SuperSearchTag {
  const SuperSearchTag({
    required this.id,
    required this.name,
    required this.facetKey,
    this.parentId,
    this.path = '',
    this.aliases = const <String>[],
  });

  factory SuperSearchTag.fromJson(Map<String, Object?> map) {
    final Object? rawAliases = map['aliases'];
    return SuperSearchTag(
      id: superSearchInt(map, 'id', fallback: -1),
      name: superSearchString(map, 'name'),
      facetKey: superSearchString(map, 'facetKey'),
      parentId: superSearchNullableInt(map, 'parentId'),
      path: superSearchString(map, 'path'),
      aliases: rawAliases is List
          ? rawAliases.whereType<String>().toList(growable: false)
          : const <String>[],
    );
  }

  final int id;
  final String name;
  final String facetKey;
  final int? parentId;
  final String path;
  final List<String> aliases;
}

/// 超级搜索与后端之间的唯一数据入口（widget 不直接碰 BridgeClient）。
///
/// 所有方法把 camelCase 参数与 JSON→模型解析收在一处；错误由生产实现映射为
/// [TeaAppError]（保留后端 code），调用方按 `TeaAppError.code` 判别语义。
abstract interface class SuperSearchGateway {
  Future<PlanAssetPageModel> listAssetsByPlan(
    Map<String, Object?> plan, {
    required int offset,
    required int limit,
  });

  Future<PlanIdsResultModel> listAssetIdsByPlan(Map<String, Object?> plan);

  Future<PlanDiagnosticsModel> diagnoseSearchPlan(
    Map<String, Object?> plan,
    int planRevision,
  );

  Future<AiSearchParseResultModel> aiParseSearchQuery(
    String text, {
    required String requestId,
  });

  Future<void> cancelAiSearch(String requestId);

  /// 空条件（C-16）等价全库浏览：走普通 `listAssets` 默认全库筛选。
  Future<PlanAssetPageModel> listAllAssets({
    required int offset,
    required int limit,
  });

  Future<List<SuperSearchTagFacet>> listTagFacets();

  /// 展开标签树为扁平列表（供条件编辑器与标签名解析使用）。
  Future<List<SuperSearchTag>> listTags();
}

/// 生产实现：只调用 `search` / `assets` / `tags` 三个 bridge 域适配器。
class BridgeSuperSearchGateway implements SuperSearchGateway {
  BridgeSuperSearchGateway({
    required SearchBridge search,
    required AssetsBridge assets,
    required TagsBridge tags,
  }) : _search = search,
       _assets = assets,
       _tags = tags;

  factory BridgeSuperSearchGateway.fromApi(BridgeClientApi api) {
    if (api is BridgeClientAdapter) {
      return BridgeSuperSearchGateway(
        search: api.client.searchBridge,
        assets: api.client.assetsBridge,
        tags: api.client.tagsBridge,
      );
    }
    throw StateError(
      'superSearchGatewayProvider 需要 BridgeClientAdapter（真实 BridgeClient）；'
      '测试请覆盖 superSearchGatewayProvider 注入 FakeSuperSearchGateway。',
    );
  }

  final SearchBridge _search;
  final AssetsBridge _assets;
  final TagsBridge _tags;

  @override
  Future<PlanAssetPageModel> listAssetsByPlan(
    Map<String, Object?> plan, {
    required int offset,
    required int limit,
  }) {
    return teaGuard<PlanAssetPageModel>(() async {
      final Object? raw = await _search.listAssetsByPlan(<String, Object?>{
        'plan': plan,
        'offset': offset,
        'limit': limit,
      });
      return PlanAssetPageModel.fromJson(raw);
    }, operation: 'super-search.listAssetsByPlan');
  }

  @override
  Future<PlanIdsResultModel> listAssetIdsByPlan(Map<String, Object?> plan) {
    return teaGuard<PlanIdsResultModel>(() async {
      final Object? raw = await _search.listAssetIdsByPlan(<String, Object?>{
        'plan': plan,
      });
      return PlanIdsResultModel.fromJson(raw);
    }, operation: 'super-search.listAssetIdsByPlan');
  }

  @override
  Future<PlanDiagnosticsModel> diagnoseSearchPlan(
    Map<String, Object?> plan,
    int planRevision,
  ) {
    return teaGuard<PlanDiagnosticsModel>(() async {
      final Object? raw = await _search.diagnoseSearchPlanCmd(<String, Object?>{
        'plan': plan,
        'planRevision': planRevision,
      });
      return PlanDiagnosticsModel.fromJson(raw);
    }, operation: 'super-search.diagnoseSearchPlan');
  }

  @override
  Future<AiSearchParseResultModel> aiParseSearchQuery(
    String text, {
    required String requestId,
  }) {
    return teaGuard<AiSearchParseResultModel>(() async {
      final Object? raw = await _search.aiParseSearchQuery(<String, Object?>{
        'text': text,
        'requestId': requestId,
      });
      return AiSearchParseResultModel.fromJson(raw);
    }, operation: 'super-search.aiParseSearchQuery');
  }

  @override
  Future<void> cancelAiSearch(String requestId) {
    return teaGuard<void>(() async {
      await _search.cancelAiSearch(<String, Object?>{'requestId': requestId});
    }, operation: 'super-search.cancelAiSearch');
  }

  @override
  Future<PlanAssetPageModel> listAllAssets({
    required int offset,
    required int limit,
  }) {
    return teaGuard<PlanAssetPageModel>(() async {
      final Object? raw = await _assets.listAssets(<String, Object?>{
        'filter': <String, Object?>{
          'assetType': 'all',
          'untaggedOnly': false,
          'facetFilters': const <Object?>[],
          'excludeTagIds': const <Object?>[],
          'metadataFilters': const <Object?>[],
          'sortBy': 'created_at',
          'sortDir': 'desc',
          'trashOnly': false,
          'offset': offset,
          'limit': limit,
        },
      });
      final Map<String, Object?> map = superSearchMap(
        raw,
        what: 'assets.listAssets',
      );
      final List<SuperSearchAsset> items = superSearchList(
        map['items'] ?? const <Object?>[],
        what: 'assets.listAssets.items',
      ).map(SuperSearchAsset.fromJson).toList(growable: false);
      final List<Object?> rawWarnings = map['warnings'] is List
          ? map['warnings']! as List<Object?>
          : const <Object?>[];
      return PlanAssetPageModel(
        items: items,
        total: superSearchInt(map, 'total', fallback: items.length),
        hasMore: superSearchBool(map, 'hasMore'),
        warnings: rawWarnings
            .map((Object? item) => SearchWarningModel.fromJson(item))
            .toList(growable: false),
      );
    }, operation: 'super-search.listAllAssets');
  }

  @override
  Future<List<SuperSearchTagFacet>> listTagFacets() {
    return teaGuard<List<SuperSearchTagFacet>>(() async {
      final Object? raw = await _tags.listTagFacets();
      if (raw is! List) return const <SuperSearchTagFacet>[];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(
            (Map<Object?, Object?> item) =>
                SuperSearchTagFacet.fromJson(superSearchMap(item)),
          )
          .toList(growable: false);
    }, operation: 'super-search.listTagFacets');
  }

  @override
  Future<List<SuperSearchTag>> listTags() {
    return teaGuard<List<SuperSearchTag>>(() async {
      final Object? raw = await _tags.listTags();
      final List<SuperSearchTag> out = <SuperSearchTag>[];
      void visit(Object? node) {
        if (node is! Map) return;
        final Map<String, Object?> map = superSearchMap(node);
        final Object? tagRaw = map['tag'];
        if (tagRaw is Map) {
          final SuperSearchTag tag = SuperSearchTag.fromJson(
            superSearchMap(tagRaw),
          );
          if (tag.id >= 0) out.add(tag);
        }
        final Object? children = map['children'];
        if (children is List) {
          for (final Object? child in children) {
            visit(child);
          }
        }
      }

      if (raw is List) {
        for (final Object? node in raw) {
          visit(node);
        }
      }
      return List<SuperSearchTag>.unmodifiable(out);
    }, operation: 'super-search.listTags');
  }
}

/// 非真实 BridgeClient 环境下的安全占位：每个调用抛 `invalidResponse`，
/// 由控制器捕获为可展示的错误状态，而不是在 Provider 构造期崩溃。
class UnavailableSuperSearchGateway implements SuperSearchGateway {
  const UnavailableSuperSearchGateway();

  Never _fail() {
    throw const BridgeFailure(
      code: TeaErrorCodes.invalidResponse,
      message: '超级搜索桥接不可用（当前未注入真实 BridgeClient）',
    );
  }

  @override
  Future<PlanAssetPageModel> listAssetsByPlan(
    Map<String, Object?> plan, {
    required int offset,
    required int limit,
  }) async => _fail();

  @override
  Future<PlanIdsResultModel> listAssetIdsByPlan(
    Map<String, Object?> plan,
  ) async => _fail();

  @override
  Future<PlanDiagnosticsModel> diagnoseSearchPlan(
    Map<String, Object?> plan,
    int planRevision,
  ) async => _fail();

  @override
  Future<AiSearchParseResultModel> aiParseSearchQuery(
    String text, {
    required String requestId,
  }) async => _fail();

  @override
  Future<void> cancelAiSearch(String requestId) async => _fail();

  @override
  Future<PlanAssetPageModel> listAllAssets({
    required int offset,
    required int limit,
  }) async => _fail();

  @override
  Future<List<SuperSearchTagFacet>> listTagFacets() async => _fail();

  @override
  Future<List<SuperSearchTag>> listTags() async => _fail();
}

/// 生产从注入的 [bridgeClientProvider] 解析真实桥；不可用时回退为安全占位。
final Provider<SuperSearchGateway> superSearchGatewayProvider =
    Provider<SuperSearchGateway>((Ref ref) {
      final BridgeClientApi api = ref.watch(bridgeClientProvider);
      if (api is BridgeClientAdapter) {
        return BridgeSuperSearchGateway.fromApi(api);
      }
      return const UnavailableSuperSearchGateway();
    });
