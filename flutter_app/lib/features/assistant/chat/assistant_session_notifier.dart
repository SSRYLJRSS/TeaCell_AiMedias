import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart' show BridgeEvent;
import 'package:teacell_ai_media_manager/core/state/event_bus.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

import 'assistant_availability.dart';
import 'assistant_gateway.dart';
import 'assistant_models.dart';
import 'assistant_session_contract.dart';

const Object _unset = Object();

@immutable
class AssistantSessionState {
  const AssistantSessionState({
    this.host = const AgentHostView.idle(),
    this.runtimes = const <String, ConversationRuntime>{},
    this.hostSendInFlight,
    this.linkedPlans = const <String, List<String>>{},
    this.linkedOperations = const <String, List<String>>{},
    this.linkedSelections = const <String, List<String>>{},
    this.plans = const <String, PlanPreview>{},
    this.operations = const <String, OperationSnapshot>{},
    this.anomalies = const <AgentAnomaly>[],
    this.permissions = const <String, AgentPermission>{},
  });

  final AgentHostView host;
  final Map<String, ConversationRuntime> runtimes;

  /// 发送单飞门：在途时禁止任何会话再发（保留 ACK 对账对象身份）。
  final HostSendInFlight? hostSendInFlight;
  final Map<String, List<String>> linkedPlans;
  final Map<String, List<String>> linkedOperations;
  final Map<String, List<String>> linkedSelections;
  final Map<String, PlanPreview> plans;
  final Map<String, OperationSnapshot> operations;
  final List<AgentAnomaly> anomalies;

  /// 只存在内存里的权限档位；不写 settings/conversations，重启后回到默认档。
  final Map<String, AgentPermission> permissions;

  ConversationRuntime runtimeOf(String conversationRef) {
    return runtimes[conversationRef] ?? ConversationRuntime.empty;
  }

  AgentPermission permissionOf(String conversationRef) {
    return normalizeAgentPermission(permissions[conversationRef]);
  }

  bool get hostRunBusy => isHostRunBusy(runtimes, hostSendInFlight);

  List<String> linkedPlanIdsOf(String conversationRef) {
    return linkedPlans[conversationRef] ?? const <String>[];
  }

  List<String> linkedOperationIdsOf(String conversationRef) {
    return linkedOperations[conversationRef] ?? const <String>[];
  }

  List<String> linkedSelectionRefsOf(String conversationRef) {
    return linkedSelections[conversationRef] ?? const <String>[];
  }

  List<PlanPreview> plansForConversation(String conversationRef) {
    return <PlanPreview>[
      for (final String planId in linkedPlanIdsOf(conversationRef))
        if (plans[planId] != null) plans[planId]!,
    ];
  }

  List<OperationSnapshot> operationsForConversation(String conversationRef) {
    return <OperationSnapshot>[
      for (final String operationId in linkedOperationIdsOf(conversationRef))
        if (operations[operationId] != null) operations[operationId]!,
    ];
  }

  List<AgentAnomaly> anomaliesForConversation(String conversationRef) {
    return <AgentAnomaly>[
      for (final AgentAnomaly anomaly in anomalies)
        if (anomaly.conversationRef == conversationRef) anomaly,
    ];
  }

  AssistantSessionState copyWith({
    AgentHostView? host,
    Map<String, ConversationRuntime>? runtimes,
    Object? hostSendInFlight = _unset,
    Map<String, List<String>>? linkedPlans,
    Map<String, List<String>>? linkedOperations,
    Map<String, List<String>>? linkedSelections,
    Map<String, PlanPreview>? plans,
    Map<String, OperationSnapshot>? operations,
    List<AgentAnomaly>? anomalies,
    Map<String, AgentPermission>? permissions,
  }) {
    return AssistantSessionState(
      host: host ?? this.host,
      runtimes: runtimes ?? this.runtimes,
      hostSendInFlight: identical(hostSendInFlight, _unset)
          ? this.hostSendInFlight
          : hostSendInFlight as HostSendInFlight?,
      linkedPlans: linkedPlans ?? this.linkedPlans,
      linkedOperations: linkedOperations ?? this.linkedOperations,
      linkedSelections: linkedSelections ?? this.linkedSelections,
      plans: plans ?? this.plans,
      operations: operations ?? this.operations,
      anomalies: anomalies ?? this.anomalies,
      permissions: permissions ?? this.permissions,
    );
  }
}

/// 停止成功（或 run 已不存在）时释放本地投影，不依赖可能永远不来的 settled 帧。
ConversationRuntime releaseStoppedRun(
  ConversationRuntime runtime,
  String runId,
  String? error,
) {
  return runtime.copyWith(
    messages: <AgentMessage>[
      for (final AgentMessage item in runtime.messages)
        if (item.isAssistant && item.runId == runId)
          item.copyWith(status: AgentMessageStatus.aborted)
        else
          item,
    ],
    finishedRuns: <String, AgentMessageStatus>{
      ...runtime.finishedRuns,
      runId: AgentMessageStatus.aborted,
    },
    activeRunId: null,
    stoppingRunId: null,
    status: AgentRuntimeStatus.ready,
    error: error,
  );
}

