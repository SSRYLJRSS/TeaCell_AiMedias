import 'dart:async';

import 'ai_tagging_contract.dart';
import 'app_lifecycle_contract.dart';
import 'import_workbench_contract.dart';
import 'selection_contract.dart';
import 'viewer_launcher.dart';

/// 应用生命周期测试替身：记录关停次数，可注入同步/异步钩子或失败。
class FakeAppLifecycleContract implements AppLifecycleContract {
  FakeAppLifecycleContract({this.onShutdown});

  final Future<void> Function()? onShutdown;
  int shutdownCalls = 0;
  bool get wasShutdown => shutdownCalls > 0;

  @override
  Future<void> shutdown() async {
    shutdownCalls++;
    final hook = onShutdown;
    if (hook != null) {
      await hook();
    }
  }
}

class ViewerOpenCall {
  const ViewerOpenCall({
    required this.assetId,
    required this.orderedAssetIds,
    required this.startIndex,
  });

  final int assetId;
  final List<int> orderedAssetIds;
  final int? startIndex;
}

/// 查看器启动器测试替身。
class FakeViewerLauncher implements ViewerLauncher {
  final StreamController<bool> _openController =
      StreamController<bool>.broadcast(sync: true);
  bool _isOpen = false;
  final List<ViewerOpenCall> openCalls = <ViewerOpenCall>[];
  int closeCalls = 0;

  @override
  bool get isOpen => _isOpen;

  @override
  Stream<bool> get openChanges => _openController.stream;

  @override
  Future<void> open({
    required int assetId,
    List<int> orderedAssetIds = const <int>[],
    int? startIndex,
  }) async {
    openCalls.add(
      ViewerOpenCall(
        assetId: assetId,
        orderedAssetIds: List<int>.unmodifiable(orderedAssetIds),
        startIndex: startIndex,
      ),
    );
    if (!_isOpen) {
      _isOpen = true;
      _openController.add(true);
    }
  }

  @override
  Future<void> close() async {
    closeCalls++;
    if (_isOpen) {
      _isOpen = false;
      _openController.add(false);
    }
  }

  Future<void> dispose() => _openController.close();
}

/// 网格多选测试替身：与现行 `selectionStore.ts` 语义一致的纯内存实现。
class FakeSelectionContract implements SelectionContract {
  FakeSelectionContract({
    Set<int> selected = const <int>{},
    int? anchorIndex,
    bool truncated = false,
    int? selectionTotal,
  }) : _snapshot = SelectionSnapshot(
          selected: selected,
          anchorIndex: anchorIndex,
          truncated: truncated,
          selectionTotal: selectionTotal,
        );

  final StreamController<SelectionSnapshot> _controller =
      StreamController<SelectionSnapshot>.broadcast(sync: true);
  SelectionSnapshot _snapshot;

  @override
  SelectionSnapshot get snapshot => _snapshot;

  @override
  Stream<SelectionSnapshot> get changes => _controller.stream;

  void _emit(SelectionSnapshot next) {
    _snapshot = next;
    if (!_controller.isClosed) {
      _controller.add(next);
    }
  }

  @override
  void toggle(int assetId, int index, {required bool additive}) {
    final next = <int>{if (additive) ..._snapshot.selected};
    if (additive && next.contains(assetId)) {
      next.remove(assetId);
    } else {
      next.add(assetId);
    }
    _emit(
      SelectionSnapshot(
        selected: next,
        anchorIndex: index,
        truncated: _snapshot.truncated,
        selectionTotal: _snapshot.selectionTotal,
      ),
    );
  }

  @override
  void rangeTo(int index, List<int> orderedIds) {
    final from = _snapshot.anchorIndex ?? index;
    final lo = from < index ? from : index;
    final hi = from < index ? index : from;
    final idsInRange = <int>[];
    for (var i = lo; i <= hi; i++) {
      if (i >= 0 && i < orderedIds.length) {
        idsInRange.add(orderedIds[i]);
      }
    }
    final allSelected =
        idsInRange.every((id) => _snapshot.selected.contains(id));
    final next = <int>{..._snapshot.selected};
    if (allSelected) {
      next.removeAll(idsInRange);
    } else {
      next.addAll(idsInRange);
    }
    _emit(
      SelectionSnapshot(
        selected: next,
        anchorIndex: index,
        truncated: _snapshot.truncated,
        selectionTotal: _snapshot.selectionTotal,
      ),
    );
  }

  @override
  void setAll(List<int> ids, {SelectionMeta? meta}) {
    _emit(
      SelectionSnapshot(
        selected: ids.toSet(),
        anchorIndex: ids.isEmpty ? null : ids.length - 1,
        truncated: meta?.truncated ?? _snapshot.truncated,
        selectionTotal: meta?.total ?? ids.length,
      ),
    );
  }

  @override
  void invert(List<int> allIds, {SelectionMeta? meta}) {
    _emit(
      SelectionSnapshot(
        selected: <int>{
          for (final id in allIds)
            if (!_snapshot.selected.contains(id)) id,
        },
        anchorIndex: _snapshot.anchorIndex,
        truncated: meta?.truncated ?? _snapshot.truncated,
        selectionTotal: meta?.total ?? allIds.length,
      ),
    );
  }

  @override
  void clear() {
    _emit(
      SelectionSnapshot(
        anchorIndex: null,
        truncated: false,
        selectionTotal: 0,
      ),
    );
  }

  Future<void> dispose() => _controller.close();
}

