import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';

import 'library_backend.dart';
import 'library_color.dart';
import 'library_filter.dart';
import 'library_models.dart';
import 'library_selection.dart';

@immutable
class ManualTagLink {
  const ManualTagLink({
    required this.assetId,
    required this.tagId,
    required this.assetName,
    required this.tagName,
  });

  final int assetId;
  final int tagId;
  final String assetName;
  final String tagName;
}

/// 手工打标的撤销入口（D-11）：只记录本次真实新增的 (assetId, tagId) 对，
/// 撤销时用 `remove_tags` 做逆操作，不误删打标前已存在的关联。
@immutable
class ManualTagUndo {
  const ManualTagUndo({required this.links});

  final List<ManualTagLink> links;

  String get message {
    if (links.length == 1) {
      final ManualTagLink link = links.single;
      return '已给「${link.assetName}」打上「${link.tagName}」';
    }
    final Set<String> names = links
        .map((ManualTagLink link) => link.tagName)
        .toSet();
    if (names.length == 1) {
      final Set<int> assets = links
          .map((ManualTagLink link) => link.assetId)
          .toSet();
      return '已为 ${assets.length} 项素材打上「${names.single}」';
    }
    return '已为 ${links.length} 项素材关联打上标签';
  }
}

@immutable
class LibraryState {
  const LibraryState({
    required this.filter,
    this.items = const <LibraryAsset>[],
    this.total = 0,
    this.loading = false,
    this.loadingMore = false,
    this.error,
    this.warnings = const <String>[],
    this.tagTree = const <LibraryTagNode>[],
    this.tagFacets = const <LibraryTagFacet>[],
    this.tagsLoading = false,
    this.tagsError,
    this.lastTagUndo,
    this.revision = 0,
    this.viewMode = LibraryViewMode.grid,
    this.colorStrip = const ColorStripConfig(),
  });

  static const LibraryState initial = LibraryState(
    filter: LibraryFilter.initial,
  );

  final LibraryFilter filter;
  final List<LibraryAsset> items;
  final int total;
  final bool loading;
  final bool loadingMore;
  final TeaAppError? error;
  final List<String> warnings;
  final List<LibraryTagNode> tagTree;
  final List<LibraryTagFacet> tagFacets;
  final bool tagsLoading;
  final TeaAppError? tagsError;
  final ManualTagUndo? lastTagUndo;

  /// 筛选代次：全选/反选返回时若代次已变，丢弃旧结果。
  final int revision;
  final LibraryViewMode viewMode;
  final ColorStripConfig colorStrip;

  bool get hasActiveFilter => filter.hasActiveFilter;
  List<int> get orderedIds =>
      items.map((LibraryAsset asset) => asset.id).toList(growable: false);

  LibraryState copyWith({
    LibraryFilter? filter,
    List<LibraryAsset>? items,
    int? total,
    bool? loading,
    bool? loadingMore,
    TeaAppError? error,
    bool clearError = false,
    List<String>? warnings,
    List<LibraryTagNode>? tagTree,
    List<LibraryTagFacet>? tagFacets,
    bool? tagsLoading,
    TeaAppError? tagsError,
    bool clearTagsError = false,
    ManualTagUndo? lastTagUndo,
    bool clearTagUndo = false,
    int? revision,
    LibraryViewMode? viewMode,
    ColorStripConfig? colorStrip,
  }) {
    return LibraryState(
      filter: filter ?? this.filter,
      items: items ?? this.items,
      total: total ?? this.total,
      loading: loading ?? this.loading,
      loadingMore: loadingMore ?? this.loadingMore,
      error: clearError ? null : (error ?? this.error),
      warnings: warnings ?? this.warnings,
      tagTree: tagTree ?? this.tagTree,
      tagFacets: tagFacets ?? this.tagFacets,
      tagsLoading: tagsLoading ?? this.tagsLoading,
      tagsError: clearTagsError ? null : (tagsError ?? this.tagsError),
      lastTagUndo: clearTagUndo ? null : (lastTagUndo ?? this.lastTagUndo),
      revision: revision ?? this.revision,
      viewMode: viewMode ?? this.viewMode,
      colorStrip: colorStrip ?? this.colorStrip,
    );
  }
}

class LibraryController extends Notifier<LibraryState> {
  static const int pageSize = 200;
  static const int selectAllLimit = 100000;

  int _requestSeq = 0;
  int _tagsSeq = 0;
  bool _disposed = false;
  LibraryBackend? _backendOrNull;

