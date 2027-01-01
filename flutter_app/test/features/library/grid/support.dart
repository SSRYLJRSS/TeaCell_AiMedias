import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_backend.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_filter.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_grid_workspace.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_models.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_selection.dart';

import '../../../helpers/fake_bridge_client.dart';
import '../../../helpers/pump_tea_app.dart';

LibraryAsset buildAsset(
  int id, {
  String? fileName,
  bool video = false,
  int rating = 0,
  int favorite = 0,
  List<LibraryTag> tags = const <LibraryTag>[],
  List<LibraryPaletteSegment> palette = const <LibraryPaletteSegment>[],
  String? placeholderPath,
  int? durationMs,
  int fileSize = 123456,
  int? width = 1920,
  int? height = 1080,
  int? dominantHue,
  int? dominantSat,
  int? dominantLum,
}) {
  final String resolvedName =
      fileName ?? (video ? 'clip$id.mp4' : 'asset$id.jpg');
  return LibraryAsset(
    id: id,
    filePath: 'C:/library/$resolvedName',
    fileName: resolvedName,
    fileExt: video ? 'mp4' : 'jpg',
    fileSize: fileSize,
    mimeType: video ? 'video/mp4' : 'image/jpeg',
    width: width,
    height: height,
    durationMs: durationMs ?? (video ? 125000 : null),
    createdAt: 1700000000000 + id,
    modifiedAt: 1700000000000 + id,
    placeholderPath: placeholderPath,
    palette: palette,
    dominantHue: dominantHue,
    dominantSat: dominantSat,
    dominantLum: dominantLum,
    favorite: favorite,
    rating: rating,
    tags: tags,
  );
}

LibraryTag buildTag(
  int id,
  String name, {
  String facetKey = 'custom',
  int totalCount = 0,
  int assetCount = 0,
  bool isSystem = false,
  String path = '',
  List<String> aliases = const <String>[],
}) {
  return LibraryTag(
    id: id,
    name: name,
    facetKey: facetKey,
    totalCount: totalCount,
    assetCount: assetCount,
    isSystem: isSystem,
    path: path,
    aliases: aliases,
  );
}

LibraryTagNode buildNode(
  LibraryTag tag, [
  List<LibraryTagNode> children = const <LibraryTagNode>[],
]) {
  return LibraryTagNode(tag: tag, children: children);
}

LibraryTagFacet buildFacet(
  String key,
  String displayName, {
  int sortOrder = 0,
  bool isSystem = false,
  String status = 'active',
}) {
  return LibraryTagFacet(
    key: key,
    displayName: displayName,
    sortOrder: sortOrder,
    isSystem: isSystem,
    status: status,
  );
}

LibraryPaletteSegment buildSegment(
  int r,
  int g,
  int b, {
  double ratio = 1,
  String? hex,
}) {
  String two(int value) => value.toRadixString(16).padLeft(2, '0');
  return LibraryPaletteSegment(
    hex: hex ?? '#${two(r)}${two(g)}${two(b)}',
    r: r,
    g: g,
    b: b,
    ratio: ratio,
  );
}

LibraryAssetPage buildPage(
  List<LibraryAsset> items, {
  int? total,
  List<String> warnings = const <String>[],
}) {
  final int resolvedTotal = total ?? items.length;
  return LibraryAssetPage(
    items: items,
    total: resolvedTotal,
    hasMore: items.length < resolvedTotal,
    warnings: warnings,
  );
}

/// 纯内存后端替身：记录全部调用，默认按请求真实回写素材/标签，便于走通
/// 控制器刷新与弹窗流程；每个方法都能注入异常或自定义结果。
class FakeLibraryBackend implements LibraryBackend {
  FakeLibraryBackend({
    List<LibraryAsset> assets = const <LibraryAsset>[],
    List<LibraryTagNode> tagTree = const <LibraryTagNode>[],
    List<LibraryTagFacet> tagFacets = const <LibraryTagFacet>[],
  }) : assets = List<LibraryAsset>.of(assets),
       tagTree = List<LibraryTagNode>.of(tagTree),
       tagFacets = List<LibraryTagFacet>.of(tagFacets);

