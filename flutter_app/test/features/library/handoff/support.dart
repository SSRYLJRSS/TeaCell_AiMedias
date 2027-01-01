import 'package:teacell_ai_media_manager/features/library/handoff/handoff.dart';
import 'package:teacell_ai_media_manager/features/library/trash/trash.dart';

/// 交接 / 结果视图测试替身：记录调用参数并可注入同步或挂起结果。
class FakeHandoffGateway implements HandoffGateway {
  final List<({String query, List<int> assetIds, int total})>
      snapshotRequests = <({String query, List<int> assetIds, int total})>[];
  final List<String> summaryRequests = <String>[];
  final List<({String selectionRef, int offset, int limit})> pageRequests =
      <({String selectionRef, int offset, int limit})>[];
  final List<String> createdTitles = <String>[];
  final List<({String conversationRef, String kind, String reference})>
      linkRequests =
      <({String conversationRef, String kind, String reference})>[];

  Future<SelectionView> Function(String query, List<int> assetIds, int total)?
      onSnapshot;
  Future<SelectionSummary> Function(String selectionRef)? onSummary;
  Future<SelectionPage> Function(String selectionRef, int offset, int limit)?
      onPage;
  Future<String> Function(String title)? onCreateConversation;
  Future<void> Function(String conversationRef, String kind, String reference)?
      onLinkConversation;

  int get snapshotCalls => snapshotRequests.length;
  int get summaryCalls => summaryRequests.length;
  int get pageCalls => pageRequests.length;
  int get createCalls => createdTitles.length;
  int get linkCalls => linkRequests.length;

  @override
  Future<SelectionView> snapshotSelection({
    required String query,
    required List<int> assetIds,
    required int total,
  }) async {
    snapshotRequests.add((
      query: query,
      assetIds: List<int>.unmodifiable(assetIds),
      total: total,
    ));
    final Future<SelectionView> Function(
      String,
      List<int>,
      int,
    )? handler = onSnapshot;
    if (handler != null) return handler(query, assetIds, total);
    return SelectionView(
      selectionRef: 'sel_1',
      total: assetIds.length,
      truncated: false,
    );
  }

  @override
  Future<SelectionSummary> summarySelection(String selectionRef) async {
    summaryRequests.add(selectionRef);
    final Future<SelectionSummary> Function(String)? handler = onSummary;
    if (handler != null) return handler(selectionRef);
    return resultSummary(selectionRef: selectionRef);
  }

  @override
  Future<SelectionPage> pageSelection({
    required String selectionRef,
    required int offset,
    required int limit,
  }) async {
    pageRequests.add((
      selectionRef: selectionRef,
      offset: offset,
      limit: limit,
    ));
    final Future<SelectionPage> Function(String, int, int)? handler = onPage;
    if (handler != null) return handler(selectionRef, offset, limit);
    return resultPage(selectionRef: selectionRef);
  }

  @override
  Future<String> createConversation(String title) async {
    createdTitles.add(title);
    final Future<String> Function(String)? handler = onCreateConversation;
    if (handler != null) return handler(title);
    return 'conv_created';
  }

  @override
  Future<void> linkConversation({
    required String conversationRef,
    required String kind,
    required String reference,
  }) async {
    linkRequests.add((
      conversationRef: conversationRef,
      kind: kind,
      reference: reference,
    ));
    final Future<void> Function(String, String, String)? handler =
        onLinkConversation;
    if (handler != null) {
      await handler(conversationRef, kind, reference);
    }
  }
}

SelectionAsset resultAsset(int id, {String? fileName, bool video = false}) {
  return SelectionAsset(
    id: id,
    fileName: fileName ?? '素材$id.jpg',
    filePath: 'C:/library/素材$id.jpg',
    fileExt: video ? 'mp4' : 'jpg',
    mimeType: video ? 'video/mp4' : 'image/jpeg',
    width: 1920,
    height: 1080,
    durationMs: video ? 125000 : null,
    fileSize: 123456,
  );
}

SelectionPage resultPage({
  String selectionRef = 'sel_1',
  String query = '素材库中的选择',
  int snapshot = 0,
  int available = 0,
  int missing = 0,
  bool truncated = false,
  List<SelectionAsset> items = const <SelectionAsset>[],
  int? nextOffset,
}) {
  return SelectionPage(
    selectionRef: selectionRef,
    total: snapshot,
    truncated: truncated,
    snapshot: snapshot,
    available: available,
    missing: missing,
    query: query,
    items: items,
    nextOffset: nextOffset,
  );
}

SelectionSummary resultSummary({
  String selectionRef = 'sel_1',
  int total = 0,
  int snapshot = 0,
  int available = 0,
  int missing = 0,
  bool truncated = false,
  String query = '素材库中的选择',
}) {
  return SelectionSummary(
    selectionRef: selectionRef,
    total: total,
    truncated: truncated,
    snapshot: snapshot,
    available: available,
    missing: missing,
    query: query,
  );
}

/// 回收站 / 删除测试替身：记录调用并可注入逐项结果或错误。
class FakeTrashGateway implements TrashGateway {
  List<TrashEntry> entries = <TrashEntry>[];

  Future<List<TrashEntry>> Function()? onListTrash;
  Future<List<TrashEntry>> Function(List<int> ids)? onRetention;
  Future<RestoreReport> Function(List<int> ids)? onRestore;
  Future<EmptyReport> Function(List<int> ids)? onEmpty;
  Future<DeleteResult> Function(List<int> ids, DeleteStrategy strategy)?
      onDelete;

