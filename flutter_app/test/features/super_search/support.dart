import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs_provider.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_controller.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_gateway.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_models.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_page.dart';
import 'package:teacell_ai_media_manager/features/super_search/super_search_plan.dart';

import '../../helpers/fake_bridge_client.dart';
import '../../helpers/pump_tea_app.dart';

PlatformCapabilities superSearchCaps({bool mac = false}) {
  return PlatformCapabilities.placeholder(
    platform: mac ? TargetPlatform.macOS : TargetPlatform.windows,
  );
}

UiPrefs superSearchPrefs({
  Map<String, Object?>? plan,
  List<String> recentFields = const <String>[],
}) {
  return UiPrefs.defaults()
      .withSuperSearchPlan(plan)
      .withSuperSearchRecentFields(recentFields);
}

/// 内存版 `UiPrefsNotifier`：不触盘、记录最新偏好，供持久化/恢复测试断言。
class InMemorySuperSearchPrefsNotifier extends UiPrefsNotifier {
  InMemorySuperSearchPrefsNotifier(UiPrefs initial)
    : latest = initial;

  UiPrefs latest;
  int planWrites = 0;
  int recentWrites = 0;
  List<Map<String, Object?>?> writtenPlans = <Map<String, Object?>?>[];
  List<List<String>> writtenRecent = <List<String>>[];

  @override
  Future<UiPrefsState> build() async {
    return UiPrefsState(
      // 模拟落盘：同一实例重新挂载（ProviderScope 重建 / 重启）时读回最新值。
      prefs: latest,
      filePath: '/in-memory/ui_prefs.json',
    );
  }

  Future<void> _put(UiPrefs next) async {
    latest = next;
    state = AsyncData<UiPrefsState>(
      UiPrefsState(prefs: next, filePath: '/in-memory/ui_prefs.json'),
    );
  }

  @override
  Future<void> setSuperSearchPlan(Map<String, Object?>? plan) async {
    planWrites += 1;
    writtenPlans.add(plan);
    await _put(state.requireValue.prefs.withSuperSearchPlan(plan));
  }

  @override
  Future<void> setSuperSearchRecentFields(List<String> fields) async {
    recentWrites += 1;
    writtenRecent.add(fields);
    await _put(state.requireValue.prefs.withSuperSearchRecentFields(fields));
  }

  @override
  Future<void> setManualWorkbenchRef(String? ref) async {
    await _put(state.requireValue.prefs.withManualWorkbenchRef(ref));
  }
}

/// 假网关目录里的一条素材：真实模型 + 评测用的标签/分面/元数据。
class FakeSuperItem {
  FakeSuperItem({
    required this.asset,
    Set<int>? tagIds,
    Set<String>? tagFacets,
    Map<String, Object?>? meta,
    Map<String, Object?>? fields,
  }) : tagIds = tagIds ?? <int>{},
       tagFacets = tagFacets ?? <String>{},
       meta = meta ?? <String, Object?>{},
       fields = fields ?? <String, Object?>{};

  final SuperSearchAsset asset;
  final Set<int> tagIds;
  final Set<String> tagFacets;
  final Map<String, Object?> meta;
  final Map<String, Object?> fields;
}

SuperSearchAsset buildSuperAsset(
  int id, {
  String? fileName,
  bool video = false,
  int rating = 0,
  bool favorite = false,
  int width = 1920,
  int height = 1080,
  int fileSize = 2000,
  int? durationMs,
}) {
  final String name = fileName ?? (video ? 'clip$id.mp4' : 'asset$id.jpg');
  return SuperSearchAsset(
    id: id,
    fileName: name,
    filePath: 'C:/fake_library/$name',
    fileExt: video ? 'mp4' : 'jpg',
    mimeType: video ? 'video/mp4' : 'image/jpeg',
    width: width,
    height: height,
    durationMs: video ? (durationMs ?? 65000) : null,
    fileSize: fileSize,
    rating: rating,
    favorite: favorite,
  );
}

