import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';

import 'trash_gateway.dart';
import 'trash_models.dart';

/// 回收站界面状态。
@immutable
class TrashUiState {
  const TrashUiState({
    this.entries = const <TrashEntry>[],
    this.selectedIds = const <int>{},
    this.loading = false,
    this.restoring = false,
    this.purging = false,
    this.deleting = false,
    this.loadError,
    this.restoreReport,
    this.restoreError,
    this.purgeReport,
    this.purgeError,
    this.lastPurgeIds = const <int>[],
    this.deleteResult,
    this.deleteError,
  });

  static const Object _unset = Object();

  final List<TrashEntry> entries;
  final Set<int> selectedIds;
  final bool loading;
  final bool restoring;
  final bool purging;
  final bool deleting;
  final TeaAppError? loadError;
  final RestoreReport? restoreReport;
  final TeaAppError? restoreError;
  final EmptyReport? purgeReport;
  final TeaAppError? purgeError;
  final List<int> lastPurgeIds;
  final DeleteResult? deleteResult;
  final TeaAppError? deleteError;

  bool get busy => restoring || purging || deleting;

  /// 保留天数：优先取当前回收站条目返回的设置值，默认 30 天。
  int get retentionDays => entries.isEmpty ? 30 : entries.first.retentionDays;

  TrashUiState copyWith({
    List<TrashEntry>? entries,
    Set<int>? selectedIds,
    bool? loading,
    bool? restoring,
    bool? purging,
    bool? deleting,
    Object? loadError = _unset,
    Object? restoreReport = _unset,
    Object? restoreError = _unset,
    Object? purgeReport = _unset,
    Object? purgeError = _unset,
    List<int>? lastPurgeIds,
    Object? deleteResult = _unset,
    Object? deleteError = _unset,
  }) {
    return TrashUiState(
      entries: entries ?? this.entries,
      selectedIds: selectedIds ?? this.selectedIds,
      loading: loading ?? this.loading,
      restoring: restoring ?? this.restoring,
      purging: purging ?? this.purging,
      deleting: deleting ?? this.deleting,
      loadError: identical(loadError, _unset)
          ? this.loadError
          : loadError as TeaAppError?,
      restoreReport: identical(restoreReport, _unset)
          ? this.restoreReport
          : restoreReport as RestoreReport?,
      restoreError: identical(restoreError, _unset)
          ? this.restoreError
          : restoreError as TeaAppError?,
      purgeReport: identical(purgeReport, _unset)
          ? this.purgeReport
          : purgeReport as EmptyReport?,
      purgeError: identical(purgeError, _unset)
          ? this.purgeError
          : purgeError as TeaAppError?,
      lastPurgeIds: lastPurgeIds ?? this.lastPurgeIds,
      deleteResult: identical(deleteResult, _unset)
          ? this.deleteResult
          : deleteResult as DeleteResult?,
      deleteError: identical(deleteError, _unset)
          ? this.deleteError
          : deleteError as TeaAppError?,
    );
  }
}

TeaAppError _appError(Object error, String operation, StackTrace stackTrace) {
  if (error is TeaAppError) return error;
  return TeaAppError.from(
    error,
    requestId: RequestId.next(operation),
    durationMs: 0,
    stackTrace: stackTrace,
  );
}

class TrashNotifier extends Notifier<TrashUiState> {
  @override
  TrashUiState build() => const TrashUiState();

  Future<void> load() async {
    if (state.loading || state.busy) return;
    state = state.copyWith(loading: true, loadError: null);
    final TrashGateway gateway = ref.read(trashGatewayProvider);
    try {
      final List<TrashEntry> entries = await teaGuard<List<TrashEntry>>(
        gateway.listTrash,
        operation: 'trash-list',
      );
      final Set<int> presentIds = <int>{
        for (final TrashEntry entry in entries) entry.assetId,
      };
      state = state.copyWith(
        loading: false,
        entries: List<TrashEntry>.unmodifiable(entries),
        selectedIds: <int>{
          for (final int id in state.selectedIds)
            if (presentIds.contains(id)) id,
        },
      );
    } catch (error, stackTrace) {
      state = state.copyWith(
        loading: false,
        loadError: _appError(error, 'trash-list', stackTrace),
      );
    }
  }

  void toggleSelected(int assetId) {
    if (state.busy) return;
    final Set<int> next = <int>{...state.selectedIds};
    if (next.contains(assetId)) {
      next.remove(assetId);
    } else {
      next.add(assetId);
    }
    state = state.copyWith(selectedIds: Set<int>.unmodifiable(next));
  }

  void clearSelection() {
    if (state.busy) return;
    state = state.copyWith(selectedIds: const <int>{});
  }

