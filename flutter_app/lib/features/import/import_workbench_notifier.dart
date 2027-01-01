import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/contracts/import_workbench_contract.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs_provider.dart';
import 'package:teacell_ai_media_manager/core/state/request_id.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

import 'import_gateway.dart';
import 'import_models.dart';

const Set<String> definitelyRejectedSubmissionCodes = <String>{
  'INVALID_ARG',
  'INVALID_INPUT',
  'NOT_FOUND',
  'UNAUTHORIZED',
  'GRANT_REVOKED',
  'REFERENCE_EXPIRED',
  'LIBRARY_CHANGED',
  'LIBRARY_OFFLINE',
  'PLAN_EXPIRED',
  'PLAN_CHANGED',
  'IDEMPOTENCY_CONFLICT',
  'UNSUPPORTED_CAPABILITY',
};

class _ImportUserError implements Exception {
  const _ImportUserError(this.message);

  final String message;

  @override
  String toString() => message;
}

@immutable
class ImportWorkbenchState {
  const ImportWorkbenchState({
    this.initialized = false,
    this.loading = false,
    this.preparing = false,
    this.submitting = false,
    this.phase = ImportWorkbenchPhase.idle,
    this.preparingTaskId,
    this.errorMessage,
    this.conversationRef,
    this.draft = ImportDraft.empty,
    this.plans = const <String, ImportPlan>{},
    this.planPaths = const <String, Map<String, String>>{},
    this.planErrors = const <String, String>{},
    this.operations = const <String, OperationSnapshot>{},
    this.operationResults = const <String, ImportResultView>{},
    this.operationResultErrors = const <String, String>{},
    this.operationResultLoading = const <String>{},
    this.sessionOperationRefs = const <String>[],
    this.rememberedGrants = const <DirectoryGrant>[],
    this.lastHandoff,
    this.libraryRoot = '',
    this.settingsLoaded = false,
    this.settingsError,
  });

  static const Object _unset = Object();

  final bool initialized;
  final bool loading;
  final bool preparing;
  final bool submitting;
  final ImportWorkbenchPhase phase;
  final String? preparingTaskId;
  final String? errorMessage;
  final String? conversationRef;
  final ImportDraft draft;
  final Map<String, ImportPlan> plans;
  final Map<String, Map<String, String>> planPaths;
  final Map<String, String> planErrors;
  final Map<String, OperationSnapshot> operations;
  final Map<String, ImportResultView> operationResults;
  final Map<String, String> operationResultErrors;
  final Set<String> operationResultLoading;
  final List<String> sessionOperationRefs;
  final List<DirectoryGrant> rememberedGrants;
  final ImportHandoff? lastHandoff;
  final String libraryRoot;
  final bool settingsLoaded;
  final String? settingsError;

  ImportWorkbenchState copyWith({
    bool? initialized,
    bool? loading,
    bool? preparing,
    bool? submitting,
    ImportWorkbenchPhase? phase,
    Object? preparingTaskId = _unset,
    Object? errorMessage = _unset,
    Object? conversationRef = _unset,
    ImportDraft? draft,
    Map<String, ImportPlan>? plans,
    Map<String, Map<String, String>>? planPaths,
    Map<String, String>? planErrors,
    Map<String, OperationSnapshot>? operations,
    Map<String, ImportResultView>? operationResults,
    Map<String, String>? operationResultErrors,
    Set<String>? operationResultLoading,
    List<String>? sessionOperationRefs,
    List<DirectoryGrant>? rememberedGrants,
    Object? lastHandoff = _unset,
    String? libraryRoot,
    bool? settingsLoaded,
    Object? settingsError = _unset,
  }) {
    return ImportWorkbenchState(
      initialized: initialized ?? this.initialized,
      loading: loading ?? this.loading,
      preparing: preparing ?? this.preparing,
      submitting: submitting ?? this.submitting,
      phase: phase ?? this.phase,
      preparingTaskId: identical(preparingTaskId, _unset)
          ? this.preparingTaskId
          : preparingTaskId as String?,
      errorMessage: identical(errorMessage, _unset)
          ? this.errorMessage
          : errorMessage as String?,
      conversationRef: identical(conversationRef, _unset)
          ? this.conversationRef
          : conversationRef as String?,
      draft: draft ?? this.draft,
      plans: plans ?? this.plans,
      planPaths: planPaths ?? this.planPaths,
      planErrors: planErrors ?? this.planErrors,
      operations: operations ?? this.operations,
      operationResults: operationResults ?? this.operationResults,
      operationResultErrors:
          operationResultErrors ?? this.operationResultErrors,
      operationResultLoading:
          operationResultLoading ?? this.operationResultLoading,
      sessionOperationRefs: sessionOperationRefs ?? this.sessionOperationRefs,
      rememberedGrants: rememberedGrants ?? this.rememberedGrants,
      lastHandoff: identical(lastHandoff, _unset)
          ? this.lastHandoff
          : lastHandoff as ImportHandoff?,
      libraryRoot: libraryRoot ?? this.libraryRoot,
      settingsLoaded: settingsLoaded ?? this.settingsLoaded,
      settingsError: identical(settingsError, _unset)
          ? this.settingsError
          : settingsError as String?,
    );
  }

  List<PendingImportItem> get items {
    final List<PendingImportItem> out = <PendingImportItem>[];
    for (final PendingPlanEntry entry in draft.pendingPlans) {
      final ImportPlan? plan = plans[entry.planRef];
      if (plan == null) continue;
      final Map<String, String> pathMap =
          planPaths[entry.planRef] ?? const <String, String>{};
      for (final ImportPlanItem item in plan.items) {
        if (item.excluded) continue;
        out.add(
          PendingImportItem(
            planRef: entry.planRef,
            item: item,
            path: pathMap[item.itemRef] ?? '',
          ),
        );
      }
    }
    return out;
  }

  int get imageCount =>
      items.where((PendingImportItem entry) => !entry.item.isVideo).length;

  int get videoCount => items.length - imageCount;

  int get totalSize => items.fold<int>(
    0,
    (int sum, PendingImportItem entry) => sum + entry.item.size,
  );

  List<PendingImportItem> get unsupportedItems => items
      .where((PendingImportItem entry) => entry.item.isUnsupported)
      .toList(growable: false);

  int get unsupportedCount => unsupportedItems.length;

  List<PendingPlanEntry> get pendingPlans => draft.pendingPlans;

  List<OperationSnapshot> get activeOperations => operations.values
      .where((OperationSnapshot operation) => operation.isRunning)
      .toList(growable: false);

  List<String> get visibleOperationRefs {
    final Set<String> visible = sessionOperationRefs.toSet();
    return draft.recentOperationRefs
        .where(visible.contains)
        .toList(growable: false);
  }

  String? get activeOperationRef {
    for (final OperationSnapshot operation in activeOperations) {
      return operation.operationId;
    }
    final List<String> visible = visibleOperationRefs;
    return visible.isEmpty ? null : visible.first;
  }

  PendingPlanEntry? get uncertainPendingEntry {
    for (final PendingPlanEntry entry in draft.pendingPlans) {
      if (entry.idempotencyKey != null && entry.idempotencyKey!.isNotEmpty) {
        return entry;
      }
    }
    return null;
  }

  bool get submissionUncertain => uncertainPendingEntry != null;

  bool get operationInProgress =>
      loading || preparing || submitting || activeOperations.isNotEmpty;

  bool get busy => operationInProgress || submissionUncertain;

  bool get hasMissingPlan => draft.pendingPlans.any(
    (PendingPlanEntry entry) =>
        entry.idempotencyKey == null && plans[entry.planRef] == null,
  );