FakeSuperItem superItem(
  int id, {
  String? fileName,
  bool video = false,
  int rating = 0,
  int width = 1920,
  int height = 1080,
  int fileSize = 2000,
  List<int> tags = const <int>[],
  List<String> facets = const <String>[],
  Map<String, Object?> meta = const <String, Object?>{},
  Map<String, Object?> fields = const <String, Object?>{},
}) {
  final SuperSearchAsset asset = buildSuperAsset(
    id,
    fileName: fileName,
    video: video,
    rating: rating,
    width: width,
    height: height,
    fileSize: fileSize,
  );
  return FakeSuperItem(
    asset: asset,
    tagIds: tags.toSet(),
    tagFacets: facets.toSet(),
    meta: <String, Object?>{
      'file_size': fileSize,
      'width': width,
      'height': height,
      'file_ext': video ? 'mp4' : 'jpg',
      'mime_type': video ? 'video/mp4' : 'image/jpeg',
      ...meta,
    },
    fields: <String, Object?>{
      'created_at': 1700000000000 + id,
      'taken_at': 1700000000000 + id,
      'modified_at': 1700000000000 + id,
      'name': asset.fileName,
      'size': fileSize,
      'rating': rating,
      'resolution': width * height,
      ...fields,
    },
  );
}

AiSearchParseResultModel aiResult({
  Map<String, Object?>? plan,
  Map<String, Object?>? expr,
  String sortBy = 'created_at',
  String sortDir = 'desc',
  String explanation = '',
  List<String> warnings = const <String>[],
  List<ResolvedTagModel> resolvedTags = const <ResolvedTagModel>[],
  String parseStatus = 'full',
}) {
  return AiSearchParseResultModel(
    intent: null,
    expr: expr,
    plan: plan,
    sortBy: sortBy,
    sortDir: sortDir,
    explanation: explanation,
    warnings: warnings,
    resolvedTags: resolvedTags,
    parseStatus: parseStatus,
  );
}

/// 以真实计划求值器驱动的假网关：
/// - 按 filter / should / mustNot 语义对目录做过滤、打分与排序；
/// - `diagnose` 逐叶计算 selfCount / countWithoutLeaf / delta，可用假数据证伪；
/// - AI 端可脚本化返回成功、部分、关键词、截断或各类错误，并可挂起以测取消。
class FakeSuperSearchGateway implements SuperSearchGateway {
  FakeSuperSearchGateway({
    List<FakeSuperItem> catalog = const <FakeSuperItem>[],
    List<SuperSearchTagFacet>? tagFacets,
    List<SuperSearchTag>? tags,
  }) : catalog = List<FakeSuperItem>.of(catalog),
       tagFacets = List<SuperSearchTagFacet>.of(tagFacets ?? const <SuperSearchTagFacet>[]),
       tags = List<SuperSearchTag>.of(tags ?? const <SuperSearchTag>[]);

  List<FakeSuperItem> catalog;
  List<SuperSearchTagFacet> tagFacets;
  List<SuperSearchTag> tags;
  List<SearchWarningModel> listWarnings = const <SearchWarningModel>[];
  List<SearchWarningModel> diagnoseWarnings = const <SearchWarningModel>[];
  bool includeDiagnosticsWarnings = true;
  int? idsCap;

  Object? listAllError;
  Object? listByPlanError;
  Object? diagnoseError;
  Object? listTagFacetsError;
  Object? listTagsError;
  Object? cancelError;
  Object? listIdsError;

  Future<PlanAssetPageModel> Function(
    Map<String, Object?> plan,
    int offset,
    int limit,
  )?
  onListAssetsByPlan;
  Future<PlanAssetPageModel> Function(int offset, int limit)? onListAllAssets;
  Future<PlanDiagnosticsModel> Function(
    Map<String, Object?> plan,
    int planRevision,
  )?
  onDiagnose;
  Future<AiSearchParseResultModel> Function(String text, String requestId)?
  onAiParse;
  Future<void> Function(String requestId)? onCancelAi;