  List<LibraryAsset> assets;
  List<LibraryTagNode> tagTree;
  List<LibraryTagFacet> tagFacets;
  int? totalOverride;
  List<String> pageWarnings = const <String>[];
  List<LibraryMoveTarget> moveTargets = const <LibraryMoveTarget>[];

  Future<LibraryAssetPage> Function(
    LibraryFilter filter,
    int offset,
    int limit,
  )?
  onListAssets;
  Future<List<int>> Function(LibraryFilter filter)? onListAssetIds;
  Future<List<LibraryTagNode>> Function()? onListTags;
  Future<List<LibraryTagFacet>> Function()? onListTagFacets;
  Future<void> Function(List<int> assetIds, List<int> tagIds)? onAssignTags;
  Future<void> Function(List<int> assetIds, List<int> tagIds)? onRemoveTags;
  Future<LibraryTag> Function(String name, String facetKey, int? parentId)?
  onCreateCanonicalTag;
  Future<int> Function(List<int> ids, int rating)? onSetRating;
  Future<int> Function(List<int> ids, bool favorite)? onSetFavorite;
  Future<String?> Function(int assetId, String kind, int? size)? onGetThumbnail;
  Future<List<String>> Function(List<int> ids)? onGetAssetUrls;
  Future<void> Function(String path)? onReveal;
  Future<void> Function(String path)? onOpenExternal;
  Future<LibraryDirectoryGrant?> Function()? onPickExportDirectory;
  Future<LibraryExportTask> Function(
    List<int> assetIds,
    String directoryRef,
    String layout,
  )?
  onExportLocalFiles;
  Future<LibraryExportReport> Function(int taskId)? onExportReport;
  Future<String> Function(List<int> assetIds, String directoryRef)?
  onExportCsvManifest;
  Future<List<LibraryMoveTarget>> Function()? onListMoveTargets;
  Future<LibraryMoveReport> Function(List<int> assetIds, String collectionRef)?
  onMoveAssets;
  Future<int> Function(int batchId)? onUndoTagBatch;
  Future<List<LibraryTagOp>> Function(int limit)? onRecentTagOps;

  final List<({LibraryFilter filter, int offset, int limit})> listAssetsCalls =
      <({LibraryFilter filter, int offset, int limit})>[];
  final List<LibraryFilter> listAssetIdsCalls = <LibraryFilter>[];
  final List<({List<int> assetIds, List<int> tagIds, int batchId})>
  assignCalls = <({List<int> assetIds, List<int> tagIds, int batchId})>[];
  final List<({List<int> assetIds, List<int> tagIds})> removeCalls =
      <({List<int> assetIds, List<int> tagIds})>[];
  final List<({String name, String facetKey, int? parentId})> createTagCalls =
      <({String name, String facetKey, int? parentId})>[];
  final List<({List<int> ids, int rating})> setRatingCalls =
      <({List<int> ids, int rating})>[];
  final List<({List<int> ids, bool favorite})> setFavoriteCalls =
      <({List<int> ids, bool favorite})>[];
  final List<({int assetId, String kind, int? size})> thumbnailCalls =
      <({int assetId, String kind, int? size})>[];
  final List<List<int>> getAssetUrlsCalls = <List<int>>[];
  final List<String> revealCalls = <String>[];
  final List<String> openExternalCalls = <String>[];
  int pickDirectoryCalls = 0;
  final List<({List<int> assetIds, String directoryRef, String layout})>
  exportLocalFilesCalls =
      <({List<int> assetIds, String directoryRef, String layout})>[];
  final List<int> exportReportCalls = <int>[];
  final List<({List<int> assetIds, String directoryRef})>
  exportCsvManifestCalls = <({List<int> assetIds, String directoryRef})>[];
  int listMoveTargetsCalls = 0;
  final List<({List<int> assetIds, String collectionRef})> moveAssetsCalls =
      <({List<int> assetIds, String collectionRef})>[];
  final List<int> undoTagBatchCalls = <int>[];
  final List<int> recentTagOpsCalls = <int>[];