  @override
  LibraryState build() {
    _disposed = false;
    _backendOrNull = null;
    TeaAppError? setupError;
    try {
      _backendOrNull = ref.watch(libraryBackendProvider);
    } catch (error, stackTrace) {
      setupError = TeaAppError.from(
        error,
        requestId: RequestId.next('library-setup'),
        durationMs: 0,
        stackTrace: stackTrace,
      );
    }
    ref.onDispose(() {
      _disposed = true;
    });
    final LibraryState initial = setupError == null
        ? LibraryState.initial
        : LibraryState.initial.copyWith(error: setupError);
    Future<void>.microtask(() {
      if (!_disposed) {
        unawaited(refresh());
        unawaited(reloadTags());
      }
    });
    return initial;
  }

  LibraryBackend _requireBackend() {
    final LibraryBackend? backend = _backendOrNull;
    if (backend == null) {
      throw StateError('素材库后端未注入');
    }
    return backend;
  }

  TeaAppError _mapError(
    Object error,
    StackTrace stackTrace,
    String operation,
    Stopwatch stopwatch,
  ) {
    stopwatch.stop();
    return TeaAppError.from(
      error,
      requestId: RequestId.next(operation),
      durationMs: stopwatch.elapsedMilliseconds,
      stackTrace: stackTrace,
    );
  }

  Future<void> refresh() async {
    final int seq = ++_requestSeq;
    final LibraryFilter filter = state.filter;
    final Stopwatch stopwatch = Stopwatch()..start();
    state = state.copyWith(loading: true, clearError: true);
    try {
      final LibraryAssetPage page = await _requireBackend().listAssets(
        filter,
        offset: 0,
        limit: pageSize,
      );
      if (seq != _requestSeq || _disposed) return;
      stopwatch.stop();
      state = state.copyWith(
        items: page.items,
        total: page.total,
        loading: false,
        loadingMore: false,
        warnings: page.warnings,
        clearError: true,
      );
    } catch (error, stackTrace) {
      if (seq != _requestSeq || _disposed) return;
      state = state.copyWith(
        loading: false,
        loadingMore: false,
        error: _mapError(error, stackTrace, 'library-list', stopwatch),
      );
    }
  }

  Future<void> loadMore() async {
    final LibraryState current = state;
    if (current.loading ||
        current.loadingMore ||
        current.items.length >= current.total) {
      return;
    }
    final int seq = ++_requestSeq;
    final LibraryFilter filter = current.filter;
    final int offset = current.items.length;
    final Stopwatch stopwatch = Stopwatch()..start();
    state = state.copyWith(loadingMore: true, clearError: true);
    try {
      final LibraryAssetPage page = await _requireBackend().listAssets(
        filter,
        offset: offset,
        limit: pageSize,
      );
      if (seq != _requestSeq || _disposed) return;
      stopwatch.stop();
      final Set<int> known = state.items
          .map((LibraryAsset asset) => asset.id)
          .toSet();
      final List<LibraryAsset> next = <LibraryAsset>[
        ...state.items,
        ...page.items.where((LibraryAsset asset) => !known.contains(asset.id)),
      ];
      state = state.copyWith(
        items: List<LibraryAsset>.unmodifiable(next),
        total: page.total,
        loadingMore: false,
        warnings: page.warnings,
      );
    } catch (error, stackTrace) {
      if (seq != _requestSeq || _disposed) return;
      state = state.copyWith(
        loadingMore: false,
        error: _mapError(error, stackTrace, 'library-load-more', stopwatch),
      );
    }
  }

  void setFilter(LibraryFilter next) {
    if (next == state.filter) return;
    ref.read(librarySelectionContractProvider).clear();
    state = state.copyWith(
      filter: next,
      revision: state.revision + 1,
      clearError: true,
    );
    unawaited(refresh());
  }

  void clearFilter() {
    final LibraryFilter reset = LibraryFilter.initial.copyWith(
      sortBy: state.filter.sortBy,
      sortDir: state.filter.sortDir,
      trashOnly: state.filter.trashOnly,
    );
    setFilter(reset);
  }

  void applyDominantColorSegment(ColorStripSegment segment) {
    final List<LibraryMetadataFilter> filters = dominantColorFilters(
      hue: segment.hue,
      sat: segment.sat,
    );
    setFilter(state.filter.withDominantColorFilters(filters));
  }

