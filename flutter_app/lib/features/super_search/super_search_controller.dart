import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs_provider.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';

import 'super_search_diagnostics.dart';
import 'super_search_gateway.dart';
import 'super_search_models.dart';
import 'super_search_plan.dart';

const int superSearchPageSize = 60;
const int superSearchMaxAiInputLength = 200;

/// 超级搜索的全部界面状态：与普通素材库（`libraryControllerProvider`）完全隔离。
@immutable
class SuperSearchState {
  const SuperSearchState({
    required this.plan,
    this.hydrated = false,
    this.planRevision = 0,
    this.items = const <SuperSearchAsset>[],
    this.total = 0,
    this.hasMore = false,
    this.loading = false,
    this.loadingMore = false,
    this.listError,
    this.executionWarnings = const <SearchWarningModel>[],
    this.diagnostics,
    this.diagnosticsRevision = -1,
    this.preferenceWarning,
    this.aiLoading = false,
    this.aiRequestId,
    this.aiPhase,
    this.aiElapsedMs = 0,
    this.aiExplanation = '',
    this.aiWarnings = const <String>[],
    this.aiParseStatus,
    this.aiRawText = '',
    this.aiError,
    this.aiCancelled = false,
    this.aiAppended = false,
    this.resolvedTags = const <ResolvedTagModel>[],
    this.tagNames = const <int, String>{},
    this.tags = const <SuperSearchTag>[],
    this.tagFacets = const <SuperSearchTagFacet>[],
    this.recentFields = const <String>[],
    this.softOnly = false,
  });

  final SuperSearchPlan plan;
  final bool hydrated;

  /// 每次计划语义变化递增；诊断返回的 planRevision 必须与之匹配才被采纳。
  final int planRevision;

  final List<SuperSearchAsset> items;
  final int total;
  final bool hasMore;
  final bool loading;
  final bool loadingMore;
  final TeaAppError? listError;
  final List<SearchWarningModel> executionWarnings;
  final PlanDiagnosticsModel? diagnostics;
  final int diagnosticsRevision;
  final String? preferenceWarning;

  final bool aiLoading;
  final String? aiRequestId;
  final String? aiPhase;
  final int aiElapsedMs;
  final String aiExplanation;
  final List<String> aiWarnings;

  /// `full` / `partial` / `keyword`；null 表示本次尚未成功解析。
  final String? aiParseStatus;
  final String aiRawText;
  final TeaAppError? aiError;
  final bool aiCancelled;
  final bool aiAppended;
  final List<ResolvedTagModel> resolvedTags;
  final Map<int, String> tagNames;
  final List<SuperSearchTag> tags;
  final List<SuperSearchTagFacet> tagFacets;
  final List<String> recentFields;

  /// 仅优先区有内容（无硬条件）：结果不淘汰，只调顺序（C-15）。
  final bool softOnly;

  static const Object _unset = Object();

  bool get planEmpty => plan.isEmpty;

  SuperSearchZoneCounts get counts => plan.counts;

  Map<int, String> get effectiveTagNames {
    if (resolvedTags.isEmpty) return tagNames;
    final Map<int, String> merged = <int, String>{...tagNames};
    for (final ResolvedTagModel tag in resolvedTags) {
      merged[tag.tagId] = tag.text;
    }
    return merged;
  }

  List<SuperSearchDiagnosisItem> get zeroDiagnosisItems {
    final PlanDiagnosticsModel? diag = diagnostics;
    if (diag == null) return const <SuperSearchDiagnosisItem>[];
    return superSearchDiagnoseZero(diag, plan, tagNames: effectiveTagNames);
  }