  final List<({Map<String, Object?> plan, int offset, int limit})>
  listByPlanCalls = <({Map<String, Object?> plan, int offset, int limit})>[];
  final List<({int offset, int limit})> listAllCalls =
      <({int offset, int limit})>[];
  final List<({Map<String, Object?> plan, int planRevision})> diagnoseCalls =
      <({Map<String, Object?> plan, int planRevision})>[];
  final List<({String text, String requestId})> aiCalls =
      <({String text, String requestId})>[];
  final List<String> cancelCalls = <String>[];
  final List<Map<String, Object?>> idsPlanCalls =
      <Map<String, Object?>>[];
  int listTagFacetsCalls = 0;
  int listTagsCalls = 0;

  /// AI 响应脚本：模型结果、错误对象或返回它们的异步函数（按顺序消费）。
  final List<Object?> aiQueue = <Object?>[];

  Map<int, String> get tagNames => <int, String>{
    for (final SuperSearchTag tag in tags) tag.id: tag.name,
  };

  // ---------------------------------------------------------------------------
  // 计划求值
  // ---------------------------------------------------------------------------

  SuperSearchPlan _decodePlan(Map<String, Object?> raw) {
    final SuperSearchPlanDecodeResult result = SuperSearchPlan.decode(raw);
    return result.plan ?? SuperSearchPlan.initial();
  }

  bool _matchesPlan(SuperSearchPlan plan, FakeSuperItem item) {
    if (!_evalExpr(plan.filter, item)) return false;
    final Map<String, Object?>? mustNot = plan.mustNot;
    if (mustNot != null && _evalExpr(mustNot, item)) return false;
    return true;
  }

  bool _evalExpr(Map<String, Object?>? expr, FakeSuperItem item) {
    if (expr == null) return true;
    final Object? op = expr['op'];
    if (op == 'leaf') {
      final Object? cond = expr['cond'];
      if (cond is! Map) return true;
      return _evalLeaf(SuperSearchLeaf.fromJson(superSearchMap(cond)), item);
    }
    if (op == 'not') {
      final Object? child = expr['child'];
      if (child is! Map) return true;
      return !_evalExpr(superSearchMap(child), item);
    }
    final Object? children = expr['children'];
    if (children is! List) return true;
    if (op == 'or') {
      for (final Object? child in children) {
        if (child is Map && _evalExpr(superSearchMap(child), item)) {
          return true;
        }
      }
      return false;
    }
    for (final Object? child in children) {
      if (child is Map && !_evalExpr(superSearchMap(child), item)) {
        return false;
      }
    }
    return true;
  }

  bool _evalLeaf(SuperSearchLeaf leaf, FakeSuperItem item) {
    switch (leaf.type) {
      case 'tag':
        final Set<int> wanted = leaf.tagIds.toSet();
        final String? term = leaf.termQuery;
        final Map<int, String> names = tagNames;
        bool termHit = false;
        if (term != null) {
          final String needle = term.toLowerCase();
          for (final int id in item.tagIds) {
            final String name = (names[id] ?? '').toLowerCase();
            if (name.contains(needle)) {
              termHit = true;
              break;
            }
          }
        }
        final bool tagsHit = wanted.isNotEmpty &&
            (leaf.cond['mode'] == 'all'
                ? wanted.every(item.tagIds.contains)
                : wanted.any(item.tagIds.contains));
        if (wanted.isNotEmpty && term != null) return tagsHit && termHit;
        if (wanted.isNotEmpty) return tagsHit;
        return term != null && termHit;
      case 'excludeTag':
        return leaf.tagIds.any(item.tagIds.contains);
      case 'assetType':
        final Object? value = leaf.cond['value'];
        if (value == 'video') return item.asset.isVideo;
        if (value == 'image') return !item.asset.isVideo;
        return true;
      case 'untagged':
        return item.tagIds.isEmpty;
      case 'metadata':
        return _evalMetadata(leaf.metadataFilter, item);
      case 'search':
        final Object? value = leaf.cond['value'];
        if (value is! String || value.trim().isEmpty) return false;
        final String needle = value.toLowerCase();
        if (item.asset.fileName.toLowerCase().contains(needle)) return true;
        for (final Object? metaValue in item.meta.values) {
          if (metaValue is String &&
              metaValue.toLowerCase().contains(needle)) {
            return true;
          }
        }
        for (final int id in item.tagIds) {
          if ((tagNames[id] ?? '').toLowerCase().contains(needle)) return true;
        }
        return false;
      case 'facetHasAny':
        return item.tagFacets.contains(leaf.facetKey);
      case 'facetMissing':
        return !item.tagFacets.contains(leaf.facetKey);
      case 'facetNumber':
        final Object? raw = item.meta['facet:${leaf.facetKey}'];
        final num? value = raw is num ? raw : num.tryParse('$raw');
        final num? target = leaf.numericValue;
        if (value == null || target == null) return false;
        return _compareNumeric(value, target, leaf.cond['op'] as String? ?? 'eq', max: leaf.cond['maxValue']);
      default:
        return false;
    }
  }

