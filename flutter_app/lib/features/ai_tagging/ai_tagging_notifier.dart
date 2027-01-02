import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart'
    show BridgeEvent, BridgeFailure;
import 'package:teacell_ai_media_manager/core/contracts/ai_tagging_contract.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart';
import 'package:teacell_ai_media_manager/core/state/request_id.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

import 'ai_tagging_gateway.dart';
import 'ai_tagging_models.dart';

const Object _unset = Object();

int _clampProgress(int processed, int total) {
  if (processed < 0) return 0;
  if (total > 0) return processed > total ? total : processed;
  return processed;
}

@immutable
class AiTaggingState {
  const AiTaggingState({
    this.initialized = false,
    this.loading = false,
    this.refreshing = false,
    this.preparing = false,
    this.approving = false,
    this.starting = false,
    this.cancelling = false,
    this.confirmAllBusy = false,
    this.switchingConnection = false,
    this.phase = AiTaggingPhase.idle,
    this.processed = 0,
    this.total = 0,
    this.currentAssetId,
    this.runBatchId,
    this.cumulativeBase = 0,
    this.cumulativeProcessed = 0,
    this.cumulativeTotal = 0,
    this.selectedBatchId,
    this.connections = const <AiConnection>[],
    this.bindings = const AiUsageBindings(),
    this.facets = const <TagFacet>[],
    this.batches = const <AiTaggingBatch>[],
    this.suggestions = const <AiSuggestion>[],
    this.suggestionItems = const <int, List<AiSuggestionItem>>{},
    this.preparedPlan,
    this.errorMessage,
    this.errorCode,
    this.progressConnection = EventBusConnectionStatus.idle,
    this.reconnectAttempts = 0,
    this.busySuggestions = const <int>{},
    this.busyFacets = const <String>{},
    this.loadingItems = const <int>{},
  });

  final bool initialized;
  final bool loading;
  final bool refreshing;
  final bool preparing;
  final bool approving;
  final bool starting;
  final bool cancelling;
  final bool confirmAllBusy;
  final bool switchingConnection;

  final AiTaggingPhase phase;
  final int processed;
  final int total;
  final int? currentAssetId;
  final int? runBatchId;
  final int cumulativeBase;
  final int cumulativeProcessed;
  final int cumulativeTotal;
  final int? selectedBatchId;

  final List<AiConnection> connections;
  final AiUsageBindings bindings;
  final List<TagFacet> facets;
  final List<AiTaggingBatch> batches;
  final List<AiSuggestion> suggestions;
  final Map<int, List<AiSuggestionItem>> suggestionItems;
  final PreparedTaggingPlan? preparedPlan;
  final String? errorMessage;
  final String? errorCode;

  final EventBusConnectionStatus progressConnection;
  final int reconnectAttempts;

  final Set<int> busySuggestions;
  final Set<String> busyFacets;
  final Set<int> loadingItems;

  bool get isRunning =>
      phase == AiTaggingPhase.starting ||
      phase == AiTaggingPhase.running ||
      phase == AiTaggingPhase.cancelling;

  /// Contract projection shared with the assistant right panel (W3-B).
  AiTaggingSnapshot get contractSnapshot => AiTaggingSnapshot(
    phase: phase,
    processed: processed,
    total: total,
    currentAssetId: currentAssetId,
    batchId: runBatchId ?? selectedBatchId,
    errorMessage: errorMessage,
  );

  AiConnection? get taggingConnection {
    final String? id = bindings.tagging;
    if (id == null) return null;
    for (final AiConnection connection in connections) {
      if (connection.id == id) return connection;
    }
    return null;
  }

  bool get hasReadyTaggingConnection {
    final AiConnection? connection = taggingConnection;
    return connection != null && connection.isReadyForTagging;
  }

  List<AiConnection> get readyConnections => connections
      .where((AiConnection connection) => connection.isReadyForTagging)
      .toList(growable: false);

  AiTaggingBatch? get selectedBatch => _findBatch(batches, selectedBatchId);

  /// AI-assignable facets sorted by the backend sort order (active or not so
  /// the user can re-enable deactivated categories).
  List<TagFacet> get aiFacets {
    final List<TagFacet> out = facets
        .where((TagFacet facet) => facet.supportsAi)
        .toList(growable: true);
    out.sort((TagFacet a, TagFacet b) {
      final int byOrder = a.sortOrder.compareTo(b.sortOrder);
      if (byOrder != 0) return byOrder;
      return a.displayName.compareTo(b.displayName);
    });
    return List<TagFacet>.unmodifiable(out);
  }

  List<TagFacet> get activeAiFacets => aiFacets
      .where((TagFacet facet) => facet.isActive)
      .toList(growable: false);

  bool get hasAiFacets => aiFacets.isNotEmpty;

  bool get hasActiveAiFacets => activeAiFacets.isNotEmpty;

  /// True only when the tagging usage resolves to a ready connection and at
  /// least one AI-assignable facet is enabled.
  bool get serviceReady => hasReadyTaggingConnection && hasActiveAiFacets;

  int get pendingCount =>
      suggestions.where((AiSuggestion item) => item.isPending).length;

  int get confirmedCount =>
      suggestions.where((AiSuggestion item) => item.isConfirmed).length;

  int get rejectedCount =>
      suggestions.where((AiSuggestion item) => item.isRejected).length;

  /// Mirrors the backend confirm-all filter: pending suggestions carrying AI
  /// output (tags or description).
  int get awaitingConfirmationCount => suggestions
      .where(
        (AiSuggestion item) => item.isPending && item.hasSuggestion,
      )
      .length;

  double get runFraction =>
      total > 0 ? (processed / total).clamp(0.0, 1.0) : 0.0;

  double get cumulativeFraction => cumulativeTotal > 0
      ? (displayedCumulativeProcessed / cumulativeTotal).clamp(0.0, 1.0)
      : 0.0;

  /// Cumulative progress derived from the run base + accepted run events,
  /// clamped to the batch total. Completion overwrites it with the backend's
  /// authoritative batch counters.
  int get liveCumulativeProcessed => cumulativeTotal > 0
      ? (cumulativeBase + processed).clamp(0, cumulativeTotal)
      : cumulativeBase + processed;

  /// After a run completes the backend batch counters are authoritative; while
  /// running the cumulative value is derived from the run base + accepted
  /// progress events.
  int get displayedCumulativeProcessed =>
      phase == AiTaggingPhase.done ? cumulativeProcessed : liveCumulativeProcessed;