  SuperSearchState copyWith({
    SuperSearchPlan? plan,
    bool? hydrated,
    int? planRevision,
    List<SuperSearchAsset>? items,
    int? total,
    bool? hasMore,
    bool? loading,
    bool? loadingMore,
    Object? listError = _unset,
    List<SearchWarningModel>? executionWarnings,
    Object? diagnostics = _unset,
    int? diagnosticsRevision,
    Object? preferenceWarning = _unset,
    bool? aiLoading,
    Object? aiRequestId = _unset,
    Object? aiPhase = _unset,
    int? aiElapsedMs,
    String? aiExplanation,
    List<String>? aiWarnings,
    Object? aiParseStatus = _unset,
    String? aiRawText,
    Object? aiError = _unset,
    bool? aiCancelled,
    bool? aiAppended,
    List<ResolvedTagModel>? resolvedTags,
    Map<int, String>? tagNames,
    List<SuperSearchTag>? tags,
    List<SuperSearchTagFacet>? tagFacets,
    List<String>? recentFields,
    bool? softOnly,
  }) {
    return SuperSearchState(
      plan: plan ?? this.plan,
      hydrated: hydrated ?? this.hydrated,
      planRevision: planRevision ?? this.planRevision,
      items: items ?? this.items,
      total: total ?? this.total,
      hasMore: hasMore ?? this.hasMore,
      loading: loading ?? this.loading,
      loadingMore: loadingMore ?? this.loadingMore,
      listError: identical(listError, _unset)
          ? this.listError
          : listError as TeaAppError?,
      executionWarnings: executionWarnings ?? this.executionWarnings,
      diagnostics: identical(diagnostics, _unset)
          ? this.diagnostics
          : diagnostics as PlanDiagnosticsModel?,
      diagnosticsRevision: diagnosticsRevision ?? this.diagnosticsRevision,
      preferenceWarning: identical(preferenceWarning, _unset)
          ? this.preferenceWarning
          : preferenceWarning as String?,
      aiLoading: aiLoading ?? this.aiLoading,
      aiRequestId: identical(aiRequestId, _unset)
          ? this.aiRequestId
          : aiRequestId as String?,
      aiPhase: identical(aiPhase, _unset)
          ? this.aiPhase
          : aiPhase as String?,
      aiElapsedMs: aiElapsedMs ?? this.aiElapsedMs,
      aiExplanation: aiExplanation ?? this.aiExplanation,
      aiWarnings: aiWarnings ?? this.aiWarnings,
      aiParseStatus: identical(aiParseStatus, _unset)
          ? this.aiParseStatus
          : aiParseStatus as String?,
      aiRawText: aiRawText ?? this.aiRawText,
      aiError: identical(aiError, _unset)
          ? this.aiError
          : aiError as TeaAppError?,
      aiCancelled: aiCancelled ?? this.aiCancelled,
      aiAppended: aiAppended ?? this.aiAppended,
      resolvedTags: resolvedTags ?? this.resolvedTags,
      tagNames: tagNames ?? this.tagNames,
      tags: tags ?? this.tags,
      tagFacets: tagFacets ?? this.tagFacets,
      recentFields: recentFields ?? this.recentFields,
      softOnly: softOnly ?? this.softOnly,
    );
  }
}

class SuperSearchController extends Notifier<SuperSearchState> {
  int _listSeq = 0;
  int _aiSeq = 0;
  /// 当前查询已从网关拉取的原始行数（去重前），用于 loadMore 推进偏移。
  int _fetchedRows = 0;
  bool _initStarted = false;
  bool _disposed = false;

  SuperSearchGateway get _gateway => ref.read(superSearchGatewayProvider);

  @override
  SuperSearchState build() {
    ref.onDispose(() {
      _disposed = true;
    });
    return SuperSearchState(plan: SuperSearchPlan.initial());
  }

  /// 首次进入时恢复 `uiPrefs` 里的计划与最近字段，然后加载标签与结果。
  Future<void> initialize() async {
    if (_initStarted) return;
    _initStarted = true;
    UiPrefs? prefs;
    try {
      final UiPrefsState prefsState = await ref.read(uiPrefsProvider.future);
      prefs = prefsState.prefs;
    } catch (_) {
      prefs = null;
    }
    if (!ref.mounted || _disposed) return;
    final SuperSearchPlanDecodeResult decoded = SuperSearchPlan.decode(
      prefs?.superSearchPlan,
    );
    final SuperSearchPlan restored = decoded.plan ?? SuperSearchPlan.initial();
    final List<String> recent = prefs == null
        ? const <String>[]
        : UiPrefs.sanitizeRecentFields(prefs.superSearchRecentFields);
    state = state.copyWith(
      plan: restored,
      planRevision: state.planRevision + 1,
      hydrated: true,
      preferenceWarning: decoded.warning,
      recentFields: recent,
      diagnostics: null,
      diagnosticsRevision: -1,
    );
    if (decoded.discarded) {
      // 未来版本/非法格式整份丢弃，同时清掉已保存的旧计划，避免反复提示。
      unawaited(_persistPlan(restored));
    }
    unawaited(_loadTags());
    await refresh();
  }