  bool _evalMetadata(SuperSearchMetadataFilter? filter, FakeSuperItem item) {
    if (filter == null) return false;
    final Object? actual = item.meta[filter.key];
    if (actual == null) return false;
    switch (filter.op) {
      case 'eq':
        return _equalsValue(actual, filter.value);
      case 'in':
        final List<Object?> values = filter.values ?? const <Object?>[];
        return values.any((Object? v) => _equalsValue(actual, v));
      case 'contains':
        return '$actual'.toLowerCase().contains('${filter.value ?? ''}'.toLowerCase());
      case 'gt':
      case 'gte':
      case 'lt':
      case 'lte':
      case 'between':
        final num? a = _num(actual);
        if (a == null) return false;
        if (filter.op == 'between') {
          final num? lo = _num(filter.min);
          final num? hi = _num(filter.max);
          if (lo == null || hi == null) return false;
          return a >= lo && a <= hi;
        }
        final num? target = _num(filter.value);
        if (target == null) return false;
        return _compareNumeric(a, target, filter.op);
      default:
        return false;
    }
  }

  bool _equalsValue(Object? actual, Object? expected) {
    if (actual is num && expected is num) return actual == expected;
    return '$actual' == '$expected';
  }

  num? _num(Object? value) {
    if (value is num) return value;
    if (value is String) return num.tryParse(value);
    return null;
  }

  bool _compareNumeric(num a, num b, String op, {Object? max}) {
    switch (op) {
      case 'eq':
        return a == b;
      case 'gt':
        return a > b;
      case 'gte':
        return a >= b;
      case 'lt':
        return a < b;
      case 'lte':
        return a <= b;
      case 'between':
        final num? hi = _num(max);
        return hi != null && a >= b && a <= hi;
      default:
        return false;
    }
  }

  double _score(SuperSearchPlan plan, FakeSuperItem item) {
    double total = 0;
    for (final SuperSearchShouldClause clause in plan.should) {
      if (_evalLeaf(clause.leaf, item)) total += clause.weight;
    }
    return total;
  }

  Object? _fieldValue(FakeSuperItem item, String key) {
    return item.fields[key];
  }

  int _compareField(FakeSuperItem a, FakeSuperItem b, String key) {
    final Object? va = _fieldValue(a, key);
    final Object? vb = _fieldValue(b, key);
    if (va is num && vb is num) return va.compareTo(vb);
    if (va is String && vb is String) return va.compareTo(vb);
    return 0;
  }

  List<FakeSuperItem> matching(SuperSearchPlan plan) {
    final List<FakeSuperItem> out =
        catalog.where((FakeSuperItem item) => _matchesPlan(plan, item)).toList();
    final String dir = plan.sortDir;
    out.sort((FakeSuperItem a, FakeSuperItem b) {
      if (plan.should.isNotEmpty) {
        final int scoreCmp = _score(plan, b).compareTo(_score(plan, a));
        if (scoreCmp != 0) return scoreCmp;
      }
      final int fieldCmp = _compareField(a, b, plan.sortBy);
      if (fieldCmp != 0) return dir == 'asc' ? fieldCmp : -fieldCmp;
      return b.asset.id.compareTo(a.asset.id);
    });
    return out;
  }

