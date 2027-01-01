import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart';

enum GlobalTaskKind {
  import,
  export,
  aiTagging,
  dedup,
  mediaRefill,
  superSearch,
  ollamaPull,
  ollamaInstall,
  other,
}

enum GlobalTaskStatus { running, succeeded, failed, cancelled }

@immutable
class GlobalTask {
  const GlobalTask({
    required this.id,
    required this.kind,
    required this.status,
    this.title,
    this.progress,
    this.message,
    this.updatedAt = 0,
    this.meta = const <String, Object?>{},
  });

  final String id;
  final GlobalTaskKind kind;
  final GlobalTaskStatus status;
  final String? title;

  /// Normalized progress in `[0, 1]` when the backend reports a denominator.
  final double? progress;
  final String? message;

  /// Milliseconds since epoch of the last update (0 for locally seeded tasks).
  final int updatedAt;
  final Map<String, Object?> meta;

  bool get isActive => status == GlobalTaskStatus.running;

  GlobalTask copyWith({
    GlobalTaskKind? kind,
    GlobalTaskStatus? status,
    String? title,
    double? progress,
    bool clearProgress = false,
    String? message,
    int? updatedAt,
    Map<String, Object?>? meta,
  }) {
    return GlobalTask(
      id: id,
      kind: kind ?? this.kind,
      status: status ?? this.status,
      title: title ?? this.title,
      progress: clearProgress ? null : (progress ?? this.progress),
      message: message ?? this.message,
      updatedAt: updatedAt ?? this.updatedAt,
      meta: meta ?? this.meta,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is GlobalTask &&
        other.id == id &&
        other.kind == kind &&
        other.status == status &&
        other.title == title &&
        other.progress == progress &&
        other.message == message &&
        other.updatedAt == updatedAt;
  }

  @override
  int get hashCode =>
      Object.hash(id, kind, status, title, progress, message, updatedAt);
}

@immutable
class GlobalTasksState {
  const GlobalTasksState({this.tasks = const <GlobalTask>[]});

  final List<GlobalTask> tasks;

  List<GlobalTask> get activeTasks =>
      tasks.where((GlobalTask task) => task.isActive).toList(growable: false);

  int get activeCount => tasks.where((GlobalTask task) => task.isActive).length;

  GlobalTask? byId(String id) {
    for (final GlobalTask task in tasks) {
      if (task.id == id) return task;
    }
    return null;
  }

  GlobalTask? get primaryActiveTask {
    final List<GlobalTask> active = activeTasks;
    return active.isEmpty ? null : active.first;
  }

  @override
  bool operator ==(Object other) {
    return other is GlobalTasksState &&
        listEquals(tasks, other.tasks);
  }