  Future<void> _loadTags() async {
    try {
      final List<SuperSearchTagFacet> facets = await _gateway.listTagFacets();
      final List<SuperSearchTag> tags = await _gateway.listTags();
      if (!ref.mounted || _disposed) return;
      final Map<int, String> names = <int, String>{};
      for (final SuperSearchTag tag in tags) {
        names[tag.id] = tag.name;
      }
      state = state.copyWith(
        tagFacets: facets,
        tagNames: Map<int, String>.unmodifiable(names),
        tags: tags,
      );
    } catch (_) {
      // 标签选择辅助数据不可用不阻塞搜索本身；可手动输入分面 key。
    }
  }

  Future<void> _persistPlan(SuperSearchPlan plan) async {
    try {
      await ref.read(uiPrefsProvider.future);
      if (!ref.mounted || _disposed) return;
      await ref
          .read(uiPrefsProvider.notifier)
          .setSuperSearchPlan(plan.isEmpty ? null : plan.toJson());
    } catch (_) {
      // 偏好写入失败不打断搜索；内存状态仍然有效。
    }
  }

  Future<void> _persistRecentFields(List<String> fields) async {
    try {
      await ref.read(uiPrefsProvider.future);
      if (!ref.mounted || _disposed) return;
      await ref
          .read(uiPrefsProvider.notifier)
          .setSuperSearchRecentFields(fields);
    } catch (_) {
      // 同上：偏好失败静默，不影响搜索。
    }
  }

  Future<void> _recordRecentField(String field) async {
    final List<String> next = superSearchPushRecentField(
      state.recentFields,
      field,
    );
    bool same = next.length == state.recentFields.length;
    if (same) {
      for (int i = 0; i < next.length; i++) {
        if (next[i] != state.recentFields[i]) {
          same = false;
          break;
        }
      }
    }
    if (same) return;
    if (ref.mounted && !_disposed) {
      state = state.copyWith(recentFields: next);
    }
    await _persistRecentFields(next);
  }

  TeaAppError _mapError(
    Object error,
    StackTrace stackTrace,
    String operation,
    Stopwatch stopwatch,
  ) {
    return TeaAppError.from(
      error,
      requestId: RequestId.next(operation),
      durationMs: stopwatch.elapsedMilliseconds,
      stackTrace: stackTrace,
    );
  }

  /// 应用新计划：归一化、修订号、持久化并在语义变化时重新查询。
  void _applyPlan(
    SuperSearchPlan next, {
    String? recentField,
    bool refreshEvenIfEqual = false,
  }) {
    final SuperSearchPlan normalized = next.normalized();
    final bool changed = normalized != state.plan || refreshEvenIfEqual;
    state = state.copyWith(
      plan: normalized,
      planRevision: changed ? state.planRevision + 1 : state.planRevision,
      diagnostics: null,
      diagnosticsRevision: -1,
      listError: null,
      aiCancelled: false,
    );
    if (recentField != null) {
      unawaited(_recordRecentField(recentField));
    }
    if (changed) {
      unawaited(_persistPlan(normalized));
      unawaited(refresh());
    }
  }

  void addMust(SuperSearchLeaf leaf, {String? recentField}) {
    if (!leaf.isComplete) return;
    _applyPlan(state.plan.addMust(leaf), recentField: recentField ?? leaf.type);
  }

  void addExclude(SuperSearchLeaf leaf, {String? recentField}) {
    if (!leaf.isComplete) return;
    _applyPlan(
      state.plan.addExclude(leaf),
      recentField: recentField ?? 'excludeTag',
    );
  }

  void addShould(
    SuperSearchLeaf leaf, {
    String label = '',
    String? evidence,
    String? recentField,
  }) {
    if (!leaf.isComplete) return;
    if (state.plan.should.length >= SuperSearchPlanVersions.maxShouldClauses) {
      return;
    }
    _applyPlan(
      state.plan.addShould(leaf, label: label, evidence: evidence),
      recentField: recentField ?? leaf.type,
    );
  }

  void removeAt(SuperSearchZone zone, List<int> path) {
    _applyPlan(state.plan.removeAt(zone, path));
  }

  void removeShould(int index) {
    _applyPlan(state.plan.removeShould(index));
  }

  void moveShould(int from, int delta) {
    final SuperSearchPlan next = state.plan.moveShould(from, delta);
    if (next == state.plan) return;
    _applyPlan(next);
  }