  // ---------------------------------------------------------------------------
  // SuperSearchGateway
  // ---------------------------------------------------------------------------

  @override
  Future<PlanAssetPageModel> listAssetsByPlan(
    Map<String, Object?> plan, {
    required int offset,
    required int limit,
  }) async {
    listByPlanCalls.add((
      plan: Map<String, Object?>.of(plan),
      offset: offset,
      limit: limit,
    ));
    final Object? error = listByPlanError;
    if (error != null) throw error;
    final Future<PlanAssetPageModel> Function(
      Map<String, Object?>,
      int,
      int,
    )?
    handler = onListAssetsByPlan;
    if (handler != null) return handler(plan, offset, limit);
    final SuperSearchPlan decoded = _decodePlan(plan);
    final List<FakeSuperItem> all = matching(decoded);
    final List<FakeSuperItem> slice = all
        .skip(offset)
        .take(limit)
        .toList(growable: false);
    return PlanAssetPageModel(
      items: slice.map((FakeSuperItem item) => item.asset).toList(growable: false),
      total: all.length,
      hasMore: offset + slice.length < all.length,
      warnings: listWarnings,
    );
  }

  @override
  Future<PlanAssetPageModel> listAllAssets({
    required int offset,
    required int limit,
  }) async {
    listAllCalls.add((offset: offset, limit: limit));
    final Object? error = listAllError;
    if (error != null) throw error;
    final Future<PlanAssetPageModel> Function(int, int)? handler =
        onListAllAssets;
    if (handler != null) return handler(offset, limit);
    final List<FakeSuperItem> all = List<FakeSuperItem>.of(catalog)
      ..sort((FakeSuperItem a, FakeSuperItem b) {
        final int cmp = _compareField(a, b, 'created_at');
        if (cmp != 0) return -cmp;
        return b.asset.id.compareTo(a.asset.id);
      });
    final List<FakeSuperItem> slice = all
        .skip(offset)
        .take(limit)
        .toList(growable: false);
    return PlanAssetPageModel(
      items: slice.map((FakeSuperItem item) => item.asset).toList(growable: false),
      total: all.length,
      hasMore: offset + slice.length < all.length,
      warnings: listWarnings,
    );
  }

  @override
  Future<PlanIdsResultModel> listAssetIdsByPlan(
    Map<String, Object?> plan,
  ) async {
    idsPlanCalls.add(Map<String, Object?>.of(plan));
    final Object? error = listIdsError;
    if (error != null) throw error;
    final SuperSearchPlan decoded = _decodePlan(plan);
    final List<FakeSuperItem> all = matching(decoded);
    final int cap = idsCap ?? 100000;
    final bool truncated = all.length > cap;
    final List<int> ids = all
        .take(cap)
        .map((FakeSuperItem item) => item.asset.id)
        .toList(growable: false);
    return PlanIdsResultModel(
      ids: ids,
      total: all.length,
      truncated: truncated,
      warnings: listWarnings,
    );
  }

  SuperSearchPlan _withFilter(
    SuperSearchPlan plan,
    Map<String, Object?>? filter,
  ) {
    return SuperSearchPlan(
      filter: filter,
      mustNot: plan.mustNot,
      should: plan.should,
      excludeMode: plan.excludeMode,
      retrievers: plan.retrievers,
      ranking: plan.ranking,
    );
  }

  SuperSearchPlan _withMustNot(
    SuperSearchPlan plan,
    Map<String, Object?>? mustNot,
  ) {
    return SuperSearchPlan(
      filter: plan.filter,
      mustNot: mustNot,
      should: plan.should,
      excludeMode: SuperSearchPlan.excludeModeForExpr(
        mustNot,
        fallback: plan.excludeMode,
      ),
      retrievers: plan.retrievers,
      ranking: plan.ranking,
    );
  }