  @override
  int get hashCode => Object.hashAll(tasks);
}

bool listEquals(List<GlobalTask> a, List<GlobalTask> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Global task state skeleton for the top bar / global progress indicators.
///
/// Tasks can be driven manually ([begin]/[update]/[complete]/[fail]/[cancel])
/// and are also updated automatically from progress events on the EventBus
/// (`import://progress`, `export://progress`, `ai://progress`,
/// `dedup://progress`, `media_refill://progress`, `super-search://progress`,
/// `ollama://pull-progress`, `ollama://install-progress`). Malformed payloads
/// are ignored without affecting existing tasks.
class GlobalTasksNotifier extends Notifier<GlobalTasksState> {
  StreamSubscription<BridgeEvent>? _subscription;

  @override
  GlobalTasksState build() {
    final EventBus bus = ref.watch(eventBusProvider);
    unawaited(_subscription?.cancel());
    _subscription = bus.events.listen(_onEvent);
    ref.onDispose(() {
      unawaited(_subscription?.cancel());
      _subscription = null;
    });
    return const GlobalTasksState();
  }

  void begin({
    required String id,
    required GlobalTaskKind kind,
    String? title,
    String? message,
    double? progress,
    Map<String, Object?> meta = const <String, Object?>{},
  }) {
    _upsert(
      GlobalTask(
        id: id,
        kind: kind,
        status: GlobalTaskStatus.running,
        title: title,
        message: message,
        progress: _clampProgress(progress),
        updatedAt: _nowMs(),
        meta: Map<String, Object?>.unmodifiable(meta),
      ),
    );
  }

  void update({
    required String id,
    double? progress,
    bool clearProgress = false,
    String? message,
    GlobalTaskStatus? status,
    Map<String, Object?>? meta,
  }) {
    final GlobalTask? existing = state.byId(id);
    if (existing == null) return;
    _upsert(
      existing.copyWith(
        progress: _clampProgress(progress),
        clearProgress: clearProgress,
        message: message,
        status: status,
        updatedAt: _nowMs(),
        meta: meta == null ? null : Map<String, Object?>.unmodifiable(meta),
      ),
    );
  }

  void complete(String id, {String? message}) {
    update(
      id: id,
      status: GlobalTaskStatus.succeeded,
      progress: 1,
      message: message,
    );
  }

  void fail(String id, {String? message}) {
    update(id: id, status: GlobalTaskStatus.failed, message: message);
  }

  void cancelTask(String id, {String? message}) {
    update(id: id, status: GlobalTaskStatus.cancelled, message: message);
  }

  void remove(String id) {
    state = GlobalTasksState(
      tasks: state.tasks
          .where((GlobalTask task) => task.id != id)
          .toList(growable: false),
    );
  }

  void clearCompleted() {
    state = GlobalTasksState(
      tasks: state.tasks
          .where((GlobalTask task) => task.isActive)
          .toList(growable: false),
    );
  }

  void clearAll() {
    state = const GlobalTasksState();
  }

  void _upsert(GlobalTask task) {
    final List<GlobalTask> next = <GlobalTask>[];
    var replaced = false;
    for (final GlobalTask existing in state.tasks) {
      if (existing.id == task.id) {
        next.add(task);
        replaced = true;
      } else {
        next.add(existing);
      }
    }
    if (!replaced) next.add(task);
    state = GlobalTasksState(tasks: List<GlobalTask>.unmodifiable(next));
  }

  void _onEvent(BridgeEvent event) {
    final Map<String, Object?>? payload = _decodePayload(event.payload);
    if (payload == null) return;
    switch (event.channel) {
      case EventChannels.importProgress:
        _applyImport(payload);
      case EventChannels.exportProgress:
        _applyExport(payload);
      case EventChannels.aiProgress:
        _applyAi(payload);
      case EventChannels.dedupProgress:
        _applySimple(
          id: 'dedup',
          kind: GlobalTaskKind.dedup,
          payload: payload,
          progress: null,
        );
      case EventChannels.mediaRefillProgress:
        _applySimple(
          id: 'media_refill',
          kind: GlobalTaskKind.mediaRefill,
          payload: payload,
          progress: _ratioFrom(payload),
        );
      case EventChannels.superSearchProgress:
        _applySuperSearch(payload);
      case EventChannels.ollamaPullProgress:
        _applyOllamaPull(payload);
      case EventChannels.ollamaInstallProgress:
        _applyOllamaInstall(payload);
      default:
        // palette/agent-host/install-log are not global progress tasks.
        break;
    }
  }

  void _applyImport(Map<String, Object?> payload) {
    final String taskId =
        _asString(payload['taskId']) ??
        _asString(payload['operationId']) ??
        'import';
    final String? phase = _asString(payload['phase']);
    final num? failed = _asNumber(payload['failed']);
    final double? progress = _ratio(payload['phaseCurrent'], payload['phaseTotal']);
    final GlobalTaskStatus status;
    if (phase == 'done') {
      status = (failed != null && failed > 0)
          ? GlobalTaskStatus.failed
          : GlobalTaskStatus.succeeded;
    } else if (phase == 'failed' || phase == 'error') {
      status = GlobalTaskStatus.failed;
    } else if (phase == 'cancelled') {
      status = GlobalTaskStatus.cancelled;
    } else {
      status = GlobalTaskStatus.running;
    }
    _upsert(
      GlobalTask(
        id: 'import:$taskId',
        kind: GlobalTaskKind.import,
        status: status,
        progress: status == GlobalTaskStatus.succeeded ? 1 : progress,
        message: _asString(payload['message']) ?? phase,
        updatedAt: _nowMs(),
        meta: Map<String, Object?>.unmodifiable(payload),
      ),
    );
  }

  void _applyExport(Map<String, Object?> payload) {
    final Object? rawId = payload['taskId'];
    final String taskId = rawId == null ? 'export' : 'export:$rawId';
    final num? done = _asNumber(payload['done']);
    final num? total = _asNumber(payload['total']);
    final double? progress = _ratio(done, total);
    final bool finished =
        done != null && total != null && total > 0 && done >= total;
    _upsert(
      GlobalTask(
        id: taskId,
        kind: GlobalTaskKind.export,
        status: finished ? GlobalTaskStatus.succeeded : GlobalTaskStatus.running,
        progress: finished ? 1 : progress,
        updatedAt: _nowMs(),
        meta: Map<String, Object?>.unmodifiable(payload),
      ),
    );
  }

  void _applyAi(Map<String, Object?> payload) {
    final Object? batchId = payload['batchId'];
    final String taskId = batchId == null ? 'ai' : 'ai:$batchId';
    final num? processed = _asNumber(payload['processed']);
    final num? total = _asNumber(payload['total']);
    final double? progress = _ratio(processed, total);
    final bool finished =
        processed != null && total != null && total > 0 && processed >= total;
    _upsert(
      GlobalTask(
        id: taskId,
        kind: GlobalTaskKind.aiTagging,
        status: finished ? GlobalTaskStatus.succeeded : GlobalTaskStatus.running,
        progress: finished ? 1 : progress,
        updatedAt: _nowMs(),
        meta: Map<String, Object?>.unmodifiable(payload),
      ),
    );
  }

  void _applySimple({
    required String id,
    required GlobalTaskKind kind,
    required Map<String, Object?> payload,
    required double? progress,
  }) {
    _upsert(
      GlobalTask(
        id: id,
        kind: kind,
        status: GlobalTaskStatus.running,
        progress: progress,
        updatedAt: _nowMs(),
        meta: Map<String, Object?>.unmodifiable(payload),
      ),
    );
  }

  void _applySuperSearch(Map<String, Object?> payload) {
    final String requestId = _asString(payload['requestId']) ?? 'current';
    final String? phase = _asString(payload['phase']);
    final String? errorCode = _asString(payload['errorCode']);
    final GlobalTaskStatus status;
    if (errorCode != null) {
      status = GlobalTaskStatus.failed;
    } else if (phase == 'done' || phase == 'finished' || phase == 'complete') {
      status = GlobalTaskStatus.succeeded;
    } else {
      status = GlobalTaskStatus.running;
    }
    _upsert(
      GlobalTask(
        id: 'super-search:$requestId',
        kind: GlobalTaskKind.superSearch,
        status: status,
        message: phase,
        updatedAt: _nowMs(),
        meta: Map<String, Object?>.unmodifiable(payload),
      ),
    );
  }

  void _applyOllamaPull(Map<String, Object?> payload) {
    final String model = _asString(payload['model']) ?? 'model';
    final bool done = payload['done'] == true;
    final String? error = _asString(payload['error']);
    final num? completed = _asNumber(payload['completed']);
    final num? total = _asNumber(payload['total']);
    final GlobalTaskStatus status;
    if (done) {
      status = error != null ? GlobalTaskStatus.failed : GlobalTaskStatus.succeeded;
    } else if (error != null) {
      status = GlobalTaskStatus.failed;
    } else {
      status = GlobalTaskStatus.running;
    }
    _upsert(
      GlobalTask(
        id: 'ollama-pull:$model',
        kind: GlobalTaskKind.ollamaPull,
        status: status,
        title: model,
        progress: status == GlobalTaskStatus.succeeded ? 1 : _ratio(completed, total),
        message: error ?? _asString(payload['status']),
        updatedAt: _nowMs(),
        meta: Map<String, Object?>.unmodifiable(payload),
      ),
    );
  }

  void _applyOllamaInstall(Map<String, Object?> payload) {
    final String? phase = _asString(payload['phase']);
    final double? progress = _ratio(
      payload['downloaded'],
      payload['total'],
    );
    _upsert(
      GlobalTask(
        id: 'ollama-install',
        kind: GlobalTaskKind.ollamaInstall,
        status: phase == 'failed'
            ? GlobalTaskStatus.failed
            : GlobalTaskStatus.running,
        progress: progress,
        message: phase,
        updatedAt: _nowMs(),
        meta: Map<String, Object?>.unmodifiable(payload),
      ),
    );
  }

  Map<String, Object?>? _decodePayload(String payload) {
    if (payload.trim().isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(payload);
      if (decoded is Map) {
        return <String, Object?>{
          for (final MapEntry<Object?, Object?> entry in decoded.entries)
            if (entry.key is String) entry.key as String: entry.value,
        };
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static double? _ratio(Object? numerator, Object? denominator) {
    final num? n = _asNumber(numerator);
    final num? d = _asNumber(denominator);
    if (n == null || d == null || d <= 0) return null;
    return _clampProgress(n / d);
  }

  static double? _ratioFrom(Map<String, Object?> payload) {
    return _ratio(payload['done'], payload['total']) ??
        _ratio(payload['processed'], payload['total']) ??
        _ratio(payload['current'], payload['total']) ??
        _ratio(payload['phaseCurrent'], payload['phaseTotal']) ??
        _ratio(payload['success'], payload['total']);
  }

  static double? _clampProgress(double? value) {
    if (value == null || !value.isFinite) return null;
    if (value < 0) return 0;
    if (value > 1) return 1;
    return value;
  }

  static String? _asString(Object? value) => value is String ? value : null;

  static num? _asNumber(Object? value) {
    if (value is num && value.isFinite) return value;
    return null;
  }

  static int _nowMs() => DateTime.now().millisecondsSinceEpoch;
}

final NotifierProvider<GlobalTasksNotifier, GlobalTasksState>
globalTasksProvider =
    NotifierProvider<GlobalTasksNotifier, GlobalTasksState>(
      GlobalTasksNotifier.new,
    );