  /// 切换排除区两态（C-03）；仅当 AST 连接词实际变化时才重查。
  void setExcludeMode(SuperSearchExcludeMode mode) {
    final SuperSearchPlan current = state.plan;
    if (current.excludeMode == mode) return;
    final SuperSearchPlan next = current.setExcludeMode(mode);
    final bool changed = next != current;
    state = state.copyWith(
      plan: next.normalized(),
      planRevision: changed ? state.planRevision + 1 : state.planRevision,
      diagnostics: null,
      diagnosticsRevision: -1,
    );
    if (changed) {
      unawaited(_persistPlan(next));
      unawaited(refresh());
    }
  }

  void clearZone(SuperSearchZone zone) {
    if (zone == SuperSearchZone.should && state.plan.should.isEmpty) return;
    _applyPlan(state.plan.clearZone(zone));
  }

  void setSort(String key, String dir) {
    _applyPlan(state.plan.setSort(key, dir));
  }

  /// C-12「清除全部」：清条件与结果、清诊断、清 AI 提示，并持久化空（null）。
  void clearAll() {
    final SuperSearchPlan blank = SuperSearchPlan.initial(
      sortBy: state.plan.sortBy,
      sortDir: state.plan.sortDir,
    );
    _listSeq++;
    _aiSeq++;
    state = state.copyWith(
      plan: blank,
      planRevision: state.planRevision + 1,
      items: const <SuperSearchAsset>[],
      total: 0,
      hasMore: false,
      loading: false,
      loadingMore: false,
      listError: null,
      executionWarnings: const <SearchWarningModel>[],
      diagnostics: null,
      diagnosticsRevision: -1,
      preferenceWarning: null,
      aiLoading: false,
      aiRequestId: null,
      aiPhase: null,
      aiElapsedMs: 0,
      aiExplanation: '',
      aiWarnings: const <String>[],
      aiParseStatus: null,
      aiRawText: '',
      aiError: null,
      aiCancelled: false,
      aiAppended: false,
      resolvedTags: const <ResolvedTagModel>[],
      softOnly: false,
    );
    unawaited(_persistPlan(blank));
    unawaited(refresh());
  }

  void dismissPreferenceWarning() {
    if (state.preferenceWarning != null) {
      state = state.copyWith(preferenceWarning: null);
    }
  }

  /// 重新执行当前计划：空条件走全库浏览（C-16），非空走 `list_assets_by_plan`。
  Future<void> refresh() async {
    if (!ref.mounted || _disposed) return;
    final int seq = ++_listSeq;
    _fetchedRows = 0;
    final SuperSearchPlan plan = state.plan.normalized();
    final int revision = state.planRevision;
    final bool empty = plan.isEmpty;
    final bool softOnly =
        plan.filter == null && plan.mustNot == null && plan.should.isNotEmpty;
    final Stopwatch stopwatch = Stopwatch()..start();
    state = state.copyWith(
      loading: true,
      loadingMore: false,
      listError: null,
      diagnostics: null,
      diagnosticsRevision: -1,
      softOnly: softOnly,
    );
    try {
      final PlanAssetPageModel page = empty
          ? await _gateway.listAllAssets(offset: 0, limit: superSearchPageSize)
          : await _gateway.listAssetsByPlan(
              plan.toJson(),
              offset: 0,
              limit: superSearchPageSize,
            );
      if (!ref.mounted || _disposed || seq != _listSeq) return;
      stopwatch.stop();
      _fetchedRows = page.items.length;
      state = state.copyWith(
        items: page.items,
        total: page.total,
        hasMore: page.hasMore,
        loading: false,
        loadingMore: false,
        executionWarnings: page.warnings,
        listError: null,
      );
      if (!empty && page.total == 0) {
        await _diagnose(plan, revision, seq: seq);
      }
    } catch (error, stackTrace) {
      if (!ref.mounted || _disposed || seq != _listSeq) return;
      stopwatch.stop();
      state = state.copyWith(
        loading: false,
        loadingMore: false,
        // 计划查询失败后旧结果不再对应当前条件：清掉，避免错误横幅下仍展示
        // 上一份计划的素材造成「结果与条件一致」的误解。
        items: const <SuperSearchAsset>[],
        total: 0,
        hasMore: false,
        executionWarnings: const <SearchWarningModel>[],
        diagnostics: null,
        diagnosticsRevision: -1,
        listError: _mapError(error, stackTrace, 'super-search-list', stopwatch),
      );
    }
  }