  @override
  Future<PlanDiagnosticsModel> diagnoseSearchPlan(
    Map<String, Object?> plan,
    int planRevision,
  ) async {
    diagnoseCalls.add((
      plan: Map<String, Object?>.of(plan),
      planRevision: planRevision,
    ));
    final Object? error = diagnoseError;
    if (error != null) throw error;
    final Future<PlanDiagnosticsModel> Function(
      Map<String, Object?>,
      int,
    )?
    handler = onDiagnose;
    if (handler != null) return handler(plan, planRevision);
    final SuperSearchPlan decoded = _decodePlan(plan);
    final List<FakeSuperItem> base = matching(decoded);
    final int resultCount = base.length;
    final Map<int, String> names = tagNames;
    final List<LeafDiagnosticModel> leaves = <LeafDiagnosticModel>[];

    void visitZone(
      SuperSearchZone zone,
      Map<String, Object?>? expr,
    ) {
      final List<SuperSearchExprLeaf> flat = superSearchFlattenExpr(expr);
      for (final SuperSearchExprLeaf leaf in flat) {
        final int selfCount = catalog
            .where((FakeSuperItem item) => _evalLeaf(leaf.leaf, item))
            .length;
        final int countWithout;
        if (zone == SuperSearchZone.filter) {
          final Map<String, Object?>? without = superSearchRemoveExprAtPath(
            expr,
            leaf.path,
          );
          countWithout = matching(_withFilter(decoded, without)).length;
        } else {
          final Map<String, Object?>? without = superSearchRemoveExprAtPath(
            expr,
            leaf.path,
          );
          countWithout = matching(_withMustNot(decoded, without)).length;
        }
        leaves.add(
          LeafDiagnosticModel(
            zone: zone.wire,
            path: leaf.path,
            planRevision: planRevision,
            label: leaf.leaf.label(names),
            selfCount: selfCount,
            resultCount: resultCount,
            countWithoutLeaf: countWithout,
            delta: countWithout - resultCount,
          ),
        );
      }
    }

    visitZone(SuperSearchZone.filter, decoded.filter);
    visitZone(SuperSearchZone.mustNot, decoded.mustNot);

    final List<ShouldDiagnosticModel> should = <ShouldDiagnosticModel>[];
    for (int i = 0; i < decoded.should.length; i++) {
      final SuperSearchShouldClause clause = decoded.should[i];
      final int hits = base
          .where((FakeSuperItem item) => _evalLeaf(clause.leaf, item))
          .length;
      should.add(
        ShouldDiagnosticModel(
          index: i,
          planRevision: planRevision,
          label: clause.displayLabel(names),
          hitCount: hits,
          totalCount: resultCount,
        ),
      );
    }
    return PlanDiagnosticsModel(
      leaves: leaves,
      should: should,
      warnings: includeDiagnosticsWarnings
          ? diagnoseWarnings
          : const <SearchWarningModel>[],
    );
  }

  @override
  Future<AiSearchParseResultModel> aiParseSearchQuery(
    String text, {
    required String requestId,
  }) async {
    aiCalls.add((text: text, requestId: requestId));
    final Future<AiSearchParseResultModel> Function(String, String)? handler =
        onAiParse;
    if (handler != null) return handler(text, requestId);
    if (aiQueue.isEmpty) {
      throw StateError('FakeSuperSearchGateway.aiQueue 为空');
    }
    final Object? scripted = aiQueue.removeAt(0);
    if (scripted is Future<AiSearchParseResultModel> Function()) {
      return scripted();
    }
    if (scripted is Future<AiSearchParseResultModel>) {
      return scripted;
    }
    if (scripted is AiSearchParseResultModel) return scripted;
    if (scripted is AiSearchParseScript) return scripted.run(text, requestId);
    throw scripted!;
  }