  AiTaggingState copyWith({
    bool? initialized,
    bool? loading,
    bool? refreshing,
    bool? preparing,
    bool? approving,
    bool? starting,
    bool? cancelling,
    bool? confirmAllBusy,
    bool? switchingConnection,
    AiTaggingPhase? phase,
    int? processed,
    int? total,
    Object? currentAssetId = _unset,
    Object? runBatchId = _unset,
    int? cumulativeBase,
    int? cumulativeProcessed,
    int? cumulativeTotal,
    Object? selectedBatchId = _unset,
    List<AiConnection>? connections,
    AiUsageBindings? bindings,
    List<TagFacet>? facets,
    List<AiTaggingBatch>? batches,
    List<AiSuggestion>? suggestions,
    Map<int, List<AiSuggestionItem>>? suggestionItems,
    Object? preparedPlan = _unset,
    Object? errorMessage = _unset,
    Object? errorCode = _unset,
    EventBusConnectionStatus? progressConnection,
    int? reconnectAttempts,
    Set<int>? busySuggestions,
    Set<String>? busyFacets,
    Set<int>? loadingItems,
  }) {
    return AiTaggingState(
      initialized: initialized ?? this.initialized,
      loading: loading ?? this.loading,
      refreshing: refreshing ?? this.refreshing,
      preparing: preparing ?? this.preparing,
      approving: approving ?? this.approving,
      starting: starting ?? this.starting,
      cancelling: cancelling ?? this.cancelling,
      confirmAllBusy: confirmAllBusy ?? this.confirmAllBusy,
      switchingConnection: switchingConnection ?? this.switchingConnection,
      phase: phase ?? this.phase,
      processed: processed ?? this.processed,
      total: total ?? this.total,
      currentAssetId: identical(currentAssetId, _unset)
          ? this.currentAssetId
          : currentAssetId as int?,
      runBatchId: identical(runBatchId, _unset)
          ? this.runBatchId
          : runBatchId as int?,
      cumulativeBase: cumulativeBase ?? this.cumulativeBase,
      cumulativeProcessed: cumulativeProcessed ?? this.cumulativeProcessed,
      cumulativeTotal: cumulativeTotal ?? this.cumulativeTotal,
      selectedBatchId: identical(selectedBatchId, _unset)
          ? this.selectedBatchId
          : selectedBatchId as int?,
      connections: connections ?? this.connections,
      bindings: bindings ?? this.bindings,
      facets: facets ?? this.facets,
      batches: batches ?? this.batches,
      suggestions: suggestions ?? this.suggestions,
      suggestionItems: suggestionItems ?? this.suggestionItems,
      preparedPlan: identical(preparedPlan, _unset)
          ? this.preparedPlan
          : preparedPlan as PreparedTaggingPlan?,
      errorMessage: identical(errorMessage, _unset)
          ? this.errorMessage
          : errorMessage as String?,
      errorCode: identical(errorCode, _unset)
          ? this.errorCode
          : errorCode as String?,
      progressConnection: progressConnection ?? this.progressConnection,
      reconnectAttempts: reconnectAttempts ?? this.reconnectAttempts,
      busySuggestions: busySuggestions ?? this.busySuggestions,
      busyFacets: busyFacets ?? this.busyFacets,
      loadingItems: loadingItems ?? this.loadingItems,
    );
  }
}

AiTaggingBatch? _findBatch(List<AiTaggingBatch> batches, int? id) {
  if (id == null) return null;
  for (final AiTaggingBatch batch in batches) {
    if (batch.id == id) return batch;
  }
  return null;
}

AiSuggestion? _findSuggestion(List<AiSuggestion> suggestions, int id) {
  for (final AiSuggestion suggestion in suggestions) {
    if (suggestion.id == id) return suggestion;
  }
  return null;
}

AiConnection? _findConnection(List<AiConnection> connections, String? id) {
  if (id == null) return null;
  for (final AiConnection connection in connections) {
    if (connection.id == id) return connection;
  }
  return null;
}

TagFacet? _findFacet(List<TagFacet> facets, String key) {
  for (final TagFacet facet in facets) {
    if (facet.key == key) return facet;
  }
  return null;
}

final NotifierProvider<AiTaggingNotifier, AiTaggingState> aiTaggingProvider =
    NotifierProvider<AiTaggingNotifier, AiTaggingState>(
      AiTaggingNotifier.new,
    );

/// Contract-typed facade for consumers (e.g. the assistant right panel in
/// W3-B) that must share this exact notifier instance instead of duplicating
/// tagging state.
final Provider<AiTaggingContract> aiTaggingContractProvider =
    Provider<AiTaggingContract>(
      (Ref ref) => ref.watch(aiTaggingProvider.notifier),
    );

final Provider<AiTaggingSnapshot> aiTaggingSnapshotProvider =
    Provider<AiTaggingSnapshot>(
      (Ref ref) => ref.watch(
        aiTaggingProvider.select(
          (AiTaggingState state) => state.contractSnapshot,
        ),
      ),
    );