  Future<void> reloadTags() async {
    final int seq = ++_tagsSeq;
    final Stopwatch stopwatch = Stopwatch()..start();
    state = state.copyWith(tagsLoading: true, clearTagsError: true);
    try {
      final LibraryBackend backend = _requireBackend();
      final List<Object> results = await Future.wait<Object>(<Future<Object>>[
        backend.listTags(),
        backend.listTagFacets(),
      ]);
      if (seq != _tagsSeq || _disposed) return;
      stopwatch.stop();
      state = state.copyWith(
        tagTree: results[0] as List<LibraryTagNode>,
        tagFacets: results[1] as List<LibraryTagFacet>,
        tagsLoading: false,
        clearTagsError: true,
      );
    } catch (error, stackTrace) {
      if (seq != _tagsSeq || _disposed) return;
      state = state.copyWith(
        tagsLoading: false,
        tagsError: _mapError(error, stackTrace, 'library-tags', stopwatch),
      );
    }
  }

  Map<int, LibraryTag> _tagIndex() {
    final Map<int, LibraryTag> index = <int, LibraryTag>{};
    void visit(LibraryTagNode node) {
      index[node.tag.id] = node.tag;
      node.children.forEach(visit);
    }

    state.tagTree.forEach(visit);
    for (final LibraryAsset asset in state.items) {
      for (final LibraryTag tag in asset.tags) {
        index.putIfAbsent(tag.id, () => tag);
      }
    }
    return index;
  }

  List<ManualTagLink> _newlyAddedLinks(List<int> assetIds, List<int> tagIds) {
    final Map<int, LibraryTag> tags = _tagIndex();
    final Map<int, LibraryAsset> items = <int, LibraryAsset>{
      for (final LibraryAsset asset in state.items) asset.id: asset,
    };
    final List<ManualTagLink> links = <ManualTagLink>[];
    for (final int assetId in assetIds) {
      final LibraryAsset? asset = items[assetId];
      if (asset == null) continue;
      final Set<int> existing = asset.tags
          .map((LibraryTag tag) => tag.id)
          .toSet();
      for (final int tagId in tagIds) {
        if (existing.contains(tagId)) continue;
        links.add(
          ManualTagLink(
            assetId: assetId,
            tagId: tagId,
            assetName: asset.fileName,
            tagName: tags[tagId]?.name ?? '标签 #$tagId',
          ),
        );
      }
    }
    return links;
  }

  List<LibraryAsset> _patchAssetTags(
    List<LibraryAsset> items,
    Set<int> assetIds,
    Set<int> tagIds,
    Map<int, LibraryTag> tagIndex, {
    required bool remove,
  }) {
    return items
        .map((LibraryAsset asset) {
          if (!assetIds.contains(asset.id)) return asset;
          final List<LibraryTag> nextTags = <LibraryTag>[
            for (final LibraryTag tag in asset.tags)
              if (!(remove && tagIds.contains(tag.id))) tag,
          ];
          if (!remove) {
            final Set<int> existing = nextTags
                .map((LibraryTag tag) => tag.id)
                .toSet();
            for (final int tagId in tagIds) {
              if (existing.contains(tagId)) continue;
              final LibraryTag? known = tagIndex[tagId];
              if (known != null) nextTags.add(known);
            }
          }
          return asset.copyWith(tags: List<LibraryTag>.unmodifiable(nextTags));
        })
        .toList(growable: false);
  }

  /// 手工挂标签（D-11 单图 / D-12 批量共用）。成功后立即本地回写并刷新标签树与网格。
  Future<bool> assignTags({
    required List<int> assetIds,
    required List<int> tagIds,
  }) async {
    if (assetIds.isEmpty || tagIds.isEmpty) return false;
    final Stopwatch stopwatch = Stopwatch()..start();
    try {
      final List<ManualTagLink> links = _newlyAddedLinks(assetIds, tagIds);
      await _requireBackend().assignTags(assetIds: assetIds, tagIds: tagIds);
      if (_disposed) return false;
      final Map<int, LibraryTag> tagIndex = _tagIndex();
      final List<int> addedTagIds = tagIds
          .where((int id) => tagIndex.containsKey(id))
          .toList(growable: false);
      state = state.copyWith(
        items: _patchAssetTags(
          state.items,
          assetIds.toSet(),
          addedTagIds.toSet(),
          tagIndex,
          remove: false,
        ),
        lastTagUndo: links.isEmpty ? null : ManualTagUndo(links: links),
        clearTagUndo: links.isEmpty,
        clearError: true,
      );
      await Future.wait<void>(<Future<void>>[reloadTags(), refresh()]);
      return true;
    } catch (error, stackTrace) {
      if (_disposed) return false;
      state = state.copyWith(
        error: _mapError(error, stackTrace, 'library-assign-tags', stopwatch),
      );
      return false;
    }
  }