/// 入库工作台测试替身：记录调用并允许按需配置返回结果。
class FakeImportWorkbenchContract implements ImportWorkbenchContract {
  FakeImportWorkbenchContract({
    ImportWorkbenchSnapshot initial = const ImportWorkbenchSnapshot(),
  }) : _snapshot = initial;

  final StreamController<ImportWorkbenchSnapshot> _controller =
      StreamController<ImportWorkbenchSnapshot>.broadcast(sync: true);
  ImportWorkbenchSnapshot _snapshot;

  final List<String> calls = <String>[];
  final List<List<String>> preparedFiles = <List<String>>[];
  final List<String> preparedDirectories = <String>[];
  final List<String> submittedPlans = <String>[];
  final List<String> cancelledOperations = <String>[];
  String? lastCollection;
  String? lastRenamePattern;

  ImportPrepareOutcome Function(List<String> paths)? onPrepareFiles;
  ImportPrepareOutcome Function(String sourceRef)? onPrepareDirectory;
  Future<String?> Function(String planRef)? onSubmitPlan;

  @override
  ImportWorkbenchSnapshot get snapshot => _snapshot;

  @override
  Stream<ImportWorkbenchSnapshot> get changes => _controller.stream;

  void setSnapshot(ImportWorkbenchSnapshot next) {
    _snapshot = next;
    if (!_controller.isClosed) {
      _controller.add(next);
    }
  }

  @override
  Future<void> initialize() async {
    calls.add('initialize');
  }

  @override
  Future<void> switchConversation(String? conversationRef) async {
    calls.add('switchConversation');
    setSnapshot(
      ImportWorkbenchSnapshot(
        phase: _snapshot.phase,
        conversationRef: conversationRef,
        pendingPlanRefs: _snapshot.pendingPlanRefs,
        activeOperationRef: _snapshot.activeOperationRef,
        errorMessage: _snapshot.errorMessage,
      ),
    );
  }

  @override
  Future<void> updateOptions({
    required String collection,
    required String renamePattern,
  }) async {
    calls.add('updateOptions');
    lastCollection = collection;
    lastRenamePattern = renamePattern;
  }

  @override
  Future<ImportPrepareOutcome> prepareFiles(
    List<String> paths, {
    String? taskId,
  }) async {
    calls.add('prepareFiles');
    preparedFiles.add(List<String>.unmodifiable(paths));
    final handler = onPrepareFiles;
    return handler != null
        ? handler(paths)
        : ImportPrepareOutcome(planRef: 'plan-${preparedFiles.length}', taskId: taskId);
  }

  @override
  Future<ImportPrepareOutcome> prepareDirectory(String sourceRef) async {
    calls.add('prepareDirectory');
    preparedDirectories.add(sourceRef);
    final handler = onPrepareDirectory;
    return handler != null
        ? handler(sourceRef)
        : ImportPrepareOutcome(planRef: 'plan-dir-${preparedDirectories.length}');
  }

  @override
  Future<void> cancelPreparation() async {
    calls.add('cancelPreparation');
  }

  @override
  Future<String?> submitPlan(String planRef) async {
    calls.add('submitPlan');
    submittedPlans.add(planRef);
    final handler = onSubmitPlan;
    return handler != null ? handler(planRef) : 'operation-${submittedPlans.length}';
  }

  @override
  Future<void> cancelOperation(String operationRef) async {
    calls.add('cancelOperation');
    cancelledOperations.add(operationRef);
  }

  Future<void> dispose() => _controller.close();
}

/// AI 打标测试替身：记录审批与启动的调用顺序，支持配置计划与快照。
class FakeAiTaggingContract implements AiTaggingContract {
  FakeAiTaggingContract({
    AiTaggingSnapshot initial = const AiTaggingSnapshot(),
    this.plan,
  }) : _snapshot = initial;

  final StreamController<AiTaggingSnapshot> _controller =
      StreamController<AiTaggingSnapshot>.broadcast(sync: true);
  AiTaggingSnapshot _snapshot;

  AiTaggingPlan? plan;
  final List<String> calls = <String>[];
  final List<String> approvedPlans = <String>[];
  final List<String> startedPlans = <String>[];
  final List<int> confirmedSuggestions = <int>[];
  final List<int> rejectedSuggestions = <int>[];
  int? lastLimit;
  AiTaggingMode? lastMode;

  @override
  AiTaggingSnapshot get snapshot => _snapshot;

  @override
  Stream<AiTaggingSnapshot> get changes => _controller.stream;

  void setSnapshot(AiTaggingSnapshot next) {
    _snapshot = next;
    if (!_controller.isClosed) {
      _controller.add(next);
    }
  }

  @override
  Future<void> initialize() async {
    calls.add('initialize');
  }

  @override
  Future<AiTaggingPlan?> prepare({
    required int limit,
    AiTaggingMode mode = AiTaggingMode.cloud,
  }) async {
    calls.add('prepare');
    lastLimit = limit;
    lastMode = mode;
    return plan;
  }

  @override
  Future<void> approve(String planRef) async {
    calls.add('approve');
    approvedPlans.add(planRef);
  }

  @override
  Future<void> start(String planRef) async {
    calls.add('start');
    startedPlans.add(planRef);
  }

  @override
  Future<void> cancel() async {
    calls.add('cancel');
  }

  @override
  Future<void> confirmSuggestion(int suggestionId) async {
    calls.add('confirmSuggestion');
    confirmedSuggestions.add(suggestionId);
  }

  @override
  Future<void> rejectSuggestion(int suggestionId) async {
    calls.add('rejectSuggestion');
    rejectedSuggestions.add(suggestionId);
  }

  Future<void> dispose() => _controller.close();
}