  @override
  Future<void> cancelAiSearch(String requestId) async {
    cancelCalls.add(requestId);
    final Object? error = cancelError;
    if (error != null) throw error;
    final Future<void> Function(String)? handler = onCancelAi;
    if (handler != null) await handler(requestId);
  }

  @override
  Future<List<SuperSearchTagFacet>> listTagFacets() async {
    listTagFacetsCalls += 1;
    final Object? error = listTagFacetsError;
    if (error != null) throw error;
    return List<SuperSearchTagFacet>.of(tagFacets);
  }

  @override
  Future<List<SuperSearchTag>> listTags() async {
    listTagsCalls += 1;
    final Object? error = listTagsError;
    if (error != null) throw error;
    return List<SuperSearchTag>.of(tags);
  }
}

/// 可在 AI 队列中延迟决定返回/抛错的脚本项。
class AiSearchParseScript {
  const AiSearchParseScript(this.run);

  final Future<AiSearchParseResultModel> Function(String text, String requestId)
  run;
}

/// 挂载超级搜索页（含 ProviderScope/主题/预置网关与内存偏好）。
Future<FakeSuperSearchGateway> pumpSuperSearchPage(
  WidgetTester tester, {
  FakeSuperSearchGateway? gateway,
  InMemorySuperSearchPrefsNotifier? prefsNotifier,
  UiPrefs? prefs,
  PlatformCapabilities? capabilities,
  Size size = TeaTestViewport.standard,
  ThemeMode themeMode = ThemeMode.light,
  VoidCallback? onBack,
  VoidCallback? onOpenSettings,
  List<Override> overrides = const <Override>[],
  FakeBridgeClient? bridge,
  bool settle = true,
}) async {
  final FakeSuperSearchGateway resolvedGateway =
      gateway ?? FakeSuperSearchGateway();
  final InMemorySuperSearchPrefsNotifier resolvedPrefs =
      prefsNotifier ??
      InMemorySuperSearchPrefsNotifier(prefs ?? superSearchPrefs());
  final PlatformCapabilities caps = capabilities ?? superSearchCaps();
  await pumpTeaPage(
    tester,
    page: Scaffold(
      body: SuperSearchPage(
        capabilities: caps,
        onBack: onBack ?? () {},
        onOpenSettings: onOpenSettings,
      ),
    ),
    bridge: bridge,
    size: size,
    themeMode: themeMode,
    settle: settle,
    overrides: <Override>[
      superSearchGatewayProvider.overrideWithValue(resolvedGateway),
      uiPrefsProvider.overrideWith(() => resolvedPrefs),
      ...overrides,
    ],
  );
  return resolvedGateway;
}

// -----------------------------------------------------------------------------
// 对话框交互辅助
// -----------------------------------------------------------------------------

Future<void> openAddConditionDialog(
  WidgetTester tester,
  String zoneWire,
) async {
  final Finder addButton = find.byKey(
    ValueKey<String>('super-search-add-$zoneWire'),
  );
  await tester.ensureVisible(addButton);
  await tester.pumpAndSettle();
  await tester.tap(addButton);
  await tester.pumpAndSettle();
  expect(
    find.byKey(const ValueKey<String>('super-search-add-dialog')),
    findsOneWidget,
  );
}