  /// 撤销上一笔手工打标（D-11）：按 tag 分组 `remove_tags`，仅移除本次真实新增的关联。
  Future<bool> undoLastManualTag() async {
    final ManualTagUndo? undo = state.lastTagUndo;
    if (undo == null || undo.links.isEmpty) return false;
    final Stopwatch stopwatch = Stopwatch()..start();
    try {
      final LibraryBackend backend = _requireBackend();
      final Map<int, Set<int>> assetsByTag = <int, Set<int>>{};
      for (final ManualTagLink link in undo.links) {
        assetsByTag.putIfAbsent(link.tagId, () => <int>{}).add(link.assetId);
      }
      for (final MapEntry<int, Set<int>> entry in assetsByTag.entries) {
        await backend.removeTags(
          assetIds: entry.value.toList(growable: false),
          tagIds: <int>[entry.key],
        );
      }
      if (_disposed) return false;
      final Map<int, LibraryTag> tagIndex = _tagIndex();
      final Set<int> undoAssetIds = undo.links
          .map((ManualTagLink link) => link.assetId)
          .toSet();
      final Set<int> undoTags = undo.links
          .map((ManualTagLink link) => link.tagId)
          .toSet();
      state = state.copyWith(
        items: _patchAssetTags(
          state.items,
          undoAssetIds,
          undoTags,
          tagIndex,
          remove: true,
        ),
        clearTagUndo: true,
        clearError: true,
      );
      await Future.wait<void>(<Future<void>>[reloadTags(), refresh()]);
      return true;
    } catch (error, stackTrace) {
      if (_disposed) return false;
      state = state.copyWith(
        error: _mapError(error, stackTrace, 'library-undo-tag', stopwatch),
      );
      return false;
    }
  }

  /// 按后端 `tag_ops` 批次撤销（D-12）：即使中间又有其他打标操作，
  /// 也只回滚 `batchId` 对应的那批关联。网格横幅默认撤销最近一笔，本方法
  /// 供批次历史 / 测试验证后端批次语义。
  Future<bool> undoTagBatch(int batchId) async {
    if (batchId <= 0) return false;
    final Stopwatch stopwatch = Stopwatch()..start();
    try {
      await _requireBackend().undoTagBatch(batchId);
      if (_disposed) return false;
      state = state.copyWith(clearTagUndo: true, clearError: true);
      await Future.wait<void>(<Future<void>>[reloadTags(), refresh()]);
      return true;
    } catch (error, stackTrace) {
      if (_disposed) return false;
      state = state.copyWith(
        error: _mapError(
          error,
          stackTrace,
          'library-undo-tag-batch',
          stopwatch,
        ),
      );
      return false;
    }
  }

  Future<bool> applyRating({
    required List<int> ids,
    required int rating,
  }) async {
    if (ids.isEmpty) return false;
    final Stopwatch stopwatch = Stopwatch()..start();
    try {
      await _requireBackend().setRating(ids: ids, rating: rating);
      if (_disposed) return false;
      final Set<int> hit = ids.toSet();
      state = state.copyWith(
        items: state.items
            .map(
              (LibraryAsset asset) => hit.contains(asset.id)
                  ? asset.copyWith(rating: rating)
                  : asset,
            )
            .toList(growable: false),
        clearError: true,
      );
      await refresh();
      return true;
    } catch (error, stackTrace) {
      if (_disposed) return false;
      state = state.copyWith(
        error: _mapError(error, stackTrace, 'library-set-rating', stopwatch),
      );
      return false;
    }
  }