  bool get canStartImport =>
      !busy && !hasMissingPlan && items.isNotEmpty && unsupportedCount == 0;

  ImportWorkbenchSnapshot get contractSnapshot => ImportWorkbenchSnapshot(
    phase: phase,
    conversationRef: conversationRef,
    pendingPlanRefs: draft.pendingPlans
        .map((PendingPlanEntry entry) => entry.planRef)
        .toList(growable: false),
    activeOperationRef: activeOperationRef,
    errorMessage: errorMessage,
  );
}

final NotifierProvider<ImportWorkbenchNotifier, ImportWorkbenchState>
importWorkbenchProvider =
    NotifierProvider<ImportWorkbenchNotifier, ImportWorkbenchState>(
      ImportWorkbenchNotifier.new,
    );

/// Contract-typed facade for consumers (e.g. the assistant right panel) that
/// must share this exact notifier instance instead of duplicating state.
final Provider<ImportWorkbenchContract> importWorkbenchContractProvider =
    Provider<ImportWorkbenchContract>(
      (Ref ref) => ref.watch(importWorkbenchProvider.notifier),
    );

final Provider<ImportWorkbenchSnapshot> importWorkbenchSnapshotProvider =
    Provider<ImportWorkbenchSnapshot>(
      (Ref ref) => ref.watch(
        importWorkbenchProvider.select(
          (ImportWorkbenchState state) => state.contractSnapshot,
        ),
      ),
    );