class AiTaggingNotifier extends Notifier<AiTaggingState>
    implements AiTaggingContract {
  final StreamController<AiTaggingSnapshot> _changesController =
      StreamController<AiTaggingSnapshot>.broadcast(sync: true);

  late AiTaggingGateway _gateway;
  StreamSubscription<BridgeEvent>? _progressSubscription;
  StreamSubscription<EventBusStatus>? _statusSubscription;
  bool _disposed = false;
  bool _startInFlight = false;
  bool _cancelRequested = false;
  Future<void>? _initializeInFlight;
  final Set<int> _decidingItems = <int>{};

  int _lastPrepareLimit = 5;
  AiTaggingMode _lastPrepareMode = AiTaggingMode.cloud;

  @override
  AiTaggingState build() {
    _gateway = ref.watch(aiTaggingGatewayProvider);
    final EventBus bus = ref.watch(eventBusProvider);
    unawaited(bus.start());
    _progressSubscription = bus
        .channel(EventChannels.aiProgress)
        .listen(_onProgressEvent);
    final EventBusStatus initialStatus = bus.status;
    _statusSubscription = bus.statusStream.listen(_onBusStatus);
    ref.onDispose(() {
      _disposed = true;
      unawaited(_progressSubscription?.cancel());
      unawaited(_statusSubscription?.cancel());
      _progressSubscription = null;
      _statusSubscription = null;
      unawaited(_changesController.close());
    });
    return AiTaggingState(
      progressConnection: initialStatus.connection,
      reconnectAttempts: initialStatus.reconnectAttempts,
    );
  }

  void _update(AiTaggingState Function(AiTaggingState current) fn) {
    if (_disposed) return;
    final AiTaggingState next = fn(state);
    state = next;
    if (!_changesController.isClosed) {
      _changesController.add(next.contractSnapshot);
    }
  }

  @override
  AiTaggingSnapshot get snapshot => state.contractSnapshot;

  @override
  Stream<AiTaggingSnapshot> get changes => _changesController.stream;

  TeaAppError _toError(Object error) {
    if (error is TeaAppError) return error;
    return TeaAppError.from(
      error,
      requestId: RequestId.next('ai-tagging'),
      durationMs: 0,
    );
  }

  void _fail(String code, {bool phaseError = false}) {
    _update(
      (AiTaggingState current) => current.copyWith(
        errorCode: code,
        errorMessage: describeAiTaggingErrorCode(code, ''),
        phase: phaseError ? AiTaggingPhase.error : current.phase,
      ),
    );
  }

  void _failFromError(Object error, {bool phaseError = false}) {
    final TeaAppError tea = _toError(error);
    _update(
      (AiTaggingState current) => current.copyWith(
        errorCode: tea.code,
        errorMessage: describeAiTaggingErrorCode(tea.code, tea.message),
        phase: phaseError ? AiTaggingPhase.error : current.phase,
      ),
    );
  }

  AiTaggingState _clearErrorFields(AiTaggingState current) =>
      current.copyWith(errorCode: null, errorMessage: null);

  @override
  Future<void> initialize() async {
    if (_initializeInFlight != null) return _initializeInFlight;
    if (state.initialized) return;
    final Future<void> future = _runInitialize();
    _initializeInFlight = future;
    try {
      await future;
    } finally {
      _initializeInFlight = null;
    }
  }

  Future<void> _runInitialize() async {
    _update(
      (AiTaggingState current) => _clearErrorFields(
        current,
      ).copyWith(loading: true),
    );
    try {
      final List<AiConnection> connections = await _gateway.listConnections();
      final AiUsageBindings bindings = await _gateway.getUsageBindings();
      final List<TagFacet> facets = await _gateway.listAllTagFacets();
      final List<AiTaggingBatch> batches = await _gateway.listBatches();
      final int? selected = _reconcileSelected(
        batches,
        state.selectedBatchId,
      );
      final List<AiSuggestion> suggestions = selected == null
          ? const <AiSuggestion>[]
          : await _gateway.listSuggestions(selected);
      if (_disposed) return;
      final AiTaggingBatch? selectedBatch = _findBatch(batches, selected);
      _update(
        (AiTaggingState current) => current.copyWith(
          initialized: true,
          loading: false,
          connections: connections,
          bindings: bindings,
          facets: facets,
          batches: batches,
          selectedBatchId: selected,
          suggestions: suggestions,
          suggestionItems: const <int, List<AiSuggestionItem>>{},
          cumulativeTotal: selectedBatch?.total ?? 0,
          cumulativeProcessed: _clampProgress(
            selectedBatch?.processed ?? 0,
            selectedBatch?.total ?? 0,
          ),
          errorCode: null,
          errorMessage: null,
        ),
      );
    } catch (error) {
      if (_disposed) return;
      _failFromError(error);
      _update(
        (AiTaggingState current) => current.copyWith(
          initialized: true,
          loading: false,
        ),
      );
    }
  }

  int? _reconcileSelected(List<AiTaggingBatch> batches, int? current) {
    if (current != null && _findBatch(batches, current) != null) return current;
    if (batches.isEmpty) return null;
    for (final AiTaggingBatch batch in batches) {
      if (batch.isProcessing) return batch.id;
    }
    return batches.first.id;
  }

  Future<void> refresh() async {
    if (!state.initialized) await initialize();
    if (state.refreshing) return;
    final bool wasError = state.phase == AiTaggingPhase.error;
    _update(
      (AiTaggingState current) => _clearErrorFields(
        current,
      ).copyWith(
        refreshing: true,
        phase: wasError ? AiTaggingPhase.idle : current.phase,
      ),
    );
    try {
      final List<AiConnection> connections = await _gateway.listConnections();
      final AiUsageBindings bindings = await _gateway.getUsageBindings();
      final List<TagFacet> facets = await _gateway.listAllTagFacets();
      final List<AiTaggingBatch> batches = await _gateway.listBatches();
      final int? selected = _reconcileSelected(batches, state.selectedBatchId);
      final List<AiSuggestion> suggestions = selected == null
          ? const <AiSuggestion>[]
          : await _gateway.listSuggestions(selected);
      if (_disposed) return;
      final AiTaggingBatch? selectedBatch = _findBatch(batches, selected);
      _update((AiTaggingState current) {
        final bool running = current.isRunning;
        return current.copyWith(
          initialized: true,
          loading: false,
          refreshing: false,
          connections: connections,
          bindings: bindings,
          facets: facets,
          batches: batches,
          selectedBatchId: selected,
          suggestions: suggestions,
          suggestionItems: const <int, List<AiSuggestionItem>>{},
          cumulativeTotal: running
              ? current.cumulativeTotal
              : (selectedBatch?.total ?? 0),
          cumulativeProcessed: running
              ? current.cumulativeProcessed
              : _clampProgress(
                  selectedBatch?.processed ?? 0,
                  selectedBatch?.total ?? 0,
                ),
          errorCode: null,
          errorMessage: null,
        );
      });
    } catch (error) {
      if (_disposed) return;
      _update(
        (AiTaggingState current) => current.copyWith(refreshing: false),
      );
      _failFromError(error);
    }
  }

  /// Reloads service connections, usage bindings and facets only. Used as the
  /// fallback recovery when returning from the external service settings page
  /// and no shell callback was provided.
  Future<void> refreshService() async {
    try {
      final List<AiConnection> connections = await _gateway.listConnections();
      final AiUsageBindings bindings = await _gateway.getUsageBindings();
      final List<TagFacet> facets = await _gateway.listAllTagFacets();
      if (_disposed) return;
      _update(
        (AiTaggingState current) => current.copyWith(
          initialized: true,
          connections: connections,
          bindings: bindings,
          facets: facets,
          errorCode: null,
          errorMessage: null,
          phase: current.phase == AiTaggingPhase.error
              ? AiTaggingPhase.idle
              : current.phase,
        ),
      );
    } catch (error) {
      if (_disposed) return;
      _failFromError(error);
    }
  }

  void clearError() {
    _update(
      (AiTaggingState current) => _clearErrorFields(current).copyWith(
        phase: current.phase == AiTaggingPhase.error
            ? AiTaggingPhase.idle
            : current.phase,
      ),
    );
  }

  void discardPlan() {
    _update(
      (AiTaggingState current) => current.copyWith(
        preparedPlan: null,
        errorCode: null,
        errorMessage: null,
        phase: current.phase == AiTaggingPhase.error
            ? AiTaggingPhase.idle
            : current.phase,
      ),
    );
  }

  AiTaggingRecoveryInfo get recoveryInfo =>
      describeAiTaggingRecovery(state.errorCode);

  /// Executes the recovery action for the current machine error code.
  Future<void> recover({void Function()? onOpenSettings}) async {
    final AiTaggingRecoveryInfo info = describeAiTaggingRecovery(
      state.errorCode,
    );
    switch (info.action) {
      case AiTaggingRecovery.openServiceSettings:
        _update(
          (AiTaggingState current) => _clearErrorFields(current).copyWith(
            phase: current.phase == AiTaggingPhase.error
                ? AiTaggingPhase.idle
                : current.phase,
          ),
        );
        if (onOpenSettings != null) {
          onOpenSettings();
        } else {
          await refreshService();
        }
      case AiTaggingRecovery.retryPrepare:
        final int limit = _lastPrepareLimit;
        final AiTaggingMode mode = _lastPrepareMode;
        _update(
          (AiTaggingState current) => _clearErrorFields(current).copyWith(
            preparedPlan: null,
            phase: current.phase == AiTaggingPhase.error
                ? AiTaggingPhase.idle
                : current.phase,
          ),
        );
        try {
          final List<AiTaggingBatch> batches = await _gateway.listBatches();
          if (_disposed) return;
          final int? selected = _reconcileSelected(
            batches,
            state.selectedBatchId,
          );
          final List<AiSuggestion> suggestions = selected == null
              ? const <AiSuggestion>[]
              : await _gateway.listSuggestions(selected);
          if (_disposed) return;
          _update(
            (AiTaggingState current) => current.copyWith(
              batches: batches,
              selectedBatchId: selected,
              suggestions: suggestions,
              suggestionItems: const <int, List<AiSuggestionItem>>{},
            ),
          );
        } catch (_) {
          // Batch reload is best-effort; prepare() surfaces any real failure.
        }
        await prepare(limit: limit, mode: mode);
      case AiTaggingRecovery.refresh:
        _update(
          (AiTaggingState current) => _clearErrorFields(current).copyWith(
            phase: current.phase == AiTaggingPhase.error
                ? AiTaggingPhase.idle
                : current.phase,
          ),
        );
        await refresh();
    }
  }

  // ---- Progress events & reconnect -----------------------------------------

  void _onProgressEvent(BridgeEvent event) {
    if (_disposed) return;
    final AiProgressEvent? parsed = AiProgressEvent.tryParse(event.payload);
    if (parsed == null) return;
    final AiTaggingState current = state;
    if (!current.isRunning) return;
    final int? runBatchId = current.runBatchId;
    if (runBatchId == null || parsed.batchId != runBatchId) return;
    if (parsed.total <= 0) return;
    // A late event from another run of the same batch has a different first-N
    // denominator once known; ignore it instead of mixing two runs.
    if (current.total > 0 && parsed.total != current.total) return;
    if (parsed.processed < current.processed) return;
    final int denominator = current.total > 0 ? current.total : parsed.total;
    final int clamped = _clampProgress(parsed.processed, denominator);
    final AiTaggingPhase nextPhase = current.phase == AiTaggingPhase.starting
        ? AiTaggingPhase.running
        : current.phase;
    _update(
      (AiTaggingState s) => s.copyWith(
        phase: nextPhase,
        processed: clamped,
        total: denominator,
        currentAssetId: parsed.currentAssetId,
      ),
    );
  }

  void _onBusStatus(EventBusStatus status) {
    if (_disposed) return;
    final EventBusConnectionStatus previous = state.progressConnection;
    final bool wasConnected =
        previous == EventBusConnectionStatus.connected;
    final bool nowConnected =
        status.connection == EventBusConnectionStatus.connected;
    if (state.progressConnection != status.connection ||
        state.reconnectAttempts != status.reconnectAttempts) {
      _update(
        (AiTaggingState current) => current.copyWith(
          progressConnection: status.connection,
          reconnectAttempts: status.reconnectAttempts,
        ),
      );
    }
    if (!wasConnected && nowConnected && state.isRunning) {
      unawaited(_quietResyncAfterReconnect());
    }
  }

  Future<void> _quietResyncAfterReconnect() async {
    final int? runId = state.runBatchId;
    if (runId == null || !state.isRunning) return;
    try {
      final List<AiTaggingBatch> batches = await _gateway.listBatches();
      if (_disposed) return;
      final AiTaggingBatch? updated = _findBatch(batches, runId);
      if (updated == null) return;
      _update(
        (AiTaggingState current) => current.copyWith(
          batches: <AiTaggingBatch>[
            for (final AiTaggingBatch batch in current.batches)
              batch.id == updated.id ? updated : batch,
          ],
        ),
      );
    } catch (_) {
      // Best-effort: the next progress event or manual refresh reconciles.
    }
  }

  // ---- Batch selection / creation ------------------------------------------

  Future<AiTaggingBatch?> createBatch(
    List<int> assetIds, {
    AiTaggingMode mode = AiTaggingMode.auto,
  }) async {
    if (state.isRunning) {
      _fail(TeaErrorCodes.conflict);
      return null;
    }
    if (assetIds.isEmpty) {
      _fail(TeaErrorCodes.invalidArg);
      return null;
    }
    _update((AiTaggingState current) => _clearErrorFields(current));
    try {
      final AiTaggingBatch batch = await _gateway.createBatch(
        assetIds,
        mode: mode.name,
      );
      if (_disposed) return null;
      _update(
        (AiTaggingState current) => current.copyWith(
          batches: <AiTaggingBatch>[
            batch,
            for (final AiTaggingBatch existing in current.batches)
              if (existing.id != batch.id) existing,
          ],
          selectedBatchId: batch.id,
          suggestions: const <AiSuggestion>[],
          suggestionItems: const <int, List<AiSuggestionItem>>{},
          preparedPlan: null,
          runBatchId: null,
          phase: AiTaggingPhase.idle,
          processed: 0,
          total: 0,
          currentAssetId: null,
          cumulativeBase: 0,
          cumulativeTotal: batch.total,
          cumulativeProcessed: _clampProgress(batch.processed, batch.total),
          errorCode: null,
          errorMessage: null,
        ),
      );
      return batch;
    } catch (error) {
      if (_disposed) return null;
      _failFromError(error);
      return null;
    }
  }

  Future<void> openBatch(int batchId) async {
    if (state.isRunning) {
      _fail(TeaErrorCodes.conflict);
      return;
    }
    final AiTaggingBatch? target = _findBatch(state.batches, batchId);
    if (target == null) {
      _fail(TeaErrorCodes.notFound);
      return;
    }
    final bool changed = state.selectedBatchId != batchId;
    _update(
      (AiTaggingState current) => _clearErrorFields(current).copyWith(
        selectedBatchId: batchId,
        suggestions: const <AiSuggestion>[],
        suggestionItems: const <int, List<AiSuggestionItem>>{},
        preparedPlan: changed ? null : current.preparedPlan,
        phase: changed ? AiTaggingPhase.idle : current.phase,
        processed: changed ? 0 : current.processed,
        total: changed ? 0 : current.total,
        currentAssetId: changed ? null : current.currentAssetId,
        runBatchId: changed ? null : current.runBatchId,
        cumulativeBase: changed ? 0 : current.cumulativeBase,
        cumulativeTotal: target.total,
        cumulativeProcessed: _clampProgress(target.processed, target.total),
      ),
    );
    try {
      final List<AiSuggestion> suggestions = await _gateway.listSuggestions(
        batchId,
      );
      if (_disposed) return;
      _update(
        (AiTaggingState current) => current.copyWith(
          suggestions: suggestions,
          suggestionItems: const <int, List<AiSuggestionItem>>{},
        ),
      );
    } catch (error) {
      if (_disposed) return;
      _failFromError(error);
    }
  }

  // ---- Prepare / approve / start / cancel ----------------------------------

  @override
  Future<AiTaggingPlan?> prepare({
    required int limit,
    AiTaggingMode mode = AiTaggingMode.cloud,
  }) async {
    if (state.isRunning) {
      _fail(TeaErrorCodes.conflict);
      return null;
    }
    final int? batchId = state.selectedBatchId;
    final AiTaggingBatch? batch = _findBatch(state.batches, batchId);
    if (batchId == null || batch == null) {
      _fail(TeaErrorCodes.invalidArg);
      return null;
    }
    if (state.preparing) return null;
    _lastPrepareLimit = limit;
    _lastPrepareMode = mode;
    _update(
      (AiTaggingState current) => _clearErrorFields(
        current,
      ).copyWith(preparing: true, preparedPlan: null),
    );
    try {
      final TaggingPreparation preparation = await _gateway.prepareBatch(
        batchId: batchId,
        limit: limit <= 0 ? null : limit,
      );
      final PreparedTaggingPlan prepared;
      if (preparation.requiresApproval) {
        final PlanPreview? preview = preparation.preview;
        if (preview == null || preview.planId.isEmpty) {
          throw const BridgeFailure(
            code: TeaErrorCodes.invalidResponse,
            message: 'aiPrepareBatch 缺少审批预览',
          );
        }
        final int total = preview.itemCount > 0
            ? preview.itemCount
            : (limit > 0 ? limit : batch.total);
        final AiTaggingPlan plan = AiTaggingPlan(
          planRef: preview.planId,
          operationId: '',
          batchId: batchId,
          total: total,
          summary: preparation.summary.trim().isNotEmpty
              ? preparation.summary
              : preview.summary,
          requiresApproval: true,
        );
        prepared = PreparedTaggingPlan(
          plan: plan,
          reviewRef: preview.reviewRef,
          limit: limit,
          mode: mode,
        );
      } else {
        final TaggingOperation? operation = preparation.operation;
        if (operation == null || operation.operationId.isEmpty) {
          throw const BridgeFailure(
            code: TeaErrorCodes.invalidResponse,
            message: 'aiPrepareBatch 缺少可启动的打标操作',
          );
        }
        final AiTaggingPlan plan = AiTaggingPlan(
          planRef: operation.operationId,
          operationId: operation.operationId,
          batchId: operation.batchId > 0 ? operation.batchId : batchId,
          // The first-N denominator is established by the first progress
          // event for pre-approved operations (no preview item count).
          total: 0,
          summary: preparation.summary,
          requiresApproval: false,
        );
        prepared = PreparedTaggingPlan(
          plan: plan,
          stepId: operation.stepId,
          approved: true,
          limit: limit,
          mode: mode,
        );
      }
      if (_disposed) return null;
      _update(
        (AiTaggingState current) => current.copyWith(
          preparing: false,
          preparedPlan: prepared,
          selectedBatchId: prepared.plan.batchId,
          phase: current.phase == AiTaggingPhase.error
              ? AiTaggingPhase.idle
              : current.phase,
          processed: 0,
          total: prepared.plan.total,
          currentAssetId: null,
          runBatchId: null,
          errorCode: null,
          errorMessage: null,
        ),
      );
      return prepared.plan;
    } catch (error) {
      if (_disposed) return null;
      _update((AiTaggingState current) => current.copyWith(preparing: false));
      _failFromError(error);
      return null;
    }
  }

  @override
  Future<void> approve(String planRef) async {
    final PreparedTaggingPlan? prepared = state.preparedPlan;
    if (prepared == null || prepared.plan.planRef != planRef) {
      _fail(TeaErrorCodes.planChanged);
      return;
    }
    if (!prepared.plan.requiresApproval) return;
    if (prepared.approved && prepared.plan.operationId.isNotEmpty) return;
    if (state.approving) return;
    if (state.isRunning) {
      _fail(TeaErrorCodes.conflict);
      return;
    }
    _update(
      (AiTaggingState current) => _clearErrorFields(
        current,
      ).copyWith(approving: true),
    );
    try {
      final String reviewStatus = await _gateway.approvePlan(
        planRef: prepared.plan.planRef,
        reviewRef: prepared.reviewRef,
      );
      if (reviewStatus != 'approved') {
        throw BridgeFailure(
          code: TeaErrorCodes.planChanged,
          message: '计划审批未通过：$reviewStatus',
        );
      }
      final TaggingOperation operation = await _gateway.submitTaggingPlan(
        planRef: prepared.plan.planRef,
        idempotencyKey: 'tagging_submit_${prepared.plan.planRef}',
      );
      if (_disposed) return;
      final AiTaggingPlan updatedPlan = AiTaggingPlan(
        planRef: prepared.plan.planRef,
        operationId: operation.operationId,
        batchId: operation.batchId > 0
            ? operation.batchId
            : prepared.plan.batchId,
        total: prepared.plan.total,
        summary: prepared.plan.summary,
        requiresApproval: prepared.plan.requiresApproval,
      );
      _update(
        (AiTaggingState current) => current.copyWith(
          approving: false,
          preparedPlan: prepared.copyWith(
            plan: updatedPlan,
            stepId: operation.stepId,
            approved: true,
          ),
          errorCode: null,
          errorMessage: null,
        ),
      );
    } catch (error) {
      if (_disposed) return;
      _update((AiTaggingState current) => current.copyWith(approving: false));
      _failFromError(error);
    }
  }

  @override
  Future<void> start(String planRef) async {
    final PreparedTaggingPlan? prepared = state.preparedPlan;
    if (prepared == null || prepared.plan.planRef != planRef) {
      _fail(TeaErrorCodes.planChanged);
      return;
    }
    if (prepared.needsApproval) {
      _fail('APPROVAL_REQUIRED');
      return;
    }
    if (prepared.plan.operationId.isEmpty || prepared.stepId.isEmpty) {
      _fail(TeaErrorCodes.planChanged);
      return;
    }
    if (state.isRunning || _startInFlight) {
      _fail(TeaErrorCodes.conflict);
      return;
    }
    final AiTaggingPlan plan = prepared.plan;
    final int? batchId = state.selectedBatchId;
    if (batchId != null && batchId != plan.batchId) {
      _fail(TeaErrorCodes.planChanged);
      return;
    }
    final AiTaggingBatch? batch = _findBatch(state.batches, plan.batchId);
    final int cumulativeTotal = batch != null && batch.total > 0
        ? batch.total
        : (plan.total > 0 ? plan.total : state.cumulativeTotal);
    final int cumulativeBase = state.cumulativeProcessed;
    _startInFlight = true;
    _cancelRequested = false;
    _update(
      (AiTaggingState current) => _clearErrorFields(current).copyWith(
        starting: true,
        cancelling: false,
        phase: AiTaggingPhase.starting,
        processed: 0,
        total: plan.total,
        currentAssetId: null,
        runBatchId: plan.batchId,
        selectedBatchId: plan.batchId,
        cumulativeBase: cumulativeBase,
        cumulativeTotal: cumulativeTotal,
        cumulativeProcessed: cumulativeBase,
        batches: <AiTaggingBatch>[
          for (final AiTaggingBatch existing in current.batches)
            if (existing.id == plan.batchId)
              existing.copyWith(status: 'processing')
            else
              existing,
        ],
      ),
    );
    try {
      final AiTaggingBatch finished = await _gateway.startTagging(
        operationId: plan.operationId,
        stepId: prepared.stepId,
      );
      _startInFlight = false;
      if (_disposed) return;
      final int runTotal = state.total > 0 ? state.total : finished.total;
      final int delta = _clampProgress(
        finished.processed - cumulativeBase,
        runTotal,
      );
      final int nextRunProcessed = state.processed > delta
          ? state.processed
          : delta;
      final int nextCumulativeTotal = finished.total > 0
          ? finished.total
          : state.cumulativeTotal;
      final int nextCumulativeProcessed = finished.total > 0
          ? _clampProgress(finished.processed, finished.total)
          : (cumulativeBase + nextRunProcessed).clamp(
              0,
              nextCumulativeTotal > 0
                  ? nextCumulativeTotal
                  : cumulativeBase + nextRunProcessed,
            );
      final bool cancelled =
          finished.isCancelled || _cancelRequested;
      _cancelRequested = false;
      _update(
        (AiTaggingState current) => current.copyWith(
          starting: false,
          cancelling: false,
          phase: cancelled ? AiTaggingPhase.idle : AiTaggingPhase.done,
          processed: runTotal > 0
              ? math.min(nextRunProcessed, runTotal)
              : nextRunProcessed,
          total: runTotal,
          currentAssetId: null,
          runBatchId: finished.id > 0 ? finished.id : plan.batchId,
          cumulativeProcessed: nextCumulativeProcessed,
          cumulativeTotal: nextCumulativeTotal,
          batches: <AiTaggingBatch>[
            for (final AiTaggingBatch existing in current.batches)
              if (existing.id == finished.id)
                finished
              else
                existing,
            if (finished.id > 0 && _findBatch(current.batches, finished.id) == null)
              finished,
          ],
          errorCode: null,
          errorMessage: null,
        ),
      );
      final int finishedBatchId = finished.id > 0 ? finished.id : plan.batchId;
      try {
        final List<AiSuggestion> suggestions = await _gateway
            .listSuggestions(finishedBatchId);
        if (_disposed) return;
        _update(
          (AiTaggingState current) => current.copyWith(
            suggestions: suggestions,
            suggestionItems: const <int, List<AiSuggestionItem>>{},
          ),
        );
      } catch (_) {
        // Suggestions reload is best-effort after a completed run; a manual
        // refresh still reconciles them without flipping the run to error.
      }
    } catch (error) {
      _startInFlight = false;
      if (_disposed) return;
      final TeaAppError tea = _toError(error);
      final bool cancelledByUser =
          _cancelRequested && tea.code == TeaErrorCodes.cancelled;
      _cancelRequested = false;
      if (cancelledByUser) {
        _update(
          (AiTaggingState current) => _clearErrorFields(current).copyWith(
            starting: false,
            cancelling: false,
            phase: AiTaggingPhase.idle,
            currentAssetId: null,
          ),
        );
      } else {
        _update(
          (AiTaggingState current) => current.copyWith(
            starting: false,
            cancelling: false,
            phase: AiTaggingPhase.error,
            currentAssetId: null,
            errorCode: tea.code,
            errorMessage: describeAiTaggingErrorCode(tea.code, tea.message),
          ),
        );
      }
    }
  }

  @override
  Future<void> cancel() async {
    if (!state.isRunning || state.cancelling) return;
    final int? batchId = state.runBatchId ?? state.selectedBatchId;
    if (batchId == null) return;
    final AiTaggingPhase previousPhase = state.phase;
    _update(
      (AiTaggingState current) => _clearErrorFields(
        current,
      ).copyWith(cancelling: true, phase: AiTaggingPhase.cancelling),
    );
    try {
      await _gateway.cancelBatch(batchId);
      if (_disposed) return;
      _cancelRequested = true;
      _update(
        (AiTaggingState current) => current.copyWith(
          cancelling: false,
          phase: _startInFlight ? AiTaggingPhase.cancelling : AiTaggingPhase.idle,
          batches: <AiTaggingBatch>[
            for (final AiTaggingBatch batch in current.batches)
              if (batch.id == batchId)
                batch.copyWith(status: 'cancelled')
              else
                batch,
          ],
        ),
      );
    } catch (error) {
      if (_disposed) return;
      _cancelRequested = false;
      _update(
        (AiTaggingState current) => current.copyWith(
          cancelling: false,
          phase: _startInFlight ? previousPhase : AiTaggingPhase.idle,
        ),
      );
      _failFromError(error);
    }
  }

  // ---- Facets & service binding --------------------------------------------

  Future<void> toggleFacet(String key, bool active) async {
    if (state.busyFacets.contains(key)) return;
    final TagFacet? facet = _findFacet(state.facets, key);
    if (facet == null) {
      _fail(TeaErrorCodes.notFound);
      return;
    }
    _update(
      (AiTaggingState current) => _clearErrorFields(current).copyWith(
        busyFacets: <String>{...current.busyFacets, key},
      ),
    );
    try {
      await _gateway.setFacetActive(key, active);
      if (_disposed) return;
      _update(
        (AiTaggingState current) => current.copyWith(
          busyFacets: <String>{...current.busyFacets}..remove(key),
          facets: <TagFacet>[
            for (final TagFacet item in current.facets)
              if (item.key == key)
                item.copyWith(status: active ? 'active' : 'inactive')
              else
                item,
          ],
        ),
      );
    } catch (error) {
      if (_disposed) return;
      _update(
        (AiTaggingState current) => current.copyWith(
          busyFacets: <String>{...current.busyFacets}..remove(key),
        ),
      );
      _failFromError(error);
    }
  }

  Future<void> switchTaggingConnection(String connectionId) async {
    if (state.isRunning) {
      _fail(TeaErrorCodes.conflict);
      return;
    }
    if (state.switchingConnection) return;
    final String normalized = connectionId.trim();
    final String? nextBinding = normalized.isEmpty ? null : normalized;
    _update(
      (AiTaggingState current) => _clearErrorFields(
        current,
      ).copyWith(switchingConnection: true),
    );
    try {
      await _gateway.setUsageBinding('tagging', nextBinding);
      if (_disposed) return;
      _update(
        (AiTaggingState current) => current.copyWith(
          switchingConnection: false,
          bindings: current.bindings.copyWith(tagging: nextBinding),
          preparedPlan: null,
          phase: current.phase == AiTaggingPhase.error
              ? AiTaggingPhase.idle
              : current.phase,
          processed: 0,
          total: 0,
        ),
      );
    } catch (error) {
      if (_disposed) return;
      _update(
        (AiTaggingState current) => current.copyWith(switchingConnection: false),
      );
      _failFromError(error);
    }
  }

  // ---- Suggestion review ---------------------------------------------------

  AiTaggingState _replaceSuggestion(
    AiTaggingState current,
    AiSuggestion next, {
    bool bumpConfirmed = false,
  }) {
    return current.copyWith(
      suggestions: <AiSuggestion>[
        for (final AiSuggestion item in current.suggestions)
          if (item.id == next.id) next else item,
      ],
      batches: bumpConfirmed
          ? <AiTaggingBatch>[
              for (final AiTaggingBatch batch in current.batches)
                if (batch.id == next.batchId)
                  batch.copyWith(
                    confirmed: math.min(
                      batch.total > 0 ? batch.total : batch.confirmed + 1,
                      batch.confirmed + 1,
                    ),
                  )
                else
                  batch,
            ]
          : current.batches,
    );
  }

  @override
  Future<void> confirmSuggestion(int suggestionId) async {
    final AiSuggestion? suggestion = _findSuggestion(
      state.suggestions,
      suggestionId,
    );
    if (suggestion == null) {
      _fail(TeaErrorCodes.notFound);
      return;
    }
    if (!suggestion.isPending) {
      _fail(TeaErrorCodes.conflict);
      return;
    }
    if (state.busySuggestions.contains(suggestionId)) return;
    final String trimmedDescription = suggestion.suggestedDescription.trim();
    final String? description = trimmedDescription.isEmpty
        ? null
        : trimmedDescription;
    _update(
      (AiTaggingState current) => _clearErrorFields(current).copyWith(
        busySuggestions: <int>{...current.busySuggestions, suggestionId},
      ),
    );
    try {
      await _gateway.confirmSuggestion(
        id: suggestionId,
        tags: suggestion.suggestedTags,
        description: description,
      );
      if (_disposed) return;
      final AiSuggestion next = suggestion.copyWith(
        status: 'confirmed',
        confirmedTags: suggestion.suggestedTags,
        confirmedDescription: description,
      );
      _update(
        (AiTaggingState current) => _replaceSuggestion(
          current.copyWith(
            busySuggestions: <int>{...current.busySuggestions}
              ..remove(suggestionId),
          ),
          next,
          bumpConfirmed: true,
        ),
      );
    } catch (error) {
      if (_disposed) return;
      _update(
        (AiTaggingState current) => current.copyWith(
          busySuggestions: <int>{...current.busySuggestions}
            ..remove(suggestionId),
        ),
      );
      _failFromError(error);
    }
  }

  /// Edits a pending suggestion's tags/description and confirms it in one
  /// backend call. Returns true only when the gateway accepted the change.
  Future<bool> editAndConfirmSuggestion({
    required int suggestionId,
    required CategorizedTags tags,
    required String description,
  }) async {
    final AiSuggestion? suggestion = _findSuggestion(
      state.suggestions,
      suggestionId,
    );
    if (suggestion == null) {
      _fail(TeaErrorCodes.notFound);
      return false;
    }
    if (!suggestion.isPending) {
      _fail(TeaErrorCodes.conflict);
      return false;
    }
    if (state.busySuggestions.contains(suggestionId)) return false;
    final String trimmedDescription = description.trim();
    if (tags.isEmpty && trimmedDescription.isEmpty) {
      _fail(TeaErrorCodes.invalidArg);
      return false;
    }
    final String? descriptionParam = trimmedDescription.isEmpty
        ? null
        : trimmedDescription;
    _update(
      (AiTaggingState current) => _clearErrorFields(current).copyWith(
        busySuggestions: <int>{...current.busySuggestions, suggestionId},
      ),
    );
    try {
      await _gateway.confirmSuggestion(
        id: suggestionId,
        tags: tags,
        description: descriptionParam,
      );
      if (_disposed) return false;
      final String nextStatus = aiTagsEqual(tags, suggestion.suggestedTags)
          ? 'confirmed'
          : 'modified';
      final AiSuggestion next = suggestion.copyWith(
        status: nextStatus,
        confirmedTags: tags,
        confirmedDescription: descriptionParam,
      );
      _update(
        (AiTaggingState current) => _replaceSuggestion(
          current.copyWith(
            busySuggestions: <int>{...current.busySuggestions}
              ..remove(suggestionId),
          ),
          next,
          bumpConfirmed: true,
        ),
      );
      return true;
    } catch (error) {
      if (_disposed) return false;
      _update(
        (AiTaggingState current) => current.copyWith(
          busySuggestions: <int>{...current.busySuggestions}
            ..remove(suggestionId),
        ),
      );
      _failFromError(error);
      return false;
    }
  }

  @override
  Future<void> rejectSuggestion(int suggestionId) async {
    final AiSuggestion? suggestion = _findSuggestion(
      state.suggestions,
      suggestionId,
    );
    if (suggestion == null) {
      _fail(TeaErrorCodes.notFound);
      return;
    }
    if (!suggestion.isPending) {
      _fail(TeaErrorCodes.conflict);
      return;
    }
    if (state.busySuggestions.contains(suggestionId)) return;
    _update(
      (AiTaggingState current) => _clearErrorFields(current).copyWith(
        busySuggestions: <int>{...current.busySuggestions, suggestionId},
      ),
    );
    try {
      await _gateway.rejectSuggestion(suggestionId);
      if (_disposed) return;
      // Reject never deletes the AI suggestion payload; it only flips status.
      final AiSuggestion next = suggestion.copyWith(status: 'rejected');
      _update(
        (AiTaggingState current) => _replaceSuggestion(
          current.copyWith(
            busySuggestions: <int>{...current.busySuggestions}
              ..remove(suggestionId),
          ),
          next,
        ),
      );
    } catch (error) {
      if (_disposed) return;
      _update(
        (AiTaggingState current) => current.copyWith(
          busySuggestions: <int>{...current.busySuggestions}
            ..remove(suggestionId),
        ),
      );
      _failFromError(error);
    }
  }

  Future<void> restoreSuggestion(int suggestionId) async {
    final AiSuggestion? suggestion = _findSuggestion(
      state.suggestions,
      suggestionId,
    );
    if (suggestion == null) {
      _fail(TeaErrorCodes.notFound);
      return;
    }
    if (!suggestion.isRejected) {
      _fail(TeaErrorCodes.conflict);
      return;
    }
    if (state.busySuggestions.contains(suggestionId)) return;
    _update(
      (AiTaggingState current) => _clearErrorFields(current).copyWith(
        busySuggestions: <int>{...current.busySuggestions, suggestionId},
      ),
    );
    try {
      await _gateway.restoreSuggestion(suggestionId);
      if (_disposed) return;
      // Restore returns to pending; it never masquerades as confirmed.
      final AiSuggestion next = suggestion.copyWith(
        status: 'pending',
        clearLastError: true,
      );
      _update(
        (AiTaggingState current) => _replaceSuggestion(
          current.copyWith(
            busySuggestions: <int>{...current.busySuggestions}
              ..remove(suggestionId),
          ),
          next,
        ),
      );
    } catch (error) {
      if (_disposed) return;
      _update(
        (AiTaggingState current) => current.copyWith(
          busySuggestions: <int>{...current.busySuggestions}
            ..remove(suggestionId),
        ),
      );
      _failFromError(error);
    }
  }

  Future<void> confirmAll() async {
    final int? batchId = state.selectedBatchId;
    if (batchId == null) {
      _fail(TeaErrorCodes.invalidArg);
      return;
    }
    if (state.confirmAllBusy) return;
    if (state.awaitingConfirmationCount == 0) return;
    final Set<int> targetIds = <int>{
      for (final AiSuggestion item in state.suggestions)
        if (item.isPending && item.hasSuggestion) item.id,
    };
    _update(
      (AiTaggingState current) => _clearErrorFields(
        current,
      ).copyWith(confirmAllBusy: true),
    );
    try {
      await _gateway.confirmAll(batchId);
      if (_disposed) return;
      _update((AiTaggingState current) {
        final List<AiSuggestion> nextSuggestions = <AiSuggestion>[
          for (final AiSuggestion item in current.suggestions)
            if (targetIds.contains(item.id) && item.isPending)
              item.copyWith(
                status: 'confirmed',
                confirmedTags: item.suggestedTags,
                confirmedDescription:
                    item.suggestedDescription.trim().isEmpty
                    ? null
                    : item.suggestedDescription.trim(),
              )
            else
              item,
        ];
        final int confirmedDelta = targetIds.length;
        return current.copyWith(
          confirmAllBusy: false,
          suggestions: nextSuggestions,
          batches: <AiTaggingBatch>[
            for (final AiTaggingBatch batch in current.batches)
              if (batch.id == batchId)
                batch.copyWith(
                  confirmed: math.min(
                    batch.total > 0
                        ? batch.total
                        : batch.confirmed + confirmedDelta,
                    batch.confirmed + confirmedDelta,
                  ),
                )
              else
                batch,
          ],
        );
      });
    } catch (error) {
      if (_disposed) return;
      final TeaAppError tea = _toError(error);
      final String failureMessage = describeAiTaggingErrorCode(
        tea.code,
        tea.message,
      );
      _update(
        (AiTaggingState current) => current.copyWith(
          confirmAllBusy: false,
          errorCode: tea.code,
          errorMessage: failureMessage,
        ),
      );
      // confirmAll commits page-by-page on the backend, so a cross-page failure
      // may have already confirmed earlier suggestions. Reload the batch and
      // suggestions to surface the committed subset while keeping the failure
      // banner visible (never pretend the whole operation succeeded).
      try {
        final List<AiTaggingBatch> batches = await _gateway.listBatches();
        if (_disposed) return;
        final int? selected = _reconcileSelected(batches, batchId);
        final List<AiSuggestion> suggestions = selected == null
            ? const <AiSuggestion>[]
            : await _gateway.listSuggestions(selected);
        if (_disposed) return;
        final AiTaggingBatch? selectedBatch = _findBatch(batches, selected);
        _update((AiTaggingState current) {
          final bool running = current.isRunning;
          return current.copyWith(
            batches: batches,
            selectedBatchId: selected,
            suggestions: suggestions,
            suggestionItems: const <int, List<AiSuggestionItem>>{},
            cumulativeTotal: running
                ? current.cumulativeTotal
                : (selectedBatch?.total ?? 0),
            cumulativeProcessed: running
                ? current.cumulativeProcessed
                : _clampProgress(
                    selectedBatch?.processed ?? 0,
                    selectedBatch?.total ?? 0,
                  ),
            errorCode: tea.code,
            errorMessage: failureMessage,
          );
        });
      } catch (_) {
        if (_disposed) return;
        _update(
          (AiTaggingState current) => current.copyWith(
            errorCode: tea.code,
            errorMessage: '$failureMessage（批次状态回载失败，请手动刷新核对。）',
          ),
        );
      }
    }
  }

  Future<void> loadSuggestionItems(int suggestionId) async {
    if (state.loadingItems.contains(suggestionId)) return;
    _update(
      (AiTaggingState current) => current.copyWith(
        loadingItems: <int>{...current.loadingItems, suggestionId},
      ),
    );
    try {
      final List<AiSuggestionItem> items = await _gateway.listSuggestionItems(
        suggestionId,
      );
      if (_disposed) return;
      _update(
        (AiTaggingState current) => current.copyWith(
          loadingItems: <int>{...current.loadingItems}..remove(suggestionId),
          suggestionItems: <int, List<AiSuggestionItem>>{
            ...current.suggestionItems,
            suggestionId: List<AiSuggestionItem>.unmodifiable(items),
          },
        ),
      );
    } catch (error) {
      if (_disposed) return;
      _update(
        (AiTaggingState current) => current.copyWith(
          loadingItems: <int>{...current.loadingItems}..remove(suggestionId),
        ),
      );
      _failFromError(error);
    }
  }

  Future<bool> decideSuggestionItem({
    required int suggestionId,
    required int itemId,
    required String decision,
    int? replacementTagId,
    String? replacementName,
    String? reason,
  }) async {
    if (decision != 'accepted' &&
        decision != 'modified' &&
        decision != 'rejected') {
      _fail(TeaErrorCodes.invalidArg);
      return false;
    }
    if (_decidingItems.contains(itemId)) return false;
    _decidingItems.add(itemId);
    _update((AiTaggingState current) => _clearErrorFields(current));
    try {
      await _gateway.decideSuggestionItem(
        itemId: itemId,
        decision: decision,
        replacementTagId: replacementTagId,
        replacementName: replacementName,
        reason: reason,
      );
      _decidingItems.remove(itemId);
      if (_disposed) return false;
      _update((AiTaggingState current) {
        final List<AiSuggestionItem>? items =
            current.suggestionItems[suggestionId];
        if (items == null) return current;
        final List<AiSuggestionItem> updated = <AiSuggestionItem>[
          for (final AiSuggestionItem item in items)
            if (item.id == itemId)
              item.copyWith(
                decision: decision,
                decisionReason: reason ??
                    (decision == 'rejected' ? '用户拒绝' : null),
              )
            else
              item,
        ];
        return current.copyWith(
          suggestionItems: <int, List<AiSuggestionItem>>{
            ...current.suggestionItems,
            suggestionId: List<AiSuggestionItem>.unmodifiable(updated),
          },
        );
      });
      return true;
    } catch (error) {
      _decidingItems.remove(itemId);
      if (_disposed) return false;
      _failFromError(error);
      return false;
    }
  }
}

/// Re-exported for widgets/consumers that only import the notifier file.
AiConnection? connectionForBinding(
  List<AiConnection> connections,
  String? id,
) => _findConnection(connections, id);