  /// 批量收藏取反：只要有一张未收藏就全部收藏（与旧 ContextActionBar 一致）。
  Future<bool> toggleFavorite({required List<int> ids}) async {
    if (ids.isEmpty) return false;
    final Stopwatch stopwatch = Stopwatch()..start();
    final Map<int, LibraryAsset> byId = <int, LibraryAsset>{
      for (final LibraryAsset asset in state.items) asset.id: asset,
    };
    final bool nextFavorite = ids.any(
      (int id) => (byId[id]?.favorite ?? 0) == 0,
    );
    try {
      await _requireBackend().setFavorite(ids: ids, favorite: nextFavorite);
      if (_disposed) return false;
      final Set<int> hit = ids.toSet();
      state = state.copyWith(
        items: state.items
            .map(
              (LibraryAsset asset) => hit.contains(asset.id)
                  ? asset.copyWith(favorite: nextFavorite ? 1 : 0)
                  : asset,
            )
            .toList(growable: false),
        clearError: true,
      );
      return true;
    } catch (error, stackTrace) {
      if (_disposed) return false;
      state = state.copyWith(
        error: _mapError(error, stackTrace, 'library-set-favorite', stopwatch),
      );
      return false;
    }
  }

  /// Ctrl/⌘+A：全选当前筛选结果；触顶 100000 记 truncated / total（§4.6）。
  Future<void> selectAll() async {
    final int revisionAtRequest = state.revision;
    final LibraryFilter filter = state.filter;
    final int totalAtRequest = state.total;
    final Stopwatch stopwatch = Stopwatch()..start();
    try {
      final List<int> ids = await _requireBackend().listAssetIds(filter);
      if (_disposed || state.revision != revisionAtRequest) return;
      final bool truncated = ids.length >= selectAllLimit;
      ref
          .read(librarySelectionContractProvider)
          .setAll(
            ids,
            meta: SelectionMeta(
              truncated: truncated,
              total: truncated ? totalAtRequest : ids.length,
            ),
          );
    } catch (error, stackTrace) {
      if (_disposed) return;
      state = state.copyWith(
        error: _mapError(error, stackTrace, 'library-select-all', stopwatch),
      );
    }
  }

  /// Ctrl/⌘+I：反选；截断集合上反选没有定义，明确拒绝并提示。
  Future<void> invertSelection() async {
    final int revisionAtRequest = state.revision;
    final LibraryFilter filter = state.filter;
    final Stopwatch stopwatch = Stopwatch()..start();
    try {
      final List<int> ids = await _requireBackend().listAssetIds(filter);
      if (_disposed || state.revision != revisionAtRequest) return;
      if (ids.length >= selectAllLimit) {
        stopwatch.stop();
        state = state.copyWith(
          error: TeaAppError(
            code: TeaErrorCodes.invalidArg,
            message: '当前结果超过 100000 张，反选在截断集合上没有定义，请先收窄条件。',
            requestId: RequestId.next('library-invert'),
            durationMs: stopwatch.elapsedMilliseconds,
          ),
        );
        return;
      }
      ref
          .read(librarySelectionContractProvider)
          .invert(
            ids,
            meta: SelectionMeta(truncated: false, total: ids.length),
          );
    } catch (error, stackTrace) {
      if (_disposed) return;
      state = state.copyWith(
        error: _mapError(error, stackTrace, 'library-invert', stopwatch),
      );
    }
  }

  void reportError(Object error, {String operation = 'library-action'}) {
    state = state.copyWith(
      error: TeaAppError.from(
        error,
        requestId: RequestId.next(operation),
        durationMs: 0,
      ),
    );
  }

  void clearError() {
    if (state.error != null) {
      state = state.copyWith(clearError: true);
    }
  }

  void dismissTagUndo() {
    if (state.lastTagUndo != null) {
      state = state.copyWith(clearTagUndo: true);
    }
  }

  void setViewMode(LibraryViewMode mode) {
    if (mode == state.viewMode) return;
    state = state.copyWith(viewMode: mode);
  }

  void setColorStripConfig(ColorStripConfig config) {
    state = state.copyWith(colorStrip: config);
  }
}

final NotifierProvider<LibraryController, LibraryState>
libraryControllerProvider = NotifierProvider<LibraryController, LibraryState>(
  LibraryController.new,
);

/// 当前选中集按网格顺序排列；页面加载范围之外但仍被选中的 id 追加在末尾，
/// 保证批量操作不会悄悄漏掉跨筛选残留。
List<int> selectedIdsInOrder(LibraryState state, SelectionSnapshot snapshot) {
  final List<int> ordered = <int>[];
  final Set<int> seen = <int>{};
  for (final LibraryAsset asset in state.items) {
    if (snapshot.isSelected(asset.id) && seen.add(asset.id)) {
      ordered.add(asset.id);
    }
  }
  for (final int id in snapshot.selected) {
    if (seen.add(id)) ordered.add(id);
  }
  return ordered;
}