  final List<List<int>> retentionRequests = <List<int>>[];
  final List<List<int>> restoreRequests = <List<int>>[];
  final List<List<int>> emptyRequests = <List<int>>[];
  final List<List<int>> deleteRequests = <List<int>>[];
  final List<DeleteStrategy> deleteStrategies = <DeleteStrategy>[];
  int listCalls = 0;

  int get retentionCalls => retentionRequests.length;
  int get restoreCalls => restoreRequests.length;
  int get emptyCalls => emptyRequests.length;
  int get deleteCalls => deleteRequests.length;

  @override
  Future<List<TrashEntry>> listTrash() async {
    listCalls += 1;
    final Future<List<TrashEntry>> Function()? handler = onListTrash;
    if (handler != null) return handler();
    return List<TrashEntry>.of(entries);
  }

  @override
  Future<List<TrashEntry>> trashRetention(List<int> ids) async {
    retentionRequests.add(List<int>.unmodifiable(ids));
    final Future<List<TrashEntry>> Function(List<int>)? handler =
        onRetention;
    if (handler != null) return handler(ids);
    return entries
        .where((TrashEntry entry) => ids.contains(entry.assetId))
        .toList(growable: false);
  }

  @override
  Future<RestoreReport> restoreAssets(List<int> assetIds) async {
    restoreRequests.add(List<int>.unmodifiable(assetIds));
    final Future<RestoreReport> Function(List<int>)? handler = onRestore;
    if (handler != null) return handler(assetIds);
    return restoreReport(
      items: <RestoreItem>[
        for (final int id in assetIds)
          restoreItem(
            id,
            fileName: _knownName(id),
            state: 'succeeded',
          ),
      ],
    );
  }

  @override
  Future<EmptyReport> emptyTrash(List<int> assetIds) async {
    emptyRequests.add(List<int>.unmodifiable(assetIds));
    final Future<EmptyReport> Function(List<int>)? handler = onEmpty;
    if (handler != null) return handler(assetIds);
    return emptyReport(
      items: <EmptyItem>[
        for (final int id in assetIds)
          EmptyItem(
            itemId: 'empty_$id',
            assetId: id,
            fileName: _knownName(id),
            state: 'succeeded',
          ),
      ],
    );
  }

  @override
  Future<DeleteResult> deleteAssets(
    List<int> ids,
    DeleteStrategy strategy,
  ) async {
    deleteRequests.add(List<int>.unmodifiable(ids));
    deleteStrategies.add(strategy);
    final Future<DeleteResult> Function(List<int>, DeleteStrategy)? handler =
        onDelete;
    if (handler != null) return handler(ids, strategy);
    return DeleteResult(deleted: ids.length, failedFiles: const <int>[]);
  }

  String _knownName(int id) {
    for (final TrashEntry entry in entries) {
      if (entry.assetId == id) return entry.fileName;
    }
    return '素材$id.jpg';
  }
}

TrashEntry trashEntry(
  int id, {
  String? fileName,
  int retentionDays = 30,
  int deletedAt = 1767225600000,
}) {
  return TrashEntry(
    assetId: id,
    fileName: fileName ?? '素材$id.jpg',
    filePath: 'C:/library/素材$id.jpg',
    deletedAt: deletedAt,
    expiresAt: deletedAt + retentionDays * 86400000,
    retentionDays: retentionDays,
  );
}

RestoreItem restoreItem(
  int assetId, {
  required String fileName,
  required String state,
  String? errorCode,
  String? detail,
}) {
  return RestoreItem(
    itemId: 'restore_$assetId',
    assetId: assetId,
    fileName: fileName,
    state: state,
    errorCode: errorCode,
    detail: detail,
  );
}

RestoreReport restoreReport({
  List<RestoreItem> items = const <RestoreItem>[],
  int? restored,
  int? failed,
  int? unknown,
  int? skipped,
  bool cancelled = false,
}) {
  return RestoreReport(
    operationRef: 'op_restore',
    restored:
        restored ??
        items.where((RestoreItem item) => item.state == 'succeeded').length,
    failed:
        failed ??
        items.where((RestoreItem item) => item.state == 'failed').length,
    unknown:
        unknown ??
        items
            .where((RestoreItem item) => item.state == 'outcome_unknown')
            .length,
    skipped:
        skipped ??
        items.where((RestoreItem item) => item.state == 'skipped').length,
    cancelled: cancelled,
    items: items,
  );
}

EmptyItem emptyItem(
  int assetId, {
  required String fileName,
  required String state,
  String? errorCode,
  String? detail,
}) {
  return EmptyItem(
    itemId: 'empty_$assetId',
    assetId: assetId,
    fileName: fileName,
    state: state,
    errorCode: errorCode,
    detail: detail,
  );
}

EmptyReport emptyReport({
  List<EmptyItem> items = const <EmptyItem>[],
  int? removed,
  int? failed,
  int? missing,
  int? unknown,
  int? skipped,
  bool cancelled = false,
}) {
  return EmptyReport(
    operationRef: 'op_empty',
    removed:
        removed ??
        items.where((EmptyItem item) => item.state == 'succeeded').length,
    failed:
        failed ??
        items.where((EmptyItem item) => item.state == 'failed').length,
    missing: missing ?? 0,
    unknown:
        unknown ??
        items
            .where((EmptyItem item) => item.state == 'outcome_unknown')
            .length,
    skipped:
        skipped ??
        items.where((EmptyItem item) => item.state == 'skipped').length,
    cancelled: cancelled,
    items: items,
  );
}