  int _nextBatchId = 0;
  int _nextTagId = 9000;
  int _nextTaskId = 0;
  final Map<int, LibraryExportTask> _tasks = <int, LibraryExportTask>{};
  final Map<int, List<int>> _taskAssetIds = <int, List<int>>{};

  Map<int, LibraryTag> _tagIndex() {
    final Map<int, LibraryTag> index = <int, LibraryTag>{};
    void visit(LibraryTagNode node) {
      index[node.tag.id] = node.tag;
      node.children.forEach(visit);
    }

    tagTree.forEach(visit);
    return index;
  }

  LibraryTag _withCounts(LibraryTag tag, int delta) {
    if (delta == 0) return tag;
    int clamped(int value) => value + delta < 0 ? 0 : value + delta;
    return LibraryTag(
      id: tag.id,
      name: tag.name,
      facetKey: tag.facetKey,
      parentId: tag.parentId,
      status: tag.status,
      isSystem: tag.isSystem,
      assetCount: clamped(tag.assetCount),
      totalCount: clamped(tag.totalCount),
      aliases: tag.aliases,
      path: tag.path,
      facetEffective: tag.facetEffective,
    );
  }

  void _bumpTagCounts(Map<int, int> deltas) {
    if (deltas.isEmpty) return;
    LibraryTagNode mapNode(LibraryTagNode node) {
      final int? delta = deltas[node.tag.id];
      return LibraryTagNode(
        tag: delta == null ? node.tag : _withCounts(node.tag, delta),
        children: node.children.map(mapNode).toList(growable: false),
      );
    }

    tagTree = tagTree.map(mapNode).toList(growable: false);
  }

  String _fileNameFor(int assetId) {
    for (final LibraryAsset asset in assets) {
      if (asset.id == assetId) return asset.fileName;
    }
    return 'asset-$assetId';
  }

  void _assignDefault(List<int> assetIds, List<int> tagIds) {
    final Map<int, LibraryTag> index = _tagIndex();
    final Set<int> assetSet = assetIds.toSet();
    final Set<int> tagSet = tagIds.toSet();
    final Map<int, int> deltas = <int, int>{};
    for (int i = 0; i < assets.length; i++) {
      final LibraryAsset asset = assets[i];
      if (!assetSet.contains(asset.id)) continue;
      final Set<int> existing = asset.tags
          .map((LibraryTag tag) => tag.id)
          .toSet();
      final List<LibraryTag> next = List<LibraryTag>.of(asset.tags);
      for (final int tagId in tagSet) {
        if (existing.contains(tagId)) continue;
        final LibraryTag? tag = index[tagId];
        if (tag == null) continue;
        next.add(tag);
        deltas[tagId] = (deltas[tagId] ?? 0) + 1;
      }
      assets[i] = asset.copyWith(tags: List<LibraryTag>.unmodifiable(next));
    }
    _bumpTagCounts(deltas);
  }

  void _removeDefault(List<int> assetIds, List<int> tagIds) {
    final Set<int> assetSet = assetIds.toSet();
    final Set<int> tagSet = tagIds.toSet();
    final Map<int, int> deltas = <int, int>{};
    for (int i = 0; i < assets.length; i++) {
      final LibraryAsset asset = assets[i];
      if (!assetSet.contains(asset.id)) continue;
      final List<LibraryTag> removed = asset.tags
          .where((LibraryTag tag) => tagSet.contains(tag.id))
          .toList(growable: false);
      if (removed.isEmpty) continue;
      for (final LibraryTag tag in removed) {
        deltas[tag.id] = (deltas[tag.id] ?? 0) - 1;
      }
      assets[i] = asset.copyWith(
        tags: List<LibraryTag>.unmodifiable(
          asset.tags.where((LibraryTag tag) => !tagSet.contains(tag.id)),
        ),
      );
    }
    _bumpTagCounts(deltas);
  }