Future<void> chooseConditionType(WidgetTester tester, String label) async {
  await tester.tap(
    find.byKey(const ValueKey<String>('super-search-condition-type')),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

Future<void> chooseDropdownByLabel(
  WidgetTester tester,
  String key,
  String itemLabel,
) async {
  await tester.tap(find.byKey(ValueKey<String>(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.text(itemLabel).last);
  await tester.pumpAndSettle();
}

Future<void> confirmAddCondition(WidgetTester tester) async {
  await tester.tap(
    find.byKey(const ValueKey<String>('super-search-add-confirm')),
  );
  await tester.pumpAndSettle();
}

Future<void> cancelAddCondition(WidgetTester tester) async {
  await tester.tap(
    find.byKey(const ValueKey<String>('super-search-add-cancel')),
  );
  await tester.pumpAndSettle();
}

/// 通过对话框给某区添加标签条件（可选择多个标签与 any/all 模式）。
Future<void> addTagCondition(
  WidgetTester tester, {
  String zone = 'filter',
  required List<int> tagIds,
  String? facetLabel,
  String mode = 'any',
  String? term,
}) async {
  await openAddConditionDialog(tester, zone);
  await chooseConditionType(tester, '标签');
  if (facetLabel != null) {
    await chooseDropdownByLabel(tester, 'super-search-tag-facet', facetLabel);
  }
  for (final int id in tagIds) {
    final Finder option = find.byKey(
      ValueKey<String>('super-search-tag-option-$id'),
    );
    await tester.ensureVisible(option);
    await tester.tap(option);
    await tester.pump();
  }
  if (mode == 'all') {
    await chooseDropdownByLabel(
      tester,
      'super-search-tag-mode',
      '全部命中（AND）',
    );
  }
  if (term != null) {
    await tester.enterText(
      find.byKey(const ValueKey<String>('super-search-tag-term')),
      term,
    );
    await tester.pump();
  }
  await confirmAddCondition(tester);
}

/// 通过对话框添加元数据条件：数值型（eq/gte/gt/lte/lt/between）或文本型。
Future<void> addMetadataCondition(
  WidgetTester tester, {
  String zone = 'filter',
  required String key,
  required String op,
  String? value,
  String? min,
  String? max,
}) async {
  await openAddConditionDialog(tester, zone);
  // 默认类型即元数据；显式选一次避免测试依赖默认值。
  await chooseConditionType(tester, '元数据');
  await chooseDropdownByLabel(tester, 'super-search-metadata-key', key);
  await chooseDropdownByLabel(
    tester,
    'super-search-metadata-op',
    '${superSearchOpLabel(op)}（$op）',
  );
  if (op == 'between') {
    await tester.enterText(
      find.byKey(const ValueKey<String>('super-search-metadata-min')),
      min ?? '',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('super-search-metadata-max')),
      max ?? '',
    );
  } else if (value != null) {
    await tester.enterText(
      find.byKey(const ValueKey<String>('super-search-metadata-value')),
      value,
    );
  }
  await tester.pump();
  await confirmAddCondition(tester);
}

Future<void> addKeywordCondition(
  WidgetTester tester, {
  String zone = 'filter',
  required String keyword,
}) async {
  await openAddConditionDialog(tester, zone);
  await chooseConditionType(tester, '关键词');
  await tester.enterText(
    find.byKey(const ValueKey<String>('super-search-search-value')),
    keyword,
  );
  await tester.pump();
  await confirmAddCondition(tester);
}

Future<void> addAssetTypeCondition(
  WidgetTester tester, {
  String zone = 'filter',
  bool video = true,
}) async {
  await openAddConditionDialog(tester, zone);
  await chooseConditionType(tester, '素材类型');
  if (video) {
    await chooseDropdownByLabel(tester, 'super-search-asset-type', '视频');
  }
  await confirmAddCondition(tester);
}

Future<void> submitAi(WidgetTester tester, String text) async {
  final Finder input = find.byKey(
    const ValueKey<String>('super-search-ai-input'),
  );
  await tester.ensureVisible(input);
  await tester.pump();
  await tester.enterText(input, text);
  await tester.pump();
  final Finder submit = find.byKey(
    const ValueKey<String>('super-search-ai-submit'),
  );
  await tester.ensureVisible(submit);
  await tester.pump();
  await tester.tap(submit);
  await tester.pump();
}

/// 读取 `superSearchControllerProvider` 当前状态（须在 ProviderContainer 内）。
SuperSearchState readState(WidgetTester tester) {
  final BuildContext context = tester.element(
    find.byKey(const ValueKey<String>('super-search-zone-summary')),
  );
  return ProviderScope.containerOf(context).read(superSearchControllerProvider);
}