  Future<void> _diagnose(
    SuperSearchPlan plan,
    int revision, {
    required int seq,
  }) async {
    try {
      final PlanDiagnosticsModel diag = await _gateway.diagnoseSearchPlan(
        plan.toJson(),
        revision,
      );
      if (!ref.mounted ||
          _disposed ||
          seq != _listSeq ||
          state.planRevision != revision) {
        return;
      }
      final List<LeafDiagnosticModel> leaves = diag.leaves
          .where((LeafDiagnosticModel leaf) => leaf.planRevision == revision)
          .toList(growable: false);
      final List<ShouldDiagnosticModel> should = diag.should
          .where((ShouldDiagnosticModel item) => item.planRevision == revision)
          .toList(growable: false);
      final bool allStale =
          (diag.leaves.isNotEmpty && leaves.isEmpty) ||
          (diag.should.isNotEmpty && should.isEmpty);
      if (allStale) return;
      state = state.copyWith(
        diagnostics: PlanDiagnosticsModel(
          leaves: leaves,
          should: should,
          warnings: diag.warnings,
        ),
        diagnosticsRevision: revision,
      );
    } catch (_) {
      // 诊断失败不覆盖正常的零结果状态；不伪装诊断成功。
    }
  }

  Future<void> loadMore() async {
    if (!ref.mounted || _disposed) return;
    final SuperSearchState current = state;
    if (current.loading || current.loadingMore || !current.hasMore) return;
    final int seq = _listSeq;
    final int revision = current.planRevision;
    final SuperSearchPlan plan = current.plan.normalized();
    final int offset = _fetchedRows;
    final Stopwatch stopwatch = Stopwatch()..start();
    state = state.copyWith(loadingMore: true, listError: null);
    try {
      final PlanAssetPageModel page = plan.isEmpty
          ? await _gateway.listAllAssets(
              offset: offset,
              limit: superSearchPageSize,
            )
          : await _gateway.listAssetsByPlan(
              plan.toJson(),
              offset: offset,
              limit: superSearchPageSize,
            );
      if (!ref.mounted ||
          _disposed ||
          seq != _listSeq ||
          state.planRevision != revision) {
        return;
      }
      _fetchedRows += page.items.length;
      stopwatch.stop();
      final Set<int> known = state.items
          .map((SuperSearchAsset asset) => asset.id)
          .toSet();
      final List<SuperSearchAsset> next = <SuperSearchAsset>[
        ...state.items,
        ...page.items.where((SuperSearchAsset asset) => !known.contains(asset.id)),
      ];
      state = state.copyWith(
        items: List<SuperSearchAsset>.unmodifiable(next),
        total: page.total,
        hasMore: page.hasMore,
        loadingMore: false,
        executionWarnings: page.warnings,
      );
    } catch (error, stackTrace) {
      if (!ref.mounted || _disposed || seq != _listSeq) return;
      stopwatch.stop();
      state = state.copyWith(
        loadingMore: false,
        listError: _mapError(error, stackTrace, 'super-search-list-more', stopwatch),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // AI 自然语言解析（C-17 ~ C-25）
  // ---------------------------------------------------------------------------

  Future<void> runAiParse(String rawText, {bool append = false}) async {
    if (!ref.mounted || _disposed) return;
    if (state.aiLoading) return;
    final String text = rawText.trim();
    if (text.isEmpty) {
      _setLocalAiInputError('查询内容不能为空，请输入想找的素材描述。');
      return;
    }
    if (text.runes.length > superSearchMaxAiInputLength) {
      _setLocalAiInputError(
        '查询内容过长（${text.runes.length} 字），请不超过 $superSearchMaxAiInputLength 字。',
      );
      return;
    }
    final int seq = ++_aiSeq;
    final String requestId = RequestId.next('search-ai');
    state = state.copyWith(
      aiLoading: true,
      aiRequestId: requestId,
      aiPhase: 'queued',
      aiElapsedMs: 0,
      aiExplanation: '',
      aiWarnings: const <String>[],
      aiParseStatus: null,
      aiRawText: text,
      aiError: null,
      aiCancelled: false,
      aiAppended: append,
    );
    try {
      final AiSearchParseResultModel result = await _gateway
          .aiParseSearchQuery(text, requestId: requestId);
      if (!ref.mounted || _disposed || seq != _aiSeq) return;
      _applyAiResult(result, text: text, append: append);
    } catch (error, stackTrace) {
      if (!ref.mounted || _disposed || seq != _aiSeq) return;
      final Stopwatch stopwatch = Stopwatch()..start();
      final TeaAppError appError = _mapError(
        error,
        stackTrace,
        'super-search-ai',
        stopwatch,
      );
      final SuperSearchAiFailure failure =
          classifySuperSearchAiFailure(appError);
      state = state.copyWith(
        aiLoading: false,
        aiPhase: failure.isCancelled ? 'cancelled' : 'failed',
        aiError: appError,
        aiCancelled: failure.isCancelled,
      );
    }
  }

  void _setLocalAiInputError(String message) {
    state = state.copyWith(
      aiLoading: false,
      aiPhase: null,
      aiError: TeaAppError(
        code: TeaErrorCodes.invalidArg,
        message: message,
        requestId: RequestId.next('super-search-ai-input'),
        durationMs: 0,
      ),
      aiCancelled: false,
    );
  }

  SuperSearchPlan? _planFromAiResult(
    AiSearchParseResultModel result, {
    required String text,
  }) {
    if (result.plan != null) {
      final SuperSearchPlanDecodeResult decoded = SuperSearchPlan.decode(
        result.plan,
      );
      if (decoded.warning != null) return null;
      if (decoded.plan != null) return decoded.plan;
    }
    if (result.expr != null) {
      final SuperSearchPlanDecodeResult decoded = SuperSearchPlan.decode(
        <String, Object?>{
          'planSchemaVersion': SuperSearchPlanVersions.planSchemaVersion,
          'filter': result.expr,
          'ranking': <String, Object?>{
            'type': 'field',
            'key': result.sortBy,
            'dir': result.sortDir,
          },
        },
      );
      if (decoded.plan != null) return decoded.plan;
    }
    if (result.parseStatus == 'keyword') {
      final SuperSearchPlan base = SuperSearchPlan.initial(
        sortBy: result.sortBy,
        sortDir: result.sortDir,
      );
      return base.addMust(SuperSearchLeaf.search(text));
    }
    return null;
  }

  void _applyAiResult(
    AiSearchParseResultModel result, {
    required String text,
    required bool append,
  }) {
    final SuperSearchPlan? incoming = _planFromAiResult(result, text: text);
    if (incoming == null) {
      state = state.copyWith(
        aiLoading: false,
        aiPhase: 'failed',
        aiError: TeaAppError(
          code: TeaErrorCodes.invalidResponse,
          message: 'AI 返回了无法应用的结果，本次解析未应用。',
          requestId: RequestId.next('super-search-ai-invalid'),
          durationMs: 0,
        ),
        aiCancelled: false,
      );
      return;
    }
    final SuperSearchPlan current = state.plan;
    final List<String> warnings = <String>[...result.warnings];
    SuperSearchPlan next;
    if (append) {
      final SuperSearchAppendMergeResult merge = superSearchAppendPlanMerge(
        current,
        incoming,
      );
      next = merge.plan;
      warnings.addAll(merge.warnings);
    } else {
      next = incoming.normalized().setSort(result.sortBy, result.sortDir);
    }
    final bool changed = next != current;
    state = state.copyWith(
      plan: next,
      planRevision: changed ? state.planRevision + 1 : state.planRevision,
      diagnostics: null,
      diagnosticsRevision: -1,
      aiLoading: false,
      aiPhase: 'completed',
      aiExplanation: result.explanation,
      aiWarnings: List<String>.unmodifiable(warnings),
      aiParseStatus: result.parseStatus,
      aiRawText: text,
      aiError: null,
      aiCancelled: false,
      aiAppended: append,
      // 契约 §9：追加模式按 tagId 合并去重，替换模式采用本次解析结果。
      resolvedTags: append
          ? _mergeResolvedTags(state.resolvedTags, result.resolvedTags)
          : result.resolvedTags,
    );
    if (changed) {
      unawaited(_persistPlan(next));
      unawaited(refresh());
    }
  }

  /// 取消当前 AI 请求：立即让在途成功/失败失效，再通知后端取消。
  Future<void> cancelAi() async {
    final String? requestId = state.aiRequestId;
    if (requestId == null || !state.aiLoading) return;
    _aiSeq++;
    state = state.copyWith(
      aiLoading: false,
      aiPhase: 'cancelling',
      aiCancelled: true,
      aiError: null,
      aiExplanation: '',
      aiWarnings: const <String>[],
    );
    try {
      await _gateway.cancelAiSearch(requestId);
    } catch (_) {
      // 取消失败不改变「本地已放弃本次结果」的事实；迟到结果仍被忽略。
    }
    if (!ref.mounted || _disposed) return;
    if (state.aiRequestId == requestId && state.aiPhase == 'cancelling') {
      state = state.copyWith(aiPhase: 'cancelled', aiCancelled: true);
    }
  }

  /// 处理 `super-search://progress` 通道事件（requestId 不匹配的迟到事件忽略）。
  void handleProgressEvent(String payload) {
    final Object? decoded;
    try {
      decoded = jsonDecode(payload);
    } catch (_) {
      return;
    }
    if (decoded is! Map) return;
    final Map<String, Object?> map = superSearchMap(decoded, what: 'progress');
    final String requestId = superSearchString(map, 'requestId');
    if (requestId.isEmpty || requestId != state.aiRequestId) return;
    if (!state.aiLoading && state.aiPhase != 'cancelling') return;
    final String phase = superSearchString(map, 'phase', fallback: 'queued');
    final int elapsed = superSearchInt(map, 'elapsedMs');
    state = state.copyWith(aiPhase: phase, aiElapsedMs: elapsed);
  }

  /// 显式「按原文搜索」：仅在用户点击后触发，绝不作为 AI 失败/截断的自动降级。
  void applyRawKeywordSearch(String rawText) {
    final String text = rawText.trim();
    if (text.isEmpty) return;
    _aiSeq++;
    final SuperSearchPlan next = SuperSearchPlan.initial(
      sortBy: state.plan.sortBy,
      sortDir: state.plan.sortDir,
    ).addMust(SuperSearchLeaf.search(text));
    state = state.copyWith(
      plan: next,
      planRevision: state.planRevision + 1,
      diagnostics: null,
      diagnosticsRevision: -1,
      aiLoading: false,
      aiRequestId: null,
      aiPhase: null,
      aiExplanation: '已按原文搜索：$text',
      aiWarnings: const <String>[],
      aiParseStatus: null,
      aiRawText: text,
      aiError: null,
      aiCancelled: false,
      aiAppended: false,
      resolvedTags: const <ResolvedTagModel>[],
    );
    unawaited(_persistPlan(next));
    unawaited(refresh());
  }

  static List<ResolvedTagModel> _mergeResolvedTags(
    List<ResolvedTagModel> base,
    List<ResolvedTagModel> incoming,
  ) {
    final Map<int, ResolvedTagModel> merged = <int, ResolvedTagModel>{};
    for (final ResolvedTagModel tag in base) {
      merged[tag.tagId] = tag;
    }
    for (final ResolvedTagModel tag in incoming) {
      merged[tag.tagId] = tag;
    }
    return List<ResolvedTagModel>.unmodifiable(merged.values);
  }

  Future<PlanIdsResultModel> listAllResultIds() {
    final SuperSearchPlan plan = state.plan.normalized();
    if (plan.isEmpty) {
      // 空计划的全库浏览无法从计划域取 id；返回当前已加载集合（不作为全选口径）。
      return Future<PlanIdsResultModel>.value(
        PlanIdsResultModel(
          ids: state.items.map((SuperSearchAsset a) => a.id).toList(growable: false),
          total: state.total,
          truncated: state.hasMore,
          warnings: const <SearchWarningModel>[],
        ),
      );
    }
    return _gateway.listAssetIdsByPlan(plan.toJson());
  }
}

final NotifierProvider<SuperSearchController, SuperSearchState>
superSearchControllerProvider =
    NotifierProvider<SuperSearchController, SuperSearchState>(
      SuperSearchController.new,
    );

String superSearchListErrorHint(TeaAppError error) {
  final String code = error.code;
  switch (code) {
    case TeaErrorCodes.planChanged:
      return '搜索条件版本已变化，请重新执行当前条件。';
    case TeaErrorCodes.invalidArg:
      return '搜索条件无效：${error.message}';
    case TeaErrorCodes.invalidResponse:
      return '超级搜索桥接暂不可用或返回异常：${error.message}';
    case TeaErrorCodes.timeout:
      return '搜索超时，请稍后重试。';
    default:
      final String message = error.message.trim();
      return message.isEmpty
          ? '搜索失败（${code.isEmpty ? '未知错误' : code}）。'
          : '搜索失败：$message';
  }
}