  @override
  Future<LibraryAssetPage> listAssets(
    LibraryFilter filter, {
    required int offset,
    required int limit,
  }) async {
    listAssetsCalls.add((filter: filter, offset: offset, limit: limit));
    final Future<LibraryAssetPage> Function(LibraryFilter, int, int)? handler =
        onListAssets;
    if (handler != null) return handler(filter, offset, limit);
    final List<LibraryAsset> slice = offset >= assets.length
        ? const <LibraryAsset>[]
        : assets.skip(offset).take(limit).toList(growable: false);
    return buildPage(
      slice,
      total: totalOverride ?? assets.length,
      warnings: pageWarnings,
    );
  }

  @override
  Future<List<int>> listAssetIds(LibraryFilter filter) async {
    listAssetIdsCalls.add(filter);
    final Future<List<int>> Function(LibraryFilter)? handler = onListAssetIds;
    if (handler != null) return handler(filter);
    return assets.map((LibraryAsset asset) => asset.id).toList(growable: false);
  }

  @override
  Future<List<LibraryTagNode>> listTags() async {
    final Future<List<LibraryTagNode>> Function()? handler = onListTags;
    if (handler != null) return handler();
    return List<LibraryTagNode>.unmodifiable(tagTree);
  }

  @override
  Future<List<LibraryTagFacet>> listTagFacets() async {
    final Future<List<LibraryTagFacet>> Function()? handler = onListTagFacets;
    if (handler != null) return handler();
    return List<LibraryTagFacet>.unmodifiable(tagFacets);
  }

  @override
  Future<void> assignTags({
    required List<int> assetIds,
    required List<int> tagIds,
  }) async {
    final int batchId = ++_nextBatchId;
    assignCalls.add((
      assetIds: List<int>.unmodifiable(assetIds),
      tagIds: List<int>.unmodifiable(tagIds),
      batchId: batchId,
    ));
    final Future<void> Function(List<int>, List<int>)? handler = onAssignTags;
    if (handler != null) {
      await handler(assetIds, tagIds);
    } else {
      _assignDefault(assetIds, tagIds);
    }
  }

  @override
  Future<void> removeTags({
    required List<int> assetIds,
    required List<int> tagIds,
  }) async {
    removeCalls.add((
      assetIds: List<int>.unmodifiable(assetIds),
      tagIds: List<int>.unmodifiable(tagIds),
    ));
    final Future<void> Function(List<int>, List<int>)? handler = onRemoveTags;
    if (handler != null) {
      await handler(assetIds, tagIds);
    } else {
      _removeDefault(assetIds, tagIds);
    }
  }

  @override
  Future<LibraryTag> createCanonicalTag({
    required String name,
    required String facetKey,
    int? parentId,
  }) async {
    createTagCalls.add((name: name, facetKey: facetKey, parentId: parentId));
    final Future<LibraryTag> Function(String, String, int?)? handler =
        onCreateCanonicalTag;
    if (handler != null) return handler(name, facetKey, parentId);
    final LibraryTag created = LibraryTag(
      id: _nextTagId++,
      name: name,
      facetKey: facetKey,
      parentId: parentId,
    );
    tagTree = <LibraryTagNode>[...tagTree, LibraryTagNode(tag: created)];
    return created;
  }

  @override
  Future<int> setRating({required List<int> ids, required int rating}) async {
    setRatingCalls.add((ids: List<int>.unmodifiable(ids), rating: rating));
    final Future<int> Function(List<int>, int)? handler = onSetRating;
    if (handler != null) return handler(ids, rating);
    final Set<int> hit = ids.toSet();
    for (int i = 0; i < assets.length; i++) {
      if (hit.contains(assets[i].id)) {
        assets[i] = assets[i].copyWith(rating: rating);
      }
    }
    return ids.length;
  }

  @override
  Future<int> setFavorite({
    required List<int> ids,
    required bool favorite,
  }) async {
    setFavoriteCalls.add((
      ids: List<int>.unmodifiable(ids),
      favorite: favorite,
    ));
    final Future<int> Function(List<int>, bool)? handler = onSetFavorite;
    if (handler != null) return handler(ids, favorite);
    final Set<int> hit = ids.toSet();
    for (int i = 0; i < assets.length; i++) {
      if (hit.contains(assets[i].id)) {
        assets[i] = assets[i].copyWith(favorite: favorite ? 1 : 0);
      }
    }
    return ids.length;
  }

