import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart' show immutable;

import '../plans/plan_card.dart' show workflowActionErrorText;
import 'workflow_gateway.dart';
import 'workflow_models.dart';

const Object _unset = Object();

/// One in-flight (or recently finished) workflow run, kept above the dialog so
/// closing the run view does not cancel the task or stop progress polling.
@immutable
class WorkflowRunSession {
  const WorkflowRunSession({
    required this.planId,
    this.workflowRef,
    this.version,
    this.workflowName,
    this.operationId,
    this.operationState = 'queued',
    this.canCancel = false,
    this.replayed = false,
    this.cancelRequested = false,
    this.cancelling = false,
    this.cancelError,
    this.liveError,
    this.report,
  });

  final String planId;
  final String? workflowRef;
  final int? version;
  final String? workflowName;
  final String? operationId;
  final String? operationState;
  final bool canCancel;

  /// Backend reported an idempotent replay (same plan, no new task).
  final bool replayed;
  final bool cancelRequested;
  final bool cancelling;
  final String? cancelError;

  /// A single poll failure does not change the conclusion; the previous
  /// report/state is kept and the reason is shown next to it.
  final String? liveError;
  final WorkflowRunReport? report;

  String get effectiveState => report?.operationState ?? operationState ?? 'queued';

  bool get isFinished => workflowRunIsFinished(effectiveState);

  bool get isRunning => !isFinished;

  WorkflowRunSession copyWith({
    String? workflowRef,
    int? version,
    String? workflowName,
    String? operationId,
    String? operationState,
    bool? canCancel,
    bool? replayed,
    bool? cancelRequested,
    bool? cancelling,
    Object? cancelError = _unset,
    Object? liveError = _unset,
    Object? report = _unset,
  }) {
    return WorkflowRunSession(
      planId: planId,
      workflowRef: workflowRef ?? this.workflowRef,
      version: version ?? this.version,
      workflowName: workflowName ?? this.workflowName,
      operationId: operationId ?? this.operationId,
      operationState: operationState ?? this.operationState,
      canCancel: canCancel ?? this.canCancel,
      replayed: replayed ?? this.replayed,
      cancelRequested: cancelRequested ?? this.cancelRequested,
      cancelling: cancelling ?? this.cancelling,
      cancelError: identical(cancelError, _unset)
          ? this.cancelError
          : cancelError as String?,
      liveError: identical(liveError, _unset)
          ? this.liveError
          : liveError as String?,
      report: identical(report, _unset)
          ? this.report
          : report as WorkflowRunReport?,
    );
  }
}

@immutable
class WorkflowRunState {
  const WorkflowRunState({
    this.sessions = const <String, WorkflowRunSession>{},
    this.lastPlanByWorkflow = const <String, String>{},
  });

  final Map<String, WorkflowRunSession> sessions;

  /// Last started plan per workflow; lets "查看上次运行" reopen the same plan.
  final Map<String, String> lastPlanByWorkflow;

  WorkflowRunSession? sessionOf(String planId) => sessions[planId];

  String? lastPlanOf(String workflowRef) => lastPlanByWorkflow[workflowRef];
}

/// Poll interval seam; tests override it with a short duration.
final Provider<Duration> workflowRunPollIntervalProvider =
    Provider<Duration>((Ref ref) => const Duration(milliseconds: 800));

final NotifierProvider<WorkflowRunController, WorkflowRunState>
workflowRunControllerProvider =
    NotifierProvider<WorkflowRunController, WorkflowRunState>(
      WorkflowRunController.new,
    );

/// Owns background polling and runtime cancellation for workflow runs.
///
/// The dialog only reads [WorkflowRunState] and calls these methods; closing
/// the dialog never calls [cancelRun], so the task keeps running in the
/// background and reopening the same plan reads the same operation/report.
class WorkflowRunController extends Notifier<WorkflowRunState> {
  final Map<String, Timer> _timers = <String, Timer>{};
  bool _disposed = false;

  @override
  WorkflowRunState build() {
    ref.onDispose(() {
      _disposed = true;
      for (final Timer timer in _timers.values) {
        timer.cancel();
      }
      _timers.clear();
    });
    return const WorkflowRunState();
  }

  bool _needsPolling(WorkflowRunSession session) {
    final WorkflowRunReport? report = session.report;
    if (report != null) return !report.isFinished;
    // Until the authoritative report is read once, keep trying even when the
    // start receipt already claimed a terminal state (report read can fail).
    return true;
  }

  void _cancelTimer(String planId) {
    _timers.remove(planId)?.cancel();
  }

  void _putSession(WorkflowRunSession session, {bool rememberWorkflow = false}) {
    final Map<String, String> last = <String, String>{
      ...state.lastPlanByWorkflow,
    };
    final String? workflowRef = session.workflowRef;
    if (rememberWorkflow && workflowRef != null && workflowRef.isNotEmpty) {
      last[workflowRef] = session.planId;
    }
    state = WorkflowRunState(
      sessions: <String, WorkflowRunSession>{
        ...state.sessions,
        session.planId: session,
      },
      lastPlanByWorkflow: last,
    );
  }

  void _updateSession(
    String planId,
    WorkflowRunSession Function(WorkflowRunSession current) update,
  ) {
    final WorkflowRunSession? current = state.sessions[planId];
    if (current == null) return;
    _putSession(update(current));
  }