class AssistantSessionNotifier extends Notifier<AssistantSessionState>
    implements AssistantSessionContract {
  late AssistantGateway _gateway;
  StreamSubscription<BridgeEvent>? _events;
  bool _disposed = false;
  Future<AgentHostStatus>? _hostStart;
  int _anomalySequence = 0;

  @override
  AssistantSessionState build() {
    _gateway = ref.watch(assistantGatewayProvider);
    final EventBus bus = ref.watch(eventBusProvider);
    _disposed = false;
    _hostStart = null;
    unawaited(_events?.cancel());
    _events = bus.channel(EventChannels.agentHostEvent).listen(_onEvent);
    unawaited(bus.start());
    ref.onDispose(() {
      _disposed = true;
      _hostStart = null;
      unawaited(_events?.cancel());
      _events = null;
    });
    return const AssistantSessionState();
  }

  void _update(
    AssistantSessionState Function(AssistantSessionState current) fn,
  ) {
    if (_disposed) return;
    state = fn(state);
  }

  void _setRuntime(String conversationRef, ConversationRuntime runtime) {
    _update(
      (AssistantSessionState current) => current.copyWith(
        runtimes: <String, ConversationRuntime>{
          ...current.runtimes,
          conversationRef: runtime,
        },
      ),
    );
  }

  void _setRuntimeError(String conversationRef, String message) {
    final ConversationRuntime base = state.runtimeOf(conversationRef);
    _setRuntime(conversationRef, base.copyWith(error: message));
  }

  String _nextAnomalyId(String code, String message) {
    _anomalySequence += 1;
    return 'anomaly_$_anomalySequence';
  }

  // -------------------------------------------------------------------------
  // Availability and errors
  // -------------------------------------------------------------------------

  bool get _unsupported =>
      ref.read(agentHostAvailabilityProvider) ==
      AgentHostAvailability.unsupported;

  TeaAppError _unsupportedError() {
    return assistantError('AGENT_HOST_UNAVAILABLE', agentHostUnsupportedMessage);
  }

  TeaAppError _asTea(Object error, {String operation = 'assistant'}) {
    return assistantErrorFrom(error, operation: operation);
  }

  // -------------------------------------------------------------------------
  // Host lifecycle
  // -------------------------------------------------------------------------

  /// 启动 Host；并发调用复用同一 Future。`recover_host` 仅在恢复入口传入 true，
  /// 普通启动不得顺手 recover，避免把仍在运行的另一实例杀掉。
  @override
  Future<AgentHostStatus> ensureHost({bool recover = false}) async {
    final AgentHostView current = state.host;
    if (!recover && current.state == AgentHostState.ready && current.info != null) {
      return current.info!;
    }
    final Future<AgentHostStatus>? inFlight = _hostStart;
    if (inFlight != null) return inFlight;
    if (_unsupported) {
      final TeaAppError error = _unsupportedError();
      _update(
        (AssistantSessionState s) => s.copyWith(
          host: const AgentHostView(
            state: AgentHostState.unavailable,
            instanceId: null,
            info: null,
            error: agentHostUnsupportedMessage,
          ),
        ),
      );
      throw error;
    }
    final bool wasInterrupted = current.state == AgentHostState.interrupted;
    _update(
      (AssistantSessionState s) => s.copyWith(
        host: s.host.copyWith(
          state: AgentHostState.starting,
          error: null,
        ),
      ),
    );
    Future<AgentHostStatus> run() async {
      try {
        final AgentHostStatus info = await _startHostWithRetry(recover);
        _update(
          (AssistantSessionState s) => s.copyWith(
            host: AgentHostView(
              state: AgentHostState.ready,
              instanceId: info.hostInstanceId,
              info: info,
              error: null,
            ),
            // 换了 Host 实例后，旧 openedOn 全部作废，下次发送前必须重新 open。
            runtimes: <String, ConversationRuntime>{
              for (final MapEntry<String, ConversationRuntime> entry
                  in s.runtimes.entries)
                entry.key: entry.value.copyWith(openedOn: null),
            },
          ),
        );
        return info;
      } catch (error) {
        final TeaAppError tea = _asTea(error, operation: 'agent-host-start');
        final AgentHostState nextState;
        if (tea.code == 'AGENT_HOST_INTERRUPTED') {
          nextState = AgentHostState.interrupted;
        } else if (tea.code == 'AGENT_HOST_UNAVAILABLE') {
          nextState = AgentHostState.unavailable;
        } else if (wasInterrupted) {
          nextState = AgentHostState.interrupted;
        } else {
          nextState = AgentHostState.error;
        }
        _update(
          (AssistantSessionState s) => s.copyWith(
            host: AgentHostView(
              state: nextState,
              instanceId: null,
              info: null,
              error: readableHostError(
                tea.code,
                readableAgentError(tea.code, tea.message),
              ),
            ),
          ),
        );
        throw tea;
      }
    }

    final Future<AgentHostStatus> promise = run();
    _hostStart = promise;
    try {
      return await promise;
    } finally {
      if (identical(_hostStart, promise)) _hostStart = null;
    }
  }

  /// 恢复入口：`recover_stranded_host: true`（会回收遗留 Host 进程）。
  @override
  Future<AgentHostStatus> recoverHost() => ensureHost(recover: true);

  Future<AgentHostStatus> _startHostWithRetry(bool recover) async {
    const int maxRetries = 20;
    final Duration delay = ref.read(assistantRetryDelayProvider);
    for (int attempt = 0; ; attempt++) {
      try {
        return await assistantGuard(
          () => _gateway.agentHostStart(recoverStrandedHost: recover),
          operation: 'agent-host-start',
        );
      } on TeaAppError catch (error) {
        if (error.code == 'AGENT_HOST_STARTING' && attempt < maxRetries) {
          if (delay > Duration.zero) {
            await Future<void>.delayed(delay);
          } else {
            await Future<void>.value();
          }
          continue;
        }
        rethrow;
      }
    }
  }

  // -------------------------------------------------------------------------
  // Conversation open / close
  // -------------------------------------------------------------------------

  /// 发送前确保会话已在当前 Host 实例上以当前权限档打开。
  @override
  Future<void> ensureOpen(String conversationRef) async {
    final ConversationRuntime runtime = state.runtimeOf(conversationRef);
    if (runtime.activeRunId != null) return;
    final bool needsOpen =
        runtime.openedOn != state.host.instanceId ||
        runtime.openedPermission != state.permissionOf(conversationRef) ||
        state.host.state != AgentHostState.ready;
    if (!needsOpen) return;
    await open(
      conversationRef,
      mode: runtime.openMode ?? AgentOpenMode.resume,
    );
  }

  /// 在 Agent Host 上打开会话；仅 `AGENT_SESSION_NOT_FOUND` 会以 `new` 重建一次。
  @override
  Future<void> open(String conversationRef, {AgentOpenMode? mode}) async {
    final ConversationRuntime current = state.runtimeOf(conversationRef);
    if (current.activeRunId != null ||
        current.status == AgentRuntimeStatus.streaming ||
        current.status == AgentRuntimeStatus.unknown) {
      return;
    }
    if (_unsupported) {
      final TeaAppError error = _unsupportedError();
      _setRuntime(
        conversationRef,
        current.copyWith(
          status: AgentRuntimeStatus.idle,
          openedOn: null,
          error: agentHostUnsupportedMessage,
        ),
      );
      throw error;
    }
    _setRuntime(
      conversationRef,
      current.copyWith(
        status: AgentRuntimeStatus.opening,
        error: null,
        hydrateError: null,
      ),
    );
    try {
      await ensureHost();
      final AgentOpenMode preferred = mode ?? AgentOpenMode.resume;
      AgentOpenMode used = preferred;
      AgentConversationOpenResult opened;
      try {
        opened = await _openWith(conversationRef, preferred);
      } on TeaAppError catch (error) {
        if (error.code == 'AGENT_SESSION_NOT_FOUND' &&
            preferred != AgentOpenMode.fresh) {
          used = AgentOpenMode.fresh;
          opened = await _openWith(conversationRef, used);
        } else {
          rethrow;
        }
      }
      _update((AssistantSessionState s) {
        final ConversationRuntime base = s.runtimeOf(conversationRef);
        final bool busy =
            base.activeRunId != null ||
            base.status == AgentRuntimeStatus.streaming ||
            base.status == AgentRuntimeStatus.unknown;
        final String openedOn =
            (s.host.instanceId != null && s.host.instanceId!.isNotEmpty)
            ? s.host.instanceId!
            : opened.hostInstanceId;
        final ConversationRuntime runtime = busy
            ? base
            : base.copyWith(
                status: AgentRuntimeStatus.ready,
                openMode: used,
                openedPermission: s.permissionOf(conversationRef),
                openedOn: openedOn,
                error: null,
                hydrateError: null,
              );
        return s.copyWith(
          runtimes: <String, ConversationRuntime>{
            ...s.runtimes,
            conversationRef: runtime,
          },
        );
      });
      await hydrate(conversationRef);
    } catch (error) {
      final TeaAppError tea = _asTea(error, operation: 'agent-open');
      final ConversationRuntime base = state.runtimeOf(conversationRef);
      final bool busy =
          base.activeRunId != null ||
          base.status == AgentRuntimeStatus.streaming ||
          base.status == AgentRuntimeStatus.unknown;
      _setRuntime(
        conversationRef,
        base.copyWith(
          status: busy ? base.status : AgentRuntimeStatus.idle,
          openedOn: busy ? base.openedOn : null,
          error: readableAssistantError(tea),
        ),
      );
      throw tea;
    }
  }

  Future<AgentConversationOpenResult> _openWith(
    String conversationRef,
    AgentOpenMode mode,
  ) {
    final AgentPermission permission = state.permissionOf(conversationRef);
    return assistantGuard(
      () => _gateway.openAgentConversation(conversationRef, mode, permission),
      operation: 'agent-open',
    );
  }

  /// 关闭 Host 会话表项（吞掉关闭错误），保留内存中的消息与已完成 run 记录。
  @override
  Future<void> close(String conversationRef) async {
    if (!_unsupported) {
      try {
        await assistantGuard(
          () => _gateway.closeAgentConversation(conversationRef),
          operation: 'agent-close',
        );
      } catch (_) {
        // 关闭失败不影响本地投影清理；Host 重启/换实例时会一并作废。
      }
    }
    final ConversationRuntime? runtime = state.runtimes[conversationRef];
    if (runtime == null) return;
    _setRuntime(
      conversationRef,
      runtime.copyWith(
        status: AgentRuntimeStatus.idle,
        activeRunId: null,
        stoppingRunId: null,
        openMode: null,
        openedPermission: null,
        openedOn: null,
        error: null,
      ),
    );
  }

  /// 移除本地运行时投影（删除会话后调用）并清掉属于该会话的发送门。
  @override
  void forget(String conversationRef) {
    _update((AssistantSessionState s) {
      final Map<String, ConversationRuntime> runtimes =
          <String, ConversationRuntime>{...s.runtimes}..remove(conversationRef);
      return s.copyWith(
        runtimes: runtimes,
        hostSendInFlight:
            s.hostSendInFlight?.conversationRef == conversationRef
            ? null
            : s.hostSendInFlight,
      );
    });
  }

  // -------------------------------------------------------------------------
  // Permission tiers
  // -------------------------------------------------------------------------

  /// 切换权限档：只改内存 map；已打开的会话走 close → open('resume') 并在
  /// 重开后恢复消息/序号/终态，保证 Host 表项确实按新档重建。
  @override
  Future<void> setPermission(
    String conversationRef,
    AgentPermission nextPermission,
  ) async {
    final AgentPermission next = normalizeAgentPermission(nextPermission);
    if (state.permissionOf(conversationRef) == next) return;
    if (_busyForPermission(state)) {
      throw assistantError(TeaErrorCodes.conflict, agentPermissionBusyMessage);
    }
    _update(
      (AssistantSessionState s) => s.copyWith(
        permissions: <String, AgentPermission>{
          ...s.permissions,
          conversationRef: next,
        },
      ),
    );
    final ConversationRuntime before = state.runtimeOf(conversationRef);
    if (before.openedOn == null) return;
    await close(conversationRef);
    await open(conversationRef, mode: AgentOpenMode.resume);
    _update((AssistantSessionState s) {
      final ConversationRuntime current = s.runtimeOf(conversationRef);
      return s.copyWith(
        runtimes: <String, ConversationRuntime>{
          ...s.runtimes,
          conversationRef: current.copyWith(
            messages: before.messages,
            lastSequence: before.lastSequence,
            finishedRuns: before.finishedRuns,
          ),
        },
      );
    });
  }

  bool _busyForPermission(AssistantSessionState s) {
    if (s.hostSendInFlight != null) return true;
    for (final ConversationRuntime runtime in s.runtimes.values) {
      if (runtime.activeRunId != null ||
          runtime.status == AgentRuntimeStatus.opening ||
          runtime.status == AgentRuntimeStatus.streaming ||
          runtime.status == AgentRuntimeStatus.unknown) {
        return true;
      }
    }
    return false;
  }

  // -------------------------------------------------------------------------
  // Send / stop (single-flight gate + precise cancel)
  // -------------------------------------------------------------------------

  /// 发送一轮消息。门在任何 await 前同步占用；ACK 未知时保留 runId 与 `unknown`
  /// 忙态，绝不自动重放提示词，只能通过 [stop] 精确取消同一 runId 释放。
  @override
  Future<void> send(String conversationRef, String rawText) async {
    final String text = rawText.trim();
    if (text.isEmpty) return;
    if (_unsupported) {
      final TeaAppError error = _unsupportedError();
      _setRuntimeError(conversationRef, agentHostUnsupportedMessage);
      throw error;
    }
    if (state.hostRunBusy) {
      _setRuntimeError(conversationRef, agentBusyMessage);
      throw assistantError(TeaErrorCodes.conflict, agentBusyMessage);
    }
    final HostSendInFlight reservation = HostSendInFlight(
      conversationRef: conversationRef,
    );
    _update(
      (AssistantSessionState s) => s.copyWith(hostSendInFlight: reservation),
    );
    try {
      try {
        await ensureOpen(conversationRef);
      } catch (error) {
        final TeaAppError tea = _asTea(error, operation: 'agent-open');
        final String message = readableAssistantError(tea);
        _update((AssistantSessionState s) {
          final ConversationRuntime base = s.runtimeOf(conversationRef);
          final bool streaming =
              base.activeRunId != null ||
              base.status == AgentRuntimeStatus.streaming;
          return s.copyWith(
            runtimes: <String, ConversationRuntime>{
              ...s.runtimes,
              conversationRef: base.copyWith(
                status: streaming ? base.status : AgentRuntimeStatus.idle,
                error: message,
              ),
            },
          );
        });
        throw tea;
      }
      AgentRunDispatch dispatch;
      try {
        dispatch = await assistantGuard(
          () => _gateway.sendAgentMessage(conversationRef, text),
          operation: 'agent-send',
        );
      } catch (error) {
        final TeaAppError tea = _asTea(error, operation: 'agent-send');
        final String message = readableAssistantError(tea);
        _setRuntimeError(conversationRef, message);
        throw TeaAppError(
          code: tea.code,
          message: message,
          cause: tea.cause,
          requestId: tea.requestId,
          durationMs: tea.durationMs,
          stackTrace: tea.stackTrace,
        );
      }
      _applyDispatchAck(conversationRef, text, dispatch, reservation);
    } finally {
      _update(
        (AssistantSessionState s) =>
            identical(s.hostSendInFlight, reservation)
            ? s.copyWith(hostSendInFlight: null)
            : s,
      );
    }
  }

  void _applyDispatchAck(
    String conversationRef,
    String text,
    AgentRunDispatch dispatch,
    HostSendInFlight reservation,
  ) {
    final String runId = dispatch.runId;
    _update((AssistantSessionState s) {
      final bool ownsGate = identical(s.hostSendInFlight, reservation);
      final ConversationRuntime? existing = s.runtimes[conversationRef];
      if (existing == null ||
          !ownsGate ||
          s.host.state != AgentHostState.ready) {
        // ACK 晚到：门已被释放 / 会话已删除 / Host 已中断或启动中。严格沿用旧
        // store 的归一化：把 streaming/unknown 落回 ready、清掉该 run 的
        // activeRunId/stoppingRunId、保留已有终态，否则补记 aborted 并写 stale
        // error；不新建 run、不把旧轮次重新塞成 streaming。
        final Map<String, ConversationRuntime> runtimes =
            existing == null
            ? s.runtimes
            : <String, ConversationRuntime>{
                ...s.runtimes,
                conversationRef: existing.copyWith(
                  status:
                      existing.status == AgentRuntimeStatus.streaming ||
                          existing.status == AgentRuntimeStatus.unknown
                      ? AgentRuntimeStatus.ready
                      : existing.status,
                  activeRunId: existing.activeRunId == runId
                      ? null
                      : existing.activeRunId,
                  stoppingRunId: existing.stoppingRunId == runId
                      ? null
                      : existing.stoppingRunId,
                  finishedRuns: existing.finishedRuns[runId] != null
                      ? existing.finishedRuns
                      : <String, AgentMessageStatus>{
                          ...existing.finishedRuns,
                          runId: AgentMessageStatus.aborted,
                        },
                  error: existing.error ?? agentStaleAckErrorMessage,
                ),
              };
        return s.copyWith(
          runtimes: runtimes,
          hostSendInFlight: ownsGate ? null : s.hostSendInFlight,
        );
      }
      final ConversationRuntime base = existing;
      final bool hasUser = base.messages.any(
        (AgentMessage item) => item.isUser && item.runId == runId,
      );
      final bool hasAssistant = base.messages.any(
        (AgentMessage item) => item.isAssistant && item.runId == runId,
      );
      final List<AgentMessage> messages = <AgentMessage>[...base.messages];
      if (!hasUser) {
        messages.add(
          AgentMessage(
            id: 'user_$runId',
            role: AgentMessageRole.user,
            text: text,
            runId: runId,
            status: AgentMessageStatus.complete,
          ),
        );
      }
      if (dispatch.isAccepted && !hasAssistant) {
        messages.add(
          AgentMessage(
            id: 'assistant_$runId',
            role: AgentMessageRole.assistant,
            text: '',
            runId: runId,
            status: AgentMessageStatus.streaming,
          ),
        );
      }
      AgentMessage? assistant;
      for (final AgentMessage item in messages) {
        if (item.isAssistant && item.runId == runId) assistant = item;
      }
      final bool assistantFinished =
          assistant != null &&
          (assistant.status == AgentMessageStatus.complete ||
              assistant.status == AgentMessageStatus.aborted ||
              assistant.status == AgentMessageStatus.failed);
      final bool settledEarly =
          base.finishedRuns[runId] != null || assistantFinished;
      final bool foreignActive =
          !settledEarly && base.activeRunId != null && base.activeRunId != runId;
      final AgentRuntimeStatus status = settledEarly || foreignActive
          ? base.status
          : (dispatch.isAccepted
                ? AgentRuntimeStatus.streaming
                : AgentRuntimeStatus.unknown);
      final String? activeRunId = settledEarly || foreignActive
          ? base.activeRunId
          : runId;
      final ConversationRuntime runtime = base.copyWith(
        messages: messages,
        status: status,
        activeRunId: activeRunId,
        error: null,
      );
      final List<AgentAnomaly> anomalies = dispatch.isOutcomeUnknown
          ? <AgentAnomaly>[
              ...s.anomalies,
              AgentAnomaly(
                id: _nextAnomalyId('OUTCOME_UNKNOWN', ''),
                conversationRef: conversationRef,
                runId: runId,
                code: 'OUTCOME_UNKNOWN',
                message: agentOutcomeUnknownAnomalyMessage,
                atUnixMs: DateTime.now().millisecondsSinceEpoch,
              ),
            ]
          : s.anomalies;
      return s.copyWith(
        runtimes: <String, ConversationRuntime>{
          ...s.runtimes,
          conversationRef: runtime,
        },
        hostSendInFlight: ownsGate ? null : s.hostSendInFlight,
        anomalies: anomalies,
      );
    });
  }

  /// 精确停止当前活动 run（只调用 `agent_host_cancel_run`，绝不碰 operations）。
  @override
  Future<void> stop(String conversationRef) async {
    if (_unsupported) {
      final TeaAppError error = _unsupportedError();
      _setRuntimeError(conversationRef, agentHostUnsupportedMessage);
      throw error;
    }
    final ConversationRuntime runtime = state.runtimeOf(conversationRef);
    final String? runId = runtime.activeRunId;
    if (runId == null) return;
    _setRuntime(
      conversationRef,
      runtime.copyWith(stoppingRunId: runId, error: null),
    );
    try {
      await assistantGuard(
        () => _gateway.cancelAgentRun(conversationRef, runId),
        operation: 'agent-cancel',
      );
      final ConversationRuntime current = state.runtimeOf(conversationRef);
      if (current.activeRunId == runId) {
        // 取消成功即释放本地门：不依赖可能被丢掉的 settled 帧。
        _setRuntime(conversationRef, releaseStoppedRun(current, runId, null));
      }
    } catch (error) {
      final TeaAppError tea = _asTea(error, operation: 'agent-cancel');
      final ConversationRuntime current = state.runtimeOf(conversationRef);
      if (isRunGoneError(tea)) {
        final String readable = readableAgentError(tea.code, tea.message);
        if (current.activeRunId == runId) {
          _setRuntime(
            conversationRef,
            releaseStoppedRun(current, runId, readable),
          );
        }
        return;
      }
      _setRuntime(
        conversationRef,
        current.copyWith(
          stoppingRunId: null,
          error: assistantErrorMessage(tea),
        ),
      );
      throw tea;
    }
  }

  // -------------------------------------------------------------------------
  // Hydrate (history + linked plans/operations/selections)
  // -------------------------------------------------------------------------

  /// 回读会话视图、关联工作与 Host 历史。
  ///
  /// 失败只记 `hydrateError`，绝不清空已有计划/任务卡；重试成功后清除错误。
  /// 历史投影只在「非流式、无活动 run、历史非空」时覆盖内存消息。
  @override
  Future<void> hydrate(String conversationRef) async {
    if (_unsupported) return;
    try {
      final ConversationView view = await assistantGuard(
        () => _gateway.getConversation(conversationRef),
        operation: 'conversation-get',
      );
      final ConversationWork work = await assistantGuard(
        () => _gateway.getConversationWork(conversationRef),
        operation: 'conversation-work',
      );
      final List<String> errors = <String>[];
      final Map<String, OperationSnapshot> operations =
          <String, OperationSnapshot>{
            for (final OperationSnapshot operation in work.operations)
              if (operation.operationId.isNotEmpty)
                operation.operationId: operation,
          };
      final List<String> operationRefs = <String>[];
      for (final ConversationLink link in view.links) {
        if (link.kind != 'operation' || link.reference.isEmpty) continue;
        if (!operationRefs.contains(link.reference)) {
          operationRefs.add(link.reference);
        }
        if (operations.containsKey(link.reference)) continue;
        try {
          final OperationSnapshot snapshot = await assistantGuard(
            () => _gateway.getOperation(link.reference),
            operation: 'operation-get',
          );
          final String key = snapshot.operationId.isEmpty
              ? link.reference
              : snapshot.operationId;
          operations[key] = snapshot;
        } catch (error) {
          errors.add(
            '读取任务 ${link.reference} 失败：${assistantErrorMessage(error)}',
          );
        }
      }
      final Map<String, PlanPreview> plans = <String, PlanPreview>{
        for (final PlanPreview plan in work.plans)
          if (plan.planId.isNotEmpty) plan.planId: plan,
      };
      final List<String> linkedPlanRefs = <String>[
        for (final PlanPreview plan in work.plans)
          if (plan.planId.isNotEmpty) plan.planId,
      ];
      final List<String> linkedOperationRefs = <String>[];
      for (final OperationSnapshot operation in work.operations) {
        if (operation.operationId.isNotEmpty &&
            !linkedOperationRefs.contains(operation.operationId)) {
          linkedOperationRefs.add(operation.operationId);
        }
      }
      for (final String ref in operationRefs) {
        if (!linkedOperationRefs.contains(ref)) linkedOperationRefs.add(ref);
      }
      final List<String> linkedSelectionRefs = <String>[];
      for (final ConversationLink link in view.links) {
        if (link.kind == 'selection' &&
            link.reference.isNotEmpty &&
            !linkedSelectionRefs.contains(link.reference)) {
          linkedSelectionRefs.add(link.reference);
        }
      }
      List<AgentHistoryMessage> history = const <AgentHistoryMessage>[];
      try {
        history = await assistantGuard(
          () => _gateway.agentHostConversationHistory(conversationRef),
          operation: 'agent-history',
        );
      } catch (error) {
        final TeaAppError tea = _asTea(error, operation: 'agent-history');
        if (tea.code != 'AGENT_SESSION_NOT_FOUND') {
          errors.add('回读会话历史失败：${assistantErrorMessage(tea)}');
        }
      }
      final List<AgentMessage> historyMessages = <AgentMessage>[
        for (int index = 0; index < history.length; index++)
          AgentMessage(
            id: history[index].id.isEmpty
                ? 'history_$index'
                : history[index].id,
            role: history[index].role,
            text: history[index].text,
            runId: 'history',
            status: AgentMessageStatus.complete,
            stopReason: history[index].stopReason,
          ),
      ];
      final String? hydrateError = errors.isEmpty ? null : errors.join('；');
      _update((AssistantSessionState s) {
        final bool runtimeExists = s.runtimes.containsKey(conversationRef);
        final ConversationRuntime base = s.runtimeOf(conversationRef);
        final bool shouldProject =
            historyMessages.isNotEmpty &&
            base.status != AgentRuntimeStatus.streaming &&
            base.activeRunId == null;
        final bool runtimeChanged =
            runtimeExists || shouldProject || hydrateError != null;
        return s.copyWith(
          plans: <String, PlanPreview>{...s.plans, ...plans},
          operations: <String, OperationSnapshot>{
            ...s.operations,
            ...operations,
          },
          linkedPlans: <String, List<String>>{
            ...s.linkedPlans,
            conversationRef: linkedPlanRefs,
          },
          linkedOperations: <String, List<String>>{
            ...s.linkedOperations,
            conversationRef: linkedOperationRefs,
          },
          linkedSelections: <String, List<String>>{
            ...s.linkedSelections,
            conversationRef: linkedSelectionRefs,
          },
          runtimes: runtimeChanged
              ? <String, ConversationRuntime>{
                  ...s.runtimes,
                  conversationRef: base.copyWith(
                    messages: shouldProject
                        ? historyMessages
                        : base.messages,
                    hydrateError: hydrateError,
                  ),
                }
              : s.runtimes,
        );
      });
    } catch (error) {
      final TeaAppError tea = _asTea(error, operation: 'conversation-hydrate');
      final String message = assistantErrorMessage(tea);
      _update((AssistantSessionState s) {
        final ConversationRuntime base = s.runtimeOf(conversationRef);
        return s.copyWith(
          runtimes: <String, ConversationRuntime>{
            ...s.runtimes,
            conversationRef: base.copyWith(hydrateError: message),
          },
        );
      });
    }
  }

  // -------------------------------------------------------------------------
  // Plans / operations (authoritative contract actions, non-optimistic)
  // -------------------------------------------------------------------------

  String? _conversationForPlan(String planId) {
    String? match;
    for (final MapEntry<String, List<String>> entry
        in state.linkedPlans.entries) {
      if (entry.value.contains(planId)) match = entry.key;
    }
    return match;
  }

  @override
  Future<ApprovalResult> approvePlanCard(
    String planId,
    String reviewRef,
  ) async {
    final ApprovalResult result = await assistantGuard(
      () => _gateway.approvePlan(planId, reviewRef),
      operation: 'plan-approve',
    );
    final String? conversationRef = _conversationForPlan(planId);
    if (conversationRef != null) await hydrate(conversationRef);
    return result;
  }

  @override
  Future<ApprovalResult> rejectPlanCard(
    String planId,
    String reviewRef,
  ) async {
    final ApprovalResult result = await assistantGuard(
      () => _gateway.rejectPlan(planId, reviewRef),
      operation: 'plan-reject',
    );
    final String? conversationRef = _conversationForPlan(planId);
    if (conversationRef != null) await hydrate(conversationRef);
    return result;
  }

  @override
  Future<OperationSnapshot> cancelOperationCard(String operationRef) {
    return _operationAction(
      () => _gateway.cancelOperation(operationRef),
      operation: 'operation-cancel',
      operationRef: operationRef,
    );
  }

  /// `outcome_unknown` 的核对由后端恢复语义处理；这里仅委托 `resume_operation`，
  /// 不在本地重放执行或重新发送提示词。
  @override
  Future<OperationSnapshot> resumeOperationCard(String operationRef) {
    return _operationAction(
      () => _gateway.resumeOperation(operationRef),
      operation: 'operation-resume',
      operationRef: operationRef,
    );
  }

  @override
  Future<OperationSnapshot> startOperationCard(String operationRef) {
    return _operationAction(
      () => _gateway.startOperation(operationRef),
      operation: 'operation-start',
      operationRef: operationRef,
    );
  }

  Future<OperationSnapshot> _operationAction(
    Future<OperationSnapshot> Function() action, {
    required String operation,
    required String operationRef,
  }) async {
    final OperationSnapshot snapshot = await assistantGuard(
      action,
      operation: operation,
    );
    final String key = snapshot.operationId.isEmpty
        ? operationRef
        : snapshot.operationId;
    _update(
      (AssistantSessionState s) => s.copyWith(
        operations: <String, OperationSnapshot>{
          ...s.operations,
          operationRef: snapshot,
          key: snapshot,
        },
      ),
    );
    return snapshot;
  }

  @override
  void dismissAnomaly(String id) {
    _update(
      (AssistantSessionState s) => s.copyWith(
        anomalies: <AgentAnomaly>[
          for (final AgentAnomaly anomaly in s.anomalies)
            if (anomaly.id != id) anomaly,
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Host event stream
  // -------------------------------------------------------------------------

  void _onEvent(BridgeEvent event) {
    final AgentHostFrame? frame = parseAgentHostFrame(event.payload);
    if (frame == null) return;
    final int nowUnixMs = DateTime.now().millisecondsSinceEpoch;
    if (frame.isHostStatus) {
      _applyHostStatusFrame(frame, nowUnixMs);
      return;
    }
    final String conversationId = frame.conversationId ?? '';
    if (!state.runtimes.containsKey(conversationId)) return;
    final ConversationRuntime runtime = state.runtimes[conversationId]!;
    final AgentFrameApplyResult result = applyAgentFrame(
      runtime: runtime,
      frame: frame,
      hostInstanceId: state.host.instanceId,
      nowUnixMs: nowUnixMs,
      anomalyId: _nextAnomalyId,
    );
    _update((AssistantSessionState s) {
      final AgentAnomaly? anomaly = result.anomaly;
      List<AgentAnomaly> anomalies = s.anomalies;
      if (anomaly != null) {
        final AgentAnomaly stamped = AgentAnomaly(
          id: anomaly.id,
          conversationRef: conversationId,
          runId: anomaly.runId,
          code: anomaly.code,
          message: anomaly.message,
          atUnixMs: anomaly.atUnixMs,
        );
        final bool duplicate =
            anomaly.code == 'STALE_HOST_INSTANCE' &&
            s.anomalies.any(
              (AgentAnomaly item) =>
                  item.code == anomaly.code &&
                  item.conversationRef == conversationId,
            );
        if (!duplicate) {
          anomalies = <AgentAnomaly>[...s.anomalies, stamped];
        }
      }
      return s.copyWith(
        runtimes: <String, ConversationRuntime>{
          ...s.runtimes,
          conversationId: result.runtime,
        },
        anomalies: anomalies,
      );
    });
    if (frame.type == AgentFrameType.settled) {
      // 终态帧之后回读真实计划/任务卡与历史，避免只凭本地投影猜测。
      unawaited(hydrate(conversationId));
    }
  }

  void _applyHostStatusFrame(AgentHostFrame frame, int nowUnixMs) {
    final AgentHostView host = state.host;
    if (host.state == AgentHostState.ready &&
        host.instanceId != null &&
        host.instanceId!.isNotEmpty &&
        frame.instance != host.instanceId) {
      _recordStaleHostAnomaly(frame.conversationId ?? '', nowUnixMs);
      return;
    }
    _update((AssistantSessionState s) {
      final Map<String, ConversationRuntime> runtimes =
          <String, ConversationRuntime>{};
      final List<AgentAnomaly> anomalies = <AgentAnomaly>[...s.anomalies];
      for (final MapEntry<String, ConversationRuntime> entry
          in s.runtimes.entries) {
        final ConversationRuntime runtime = entry.value;
        final bool active =
            runtime.activeRunId != null ||
            runtime.status == AgentRuntimeStatus.streaming ||
            runtime.status == AgentRuntimeStatus.unknown;
        if (!active) {
          runtimes[entry.key] = runtime.copyWith(openedOn: null);
          continue;
        }
        final AgentFrameApplyResult result = applyAgentFrame(
          runtime: runtime,
          frame: frame,
          hostInstanceId: host.instanceId,
          nowUnixMs: nowUnixMs,
          anomalyId: _nextAnomalyId,
        );
        runtimes[entry.key] = result.runtime.copyWith(openedOn: null);
        final AgentAnomaly? anomaly = result.anomaly;
        if (anomaly != null) {
          anomalies.add(
            AgentAnomaly(
              id: anomaly.id,
              conversationRef: entry.key,
              runId: anomaly.runId,
              code: anomaly.code,
              message: anomaly.message,
              atUnixMs: anomaly.atUnixMs,
            ),
          );
        }
      }
      return s.copyWith(
        host: s.host.copyWith(
          state: AgentHostState.interrupted,
          error: agentHostInterruptedMessage,
        ),
        runtimes: runtimes,
        anomalies: anomalies,
        hostSendInFlight: null,
      );
    });
  }

  void _recordStaleHostAnomaly(String conversationRef, int nowUnixMs) {
    // 旧 store 语义：记在帧自带的 conversationId（缺失为空串），并按该 ref
    // 去重；不因当前无活动 run 而吞掉这条异常提示。
    if (state.anomalies.any(
      (AgentAnomaly item) =>
          item.code == 'STALE_HOST_INSTANCE' &&
          item.conversationRef == conversationRef,
    )) {
      return;
    }
    _update(
      (AssistantSessionState s) => s.copyWith(
        anomalies: <AgentAnomaly>[
          ...s.anomalies,
          AgentAnomaly(
            id: _nextAnomalyId('STALE_HOST_INSTANCE', ''),
            conversationRef: conversationRef,
            code: 'STALE_HOST_INSTANCE',
            message: agentStaleHostAnomalyMessage,
            atUnixMs: nowUnixMs,
          ),
        ],
      ),
    );
  }
}