  @override
  Future<String?> getThumbnail({
    required int assetId,
    String kind = 'hd',
    int? size,
  }) async {
    thumbnailCalls.add((assetId: assetId, kind: kind, size: size));
    final Future<String?> Function(int, String, int?)? handler = onGetThumbnail;
    if (handler != null) return handler(assetId, kind, size);
    return null;
  }

  @override
  Future<List<String>> getAssetUrls(List<int> ids) async {
    getAssetUrlsCalls.add(List<int>.unmodifiable(ids));
    final Future<List<String>> Function(List<int>)? handler = onGetAssetUrls;
    if (handler != null) return handler(ids);
    return <String>[for (final int id in ids) 'C:/library/${_fileNameFor(id)}'];
  }

  @override
  Future<void> revealInFolder(String path) async {
    revealCalls.add(path);
    final Future<void> Function(String)? handler = onReveal;
    if (handler != null) await handler(path);
  }

  @override
  Future<void> openFileExternal(String path) async {
    openExternalCalls.add(path);
    final Future<void> Function(String)? handler = onOpenExternal;
    if (handler != null) await handler(path);
  }

  @override
  Future<LibraryDirectoryGrant?> pickExportDirectory() async {
    pickDirectoryCalls += 1;
    final Future<LibraryDirectoryGrant?> Function()? handler =
        onPickExportDirectory;
    if (handler != null) return handler();
    return null;
  }

  @override
  Future<LibraryExportTask> exportLocalFiles({
    required List<int> assetIds,
    required String directoryRef,
    required String layout,
  }) async {
    exportLocalFilesCalls.add((
      assetIds: List<int>.unmodifiable(assetIds),
      directoryRef: directoryRef,
      layout: layout,
    ));
    final Future<LibraryExportTask> Function(List<int>, String, String)?
    handler = onExportLocalFiles;
    if (handler != null) return handler(assetIds, directoryRef, layout);
    final int taskId = ++_nextTaskId;
    final LibraryExportTask task = LibraryExportTask(
      id: taskId,
      status: 'done',
      total: assetIds.length,
      done: assetIds.length,
      destDir: '/out',
    );
    _tasks[taskId] = task;
    _taskAssetIds[taskId] = List<int>.of(assetIds);
    return task;
  }

  @override
  Future<LibraryExportReport> exportReport(int taskId) async {
    exportReportCalls.add(taskId);
    final Future<LibraryExportReport> Function(int)? handler = onExportReport;
    if (handler != null) return handler(taskId);
    final LibraryExportTask task =
        _tasks[taskId] ??
        LibraryExportTask(
          id: taskId,
          status: 'done',
          total: 0,
          done: 0,
          destDir: '/out',
        );
    final List<int> ids = _taskAssetIds[taskId] ?? const <int>[];
    final List<LibraryExportItem> items = <LibraryExportItem>[
      for (int i = 0; i < ids.length; i++)
        LibraryExportItem(
          id: ids[i],
          fileName: _fileNameFor(ids[i]),
          state: 'copied',
        ),
    ];
    return LibraryExportReport(
      task: task,
      counts: LibraryExportCounts(copied: items.length, failed: 0, skipped: 0),
      items: items,
    );
  }

  @override
  Future<String> exportCsvManifest({
    required List<int> assetIds,
    required String directoryRef,
  }) async {
    exportCsvManifestCalls.add((
      assetIds: List<int>.unmodifiable(assetIds),
      directoryRef: directoryRef,
    ));
    final Future<String> Function(List<int>, String)? handler =
        onExportCsvManifest;
    if (handler != null) return handler(assetIds, directoryRef);
    return '/out/manifest.csv';
  }

  @override
  Future<List<LibraryMoveTarget>> listMoveTargets() async {
    listMoveTargetsCalls += 1;
    final Future<List<LibraryMoveTarget>> Function()? handler =
        onListMoveTargets;
    if (handler != null) return handler();
    return List<LibraryMoveTarget>.unmodifiable(moveTargets);
  }