  /// 恢复选中项：只移除 `state == 'succeeded'` 的条目；失败 / 结果不明 /
  /// 跳过的项仍留在回收站并保持选中，便于用户核对。后端整体拒绝时列表与选择
  /// 原样保留，仅记录 [TrashUiState.restoreError]。
  Future<void> restoreSelected() async {
    final List<int> ids = state.entries
        .where((TrashEntry entry) => state.selectedIds.contains(entry.assetId))
        .map((TrashEntry entry) => entry.assetId)
        .toList(growable: false);
    if (ids.isEmpty || state.busy) return;
    state = state.copyWith(
      restoring: true,
      restoreError: null,
      restoreReport: null,
    );
    final TrashGateway gateway = ref.read(trashGatewayProvider);
    try {
      final RestoreReport report = await teaGuard<RestoreReport>(
        () => gateway.restoreAssets(ids),
        operation: 'trash-restore',
      );
      final Set<int> restoredIds = <int>{
        for (final RestoreItem item in report.items)
          if (item.state == 'succeeded') item.assetId,
      };
      final List<TrashEntry> remaining = state.entries
          .where(
            (TrashEntry entry) => !restoredIds.contains(entry.assetId),
          )
          .toList(growable: false);
      // 结果不确定的项也算「未落定」：它们可能仍在回收站，选中态必须保留，
      // 否则用户核对时找不到这些素材。
      final bool unsettled =
          report.failed > 0 || report.unknown > 0 || report.skipped > 0;
      final Set<int> nextSelected = unsettled
          ? <int>{
              for (final RestoreItem item in report.items)
                if (item.state != 'succeeded') item.assetId,
            }
          : const <int>{};
      state = state.copyWith(
        restoring: false,
        entries: remaining,
        selectedIds: Set<int>.unmodifiable(nextSelected),
        restoreReport: report,
      );
    } catch (error, stackTrace) {
      state = state.copyWith(
        restoring: false,
        restoreError: _appError(error, 'trash-restore', stackTrace),
      );
    }
  }

  /// 永久清空冻结的 [ids]：只移除逐项 `succeeded` 的条目；失败 / 缺失 /
  /// 结果不明 / 未处理项仍留在回收站并保持选中。后端整体拒绝时不改动列表与
  /// 选择。返回本次逐项报告（整体拒绝或未执行返回 null）。
  Future<EmptyReport?> purgeIds(List<int> ids) async {
    if (ids.isEmpty || state.busy) return null;
    final List<int> requestedIds = List<int>.unmodifiable(ids);
    state = state.copyWith(
      purging: true,
      purgeError: null,
      purgeReport: null,
      lastPurgeIds: requestedIds,
    );
    final TrashGateway gateway = ref.read(trashGatewayProvider);
    try {
      final EmptyReport report = await teaGuard<EmptyReport>(
        () => gateway.emptyTrash(requestedIds),
        operation: 'trash-empty',
      );
      final Set<int> removedIds = <int>{
        for (final EmptyItem item in report.items)
          if (item.state == 'succeeded') item.assetId,
      };
      final List<TrashEntry> remaining = state.entries
          .where((TrashEntry entry) => !removedIds.contains(entry.assetId))
          .toList(growable: false);
      final Set<int> requestedSet = requestedIds.toSet();
      final Set<int> leftSelected = <int>{
        for (final int id in requestedSet)
          if (!removedIds.contains(id)) id,
      };
      state = state.copyWith(
        purging: false,
        entries: remaining,
        selectedIds: Set<int>.unmodifiable(leftSelected),
        purgeReport: report,
      );
      return report;
    } catch (error, stackTrace) {
      state = state.copyWith(
        purging: false,
        purgeError: _appError(error, 'trash-empty', stackTrace),
      );
      return null;
    }
  }

  /// 普通删除（移入回收站 / 删除文件）：永不调用 `emptyTrash`。
  /// 成功或部分失败由调用方依据 [DeleteResult] 处理本地列表与选择。
  Future<DeleteResult?> deleteAssets(
    List<int> ids,
    DeleteStrategy strategy,
  ) async {
    if (ids.isEmpty || state.busy) return null;
    final List<int> requestedIds = List<int>.unmodifiable(ids);
    state = state.copyWith(
      deleting: true,
      deleteError: null,
      deleteResult: null,
    );
    final TrashGateway gateway = ref.read(trashGatewayProvider);
    try {
      final DeleteResult result = await teaGuard<DeleteResult>(
        () => gateway.deleteAssets(requestedIds, strategy),
        operation: 'assets-delete',
      );
      state = state.copyWith(deleting: false, deleteResult: result);
      return result;
    } catch (error, stackTrace) {
      state = state.copyWith(
        deleting: false,
        deleteError: _appError(error, 'assets-delete', stackTrace),
      );
      return null;
    }
  }

  void clearPurgeFeedback() {
    state = state.copyWith(
      purgeReport: null,
      purgeError: null,
      lastPurgeIds: const <int>[],
    );
  }

  void clearDeleteFeedback() {
    state = state.copyWith(deleteResult: null, deleteError: null);
  }
}

final NotifierProvider<TrashNotifier, TrashUiState> trashControllerProvider =
    NotifierProvider<TrashNotifier, TrashUiState>(TrashNotifier.new);