class ImportWorkbenchNotifier extends Notifier<ImportWorkbenchState>
    implements ImportWorkbenchContract {
  final StreamController<ImportWorkbenchSnapshot> _changesController =
      StreamController<ImportWorkbenchSnapshot>.broadcast(sync: true);

  late ImportGateway _gateway;
  late final Random _random;
  bool _disposed = false;
  int _projectionRevision = 0;
  int _prepareToken = 0;
  int _taskCounter = 0;
  Future<void>? _initializeInFlight;
  final Map<String, Future<void>> _draftSaveTails = <String, Future<void>>{};
  final Map<String, int> _resultRevisions = <String, int>{};

  @override
  ImportWorkbenchState build() {
    _gateway = ref.watch(importGatewayProvider);
    _random = _createRandom();
    ref.onDispose(() {
      _disposed = true;
      unawaited(_changesController.close());
    });
    return const ImportWorkbenchState();
  }

  Random _createRandom() {
    try {
      return Random.secure();
    } catch (_) {
      return Random();
    }
  }

  void _update(ImportWorkbenchState Function(ImportWorkbenchState current) fn) {
    if (_disposed) return;
    final ImportWorkbenchState next = fn(state);
    state = next;
    if (!_changesController.isClosed) {
      _changesController.add(next.contractSnapshot);
    }
  }

  @override
  ImportWorkbenchSnapshot get snapshot => state.contractSnapshot;

  @override
  Stream<ImportWorkbenchSnapshot> get changes => _changesController.stream;

  TeaAppError _toError(Object error) {
    if (error is TeaAppError) return error;
    return TeaAppError.from(
      error,
      requestId: RequestId.next('import'),
      durationMs: 0,
    );
  }

  String _displayError(TeaAppError error) =>
      describeImportErrorCode(error.code, error.message);

  String _newTaskId() {
    _taskCounter += 1;
    return 'import_prepare_${DateTime.now().microsecondsSinceEpoch}_$_taskCounter';
  }

  String newIdempotencyKey() {
    final List<int> bytes = List<int>.generate(
      16,
      (_) => _random.nextInt(256),
      growable: false,
    );
    final String hex = bytes
        .map((int value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    return 'import_submit_$hex';
  }

  Future<String?> _readManualWorkbenchRef() async {
    try {
      final UiPrefsState prefs = await ref.read(uiPrefsProvider.future);
      return prefs.prefs.manualWorkbenchRef;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeManualWorkbenchRef(String? value) async {
    try {
      await ref.read(uiPrefsProvider.notifier).setManualWorkbenchRef(value);
    } catch (_) {
      // The pointer is only an optimization; the authoritative draft lives in
      // the conversation index. Callers still work without local prefs.
    }
  }

  Future<void> _loadSettings() async {
    try {
      final String root = await _gateway.getLibraryRoot();
      _update(
        (ImportWorkbenchState current) => current.copyWith(
          settingsLoaded: true,
          libraryRoot: root.trim(),
          settingsError: null,
        ),
      );
    } catch (error) {
      final String message = _displayError(_toError(error));
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(settingsLoaded: true, settingsError: message),
      );
    }
  }

  Future<void> refreshSettings() async {
    _update(
      (ImportWorkbenchState current) =>
          current.copyWith(settingsLoaded: false, settingsError: null),
    );
    await _loadSettings();
  }

  @override
  Future<void> initialize() async {
    if (state.initialized) return;
    final Future<void>? existing = _initializeInFlight;
    if (existing != null) {
      await existing;
      return;
    }
    final Future<void> run = _initialize();
    _initializeInFlight = run;
    try {
      await run;
    } finally {
      if (identical(_initializeInFlight, run)) _initializeInFlight = null;
    }
  }

  Future<void> _initialize() async {
    await _loadSettings();
    try {
      final String? remembered = await _readManualWorkbenchRef();
      if (remembered == null || remembered.isEmpty) {
        _update(
          (ImportWorkbenchState current) => current.copyWith(
            initialized: true,
            loading: false,
            errorMessage: null,
            phase: _restingPhase(current),
          ),
        );
        return;
      }
      final List<ConversationSummary> conversations = await _gateway
          .listConversations();
      final bool exists = conversations.any(
        (ConversationSummary item) => item.conversationRef == remembered,
      );
      if (!exists) {
        await _writeManualWorkbenchRef(null);
        _update(
          (ImportWorkbenchState current) => current.copyWith(
            initialized: true,
            loading: false,
            errorMessage: null,
            phase: _restingPhase(current),
          ),
        );
        return;
      }
      await _loadProjection(remembered);
    } catch (error) {
      final String message = _displayError(_toError(error));
      _update(
        (ImportWorkbenchState current) => current.copyWith(
          initialized: true,
          loading: false,
          errorMessage: message,
          phase: ImportWorkbenchPhase.error,
        ),
      );
    }
  }

  ImportWorkbenchPhase _restingPhase(
    ImportWorkbenchState current, {
    bool error = false,
  }) {
    if (error) return ImportWorkbenchPhase.error;
    if (current.submitting) return ImportWorkbenchPhase.submitting;
    if (current.submissionUncertain) return ImportWorkbenchPhase.error;
    if (current.draft.pendingPlans.isNotEmpty) {
      return ImportWorkbenchPhase.ready;
    }
    if (current.activeOperations.isNotEmpty) {
      return ImportWorkbenchPhase.submitted;
    }
    return ImportWorkbenchPhase.idle;
  }

  Future<void> _loadProjection(String conversationRef) async {
    final int revision = ++_projectionRevision;
    _update(
      (ImportWorkbenchState current) =>
          current.copyWith(loading: true, errorMessage: null),
    );
    final ConversationView view = await _gateway.getConversation(
      conversationRef,
    );
    if (revision != _projectionRevision) return;

    Object? rawPayload;
    bool hasDraft = false;
    for (final ConversationDraftView draft in view.drafts) {
      if (draft.kind == 'import') {
        rawPayload = draft.payload;
        hasDraft = true;
        break;
      }
    }

    ImportDraft draft = ImportDraft.empty;
    bool invalidDraft = false;
    bool sanitized = false;
    if (hasDraft) {
      final ImportDraftParseResult parsed = ImportDraft.parse(rawPayload);
      draft = parsed.draft;
      invalidDraft = parsed.invalid;
      sanitized = parsed.sanitized;
    }
    if (invalidDraft) {
      _update(
        (ImportWorkbenchState current) => current.copyWith(
          initialized: true,
          loading: false,
          conversationRef: conversationRef,
          draft: ImportDraft.empty,
          plans: const <String, ImportPlan>{},
          planPaths: const <String, Map<String, String>>{},
          planErrors: const <String, String>{},
          operations: const <String, OperationSnapshot>{},
          operationResults: const <String, ImportResultView>{},
          operationResultErrors: const <String, String>{},
          operationResultLoading: const <String>{},
          sessionOperationRefs: const <String>[],
          lastHandoff: null,
          errorMessage: '入库草稿版本无法识别，已保留原记录；请导出或处理后再继续。',
          phase: ImportWorkbenchPhase.error,
        ),
      );
      return;
    }
    if (sanitized) {
      try {
        await _persistDraft(conversationRef, draft);
      } catch (_) {
        // Keep restoring the sanitized in-memory projection; the pointer-only
        // draft can be persisted on the next user action.
      }
    }

    final List<_PlanLoadResult> planLoads = await Future.wait(
      draft.pendingPlans.map((PendingPlanEntry entry) async {
        try {
          final ImportPlan plan = await _gateway.getImportPlan(entry.planRef);
          final Map<String, String> paths = await _gateway
              .getImportPlanPreviewPaths(entry.planRef);
          return _PlanLoadResult(entry.planRef, plan: plan, paths: paths);
        } catch (error) {
          return _PlanLoadResult(
            entry.planRef,
            errorMessage: _displayError(_toError(error)),
          );
        }
      }),
    );
    final List<_OperationLoadResult> operationLoads = await Future.wait(
      draft.recentOperationRefs.map((String operationRef) async {
        try {
          return _OperationLoadResult(
            operationRef,
            operation: await _gateway.getOperation(operationRef),
          );
        } catch (_) {
          return _OperationLoadResult(operationRef);
        }
      }),
    );
    if (revision != _projectionRevision) return;

    final Map<String, ImportPlan> plans = <String, ImportPlan>{};
    final Map<String, Map<String, String>> paths =
        <String, Map<String, String>>{};
    final Map<String, String> planErrors = <String, String>{};
    for (final _PlanLoadResult result in planLoads) {
      if (result.plan != null) {
        plans[result.planRef] = result.plan!;
        paths[result.planRef] = result.paths ?? const <String, String>{};
      } else if (result.errorMessage != null) {
        planErrors[result.planRef] = result.errorMessage!;
      }
    }
    final Map<String, OperationSnapshot> operations =
        <String, OperationSnapshot>{};
    for (final _OperationLoadResult result in operationLoads) {
      if (result.operation != null) {
        operations[result.operationRef] = result.operation!;
      }
    }
    final List<String> sessionRefs = operations.values
        .where((OperationSnapshot operation) => operation.isRunning)
        .map((OperationSnapshot operation) => operation.operationId)
        .toList(growable: false);
    _update(
      (ImportWorkbenchState current) => current.copyWith(
        initialized: true,
        loading: false,
        conversationRef: conversationRef,
        draft: draft,
        plans: plans,
        planPaths: paths,
        planErrors: planErrors,
        operations: operations,
        operationResults: const <String, ImportResultView>{},
        operationResultErrors: const <String, String>{},
        operationResultLoading: const <String>{},
        sessionOperationRefs: sessionRefs,
        lastHandoff: null,
        errorMessage: null,
        phase:
            (draft.pendingPlans.any(
              (PendingPlanEntry entry) =>
                  entry.idempotencyKey != null &&
                  entry.idempotencyKey!.isNotEmpty,
            ))
            ? ImportWorkbenchPhase.error
            : (draft.pendingPlans.isNotEmpty
                  ? ImportWorkbenchPhase.ready
                  : (sessionRefs.isNotEmpty
                        ? ImportWorkbenchPhase.submitted
                        : ImportWorkbenchPhase.idle)),
      ),
    );
  }

  Future<void> _persistDraft(String conversationRef, ImportDraft draft) {
    final Future<void> previous =
        _draftSaveTails[conversationRef] ?? Future<void>.value();
    final Future<void> next = previous
        .then<void>((_) {}, onError: (Object _, StackTrace __) {})
        .then<void>(
          (_) => _gateway.saveConversationDraft(
            conversationRef,
            'import',
            draft.toJson(),
          ),
        );
    _draftSaveTails[conversationRef] = next;
    return next.whenComplete(() {
      if (identical(_draftSaveTails[conversationRef], next)) {
        _draftSaveTails.remove(conversationRef);
      }
    });
  }

  Future<String?> _ensureConversation() async {
    final String? current = state.conversationRef;
    if (current != null && current.isNotEmpty) return current;
    try {
      final String? remembered = await _readManualWorkbenchRef();
      if (remembered != null && remembered.isNotEmpty) {
        final List<ConversationSummary> conversations = await _gateway
            .listConversations();
        if (conversations.any(
          (ConversationSummary item) => item.conversationRef == remembered,
        )) {
          _update(
            (ImportWorkbenchState current) =>
                current.copyWith(conversationRef: remembered),
          );
          return remembered;
        }
        await _writeManualWorkbenchRef(null);
      }
      final ConversationSummary created = await _gateway.createConversation(
        '手动入库工作台',
      );
      if (created.conversationRef.isEmpty) return null;
      await _writeManualWorkbenchRef(created.conversationRef);
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(conversationRef: created.conversationRef),
      );
      return created.conversationRef;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> switchConversation(String? conversationRef) async {
    if (state.submitting) {
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: '正在确认入库，请稍候再切换会话。'),
      );
      return;
    }
    if (state.preparing) {
      await cancelPreparation();
    }
    final String? target = conversationRef?.trim();
    if (target == null || target.isEmpty) {
      _projectionRevision += 1;
      _update(
        (ImportWorkbenchState current) => current.copyWith(
          initialized: true,
          loading: false,
          conversationRef: null,
          draft: ImportDraft.empty,
          plans: const <String, ImportPlan>{},
          planPaths: const <String, Map<String, String>>{},
          planErrors: const <String, String>{},
          operations: const <String, OperationSnapshot>{},
          operationResults: const <String, ImportResultView>{},
          operationResultErrors: const <String, String>{},
          operationResultLoading: const <String>{},
          sessionOperationRefs: const <String>[],
          lastHandoff: null,
          errorMessage: null,
          phase: ImportWorkbenchPhase.idle,
        ),
      );
      return;
    }
    try {
      await _loadProjection(target);
    } catch (error) {
      final String message = _displayError(_toError(error));
      _update(
        (ImportWorkbenchState current) => current.copyWith(
          loading: false,
          errorMessage: message,
          phase: ImportWorkbenchPhase.error,
        ),
      );
    }
  }

  @override
  Future<void> updateOptions({
    required String collection,
    required String renamePattern,
  }) async {
    if (state.loading) {
      const String message = '当前会话正在切换，请等入库工作台加载完成后再修改选项。';
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: message),
      );
      throw const _ImportUserError(message);
    }
    final ImportDraft nextDraft = state.draft.copyWith(
      collection: collection,
      renamePattern: renamePattern,
    );
    _update(
      (ImportWorkbenchState current) =>
          current.copyWith(draft: nextDraft, errorMessage: null),
    );
    final String? owner = state.conversationRef;
    if (owner != null && owner.isNotEmpty) {
      try {
        await _persistDraft(owner, nextDraft);
      } catch (error) {
        final String message = _displayError(_toError(error));
        _update(
          (ImportWorkbenchState current) =>
              current.copyWith(errorMessage: message),
        );
      }
    }
  }

  bool _isActivePrepare(int token, String taskId) {
    return !_disposed &&
        _prepareToken == token &&
        state.preparing &&
        state.preparingTaskId == taskId;
  }

  ImportPrepareOutcome _cancelledOutcome(String taskId) =>
      ImportPrepareOutcome(taskId: taskId, errorMessage: '已取消准备。');

  @override
  Future<ImportPrepareOutcome> prepareFiles(
    List<String> paths, {
    String? taskId,
  }) async {
    final String resolvedTaskId = taskId ?? _newTaskId();
    final List<String> uniquePaths = <String>[];
    final Set<String> seen = <String>{};
    for (final String path in paths) {
      if (path.trim().isEmpty) continue;
      if (seen.add(path)) uniquePaths.add(path);
    }
    if (uniquePaths.isEmpty) {
      return ImportPrepareOutcome(
        taskId: resolvedTaskId,
        errorMessage: paths.isEmpty ? null : '未识别到有效的本地文件路径。',
      );
    }
    if (state.preparing) {
      return ImportPrepareOutcome(
        taskId: resolvedTaskId,
        errorMessage: '正在准备另一个入库计划，请稍候。',
      );
    }
    final int token = ++_prepareToken;
    _update(
      (ImportWorkbenchState current) => current.copyWith(
        preparing: true,
        preparingTaskId: resolvedTaskId,
        phase: ImportWorkbenchPhase.preparing,
        errorMessage: null,
      ),
    );
    try {
      final String? ownerRef = await _ensureConversation();
      if (!_isActivePrepare(token, resolvedTaskId)) {
        return _cancelledOutcome(resolvedTaskId);
      }
      if (ownerRef == null || ownerRef.isEmpty) {
        throw const _ImportUserError('无法打开入库工作台会话，请检查本地数据目录后重试。');
      }
      final ImportDraft options = state.draft;
      final ImportScanResult scan = await _gateway.inspectImport(
        uniquePaths,
        resolvedTaskId,
      );
      if (!_isActivePrepare(token, resolvedTaskId)) {
        return _cancelledOutcome(resolvedTaskId);
      }
      if (scan.warnings.isNotEmpty) {
        final ImportDraft withWarnings = state.draft.copyWith(
          warnings: ImportDraft.mergeWarnings(
            state.draft.warnings,
            scan.warnings,
          ),
        );
        await _persistDraft(ownerRef, withWarnings);
        if (!_isActivePrepare(token, resolvedTaskId)) {
          return _cancelledOutcome(resolvedTaskId);
        }
        _update(
          (ImportWorkbenchState current) =>
              current.copyWith(draft: withWarnings),
        );
      }
      if (scan.items.isEmpty) {
        _update(
          (ImportWorkbenchState current) => current.copyWith(
            preparing: false,
            preparingTaskId: null,
            phase: _restingPhase(current),
            errorMessage: null,
          ),
        );
        return ImportPrepareOutcome(
          taskId: resolvedTaskId,
          warnings: scan.warnings,
        );
      }
      if (state.draft.pendingPlans.length >= ImportDraft.maxPendingPlans) {
        throw const _ImportUserError('待入库计划已达 100 组，请先确认入库或清理草稿。');
      }
      final List<String> scanPaths = scan.items
          .map((ImportScanItem item) => item.path)
          .where((String path) => path.trim().isNotEmpty)
          .toList(growable: false);
      final List<String> pathsForPlan = scanPaths.isNotEmpty
          ? scanPaths
          : uniquePaths;
      final ImportPlan plan = await _gateway.prepareImport(
        taskId: resolvedTaskId,
        paths: pathsForPlan,
        collection: options.collection,
        renamePattern: options.renamePattern,
      );
      if (!_isActivePrepare(token, resolvedTaskId)) {
        return _cancelledOutcome(resolvedTaskId);
      }
      final Map<String, String> previewPaths = await _gateway
          .getImportPlanPreviewPaths(plan.planRef);
      if (!_isActivePrepare(token, resolvedTaskId)) {
        return _cancelledOutcome(resolvedTaskId);
      }
      final ImportDraft latest = state.draft;
      if (latest.pendingPlans.length >= ImportDraft.maxPendingPlans) {
        throw const _ImportUserError('待入库计划已达 100 组，请先确认入库或清理草稿。');
      }
      final ImportDraft nextDraft = latest.copyWith(
        pendingPlans: <PendingPlanEntry>[
          ...latest.pendingPlans,
          PendingPlanEntry(planRef: plan.planRef),
        ],
      );
      await _persistDraft(ownerRef, nextDraft);
      if (!_isActivePrepare(token, resolvedTaskId)) {
        return _cancelledOutcome(resolvedTaskId);
      }
      _update(
        (ImportWorkbenchState current) => current.copyWith(
          conversationRef: ownerRef,
          draft: nextDraft,
          plans: <String, ImportPlan>{...current.plans, plan.planRef: plan},
          planPaths: <String, Map<String, String>>{
            ...current.planPaths,
            plan.planRef: previewPaths,
          },
          planErrors: <String, String>{
            for (final MapEntry<String, String> entry
                in current.planErrors.entries)
              if (entry.key != plan.planRef) entry.key: entry.value,
          },
          preparing: false,
          preparingTaskId: null,
          phase: ImportWorkbenchPhase.ready,
          errorMessage: null,
        ),
      );
      return ImportPrepareOutcome(
        planRef: plan.planRef,
        taskId: resolvedTaskId,
        warnings: scan.warnings,
      );
    } on _ImportUserError catch (error) {
      if (_isActivePrepare(token, resolvedTaskId)) {
        _update(
          (ImportWorkbenchState current) => current.copyWith(
            preparing: false,
            preparingTaskId: null,
            phase: ImportWorkbenchPhase.error,
            errorMessage: error.message,
          ),
        );
      }
      return ImportPrepareOutcome(
        taskId: resolvedTaskId,
        errorMessage: error.message,
      );
    } catch (error) {
      final TeaAppError teaError = _toError(error);
      final String message = _displayError(teaError);
      if (_isActivePrepare(token, resolvedTaskId)) {
        _update(
          (ImportWorkbenchState current) => current.copyWith(
            preparing: false,
            preparingTaskId: null,
            phase: ImportWorkbenchPhase.error,
            errorMessage: message,
          ),
        );
      }
      if (teaError.code == TeaErrorCodes.cancelled) {
        return _cancelledOutcome(resolvedTaskId);
      }
      return ImportPrepareOutcome(
        taskId: resolvedTaskId,
        errorMessage: message,
      );
    }
  }

  @override
  Future<ImportPrepareOutcome> prepareDirectory(String sourceRef) async {
    final String ref = sourceRef.trim();
    final String taskId = _newTaskId();
    if (ref.isEmpty) {
      return ImportPrepareOutcome(
        taskId: taskId,
        errorMessage: '目录来源引用无效，请重新选择目录。',
      );
    }
    if (state.preparing) {
      return ImportPrepareOutcome(
        taskId: taskId,
        errorMessage: '正在准备另一个入库计划，请稍候。',
      );
    }
    final int token = ++_prepareToken;
    _update(
      (ImportWorkbenchState current) => current.copyWith(
        preparing: true,
        preparingTaskId: taskId,
        phase: ImportWorkbenchPhase.preparing,
        errorMessage: null,
      ),
    );
    try {
      final String? ownerRef = await _ensureConversation();
      if (!_isActivePrepare(token, taskId)) return _cancelledOutcome(taskId);
      if (ownerRef == null || ownerRef.isEmpty) {
        throw const _ImportUserError('无法打开入库工作台会话，请检查本地数据目录后重试。');
      }
      if (state.draft.pendingPlans.length >= ImportDraft.maxPendingPlans) {
        throw const _ImportUserError('待入库计划已达 100 组，请先确认入库或清理草稿。');
      }
      final ImportDraft options = state.draft;
      final ImportPlan plan = await _gateway.prepareImport(
        taskId: taskId,
        sourceRef: ref,
        collection: options.collection,
        renamePattern: options.renamePattern,
      );
      if (!_isActivePrepare(token, taskId)) return _cancelledOutcome(taskId);
      final Map<String, String> previewPaths = await _gateway
          .getImportPlanPreviewPaths(plan.planRef);
      if (!_isActivePrepare(token, taskId)) return _cancelledOutcome(taskId);
      final ImportDraft latest = state.draft;
      final ImportDraft nextDraft = latest.copyWith(
        pendingPlans: <PendingPlanEntry>[
          ...latest.pendingPlans,
          PendingPlanEntry(planRef: plan.planRef),
        ],
      );
      await _persistDraft(ownerRef, nextDraft);
      if (!_isActivePrepare(token, taskId)) return _cancelledOutcome(taskId);
      _update(
        (ImportWorkbenchState current) => current.copyWith(
          conversationRef: ownerRef,
          draft: nextDraft,
          plans: <String, ImportPlan>{...current.plans, plan.planRef: plan},
          planPaths: <String, Map<String, String>>{
            ...current.planPaths,
            plan.planRef: previewPaths,
          },
          preparing: false,
          preparingTaskId: null,
          phase: ImportWorkbenchPhase.ready,
          errorMessage: null,
        ),
      );
      return ImportPrepareOutcome(planRef: plan.planRef, taskId: taskId);
    } on _ImportUserError catch (error) {
      if (_isActivePrepare(token, taskId)) {
        _update(
          (ImportWorkbenchState current) => current.copyWith(
            preparing: false,
            preparingTaskId: null,
            phase: ImportWorkbenchPhase.error,
            errorMessage: error.message,
          ),
        );
      }
      return ImportPrepareOutcome(taskId: taskId, errorMessage: error.message);
    } catch (error) {
      final TeaAppError teaError = _toError(error);
      final String message = _displayError(teaError);
      if (_isActivePrepare(token, taskId)) {
        _update(
          (ImportWorkbenchState current) => current.copyWith(
            preparing: false,
            preparingTaskId: null,
            phase: ImportWorkbenchPhase.error,
            errorMessage: message,
          ),
        );
      }
      if (teaError.code == TeaErrorCodes.cancelled) {
        return _cancelledOutcome(taskId);
      }
      return ImportPrepareOutcome(taskId: taskId, errorMessage: message);
    }
  }

  @override
  Future<void> cancelPreparation() async {
    final String? taskId = state.preparingTaskId;
    if (taskId == null) return;
    _prepareToken += 1;
    try {
      await _gateway.cancelPrepareImport(taskId);
      _update(
        (ImportWorkbenchState current) => current.copyWith(
          preparing: false,
          preparingTaskId: null,
          phase: _restingPhase(current),
          errorMessage: null,
        ),
      );
    } catch (error) {
      final TeaAppError teaError = _toError(error);
      if (teaError.code == TeaErrorCodes.notFound) {
        _update(
          (ImportWorkbenchState current) => current.copyWith(
            preparing: false,
            preparingTaskId: null,
            phase: _restingPhase(current),
            errorMessage: null,
          ),
        );
        return;
      }
      final String message = _displayError(teaError);
      _update(
        (ImportWorkbenchState current) => current.copyWith(
          preparing: false,
          preparingTaskId: null,
          phase: ImportWorkbenchPhase.error,
          errorMessage: message,
        ),
      );
    }
  }

  Future<String?> _repreparePlan(
    String planRef, {
    required String collection,
    required String renamePattern,
    List<String> excludedItemRefs = const <String>[],
  }) async {
    if (state.preparing || state.submitting) {
      const String message = '正在准备另一个入库计划，请稍候。';
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: message),
      );
      return null;
    }
    final int slot = state.draft.pendingPlans.indexWhere(
      (PendingPlanEntry entry) => entry.planRef == planRef,
    );
    if (slot < 0 || state.plans[planRef] == null) {
      const String message = '导入计划已不可用，请重新选择文件。';
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: message),
      );
      return null;
    }
    if (state.draft.pendingPlans[slot].idempotencyKey != null) {
      const String message = '该计划正在确认受理，响应确认前不能更改范围。';
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: message),
      );
      return null;
    }
    final String taskId = _newTaskId();
    final int token = ++_prepareToken;
    _update(
      (ImportWorkbenchState current) => current.copyWith(
        preparing: true,
        preparingTaskId: taskId,
        phase: ImportWorkbenchPhase.preparing,
        errorMessage: null,
      ),
    );
    try {
      final String? ownerRef = await _ensureConversation();
      if (!_isActivePrepare(token, taskId)) return null;
      final ImportPlan nextPlan = await _gateway.prepareImport(
        taskId: taskId,
        basePlanRef: planRef,
        excludedItemRefs: excludedItemRefs,
        collection: collection,
        renamePattern: renamePattern,
      );
      if (!_isActivePrepare(token, taskId)) return null;
      final Map<String, String> nextPaths = await _gateway
          .getImportPlanPreviewPaths(nextPlan.planRef);
      if (!_isActivePrepare(token, taskId)) return null;
      final ImportDraft currentDraft = state.draft;
      final ImportDraft nextDraft = currentDraft.copyWith(
        pendingPlans: <PendingPlanEntry>[
          for (final PendingPlanEntry entry in currentDraft.pendingPlans)
            if (entry.planRef == planRef)
              PendingPlanEntry(planRef: nextPlan.planRef)
            else
              entry,
        ],
      );
      if (ownerRef != null && ownerRef.isNotEmpty) {
        await _persistDraft(ownerRef, nextDraft);
      }
      if (!_isActivePrepare(token, taskId)) return null;
      _update(
        (ImportWorkbenchState current) => current.copyWith(
          draft: nextDraft,
          plans: <String, ImportPlan>{
            for (final MapEntry<String, ImportPlan> entry
                in current.plans.entries)
              if (entry.key != planRef) entry.key: entry.value,
            nextPlan.planRef: nextPlan,
          },
          planPaths: <String, Map<String, String>>{
            for (final MapEntry<String, Map<String, String>> entry
                in current.planPaths.entries)
              if (entry.key != planRef) entry.key: entry.value,
            nextPlan.planRef: nextPaths,
          },
          planErrors: <String, String>{
            for (final MapEntry<String, String> entry
                in current.planErrors.entries)
              if (entry.key != planRef) entry.key: entry.value,
          },
          preparing: false,
          preparingTaskId: null,
          phase: ImportWorkbenchPhase.ready,
          errorMessage: null,
        ),
      );
      return nextPlan.planRef;
    } catch (error) {
      final String message = _displayError(_toError(error));
      if (_isActivePrepare(token, taskId)) {
        _update(
          (ImportWorkbenchState current) => current.copyWith(
            preparing: false,
            preparingTaskId: null,
            phase: ImportWorkbenchPhase.error,
            errorMessage: message,
          ),
        );
      }
      return null;
    }
  }

  Future<bool> removeItem(String planRef, String itemRef) async {
    final ImportPlan? plan = state.plans[planRef];
    if (plan == null) {
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: '导入计划已不可用，请重新选择文件。'),
      );
      return false;
    }
    final String? nextRef = await _repreparePlan(
      planRef,
      collection: plan.targetCollection ?? '',
      renamePattern: plan.renamePattern ?? '',
      excludedItemRefs: <String>[itemRef],
    );
    return nextRef != null;
  }

  Future<bool> removeUnsupported(String planRef) async {
    final ImportPlan? plan = state.plans[planRef];
    if (plan == null) {
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: '导入计划已不可用，请重新选择文件。'),
      );
      return false;
    }
    final List<String> excluded = plan.items
        .where((ImportPlanItem item) => !item.excluded && item.isUnsupported)
        .map((ImportPlanItem item) => item.itemRef)
        .toList(growable: false);
    if (excluded.isEmpty) return true;
    final String? nextRef = await _repreparePlan(
      planRef,
      collection: plan.targetCollection ?? '',
      renamePattern: plan.renamePattern ?? '',
      excludedItemRefs: excluded,
    );
    return nextRef != null;
  }

  Future<bool> removeAllUnsupported() async {
    final List<String> planRefs = state.plans.entries
        .where(
          (MapEntry<String, ImportPlan> entry) =>
              entry.value.unsupportedItems.isNotEmpty &&
              state.draft.pendingPlans.any(
                (PendingPlanEntry pending) => pending.planRef == entry.key,
              ),
        )
        .map((MapEntry<String, ImportPlan> entry) => entry.key)
        .toList(growable: false);
    for (final String planRef in planRefs) {
      final bool ok = await removeUnsupported(planRef);
      if (!ok) return false;
    }
    return true;
  }

  Future<bool> clearPendingPlans() async {
    if (state.loading || state.preparing || state.submitting) {
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: '当前正在执行入库动作，请稍候再清空清单。'),
      );
      return false;
    }
    if (state.submissionUncertain) {
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: '有计划的受理结果尚未确认，请先重试该计划以对账，再清空草稿。'),
      );
      return false;
    }
    final ImportDraft nextDraft = state.draft.copyWith(
      pendingPlans: const <PendingPlanEntry>[],
      warnings: const <String>[],
    );
    final String? owner = state.conversationRef;
    if (owner != null && owner.isNotEmpty) {
      try {
        await _persistDraft(owner, nextDraft);
      } catch (error) {
        final String message = _displayError(_toError(error));
        _update(
          (ImportWorkbenchState current) =>
              current.copyWith(errorMessage: message),
        );
        return false;
      }
    }
    _update(
      (ImportWorkbenchState current) => current.copyWith(
        draft: nextDraft,
        plans: const <String, ImportPlan>{},
        planPaths: const <String, Map<String, String>>{},
        planErrors: const <String, String>{},
        phase: ImportWorkbenchPhase.idle,
        errorMessage: null,
        lastHandoff: null,
      ),
    );
    return true;
  }

  @override
  Future<String?> submitPlan(String planRef) async {
    if (state.submitting) {
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: '正在确认另一个入库计划，请稍候。'),
      );
      return null;
    }
    String? ownerRef = state.conversationRef ?? await _ensureConversation();
    if (ownerRef == null || ownerRef.isEmpty) {
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: '无法打开入库工作台会话，请检查本地数据目录后重试。'),
      );
      return null;
    }
    if (state.conversationRef != ownerRef) {
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(conversationRef: ownerRef),
      );
    }
    int slot = state.draft.pendingPlans.indexWhere(
      (PendingPlanEntry entry) => entry.planRef == planRef,
    );
    if (slot < 0) {
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: '待入库计划已变化，请重新预检后重试。'),
      );
      return null;
    }
    String targetPlanRef = planRef;
    PendingPlanEntry entry = state.draft.pendingPlans[slot];
    if (entry.idempotencyKey == null || entry.idempotencyKey!.isEmpty) {
      final ImportPlan? plan = state.plans[targetPlanRef];
      if (plan == null) {
        _update(
          (ImportWorkbenchState current) =>
              current.copyWith(errorMessage: '导入计划已不可用，请重新选择文件。'),
        );
        return null;
      }
      final ImportDraft options = state.draft;
      if (!plan.matchesOptions(options.collection, options.renamePattern)) {
        final String? nextRef = await _repreparePlan(
          targetPlanRef,
          collection: options.collection,
          renamePattern: options.renamePattern,
        );
        if (nextRef == null) return null;
        targetPlanRef = nextRef;
        ownerRef = state.conversationRef ?? ownerRef;
        slot = state.draft.pendingPlans.indexWhere(
          (PendingPlanEntry item) => item.planRef == targetPlanRef,
        );
        if (slot < 0) {
          _update(
            (ImportWorkbenchState current) =>
                current.copyWith(errorMessage: '规则已应用，但待入库计划刷新失败，请重试。'),
          );
          return null;
        }
        entry = state.draft.pendingPlans[slot];
      }
    }
    final String idempotencyKey = entry.idempotencyKey ?? newIdempotencyKey();
    final ImportDraft keyedDraft = state.draft.copyWith(
      pendingPlans: <PendingPlanEntry>[
        for (final PendingPlanEntry item in state.draft.pendingPlans)
          if (item.planRef == targetPlanRef)
            PendingPlanEntry(
              planRef: targetPlanRef,
              idempotencyKey: idempotencyKey,
            )
          else
            item,
      ],
    );
    _update(
      (ImportWorkbenchState current) => current.copyWith(
        submitting: true,
        phase: ImportWorkbenchPhase.submitting,
        errorMessage: null,
      ),
    );
    bool confirmAttempted = false;
    bool submissionAccepted = false;
    try {
      await _persistDraft(ownerRef, keyedDraft);
      _update(
        (ImportWorkbenchState current) => current.copyWith(draft: keyedDraft),
      );
      confirmAttempted = true;
      final ImportSubmissionResult submission = await _gateway.confirmImport(
        targetPlanRef,
        idempotencyKey,
      );
      submissionAccepted = true;
      final OperationSnapshot operation = submission.operation;
      await _gateway.linkConversation(
        ownerRef,
        'operation',
        operation.operationId,
      );
      final ImportDraft currentDraft = state.draft;
      final List<String> recent = <String>[
        operation.operationId,
        for (final String ref in currentDraft.recentOperationRefs)
          if (ref != operation.operationId) ref,
      ];
      final ImportDraft completedDraft = currentDraft.copyWith(
        pendingPlans: currentDraft.pendingPlans
            .where((PendingPlanEntry item) => item.planRef != targetPlanRef)
            .toList(growable: false),
        recentOperationRefs: recent
            .take(ImportDraft.maxRecentOperations)
            .toList(growable: false),
      );
      await _persistDraft(ownerRef, completedDraft);
      final Map<String, ImportPlan> nextPlans = Map<String, ImportPlan>.of(
        state.plans,
      )..remove(targetPlanRef);
      final Map<String, Map<String, String>> nextPaths =
          Map<String, Map<String, String>>.of(state.planPaths)
            ..remove(targetPlanRef);
      final Map<String, String> nextErrors = Map<String, String>.of(
        state.planErrors,
      )..remove(targetPlanRef);
      final List<String> nextSessionRefs = <String>[
        operation.operationId,
        for (final String ref in state.sessionOperationRefs)
          if (ref != operation.operationId) ref,
      ];
      _update(
        (ImportWorkbenchState current) => current.copyWith(
          draft: completedDraft,
          plans: nextPlans,
          planPaths: nextPaths,
          planErrors: nextErrors,
          operations: <String, OperationSnapshot>{
            ...current.operations,
            operation.operationId: operation,
          },
          sessionOperationRefs: nextSessionRefs,
          submitting: false,
          phase: ImportWorkbenchPhase.submitted,
          errorMessage: null,
          lastHandoff: null,
        ),
      );
      if (operation.isTerminal) {
        await loadOperationResult(
          operation.operationId,
          revision: operation.revision,
        );
      }
      return operation.operationId;
    } catch (error) {
      final TeaAppError teaError = _toError(error);
      final bool definitelyRejected =
          !submissionAccepted &&
          confirmAttempted &&
          definitelyRejectedSubmissionCodes.contains(teaError.code);
      if (definitelyRejected) {
        final ImportDraft current = state.draft;
        final ImportDraft cleared = current.copyWith(
          pendingPlans: <PendingPlanEntry>[
            for (final PendingPlanEntry item in current.pendingPlans)
              if (item.planRef == targetPlanRef &&
                  item.idempotencyKey == idempotencyKey)
                PendingPlanEntry(planRef: item.planRef)
              else
                item,
          ],
        );
        bool persisted = true;
        try {
          await _persistDraft(ownerRef, cleared);
        } catch (_) {
          persisted = false;
        }
        final String message = _displayError(teaError);
        _update(
          (ImportWorkbenchState current) => current.copyWith(
            submitting: false,
            phase: ImportWorkbenchPhase.error,
            errorMessage: message,
            draft: persisted ? cleared : current.draft,
          ),
        );
        return null;
      }
      final String detail = _displayError(teaError);
      if (!confirmAttempted) {
        _update(
          (ImportWorkbenchState current) => current.copyWith(
            submitting: false,
            phase: ImportWorkbenchPhase.error,
            errorMessage: detail,
          ),
        );
        return null;
      }
      final String message = submissionAccepted
          ? '入库已受理，但保存工作台或关联会话失败；请重试以核对受理，不会重复入库。（$detail）'
          : '受理结果未确认，已保留本次提交标识；请重试以核对受理，不会重复入库。（$detail）';
      _update(
        (ImportWorkbenchState current) => current.copyWith(
          submitting: false,
          phase: ImportWorkbenchPhase.error,
          errorMessage: message,
          draft:
              current.pendingPlans.any(
                (PendingPlanEntry item) =>
                    item.planRef == targetPlanRef &&
                    item.idempotencyKey != null,
              )
              ? current.draft
              : keyedDraft,
        ),
      );
      return null;
    }
  }

  /// Reuses the persisted idempotency key for the first uncertain plan.
  Future<String?> retryUncertainSubmission() {
    final PendingPlanEntry? entry = state.uncertainPendingEntry;
    if (entry == null) return Future<String?>.value();
    return submitPlan(entry.planRef);
  }

  /// Explicit user confirmation across every pending plan, in draft order.
  ///
  /// Stops at the first rejected or unconfirmed plan; earlier plans stay
  /// submitted and later plans stay pending so nothing is silently skipped.
  Future<bool> submitAllPending() async {
    final List<String> refs = state.draft.pendingPlans
        .map((PendingPlanEntry entry) => entry.planRef)
        .toList(growable: false);
    if (refs.isEmpty) return false;
    bool anySubmitted = false;
    for (final String ref in refs) {
      if (!state.draft.pendingPlans.any(
        (PendingPlanEntry entry) => entry.planRef == ref,
      )) {
        continue;
      }
      final String? operationRef = await submitPlan(ref);
      if (operationRef == null) {
        return false;
      }
      anySubmitted = true;
    }
    return anySubmitted;
  }

  @override
  Future<void> cancelOperation(String operationRef) async {
    final String ref = operationRef.trim();
    if (ref.isEmpty) {
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: '操作引用为空，无法取消。'),
      );
      return;
    }
    try {
      final OperationSnapshot next = await _gateway.cancelOperation(ref);
      _update(
        (ImportWorkbenchState current) => current.copyWith(
          operations: <String, OperationSnapshot>{
            ...current.operations,
            next.operationId.isEmpty ? ref : next.operationId: next,
          },
          errorMessage: null,
        ),
      );
      if (next.isTerminal) {
        await loadOperationResult(
          next.operationId.isEmpty ? ref : next.operationId,
          revision: next.revision,
        );
      }
    } catch (error) {
      final String message = _displayError(_toError(error));
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: message),
      );
    }
  }

  Future<void> resumeOperation(String operationRef) async {
    final String ref = operationRef.trim();
    if (ref.isEmpty) {
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: '操作引用为空，无法继续。'),
      );
      return;
    }
    OperationSnapshot? known = state.operations[ref];
    if (known == null) {
      try {
        final OperationSnapshot fetched = await _gateway.getOperation(ref);
        if (_disposed) return;
        known = fetched;
        _update(
          (ImportWorkbenchState current) => current.copyWith(
            operations: <String, OperationSnapshot>{
              ...current.operations,
              ref: fetched,
            },
          ),
        );
      } catch (error) {
        final String message = _displayError(_toError(error));
        _update(
          (ImportWorkbenchState current) =>
              current.copyWith(errorMessage: message),
        );
        return;
      }
    }
    if (known.isOutcomeUnknown) {
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: '结果待核对的操作不能直接继续，请先核对受理结果。'),
      );
      return;
    }
    try {
      final OperationSnapshot next = await _gateway.resumeOperation(ref);
      final String operationId = next.operationId.isEmpty
          ? ref
          : next.operationId;
      _update(
        (ImportWorkbenchState current) => current.copyWith(
          operations: <String, OperationSnapshot>{
            ...current.operations,
            operationId: next,
          },
          sessionOperationRefs: <String>[
            operationId,
            for (final String item in current.sessionOperationRefs)
              if (item != operationId) item,
          ],
          errorMessage: null,
        ),
      );
      if (next.isTerminal) {
        await loadOperationResult(operationId, revision: next.revision);
      }
    } catch (error) {
      final String message = _displayError(_toError(error));
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: message),
      );
    }
  }

  Future<void> refreshOperations() async {
    final List<String> refs = List<String>.of(state.draft.recentOperationRefs);
    if (refs.isEmpty) return;
    final int revisionAtStart = _projectionRevision;
    final List<OperationSnapshot?> loaded = await Future.wait(
      refs.map((String operationRef) async {
        try {
          return await _gateway.getOperation(operationRef);
        } catch (_) {
          return null;
        }
      }),
    );
    if (revisionAtStart != _projectionRevision) return;
    final Map<String, OperationSnapshot> nextOperations =
        Map<String, OperationSnapshot>.of(state.operations);
    for (final OperationSnapshot? operation in loaded) {
      if (operation == null || operation.operationId.isEmpty) continue;
      nextOperations[operation.operationId] = operation;
    }
    _update(
      (ImportWorkbenchState current) =>
          current.copyWith(operations: nextOperations),
    );
    final List<String> visible = state.visibleOperationRefs;
    for (final String operationRef in visible) {
      final OperationSnapshot? operation = nextOperations[operationRef];
      if (operation == null || !operation.isTerminal) continue;
      await loadOperationResult(operationRef, revision: operation.revision);
    }
  }

  Future<void> loadOperationResult(String operationRef, {int? revision}) async {
    final int targetRevision =
        revision ?? state.operations[operationRef]?.revision ?? 0;
    final int? latestRevision = _resultRevisions[operationRef];
    if (latestRevision != null && targetRevision < latestRevision) return;
    _resultRevisions[operationRef] = targetRevision;
    _update(
      (ImportWorkbenchState current) => current.copyWith(
        operationResults: <String, ImportResultView>{
          for (final MapEntry<String, ImportResultView> entry
              in current.operationResults.entries)
            if (entry.key != operationRef) entry.key: entry.value,
        },
        operationResultErrors: <String, String>{
          for (final MapEntry<String, String> entry
              in current.operationResultErrors.entries)
            if (entry.key != operationRef) entry.key: entry.value,
        },
        operationResultLoading: <String>{
          ...current.operationResultLoading,
          operationRef,
        },
      ),
    );
    try {
      final ImportResultView result = await _gateway.getImportResult(
        operationRef,
      );
      if (_resultRevisions[operationRef] != targetRevision) return;
      _update(
        (ImportWorkbenchState current) => current.copyWith(
          operationResults: <String, ImportResultView>{
            ...current.operationResults,
            operationRef: result,
          },
          operationResultErrors: <String, String>{
            for (final MapEntry<String, String> entry
                in current.operationResultErrors.entries)
              if (entry.key != operationRef) entry.key: entry.value,
          },
          operationResultLoading: <String>{
            for (final String ref in current.operationResultLoading)
              if (ref != operationRef) ref,
          },
        ),
      );
    } catch (error) {
      if (_resultRevisions[operationRef] != targetRevision) return;
      final String message = _displayError(_toError(error));
      _update(
        (ImportWorkbenchState current) => current.copyWith(
          operationResultErrors: <String, String>{
            ...current.operationResultErrors,
            operationRef: message,
          },
          operationResultLoading: <String>{
            for (final String ref in current.operationResultLoading)
              if (ref != operationRef) ref,
          },
        ),
      );
    }
  }

  Future<ImportHandoff?> handoffPlan(String planRef) async {
    if (state.loading) {
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: '会话正在切换，请加载完成后再交接。'),
      );
      return null;
    }
    if (!state.draft.pendingPlans.any(
      (PendingPlanEntry entry) => entry.planRef == planRef,
    )) {
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: '该导入计划已不在当前草稿中。'),
      );
      return null;
    }
    final String? ownerRef =
        state.conversationRef ?? await _ensureConversation();
    if (ownerRef == null || ownerRef.isEmpty) {
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: '当前没有可交接的入库工作台会话。'),
      );
      return null;
    }
    try {
      await _gateway.linkConversation(ownerRef, 'plan', planRef);
      final ImportHandoff handoff = ImportHandoff(
        conversationRef: ownerRef,
        kind: 'plan',
        reference: planRef,
      );
      _update(
        (ImportWorkbenchState current) => current.copyWith(
          conversationRef: ownerRef,
          lastHandoff: handoff,
          errorMessage: null,
        ),
      );
      return handoff;
    } catch (error) {
      final String message = _displayError(_toError(error));
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: message),
      );
      return null;
    }
  }

  Future<ImportHandoff?> handoffOperation(String operationRef) async {
    if (state.loading) {
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: '会话正在切换，请加载完成后再交接。'),
      );
      return null;
    }
    if (!state.draft.recentOperationRefs.contains(operationRef)) {
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: '该操作不属于当前入库工作台。'),
      );
      return null;
    }
    final String? ownerRef =
        state.conversationRef ?? await _ensureConversation();
    if (ownerRef == null || ownerRef.isEmpty) {
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: '当前没有可交接的入库工作台会话。'),
      );
      return null;
    }
    try {
      await _gateway.linkConversation(ownerRef, 'operation', operationRef);
      final ImportHandoff handoff = ImportHandoff(
        conversationRef: ownerRef,
        kind: 'operation',
        reference: operationRef,
      );
      _update(
        (ImportWorkbenchState current) => current.copyWith(
          conversationRef: ownerRef,
          lastHandoff: handoff,
          errorMessage: null,
        ),
      );
      return handoff;
    } catch (error) {
      final String message = _displayError(_toError(error));
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: message),
      );
      return null;
    }
  }

  Future<String> previewRename({
    required String template,
    required String collection,
    required String origStem,
    int seq = 1,
  }) async {
    if (template.trim().isEmpty || origStem.isEmpty) return '';
    try {
      return await _gateway.previewRename(
        template: template,
        collection: collection,
        origStem: origStem,
        seq: seq,
      );
    } catch (_) {
      return '';
    }
  }

  Future<void> refreshRememberedDirectoryGrants() async {
    try {
      final List<DirectoryGrant> grants = await _gateway.listDirectoryGrants();
      _update(
        (ImportWorkbenchState current) => current.copyWith(
          rememberedGrants: grants
              .where((DirectoryGrant grant) => grant.purpose == 'import_source')
              .toList(growable: false),
        ),
      );
    } catch (_) {
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(rememberedGrants: const <DirectoryGrant>[]),
      );
    }
  }

  Future<void> pickAndPrepareFiles() async {
    try {
      final List<String> paths = await _gateway.pickFiles(
        title: '选择要导入的素材',
        extensions: importFileExtensions,
      );
      if (paths.isNotEmpty) {
        await prepareFiles(paths);
      }
    } catch (error) {
      final String message = _displayError(_toError(error));
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: message),
      );
    }
  }

  Future<void> pickAndPrepareDirectory({required bool remembered}) async {
    try {
      final DirectoryGrant? grant = await _gateway.pickDirectoryGrant(
        purpose: 'import_source',
        remembered: remembered,
      );
      if (grant == null) return;
      final String? directoryRef = grant.directoryRef;
      if (!grant.available || directoryRef == null || directoryRef.isEmpty) {
        _update(
          (ImportWorkbenchState current) =>
              current.copyWith(errorMessage: '所选目录授权不可用，请重新选择目录。'),
        );
        return;
      }
      await prepareDirectory(directoryRef);
      if (remembered) {
        await refreshRememberedDirectoryGrants();
      }
    } catch (error) {
      final String message = _displayError(_toError(error));
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: message),
      );
    }
  }

  Future<void> prepareRememberedDirectory(String grantRef) async {
    try {
      final DirectoryGrant grant = await _gateway.reissueDirectoryGrant(
        grantRef,
      );
      final String? directoryRef = grant.directoryRef;
      if (!grant.available || directoryRef == null || directoryRef.isEmpty) {
        _update(
          (ImportWorkbenchState current) =>
              current.copyWith(errorMessage: '这个目录已不可用（可能被移动或删除），请重新选择目录。'),
        );
        await refreshRememberedDirectoryGrants();
        return;
      }
      await prepareDirectory(directoryRef);
    } catch (error) {
      final String message = _displayError(_toError(error));
      _update(
        (ImportWorkbenchState current) =>
            current.copyWith(errorMessage: message),
      );
      await refreshRememberedDirectoryGrants();
    }
  }

  void clearError() {
    _update(
      (ImportWorkbenchState current) => current.copyWith(errorMessage: null),
    );
  }
}

class _PlanLoadResult {
  const _PlanLoadResult(
    this.planRef, {
    this.plan,
    this.paths,
    this.errorMessage,
  });

  final String planRef;
  final ImportPlan? plan;
  final Map<String, String>? paths;
  final String? errorMessage;
}

class _OperationLoadResult {
  const _OperationLoadResult(this.operationRef, {this.operation});

  final String operationRef;
  final OperationSnapshot? operation;
}