  @override
  Future<LibraryMoveReport> moveAssets({
    required List<int> assetIds,
    required String collectionRef,
  }) async {
    moveAssetsCalls.add((
      assetIds: List<int>.unmodifiable(assetIds),
      collectionRef: collectionRef,
    ));
    final Future<LibraryMoveReport> Function(List<int>, String)? handler =
        onMoveAssets;
    if (handler != null) return handler(assetIds, collectionRef);
    final LibraryMoveTarget? target = moveTargets
        .where((LibraryMoveTarget item) => item.collectionRef == collectionRef)
        .firstOrNull;
    final List<LibraryMoveItem> items = <LibraryMoveItem>[
      for (final int id in assetIds)
        LibraryMoveItem(
          itemId: 'op-$id',
          assetId: id,
          fileName: _fileNameFor(id),
          state: 'committed',
        ),
    ];
    return LibraryMoveReport(
      operationRef: 'move-1',
      collectionPath: target?.relativePath ?? '/sub',
      moved: assetIds.length,
      failed: 0,
      unknown: 0,
      skipped: 0,
      cancelled: false,
      items: items,
    );
  }

  @override
  Future<int> undoTagBatch(int batchId) async {
    undoTagBatchCalls.add(batchId);
    final Future<int> Function(int)? handler = onUndoTagBatch;
    if (handler != null) return handler(batchId);
    int removed = 0;
    for (final ({List<int> assetIds, List<int> tagIds, int batchId}) call
        in assignCalls.where(
          (({List<int> assetIds, List<int> tagIds, int batchId}) call) =>
              call.batchId == batchId,
        )) {
      final Set<int> assetSet = call.assetIds.toSet();
      final Set<int> tagSet = call.tagIds.toSet();
      for (int i = 0; i < assets.length; i++) {
        final LibraryAsset asset = assets[i];
        if (!assetSet.contains(asset.id)) continue;
        final List<LibraryTag> hit = asset.tags
            .where((LibraryTag tag) => tagSet.contains(tag.id))
            .toList(growable: false);
        if (hit.isEmpty) continue;
        removed += hit.length;
        assets[i] = asset.copyWith(
          tags: List<LibraryTag>.unmodifiable(
            asset.tags.where((LibraryTag tag) => !tagSet.contains(tag.id)),
          ),
        );
      }
    }
    return removed;
  }

  @override
  Future<List<LibraryTagOp>> recentTagOps({int limit = 100}) async {
    recentTagOpsCalls.add(limit);
    final Future<List<LibraryTagOp>> Function(int)? handler = onRecentTagOps;
    if (handler != null) return handler(limit);
    return const <LibraryTagOp>[];
  }
}

/// 用茶馆主题与统一 ProviderScope 挂载完整网格工作区。
Future<TeaAppHarness> pumpLibraryWorkspace(
  WidgetTester tester, {
  required FakeLibraryBackend backend,
  SelectionContract? selection,
  ViewerLauncher? viewer,
  FakeBridgeClient? bridge,
  Size size = TeaTestViewport.standard,
  ThemeMode themeMode = ThemeMode.light,
  bool settle = true,
}) {
  final List<Override> overrides = <Override>[
    libraryBackendProvider.overrideWithValue(backend),
    if (selection != null)
      librarySelectionContractProvider.overrideWithValue(selection),
    if (viewer != null) libraryViewerLauncherProvider.overrideWithValue(viewer),
  ];
  return pumpTeaPage(
    tester,
    page: const Scaffold(body: LibraryGridWorkspace()),
    bridge: bridge,
    size: size,
    themeMode: themeMode,
    settle: settle,
    overrides: overrides,
  );
}

/// 供悬浮卡片测试使用的最小 MaterialApp 包装。
Widget teaTestWrapper(Widget child, {ThemeMode themeMode = ThemeMode.light}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: TeaTheme.light(),
    darkTheme: TeaTheme.dark(),
    themeMode: themeMode,
    home: Scaffold(body: child),
  );
}