  Future<void> _pollOnce(String planId) async {
    if (_disposed) return;
    final WorkflowRunSession? current = state.sessions[planId];
    if (current == null) return;
    try {
      final WorkflowRunReport report = await ref
          .read(workflowGatewayProvider)
          .workflowRunInstanceReport(planId);
      if (_disposed || state.sessions[planId] == null) return;
      _updateSession(
        planId,
        (WorkflowRunSession session) {
          // Reattached sessions start without an in-memory receipt; the
          // authoritative report is the first source of the operation id.
          // Backfill it (and the initial cancel capability) so a resumed,
          // still-running plan can actually be cancelled.
          final bool fillsOperation =
              session.operationId == null || session.operationId!.isEmpty;
          return session.copyWith(
            operationId: fillsOperation
                ? report.operationId
                : session.operationId,
            cancelError: fillsOperation ? null : session.cancelError,
            report: report,
            operationState: report.operationState,
            canCancel: report.isFinished
                ? false
                : (report.operationState == 'queued' ||
                      report.operationState == 'running' ||
                      session.canCancel),
            liveError: null,
          );
        },
      );
    } catch (error) {
      if (_disposed || state.sessions[planId] == null) return;
      _updateSession(
        planId,
        (WorkflowRunSession session) =>
            session.copyWith(liveError: workflowActionErrorText(error)),
      );
    }
  }

  void _schedulePollIfNeeded(String planId) {
    _cancelTimer(planId);
    if (_disposed) return;
    final WorkflowRunSession? session = state.sessions[planId];
    if (session == null || !_needsPolling(session)) return;
    final Duration interval = ref.read(workflowRunPollIntervalProvider);
    _timers[planId] = Timer(interval, () async {
      _timers.remove(planId);
      if (_disposed) return;
      await _pollOnce(planId);
      if (_disposed) return;
      _schedulePollIfNeeded(planId);
    });
  }

  /// Confirm & start (or idempotently re-confirm) [planId]. Throws on start
  /// failure so the dialog can show "执行失败：…" and stay out of the run view.
  Future<WorkflowRunSession> startRun({
    required String planId,
    String? workflowRef,
    int? version,
    String? workflowName,
  }) async {
    final WorkflowRunStart start = await ref
        .read(workflowGatewayProvider)
        .runWorkflowInstance(planId);
    if (_disposed) {
      return WorkflowRunSession(
        planId: planId,
        operationId: start.operationId,
        operationState: start.operationState,
        canCancel: start.canCancel,
        replayed: start.replayed,
      );
    }
    _cancelTimer(planId);
    final WorkflowRunSession session = WorkflowRunSession(
      planId: planId,
      workflowRef: workflowRef,
      version: version,
      workflowName: workflowName,
      operationId: start.operationId,
      operationState: start.operationState,
      canCancel: start.canCancel,
      replayed: start.replayed,
    );
    _putSession(session, rememberWorkflow: true);
    if (start.operationState == 'succeeded' ||
        start.operationState == 'partially_succeeded' ||
        start.operationState == 'failed' ||
        start.operationState == 'cancelled' ||
        start.operationState == 'outcome_unknown') {
      // Idempotent replay of a finished plan: read the real result right away.
      await _pollOnce(planId);
    }
    _schedulePollIfNeeded(planId);
    return state.sessions[planId] ?? session;
  }

  /// Re-attach to a plan run (dialog reopen / reconnect). Reads the same
  /// operation report; never replays writes.
  Future<WorkflowRunSession> ensureRun(
    String planId, {
    String? workflowRef,
    int? version,
    String? workflowName,
  }) async {
    WorkflowRunSession? session = state.sessions[planId];
    if (session == null) {
      session = WorkflowRunSession(
        planId: planId,
        workflowRef: workflowRef,
        version: version,
        workflowName: workflowName,
      );
      _putSession(session, rememberWorkflow: workflowRef != null);
    }
    await _pollOnce(planId);
    _schedulePollIfNeeded(planId);
    return state.sessions[planId] ?? session;
  }

  /// Request runtime cancellation while running; already-completed items stay
  /// untouched and the report decides the final state.
  Future<void> cancelRun(String planId) async {
    final WorkflowRunSession? session = state.sessions[planId];
    if (session == null || session.cancelling || session.cancelRequested) {
      return;
    }
    final String? operationId = session.operationId;
    if (operationId == null || operationId.isEmpty) {
      _updateSession(
        planId,
        (WorkflowRunSession current) => current.copyWith(
          cancelError: '任务尚未受理，暂时无法取消。',
        ),
      );
      return;
    }
    _updateSession(
      planId,
      (WorkflowRunSession current) =>
          current.copyWith(cancelling: true, cancelError: null),
    );
    try {
      await ref
          .read(workflowGatewayProvider)
          .cancelWorkflowInstance(operationId);
      if (_disposed) return;
      _updateSession(
        planId,
        (WorkflowRunSession current) =>
            current.copyWith(cancelling: false, cancelRequested: true),
      );
    } catch (error) {
      if (_disposed) return;
      _updateSession(
        planId,
        (WorkflowRunSession current) => current.copyWith(
          cancelling: false,
          cancelError: workflowActionErrorText(error),
        ),
      );
    }
  }

  /// Read the report once right now (used after reconnect).
  Future<void> refreshRun(String planId) async {
    await _pollOnce(planId);
    _schedulePollIfNeeded(planId);
  }
}
