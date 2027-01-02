import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:teacell_ai_media_manager/core/state/request_id.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

/// W3-A 助手域模型与契约解析（纯 Dart，零平台分支、零颜色）。
///
/// 所有来自桥接的 JSON 都在这里做防御式解析；后端 DTO 字段一律 camelCase。
/// 错误分支只按 [TeaAppError.code] 判别，文案集中在本文件。

// ---------------------------------------------------------------------------
// JSON helpers
// ---------------------------------------------------------------------------

const Object _unset = Object();

Map<String, Object?> assistantJsonMap(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) {
    return value.map(
      (Object? key, Object? item) => MapEntry(key.toString(), item),
    );
  }
  return const <String, Object?>{};
}

List<Object?> assistantJsonList(Object? value) {
  if (value is List) return value;
  return const <Object?>[];
}

String assistantJsonString(Object? value, {String fallback = ''}) {
  if (value is String) return value;
  return fallback;
}

String? assistantJsonOptionalString(Object? value) {
  if (value is String && value.isNotEmpty) return value;
  return null;
}

int assistantJsonInt(Object? value, {int fallback = 0}) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

int? assistantJsonOptionalInt(Object? value) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

bool assistantJsonBool(Object? value, {bool fallback = false}) {
  if (value is bool) return value;
  return fallback;
}

// ---------------------------------------------------------------------------
// Errors and error codes
// ---------------------------------------------------------------------------

/// 所有助手命令的错误都包成 [TeaAppError]，保留 code/cause 与请求元数据。
Future<T> assistantGuard<T>(
  Future<T> Function() action, {
  String operation = 'assistant',
}) async {
  final String requestId = RequestId.next(operation);
  final Stopwatch stopwatch = Stopwatch()..start();
  try {
    return await action();
  } catch (error, stackTrace) {
    stopwatch.stop();
    throw TeaAppError.from(
      error,
      requestId: requestId,
      durationMs: stopwatch.elapsedMilliseconds,
      stackTrace: stackTrace,
    );
  }
}

/// 上位机本地合成的错误（例如「回答进行中」或「当前平台不支持」）。
TeaAppError assistantError(String code, String message) {
  return TeaAppError(
    code: code,
    message: message,
    requestId: RequestId.next('assistant'),
    durationMs: 0,
  );
}

TeaAppError assistantErrorFrom(Object error, {String operation = 'assistant'}) {
  if (error is TeaAppError) return error;
  return TeaAppError.from(
    error,
    requestId: RequestId.next(operation),
    durationMs: 0,
  );
}

String assistantErrorMessage(Object error) {
  if (error is TeaAppError) return error.message;
  return error.toString();
}

/// 协议错误码固定集合（`docs/contracts/agent-v1.json`）。
const List<String> agentErrorCodeValues = <String>[
  'INVALID_INPUT',
  'UNSUPPORTED_PROTOCOL',
  'UNSUPPORTED_CAPABILITY',
  'UNSUPPORTED_PLATFORM',
  'UNAUTHORIZED',
  'GRANT_REVOKED',
  'REFERENCE_EXPIRED',
  'LIBRARY_CHANGED',
  'LIBRARY_OFFLINE',
  'OWNERSHIP_UNVERIFIED',
  'APPROVAL_REQUIRED',
  'PLAN_EXPIRED',
  'PLAN_CHANGED',
  'IDEMPOTENCY_CONFLICT',
  'RESOURCE_CONFLICT',
  'MAINTENANCE_ACTIVE',
  'SERVICE_UNAVAILABLE',
  'BUDGET_EXCEEDED',
  'OUTCOME_UNKNOWN',
  'CANCELLED',
  'INTERNAL',
];

const Set<String> _knownAgentErrorCodes = <String>{
  'INVALID_INPUT',
  'UNSUPPORTED_PROTOCOL',
  'UNSUPPORTED_CAPABILITY',
  'UNSUPPORTED_PLATFORM',
  'UNAUTHORIZED',
  'GRANT_REVOKED',
  'REFERENCE_EXPIRED',
  'LIBRARY_CHANGED',
  'LIBRARY_OFFLINE',
  'OWNERSHIP_UNVERIFIED',
  'APPROVAL_REQUIRED',
  'PLAN_EXPIRED',
  'PLAN_CHANGED',
  'IDEMPOTENCY_CONFLICT',
  'RESOURCE_CONFLICT',
  'MAINTENANCE_ACTIVE',
  'SERVICE_UNAVAILABLE',
  'BUDGET_EXCEEDED',
  'OUTCOME_UNKNOWN',
  'CANCELLED',
  'INTERNAL',
};

const Map<String, String> agentErrorMessages = <String, String>{
  'INVALID_INPUT': '请求格式或大小不符合要求，请修改后重试。',
  'UNSUPPORTED_PROTOCOL': '请求协议版本不受支持，请更新调用方。',
  'UNSUPPORTED_CAPABILITY': '当前版本不支持此操作。',
  'UNSUPPORTED_PLATFORM': '当前平台不支持此操作。',
  'UNAUTHORIZED': '没有访问此资源的权限，请通过可信界面授权。',
  'GRANT_REVOKED': '资源授权已撤销，请重新授权。',
  'REFERENCE_EXPIRED': '资源引用已失效，请重新选择。',
  'LIBRARY_CHANGED': '总仓状态已改变，请重新准备计划。',
  'LIBRARY_OFFLINE': '总仓当前不可用，请检查总仓位置。',
  'OWNERSHIP_UNVERIFIED': '文件归属尚未核验，请先处理待核验记录。',
  'APPROVAL_REQUIRED': '此操作需要对应计划的明确确认。',
  'PLAN_EXPIRED': '计划已过期，请重新准备并确认。',
  'PLAN_CHANGED': '计划范围或配置已改变，请重新审核。',
  'IDEMPOTENCY_CONFLICT': '同一提交标识已用于另一计划，请检查原操作。',
  'RESOURCE_CONFLICT': '资源正在使用或目标发生冲突，请检查后重试。',
  'MAINTENANCE_ACTIVE': '总仓维护正在进行，请稍后重试。',
  'SERVICE_UNAVAILABLE': '服务暂时不可用，请选择重试或其他服务。',
  'BUDGET_EXCEEDED': '任务已达到批准的预算上限，请重新审核预算。',
  'OUTCOME_UNKNOWN': '部分操作结果需要核实，请查看恢复摘要。',
  'CANCELLED': '操作已取消，已经完成的结果仍予保留。',
  'INTERNAL': '操作未能完成，请查看诊断信息后重试。',
};

/// Host 生命周期与绑定类错误的可行动文案（与旧前端一致，仅按 code 判别）。
const Map<String, String> hostOrBindingErrorText = <String, String>{
  'AGENT_HOST_INTERRUPTED':
      '上次运行被强制结束了。确认没有正在进行的对话后，点「恢复 Agent 服务」再继续。',
  'AGENT_HOST_STARTING': 'Agent 服务正在启动，请稍候重试。',
  'AGENT_HOST_UNAVAILABLE':
      'Agent 服务未运行，或这个平台/安装包不提供 Agent 能力。请先启动服务；仍失败时请重装完整版本。',
  'AGENT_SERVICE_UNBOUND':
      '还没有为 Agent 选择 AI 服务，或原来绑定的服务已经不存在。请在「设置 → AI 服务」里绑定一个服务（可用云模型或本机 Ollama）。',
  'AGENT_CREDENTIAL_MISSING':
      'Agent 绑定的 AI 服务还没有保存密钥。请在「设置 → AI 服务」里补充后重试。',
  'AGENT_MODEL_NETWORK_DISABLED':
      'Agent 网络出口没有就绪：当前平台或安装包不含 Agent 运行资源。请确认支持范围，或重装完整版本后重试。',
  'AGENT_CONVERSATION_NOT_OPEN':
      '会话需要在 Agent 服务里重新打开。已自动重试一次；仍失败请新建对话。',
  'AGENT_SESSION_NOT_FOUND':
      'Agent 服务上已不存在这个会话，已按新会话继续（历史计划与任务卡仍在）。',
  'AGENT_CONVERSATION_UNSUPPORTED_PLATFORM':
      '当前平台不提供本机 AI 助手（Agent Host 仅支持 Windows x64）。',
};

/// 网关失败类别的中文说明：只在 `RUN_FAILED` 且带 `gatewayError.code` 时启用。
const Map<String, String> gatewayFailureText = <String, String>{
  'UPSTREAM_UNAVAILABLE':
      '连不上这个 AI 服务（本机服务未启动，或网络不可达）。请检查服务后重试。',
  'UPSTREAM_HTTP':
      'AI 服务拒绝了这次请求。请检查密钥、服务状态和所选模型后重试。',
  'TIMEOUT': 'AI 服务在限定时间内没有响应。可以稍后重试，或在设置里换一个更快的服务。',
  'STREAM_FAILED': 'AI 服务的回答中途断开，已保留收到的内容。可以重试本轮。',
  'REQUEST_LIMIT': '请求太频繁，已被本地发送限制挡住。请稍等片刻再发送。',
  'BUDGET_EXCEEDED': '本轮已达到批准的预算上限，已停止发送。需要更多预算请重新审核。',
  'ROUTE_DENIED': '这个服务或模型不在允许的路由范围内，请换一个受支持的服务。',
  'CONNECTION_CHANGED': '服务配置在回答期间发生了变化，本轮已停止。请确认服务后重新发送。',
  'LEASE_REVOKED': '服务租约已失效（可能被停用或撤销授权），本轮已停止。请重新选择服务。',
  'REQUEST_INVALID': '这次请求的格式不被 AI 服务接受，本轮已停止。可以调整描述后重试。',
  'REDIRECT_DENIED': 'AI 服务要求跳转到其他地址，已按安全策略拒绝。请检查服务地址。',
  'CANCELLED': '本轮已取消，已经收到的内容仍予保留。',
};

bool isAgentErrorCode(String code) => _knownAgentErrorCodes.contains(code);

String readableAgentError(String code, String fallback) {
  if (isAgentErrorCode(code)) return agentErrorMessages[code] ?? fallback;
  return fallback;
}

/// Host/绑定类错误优先用可行动文案，其余回落到协议码表或后端原文。
String readableHostError(String code, String fallback) {
  return hostOrBindingErrorText[code] ?? fallback;
}

/// 失败文案：优先给出网关具体原因，其次才是固定错误码表。
String readableRunFailure(String code, String? gatewayCode) {
  if (code == 'RUN_FAILED' && gatewayCode != null && gatewayCode.isNotEmpty) {
    final String? specific = gatewayFailureText[gatewayCode];
    if (specific != null) return specific;
  }
  return readableAgentError(code, '本轮回答未能完成，请查看诊断信息后重试。');
}

String readableAssistantError(TeaAppError error) {
  return readableHostError(
    error.code,
    readableAgentError(error.code, error.message),
  );
}

final RegExp _runGoneMessage = RegExp('运行已结束或引用不匹配|运行引用已变化');

/// 取消失败是否属于「运行已结束/引用不匹配」：这类失败说明 Host 侧该 run 已无
/// 终态帧可等，本地同样要释放投影，否则发送门永久锁死。
bool isRunGoneError(TeaAppError error) {
  if (error.code == 'RUN_MISMATCH') return true;
  if (error.code != TeaErrorCodes.conflict) return false;
  return _runGoneMessage.hasMatch(error.message);
}

/// 平台不支持 Agent Host 时的固定提示（非 Windows 显式禁用，不假装可用）。
const String agentHostUnsupportedTitle = '本机 AI 助手在当前平台不可用';
const String agentHostUnsupportedMessage =
    '当前平台不提供本机 AI 助手（Agent Host 仅支持 Windows x64）。云端或自建兼容 AI 服务仍可在设置中使用。';

const String agentBusyMessage = '上一轮回答尚未结束，请先停止回答或等待完成。';
const String agentPermissionBusyMessage = '回答进行中，请先停止再切换权限。';
const String agentHostInterruptedMessage =
    'Agent Host 连接已中断。核对会话与任务后可恢复或新建对话。';
const String agentHostInterruptedEmptyText =
    'Agent 服务上次异常中断。核对会话与任务后，点「恢复 Agent 服务」继续。';
const String agentHostUnavailableEmptyText =
    '这个平台或安装包不提供 Agent 能力；其余功能不受影响。';
const String agentHostErrorEmptyText = 'Agent 服务启动失败。可以重试；仍失败请查看诊断日志。';
const String agentEmptyStateText = '描述要处理的素材和目标。助手会先给出计划，你确认后才会执行。';
const String agentNoConversationText = '选择左侧对话，或新建一个对话开始。';
const String agentDeleteConflictMessage =
    '该对话还有未完成的任务，请先在任务卡中处理或取消后再删除。';
const String agentOutcomeUnknownAnomalyMessage =
    '本轮发送结果未知，已保留运行标识；请核对后决定是否停止，不要重复发送同一提示词。';
const String agentOutcomeUnknownSubtitle = '上一轮发送结果未知，请核对后再决定';
const String agentStaleHostAnomalyMessage =
    '已忽略旧 Agent Host 实例的迟到事件，当前会话状态未改变。';
const String agentStaleAckErrorMessage =
    '连接中断后才收到上一轮发送确认，已按中断处理；请核对会话内容后重新发送。';
const String agentHostStatusFrameAnomalyMessage =
    'Agent Host 连接已中断，本轮回答未完成。请核对任务卡后决定是否恢复。';
const String agentHostStatusRuntimeError =
    'Agent Host 已中断。已保留收到的内容；核对会话与任务后可恢复或新建对话。';

// ---------------------------------------------------------------------------
// Permission tiers (contract §6.2)
// ---------------------------------------------------------------------------

enum AgentPermission { read, standard, full }

const AgentPermission defaultAgentPermission = AgentPermission.standard;

@immutable
class AgentPermissionOption {
  const AgentPermissionOption({
    required this.value,
    required this.label,
    required this.summary,
  });

  final AgentPermission value;
  final String label;
  final String summary;
}

/// 顺序必须保持「从窄到宽」：选择器按此顺序渲染，测试也按它断言单调性。
const List<AgentPermissionOption> agentPermissionOptions =
    <AgentPermissionOption>[
      AgentPermissionOption(
        value: AgentPermission.read,
        label: '仅阅读',
        summary: '只能搜索素材、查看任务和工作流；不会改动任何素材。',
      ),
      AgentPermissionOption(
        value: AgentPermission.standard,
        label: '可执行改动',
        summary: '能打标、导出、从回收站恢复；移动和删除不在这一档。',
      ),
      AgentPermissionOption(
        value: AgentPermission.full,
        label: '完全权限',
        summary: '额外允许准备移动和删除；执行前仍需你批准，删除仍会单独确认。',
      ),
    ];

const String agentPermissionFullConfirmText =
    '切换到「完全权限」后，助手可以准备移动和删除素材。执行前仍然需要你批准，删除仍会单独确认。';

AgentPermission? parseAgentPermission(Object? value) {
  if (value is AgentPermission) return value;
  if (value == 'read') return AgentPermission.read;
  if (value == 'standard') return AgentPermission.standard;
  if (value == 'full') return AgentPermission.full;
  return null;
}

/// 未知取值一律按默认档收窄，不把陌生字符串当成宽档。
AgentPermission normalizeAgentPermission(Object? value) {
  return parseAgentPermission(value) ?? defaultAgentPermission;
}

String agentPermissionLabel(AgentPermission value) {
  for (final AgentPermissionOption option in agentPermissionOptions) {
    if (option.value == value) return option.label;
  }
  return value.name;
}

String agentPermissionWire(AgentPermission value) => value.name;

// ---------------------------------------------------------------------------
// Prompt limits
// ---------------------------------------------------------------------------

const int agentPromptMaxUtf8Bytes = 4096;
const int agentDraftSaveDelayMs = 600;

int agentPromptUtf8Bytes(String text) => utf8.encode(text).length;

bool isAgentPromptTooLong(String text) =>
    agentPromptUtf8Bytes(text) > agentPromptMaxUtf8Bytes;

// ---------------------------------------------------------------------------
// Messages, runtime projection, anomalies
// ---------------------------------------------------------------------------

enum AgentMessageRole { user, assistant }

AgentMessageRole? parseAgentMessageRole(Object? value) {
  if (value == 'user') return AgentMessageRole.user;
  if (value == 'assistant') return AgentMessageRole.assistant;
  return null;
}

enum AgentMessageStatus { streaming, complete, aborted, failed }

@immutable
class AgentMessage {
  const AgentMessage({
    required this.id,
    required this.role,
    required this.text,
    required this.runId,
    required this.status,
    this.errorCode,
    this.stopReason,
  });

  /// 稳定 id：同一 run 的增量始终落到同一条消息上，避免重复气泡。
  final String id;
  final AgentMessageRole role;
  final String text;
  final String runId;
  final AgentMessageStatus status;
  final String? errorCode;

  /// 助手消息的结束原因（如 `length`），来自 Pi JSONL 历史投影。
  final String? stopReason;

  bool get isUser => role == AgentMessageRole.user;
  bool get isAssistant => role == AgentMessageRole.assistant;

  AgentMessage copyWith({
    String? id,
    AgentMessageRole? role,
    String? text,
    String? runId,
    AgentMessageStatus? status,
    Object? errorCode = _unset,
    Object? stopReason = _unset,
  }) {
    return AgentMessage(
      id: id ?? this.id,
      role: role ?? this.role,
      text: text ?? this.text,
      runId: runId ?? this.runId,
      status: status ?? this.status,
      errorCode: identical(errorCode, _unset)
          ? this.errorCode
          : errorCode as String?,
      stopReason: identical(stopReason, _unset)
          ? this.stopReason
          : stopReason as String?,
    );
  }
}

/// 重要异常单列：不混进消息气泡，也不会被后续正常消息覆盖。
@immutable
class AgentAnomaly {
  const AgentAnomaly({
    required this.id,
    required this.conversationRef,
    this.runId,
    required this.code,
    required this.message,
    required this.atUnixMs,
  });

  final String id;
  final String conversationRef;
  final String? runId;
  final String code;
  final String message;
  final int atUnixMs;
}

enum AgentHostState { idle, starting, ready, interrupted, unavailable, error }

enum AgentRuntimeStatus { idle, opening, ready, streaming, unknown }

/// 会话打开模式：新建会话必须显式 `new`，其余恢复已有 Pi 会话。
enum AgentOpenMode {
  resume('resume'),
  open('open'),
  fresh('new');

  const AgentOpenMode(this.wireValue);

  final String wireValue;

  static AgentOpenMode fromWire(Object? value) {
    if (value == 'new') return AgentOpenMode.fresh;
    if (value == 'open') return AgentOpenMode.open;
    return AgentOpenMode.resume;
  }
}

@immutable
class HostSendInFlight {
  const HostSendInFlight({required this.conversationRef});

  final String conversationRef;
}

@immutable
class AgentHostView {
  const AgentHostView({
    required this.state,
    this.instanceId,
    this.info,
    this.error,
  });

  const AgentHostView.idle()
    : state = AgentHostState.idle,
      instanceId = null,
      info = null,
      error = null;

  final AgentHostState state;

  /// 当前 Host 实例 id；用于丢弃旧实例的迟到帧。
  final String? instanceId;
  final AgentHostStatus? info;
  final String? error;

  AgentHostView copyWith({
    AgentHostState? state,
    Object? instanceId = _unset,
    Object? info = _unset,
    Object? error = _unset,
  }) {
    return AgentHostView(
      state: state ?? this.state,
      instanceId: identical(instanceId, _unset)
          ? this.instanceId
          : instanceId as String?,
      info: identical(info, _unset) ? this.info : info as AgentHostStatus?,
      error: identical(error, _unset) ? this.error : error as String?,
    );
  }
}

@immutable
class ConversationRuntime {
  const ConversationRuntime({
    required this.messages,
    required this.status,
    required this.activeRunId,
    required this.stoppingRunId,
    required this.lastSequence,
    required this.finishedRuns,
    required this.openMode,
    required this.openedOn,
    required this.openedPermission,
    required this.hydrateError,
    required this.error,
  });

  static const ConversationRuntime empty = ConversationRuntime(
    messages: <AgentMessage>[],
    status: AgentRuntimeStatus.idle,
    activeRunId: null,
    stoppingRunId: null,
    lastSequence: <String, int>{},
    finishedRuns: <String, AgentMessageStatus>{},
    openMode: null,
    openedOn: null,
    openedPermission: null,
    hydrateError: null,
    error: null,
  );

  final List<AgentMessage> messages;
  final AgentRuntimeStatus status;
  final String? activeRunId;

  /// 正在请求停止的 run（按钮据此禁用，避免重复点击）。
  final String? stoppingRunId;

  /// `instance|runId` → 已应用的最大 sequence。
  final Map<String, int> lastSequence;

  /// runId → 已到达的终态（settled/error/aborted），供 send 做幂等对账。
  final Map<String, AgentMessageStatus> finishedRuns;
  final AgentOpenMode? openMode;

  /// 这条运行时是在哪个 Host 实例上打开的（Host 重启后实例 id 会变）。
  final String? openedOn;

  /// 这条运行时是按哪一档权限打开的（A3-10）。
  final AgentPermission? openedPermission;

  /// 最近一次 hydrate 的失败原因；成功后清空，已有卡片与消息保留。
  final String? hydrateError;
  final String? error;

  ConversationRuntime copyWith({
    List<AgentMessage>? messages,
    AgentRuntimeStatus? status,
    Object? activeRunId = _unset,
    Object? stoppingRunId = _unset,
    Map<String, int>? lastSequence,
    Map<String, AgentMessageStatus>? finishedRuns,
    Object? openMode = _unset,
    Object? openedOn = _unset,
    Object? openedPermission = _unset,
    Object? hydrateError = _unset,
    Object? error = _unset,
  }) {
    return ConversationRuntime(
      messages: messages ?? this.messages,
      status: status ?? this.status,
      activeRunId: identical(activeRunId, _unset)
          ? this.activeRunId
          : activeRunId as String?,
      stoppingRunId: identical(stoppingRunId, _unset)
          ? this.stoppingRunId
          : stoppingRunId as String?,
      lastSequence: lastSequence ?? this.lastSequence,
      finishedRuns: finishedRuns ?? this.finishedRuns,
      openMode: identical(openMode, _unset)
          ? this.openMode
          : openMode as AgentOpenMode?,
      openedOn: identical(openedOn, _unset) ? this.openedOn : openedOn as String?,
      openedPermission: identical(openedPermission, _unset)
          ? this.openedPermission
          : openedPermission as AgentPermission?,
      hydrateError: identical(hydrateError, _unset)
          ? this.hydrateError
          : hydrateError as String?,
      error: identical(error, _unset) ? this.error : error as String?,
    );
  }
}

/// 全 Host 单飞派生：发送未决或任意会话仍有活动/未知 run 时为 true。
bool isHostRunBusy(
  Map<String, ConversationRuntime> runtimes,
  HostSendInFlight? hostSendInFlight,
) {
  if (hostSendInFlight != null) return true;
  for (final ConversationRuntime runtime in runtimes.values) {
    if (runtime.activeRunId != null ||
        runtime.status == AgentRuntimeStatus.streaming ||
        runtime.status == AgentRuntimeStatus.unknown) {
      return true;
    }
  }
  return false;
}

// ---------------------------------------------------------------------------
// Host / run DTOs
// ---------------------------------------------------------------------------

@immutable
class AgentHostStatus {
  const AgentHostStatus({
    required this.hostInstanceId,
    required this.protocolVersion,
    required this.sdkVersion,
    required this.recoveredStrandedHost,
    required this.modelNetworkEnabled,
  });

  factory AgentHostStatus.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return AgentHostStatus(
      hostInstanceId: assistantJsonString(map['hostInstanceId']),
      protocolVersion: assistantJsonInt(map['protocolVersion']),
      sdkVersion: assistantJsonString(map['sdkVersion']),
      recoveredStrandedHost: assistantJsonBool(map['recoveredStrandedHost']),
      modelNetworkEnabled: assistantJsonBool(map['modelNetworkEnabled']),
    );
  }

  final String hostInstanceId;
  final int protocolVersion;
  final String sdkVersion;
  final bool recoveredStrandedHost;
  final bool modelNetworkEnabled;
}

@immutable
class AgentConversationOpenResult {
  const AgentConversationOpenResult({
    required this.hostInstanceId,
    required this.conversationRef,
    required this.sessionId,
  });

  factory AgentConversationOpenResult.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return AgentConversationOpenResult(
      hostInstanceId: assistantJsonString(map['hostInstanceId']),
      conversationRef: assistantJsonString(map['conversationRef']),
      sessionId: assistantJsonString(map['sessionId']),
    );
  }

  final String hostInstanceId;
  final String conversationRef;
  final String sessionId;
}

enum AgentRunDispatchState { accepted, outcomeUnknown }

@immutable
class AgentRunDispatch {
  const AgentRunDispatch({required this.runId, required this.state});

  factory AgentRunDispatch.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    final String runId = assistantJsonString(map['runId']);
    final Object? rawState = map['state'];
    final AgentRunDispatchState? state;
    if (rawState == 'accepted') {
      state = AgentRunDispatchState.accepted;
    } else if (rawState == 'outcomeUnknown' || rawState == 'outcome_unknown') {
      state = AgentRunDispatchState.outcomeUnknown;
    } else {
      state = null;
    }
    if (runId.isEmpty || state == null) {
      throw TeaAppError(
        code: TeaErrorCodes.invalidResponse,
        message: '发送确认响应缺少运行标识或状态。',
        requestId: RequestId.next('agent-send'),
        durationMs: 0,
      );
    }
    return AgentRunDispatch(runId: runId, state: state);
  }

  final String runId;
  final AgentRunDispatchState state;

  bool get isAccepted => state == AgentRunDispatchState.accepted;
  bool get isOutcomeUnknown => state == AgentRunDispatchState.outcomeUnknown;
}

@immutable
class AgentHistoryMessage {
  const AgentHistoryMessage({
    required this.id,
    required this.role,
    required this.text,
    this.stopReason,
  });

  final String id;
  final AgentMessageRole role;
  final String text;
  final String? stopReason;
}

/// 解析 `agent_host_conversation_history` 的返回值：Rust 返回 `messages` 数组本身，
/// 这里同时兼容 `{messages: [...]}` 包裹，坏条目跳过而不抛错。
List<AgentHistoryMessage> parseAgentHistoryMessages(Object? raw) {
  Object? listRaw = raw;
  if (raw is Map) {
    listRaw = assistantJsonMap(raw)['messages'];
  }
  final List<AgentHistoryMessage> messages = <AgentHistoryMessage>[];
  final List<Object?> items = assistantJsonList(listRaw);
  for (int index = 0; index < items.length; index++) {
    final Object? item = items[index];
    if (item is! Map) continue;
    final Map<String, Object?> map = assistantJsonMap(item);
    final AgentMessageRole? role = parseAgentMessageRole(map['role']);
    if (role == null) continue;
    final String text = assistantJsonString(map['text']);
    final String id =
        assistantJsonOptionalString(map['id']) ?? 'history_$index';
    messages.add(
      AgentHistoryMessage(
        id: id,
        role: role,
        text: text,
        stopReason: assistantJsonOptionalString(map['stopReason']),
      ),
    );
  }
  return messages;
}

// ---------------------------------------------------------------------------
// Agent Host frames
// ---------------------------------------------------------------------------

enum AgentFrameType { delta, settled, error, hostStatus }

@immutable
class AgentGatewayErrorDetail {
  const AgentGatewayErrorDetail({required this.code, this.status});

  final String code;
  final int? status;
}

@immutable
class AgentHostFrame {
  const AgentHostFrame({
    required this.type,
    required this.instance,
    this.protocol,
    this.sequence,
    this.conversationId,
    this.runId,
    this.text,
    this.aborted = false,
    this.stopReason,
    this.rawStopReason,
    this.code,
    this.gatewayError,
    this.hostState,
    this.reason,
  });

  final AgentFrameType type;
  final String instance;
  final int? protocol;

  /// 全局递增序号；协议帧必有，状态帧没有。
  final int? sequence;
  final String? conversationId;
  final String? runId;
  final String? text;
  final bool aborted;
  final String? stopReason;
  final String? rawStopReason;
  final String? code;
  final AgentGatewayErrorDetail? gatewayError;

  /// 仅 `host.status` 帧：Host 状态（例如 `interrupted`）。
  final String? hostState;
  final String? reason;

  bool get isHostStatus => type == AgentFrameType.hostStatus;
  bool get isProtocol => !isHostStatus;
}

/// 解析 `agent-host-event` 的 JSON 字符串；非法/未知帧返回 null（忽略，不抛错）。
AgentHostFrame? parseAgentHostFrame(String rawPayload) {
  Object? decoded;
  try {
    decoded = jsonDecode(rawPayload);
  } catch (_) {
    return null;
  }
  if (decoded is! Map) return null;
  final Map<String, Object?> map = assistantJsonMap(decoded);
  final String? typeRaw = assistantJsonOptionalString(map['type']);
  final String instance = assistantJsonString(map['instance']);
  if (typeRaw == null || instance.isEmpty) return null;
  if (typeRaw == 'host.status') {
    return AgentHostFrame(
      type: AgentFrameType.hostStatus,
      instance: instance,
      conversationId: assistantJsonOptionalString(map['conversationId']),
      hostState: assistantJsonOptionalString(map['state']),
      reason: assistantJsonOptionalString(map['reason']),
    );
  }
  final AgentFrameType? type = switch (typeRaw) {
    'delta' => AgentFrameType.delta,
    'settled' => AgentFrameType.settled,
    'error' => AgentFrameType.error,
    _ => null,
  };
  if (type == null) return null;
  final String conversationId = assistantJsonString(map['conversationId']);
  final String runId = assistantJsonString(map['runId']);
  if (conversationId.isEmpty || runId.isEmpty) return null;
  final Object? rawGateway = map['gatewayError'];
  AgentGatewayErrorDetail? gatewayError;
  if (rawGateway is Map) {
    final Map<String, Object?> gateway = assistantJsonMap(rawGateway);
    final String gatewayCode = assistantJsonString(gateway['code']);
    if (gatewayCode.isNotEmpty) {
      gatewayError = AgentGatewayErrorDetail(
        code: gatewayCode,
        status: assistantJsonOptionalInt(gateway['status']),
      );
    }
  }
  return AgentHostFrame(
    type: type,
    protocol: assistantJsonOptionalInt(map['protocol']),
    instance: instance,
    sequence: assistantJsonOptionalInt(map['sequence']),
    conversationId: conversationId,
    runId: runId,
    text: map['text'] is String ? map['text'] as String : null,
    aborted: assistantJsonBool(map['aborted']),
    stopReason: assistantJsonOptionalString(map['stopReason']),
    rawStopReason: assistantJsonOptionalString(map['rawStopReason']),
    code: assistantJsonOptionalString(map['code']),
    gatewayError: gatewayError,
  );
}

@immutable
class AgentFrameApplyResult {
  const AgentFrameApplyResult({required this.runtime, this.anomaly});

  final ConversationRuntime runtime;
  final AgentAnomaly? anomaly;
}

/// 把一帧应用到某会话的运行时。判定为迟到/重复时返回原对象与可选异常。
AgentFrameApplyResult applyAgentFrame({
  required ConversationRuntime runtime,
  required AgentHostFrame frame,
  required String? hostInstanceId,
  required int nowUnixMs,
  required String Function(String code, String message) anomalyId,
}) {
  if (hostInstanceId != null &&
      hostInstanceId.isNotEmpty &&
      frame.instance != hostInstanceId) {
    // 旧 Host 实例的迟到帧：不改当前状态，只在流式期间提示一次。
    if (runtime.status != AgentRuntimeStatus.streaming) {
      return AgentFrameApplyResult(runtime: runtime);
    }
    return AgentFrameApplyResult(
      runtime: runtime,
      anomaly: AgentAnomaly(
        id: anomalyId('STALE_HOST_INSTANCE', agentStaleHostAnomalyMessage),
        conversationRef: frame.conversationId ?? '',
        code: 'STALE_HOST_INSTANCE',
        message: agentStaleHostAnomalyMessage,
        atUnixMs: nowUnixMs,
      ),
    );
  }
  if (frame.type == AgentFrameType.hostStatus) {
    // Host 流已断：保留已收到的文本，把流式消息标为中断，并释放活动 run。
    final List<AgentMessage> messages = <AgentMessage>[
      for (final AgentMessage item in runtime.messages)
        if (item.status == AgentMessageStatus.streaming)
          item.copyWith(status: AgentMessageStatus.aborted)
        else
          item,
    ];
    final Map<String, AgentMessageStatus> finishedRuns =
        <String, AgentMessageStatus>{
          ...runtime.finishedRuns,
          if (runtime.activeRunId != null)
            runtime.activeRunId!: AgentMessageStatus.aborted,
        };
    return AgentFrameApplyResult(
      runtime: runtime.copyWith(
        messages: messages,
        finishedRuns: finishedRuns,
        // 旧 store 语义：Host 中断后会话落回 idle（不再是 ready），恢复入口
        // 必须重新 ensureHost/open 才能继续发送。
        status: AgentRuntimeStatus.idle,
        activeRunId: null,
        stoppingRunId: null,
        error: agentHostStatusRuntimeError,
      ),
      anomaly: AgentAnomaly(
        id: anomalyId('HOST_INTERRUPTED', agentHostStatusFrameAnomalyMessage),
        conversationRef: frame.conversationId ?? '',
        code: 'HOST_INTERRUPTED',
        message: agentHostStatusFrameAnomalyMessage,
        atUnixMs: nowUnixMs,
      ),
    );
  }

  final String runId = frame.runId ?? '';
  final String key = '${frame.instance}|$runId';
  final int? last = runtime.lastSequence[key];
  if (frame.sequence != null && last != null && frame.sequence! <= last) {
    // 同帧重放：既不重复追加文本，也不让终态退回 streaming。
    return AgentFrameApplyResult(runtime: runtime);
  }
  final Map<String, int> lastSequence = frame.sequence == null
      ? runtime.lastSequence
      : <String, int>{...runtime.lastSequence, key: frame.sequence!};
  final ConversationRuntime next = runtime.copyWith(lastSequence: lastSequence);

  if (frame.type == AgentFrameType.delta) {
    final String added = frame.text ?? '';
    final int existing = next.messages.indexWhere(
      (AgentMessage item) => item.isAssistant && item.runId == runId,
    );
    final AgentMessageStatus? finishedStatus = next.finishedRuns[runId];
    final bool runFinished = finishedStatus != null;
    if (existing >= 0) {
      final List<AgentMessage> messages = <AgentMessage>[
        for (int at = 0; at < next.messages.length; at++)
          if (at == existing)
            next.messages[at].copyWith(
              text: next.messages[at].text + added,
              // 迟到增量只补文本：不把已完成的终态退回 streaming，也不重新占住
              // activeRun，否则界面会卡在「正在回答」且下一轮发送被挡。
              status: runFinished
                  ? next.messages[at].status
                  : AgentMessageStatus.streaming,
            )
          else
            next.messages[at],
      ];
      return AgentFrameApplyResult(
        runtime: next.copyWith(
          messages: messages,
          status: runFinished ? next.status : AgentRuntimeStatus.streaming,
          activeRunId: runFinished ? next.activeRunId : runId,
        ),
      );
    }
    // settled 先到、第一条 delta 后到：补建助手消息，但状态沿用已记录的终态。
    if (runFinished) {
      return AgentFrameApplyResult(
        runtime: next.copyWith(
          messages: <AgentMessage>[
            ...next.messages,
            AgentMessage(
              id: 'assistant_$runId',
              role: AgentMessageRole.assistant,
              text: added,
              runId: runId,
              status: finishedStatus,
            ),
          ],
        ),
      );
    }
    return AgentFrameApplyResult(
      runtime: next.copyWith(
        messages: <AgentMessage>[
          ...next.messages,
          AgentMessage(
            id: 'assistant_$runId',
            role: AgentMessageRole.assistant,
            text: added,
            runId: runId,
            status: AgentMessageStatus.streaming,
          ),
        ],
        status: AgentRuntimeStatus.streaming,
        activeRunId: runId,
      ),
    );
  }

  if (frame.type == AgentFrameType.settled) {
    final AgentMessageStatus status = frame.aborted
        ? AgentMessageStatus.aborted
        : AgentMessageStatus.complete;
    final List<AgentMessage> messages = <AgentMessage>[
      for (final AgentMessage item in next.messages)
        if (item.isAssistant && item.runId == runId)
          item.copyWith(status: status)
        else
          item,
    ];
    final bool isCurrent =
        next.activeRunId == null || next.activeRunId == runId;
    return AgentFrameApplyResult(
      runtime: next.copyWith(
        messages: messages,
        // settled 是协议定义的 run 终态；即便这一轮没有 delta（没有任何助手
        // 消息），也要记下来，否则 ACK 后到时无从判断本 run 早已结束。
        finishedRuns: <String, AgentMessageStatus>{
          ...next.finishedRuns,
          runId: status,
        },
        status: isCurrent ? AgentRuntimeStatus.ready : next.status,
        activeRunId: next.activeRunId == runId ? null : next.activeRunId,
        stoppingRunId: next.stoppingRunId == runId
            ? null
            : next.stoppingRunId,
      ),
    );
  }

  final String code = frame.code ?? 'INTERNAL';
  final String text = readableRunFailure(code, frame.gatewayError?.code);
  final List<AgentMessage> messages = <AgentMessage>[
    for (final AgentMessage item in next.messages)
      if (item.isAssistant && item.runId == runId)
        item.copyWith(
          status: AgentMessageStatus.failed,
          errorCode: code,
        )
      else
        item,
  ];
  return AgentFrameApplyResult(
    runtime: next.copyWith(
      messages: messages,
      // error 帧同样结束本轮（协议：运行终态仍以 settled 为准，但 error 之后
      // Rust 也已清掉 active_run，这里不能把它当成「还在跑」）。
      finishedRuns: <String, AgentMessageStatus>{
        ...next.finishedRuns,
        runId: AgentMessageStatus.failed,
      },
      status: AgentRuntimeStatus.idle,
      activeRunId: next.activeRunId == runId ? null : next.activeRunId,
      stoppingRunId: next.stoppingRunId == runId ? null : next.stoppingRunId,
      error: text,
    ),
    anomaly: AgentAnomaly(
      id: anomalyId(code, text),
      conversationRef: frame.conversationId ?? '',
      runId: runId,
      code: code,
      message: text,
      atUnixMs: nowUnixMs,
    ),
  );
}

// ---------------------------------------------------------------------------
// Conversation DTOs
// ---------------------------------------------------------------------------

@immutable
class ConversationSummary {
  const ConversationSummary({
    required this.conversationRef,
    required this.title,
    required this.status,
    required this.createdAtUnixSeconds,
    required this.updatedAtUnixSeconds,
    this.archivedAtUnixSeconds,
    required this.pinned,
    this.pinnedAtUnixSeconds,
    this.lastMessageAtUnixSeconds,
  });

  factory ConversationSummary.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return ConversationSummary(
      conversationRef: assistantJsonString(map['conversationRef']),
      title: assistantJsonString(map['title'], fallback: '新对话'),
      status: assistantJsonString(map['status'], fallback: 'active'),
      createdAtUnixSeconds: assistantJsonInt(map['createdAtUnixSeconds']),
      updatedAtUnixSeconds: assistantJsonInt(map['updatedAtUnixSeconds']),
      archivedAtUnixSeconds: assistantJsonOptionalInt(
        map['archivedAtUnixSeconds'],
      ),
      pinned: assistantJsonBool(map['pinned']),
      pinnedAtUnixSeconds: assistantJsonOptionalInt(map['pinnedAtUnixSeconds']),
      lastMessageAtUnixSeconds: assistantJsonOptionalInt(
        map['lastMessageAtUnixSeconds'],
      ),
    );
  }

  final String conversationRef;
  final String title;
  final String status;
  final int createdAtUnixSeconds;
  final int updatedAtUnixSeconds;
  final int? archivedAtUnixSeconds;
  final bool pinned;
  final int? pinnedAtUnixSeconds;
  final int? lastMessageAtUnixSeconds;

  bool get isArchived => status == 'archived';

  /// 最近真实对话活动（last_message_at，缺失回退 updated_at）。
  int get activityUnixSeconds =>
      lastMessageAtUnixSeconds ?? updatedAtUnixSeconds;
}

@immutable
class ConversationDraft {
  const ConversationDraft({
    required this.kind,
    required this.payload,
    required this.revision,
    required this.updatedAtUnixSeconds,
  });

  factory ConversationDraft.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return ConversationDraft(
      kind: assistantJsonString(map['kind']),
      payload: assistantJsonMap(map['payload']),
      revision: assistantJsonInt(map['revision']),
      updatedAtUnixSeconds: assistantJsonInt(map['updatedAtUnixSeconds']),
    );
  }

  final String kind;
  final Map<String, Object?> payload;
  final int revision;
  final int updatedAtUnixSeconds;
}

@immutable
class ConversationAttachment {
  const ConversationAttachment({
    required this.attachmentRef,
    required this.assetId,
    required this.displayName,
    required this.available,
  });

  factory ConversationAttachment.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return ConversationAttachment(
      attachmentRef: assistantJsonString(map['attachmentRef']),
      assetId: assistantJsonInt(map['assetId']),
      displayName: assistantJsonString(map['displayName']),
      available: assistantJsonBool(map['available'], fallback: true),
    );
  }

  final String attachmentRef;
  final int assetId;
  final String displayName;
  final bool available;
}

@immutable
class ConversationLink {
  const ConversationLink({required this.kind, required this.reference});

  factory ConversationLink.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return ConversationLink(
      kind: assistantJsonString(map['kind']),
      reference: assistantJsonString(map['reference']),
    );
  }

  final String kind;
  final String reference;
}

@immutable
class ConversationView {
  const ConversationView({
    required this.conversationRef,
    required this.title,
    required this.status,
    required this.createdAtUnixSeconds,
    required this.updatedAtUnixSeconds,
    required this.drafts,
    required this.attachments,
    required this.links,
  });

  factory ConversationView.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return ConversationView(
      conversationRef: assistantJsonString(map['conversationRef']),
      title: assistantJsonString(map['title'], fallback: '新对话'),
      status: assistantJsonString(map['status'], fallback: 'active'),
      createdAtUnixSeconds: assistantJsonInt(map['createdAtUnixSeconds']),
      updatedAtUnixSeconds: assistantJsonInt(map['updatedAtUnixSeconds']),
      drafts: <ConversationDraft>[
        for (final Object? item in assistantJsonList(map['drafts']))
          ConversationDraft.fromJson(item),
      ],
      attachments: <ConversationAttachment>[
        for (final Object? item in assistantJsonList(map['attachments']))
          ConversationAttachment.fromJson(item),
      ],
      links: <ConversationLink>[
        for (final Object? item in assistantJsonList(map['links']))
          ConversationLink.fromJson(item),
      ],
    );
  }

  final String conversationRef;
  final String title;
  final String status;
  final int createdAtUnixSeconds;
  final int updatedAtUnixSeconds;
  final List<ConversationDraft> drafts;
  final List<ConversationAttachment> attachments;
  final List<ConversationLink> links;
}

ConversationSummary _summaryFromRaw(Object? raw) =>
    ConversationSummary.fromJson(raw);

List<ConversationSummary> parseConversationList(Object? raw) {
  return <ConversationSummary>[
    for (final Object? item in assistantJsonList(raw)) _summaryFromRaw(item),
  ];
}

/// 助手草稿固定 kind 与 payload 形状：`{text: string}`。
const String assistantDraftKind = 'assistant';

String draftPayloadText(Map<String, Object?>? payload) {
  if (payload == null) return '';
  final Object? text = payload['text'];
  return text is String ? text : '';
}

// ---------------------------------------------------------------------------
// Plan / operation DTOs
// ---------------------------------------------------------------------------

@immutable
class PlanLibrary {
  const PlanLibrary({required this.libraryId, required this.libraryEpoch});

  factory PlanLibrary.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return PlanLibrary(
      libraryId: assistantJsonString(map['libraryId']),
      libraryEpoch: assistantJsonString(map['libraryEpoch']),
    );
  }

  final String libraryId;
  final String libraryEpoch;
}

@immutable
class PlanScope {
  const PlanScope({
    required this.scopeRef,
    this.sourceRef,
    this.selectionRef,
    this.targetRef,
    this.serviceRef,
    this.serviceRevision,
    this.model,
  });

  factory PlanScope.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return PlanScope(
      scopeRef: assistantJsonString(map['scopeRef']),
      sourceRef: assistantJsonOptionalString(map['sourceRef']),
      selectionRef: assistantJsonOptionalString(map['selectionRef']),
      targetRef: assistantJsonOptionalString(map['targetRef']),
      serviceRef: assistantJsonOptionalString(map['serviceRef']),
      serviceRevision: assistantJsonOptionalString(map['serviceRevision']),
      model: assistantJsonOptionalString(map['model']),
    );
  }

  final String scopeRef;
  final String? sourceRef;
  final String? selectionRef;
  final String? targetRef;
  final String? serviceRef;
  final String? serviceRevision;
  final String? model;
}

/// `BudgetSummary.monetaryLimit` 的真实 wire 对象：`MoneyLimit`。
@immutable
class MoneyLimit {
  const MoneyLimit({required this.currency, required this.amountMicrounits});

  factory MoneyLimit.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return MoneyLimit(
      currency: assistantJsonString(map['currency']),
      amountMicrounits: assistantJsonInt(map['amountMicrounits']),
    );
  }

  final String currency;
  final int amountMicrounits;
}

@immutable
class PlanBudget {
  const PlanBudget({
    required this.maxRequests,
    required this.maxTokens,
    required this.maxSeconds,
    required this.maxItems,
    this.monetaryLimit,
  });

  factory PlanBudget.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return PlanBudget(
      maxRequests: assistantJsonInt(map['maxRequests']),
      maxTokens: assistantJsonInt(map['maxTokens']),
      maxSeconds: assistantJsonInt(map['maxSeconds']),
      maxItems: assistantJsonInt(map['maxItems']),
      // 真实 wire 是对象 `{currency, amountMicrounits}`；非对象按缺失降级，
      // 对象内部字段继续走宽容解析（错类型回落默认值，不抛错）。
      monetaryLimit: map['monetaryLimit'] is Map
          ? MoneyLimit.fromJson(map['monetaryLimit'])
          : null,
    );
  }

  final int maxRequests;
  final int maxTokens;
  final int maxSeconds;
  final int maxItems;
  final MoneyLimit? monetaryLimit;
}

@immutable
class PlanPreview {
  const PlanPreview({
    required this.schemaVersion,
    required this.planId,
    required this.capability,
    required this.library,
    required this.reviewStatus,
    required this.reviewKind,
    required this.originKind,
    this.originLabel,
    required this.itemCount,
    required this.summary,
    required this.reviewRef,
    required this.expiresAtUnixSeconds,
    required this.scope,
    required this.budget,
  });

  factory PlanPreview.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return PlanPreview(
      schemaVersion: assistantJsonInt(map['schemaVersion']),
      planId: assistantJsonString(map['planId']),
      capability: assistantJsonString(map['capability']),
      library: PlanLibrary.fromJson(map['library']),
      reviewStatus: assistantJsonString(map['reviewStatus'], fallback: 'pending'),
      reviewKind: assistantJsonString(
        map['reviewKind'],
        fallback: 'ordinary',
      ),
      originKind: assistantJsonString(map['originKind'], fallback: 'gui'),
      originLabel: assistantJsonOptionalString(map['originLabel']),
      itemCount: assistantJsonInt(map['itemCount']),
      summary: assistantJsonString(map['summary']),
      reviewRef: assistantJsonString(map['reviewRef']),
      expiresAtUnixSeconds: assistantJsonInt(map['expiresAtUnixSeconds']),
      scope: PlanScope.fromJson(map['scope']),
      budget: PlanBudget.fromJson(map['budget']),
    );
  }

  final int schemaVersion;
  final String planId;
  final String capability;
  final PlanLibrary library;

  /// pending / approved / expired / invalidated / consumed
  final String reviewStatus;

  /// ordinary / permanent_trash
  final String reviewKind;

  /// gui / pi / mcp
  final String originKind;
  final String? originLabel;
  final int itemCount;
  final String summary;
  final String reviewRef;
  final int expiresAtUnixSeconds;
  final PlanScope scope;
  final PlanBudget budget;

  bool get isPermanentTrash => reviewKind == 'permanent_trash';
  bool get isPending => reviewStatus == 'pending';
}

/// 永久删除类计划在通用面板中只读，必须走独立确认入口（W3-B 渲染）。
bool isPermanentTrashPlan(PlanPreview plan) => plan.isPermanentTrash;

final RegExp _planOriginSeparator = RegExp(r'[^a-zA-Z0-9]+');

/// 外部来源标签：mcp 的 originLabel 原样展示，缺省回落到可读来源名。
String planOriginLabel(PlanPreview plan) {
  final String? label = plan.originLabel?.trim();
  final String normalized = plan.originKind
      .toLowerCase()
      .replaceAll(_planOriginSeparator, '');
  switch (normalized) {
    case 'mcp':
      return (label != null && label.isNotEmpty) ? label : '外部 MCP';
    case 'pi':
      return (label != null && label.isNotEmpty) ? label : '助手';
    case 'gui':
      return (label != null && label.isNotEmpty) ? label : '本机界面';
    default:
      if (label != null && label.isNotEmpty) return label;
      return plan.originKind;
  }
}

const Map<String, String> _planCapabilityLabels = <String, String>{
  'assets.search': '搜索素材',
  'imports.prepare': '准备入库',
  'imports.submit': '执行入库',
  'tagging.prepare': '准备打标',
  'tagging.submit': '提交打标',
  'exports.prepare': '准备导出',
  'exports.submit': '执行导出',
  'assets.move.prepare': '准备移动',
  'assets.move.submit': '执行移动',
  'assets.trash.prepare': '准备删除',
  'assets.trash.submit': '执行删除',
  'assets.restore.prepare': '准备恢复',
  'assets.restore.submit': '执行恢复',
  'trash.empty.prepare': '准备清空回收站',
  'trash.empty.submit': '清空回收站',
  'operations.get': '查看任务',
  'operations.cancel': '取消任务',
  'operations.resume': '恢复任务',
  'plans.approve': '批准计划',
  'workflows.load': '读取流程',
  'workflows.prepare': '准备流程',
  'workflows.submit': '执行流程',
};

String planCapabilityLabel(String capability) {
  return _planCapabilityLabels[capability] ?? capability;
}

String planReviewStatusLabel(String status) {
  switch (status) {
    case 'pending':
      return '待确认';
    case 'approved':
      return '已批准';
    case 'expired':
      return '已过期';
    case 'invalidated':
      return '已失效';
    case 'consumed':
      return '已使用';
    default:
      return status;
  }
}

@immutable
class ApprovalResult {
  const ApprovalResult({
    required this.schemaVersion,
    required this.planId,
    required this.reviewStatus,
  });

  factory ApprovalResult.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return ApprovalResult(
      schemaVersion: assistantJsonInt(map['schemaVersion']),
      planId: assistantJsonString(map['planId']),
      reviewStatus: assistantJsonString(map['reviewStatus']),
    );
  }

  final int schemaVersion;
  final String planId;
  final String reviewStatus;
}

@immutable
class OperationSnapshot {
  const OperationSnapshot({
    required this.schemaVersion,
    required this.operationId,
    required this.library,
    required this.revision,
    required this.state,
    required this.phase,
    required this.completed,
    required this.failed,
    this.total,
    this.resultSelectionRef,
    this.errorCode,
    required this.canCancel,
    required this.canResume,
  });

  factory OperationSnapshot.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return OperationSnapshot(
      schemaVersion: assistantJsonInt(map['schemaVersion']),
      operationId: assistantJsonString(map['operationId']),
      library: PlanLibrary.fromJson(map['library']),
      revision: assistantJsonInt(map['revision']),
      state: assistantJsonString(map['state'], fallback: 'queued'),
      phase: assistantJsonString(map['phase'], fallback: 'ready'),
      completed: assistantJsonInt(map['completed']),
      failed: assistantJsonInt(map['failed']),
      total: assistantJsonOptionalInt(map['total']),
      resultSelectionRef: assistantJsonOptionalString(
        map['resultSelectionRef'],
      ),
      errorCode: assistantJsonOptionalString(map['errorCode']),
      canCancel: assistantJsonBool(map['canCancel']),
      canResume: assistantJsonBool(map['canResume']),
    );
  }

  final int schemaVersion;
  final String operationId;
  final PlanLibrary library;
  final int revision;

  /// queued / running / succeeded / partially_succeeded / failed / cancelled /
  /// interrupted / outcome_unknown
  final String state;

  /// ready / executing / waiting_review / waiting_tags / cancelling /
  /// reconciling / complete
  final String phase;
  final int completed;
  final int failed;
  final int? total;
  final String? resultSelectionRef;
  final String? errorCode;
  final bool canCancel;
  final bool canResume;

  bool get isOutcomeUnknown => state == 'outcome_unknown';
}

String operationStateLabel(String state) {
  switch (state) {
    case 'queued':
      return '排队中';
    case 'running':
      return '执行中';
    case 'succeeded':
      return '已完成';
    case 'partially_succeeded':
      return '部分完成';
    case 'failed':
      return '失败';
    case 'cancelled':
      return '已取消';
    case 'interrupted':
      return '已中断';
    case 'outcome_unknown':
      return '结果待核实';
    default:
      return state;
  }
}

@immutable
class ConversationWork {
  const ConversationWork({required this.plans, required this.operations});

  factory ConversationWork.fromJson(Object? raw) {
    final Map<String, Object?> map = assistantJsonMap(raw);
    return ConversationWork(
      plans: <PlanPreview>[
        for (final Object? item in assistantJsonList(map['plans']))
          PlanPreview.fromJson(item),
      ],
      operations: <OperationSnapshot>[
        for (final Object? item in assistantJsonList(map['operations']))
          OperationSnapshot.fromJson(item),
      ],
    );
  }

  static const ConversationWork empty = ConversationWork(
    plans: <PlanPreview>[],
    operations: <OperationSnapshot>[],
  );

  final List<PlanPreview> plans;
  final List<OperationSnapshot> operations;
}

// ---------------------------------------------------------------------------
// Conversation ordering and grouping (sidebar)
// ---------------------------------------------------------------------------

/// 置顶优先、归档靠后、再按最近活动倒序，引用作为稳定 tie-breaker。
List<ConversationSummary> sortConversations(
  Iterable<ConversationSummary> items,
) {
  final List<ConversationSummary> list = <ConversationSummary>[...items];
  list.sort((ConversationSummary a, ConversationSummary b) {
    if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
    if (a.isArchived != b.isArchived) return a.isArchived ? 1 : -1;
    final int activity = b.activityUnixSeconds.compareTo(
      a.activityUnixSeconds,
    );
    if (activity != 0) return activity;
    return a.conversationRef.compareTo(b.conversationRef);
  });
  return list;
}

@immutable
class ConversationGroup {
  const ConversationGroup({
    required this.key,
    required this.label,
    required this.items,
  });

  final String key;
  final String label;
  final List<ConversationSummary> items;
}

DateTime _startOfLocalDay(int unixMilliseconds) {
  final DateTime moment = DateTime.fromMillisecondsSinceEpoch(
    unixMilliseconds,
  );
  return DateTime(moment.year, moment.month, moment.day);
}

/// 侧栏分组（重开/切回按时间归属，空组不返回）。
List<ConversationGroup> groupConversations(
  List<ConversationSummary> conversations, {
  required int nowUnixMs,
  bool includeArchived = false,
}) {
  final List<ConversationSummary> rows = sortConversations(
    conversations.where(
      (ConversationSummary item) => includeArchived || !item.isArchived,
    ),
  );
  final List<ConversationSummary> pinned = <ConversationSummary>[];
  final List<ConversationSummary> today = <ConversationSummary>[];
  final List<ConversationSummary> yesterday = <ConversationSummary>[];
  final List<ConversationSummary> week = <ConversationSummary>[];
  final List<ConversationSummary> earlier = <ConversationSummary>[];
  final List<ConversationSummary> archived = <ConversationSummary>[];
  final DateTime todayStart = _startOfLocalDay(nowUnixMs);
  for (final ConversationSummary item in rows) {
    if (item.pinned) {
      pinned.add(item);
      continue;
    }
    if (item.isArchived) {
      archived.add(item);
      continue;
    }
    final DateTime activityDay = _startOfLocalDay(
      item.activityUnixSeconds * 1000,
    );
    final int days = todayStart.difference(activityDay).inDays;
    if (days <= 0) {
      today.add(item);
    } else if (days == 1) {
      yesterday.add(item);
    } else if (days < 7) {
      week.add(item);
    } else {
      earlier.add(item);
    }
  }
  final List<ConversationGroup> groups = <ConversationGroup>[];
  void addGroup(String key, String label, List<ConversationSummary> items) {
    if (items.isEmpty) return;
    groups.add(
      ConversationGroup(key: key, label: label, items: List.unmodifiable(items)),
    );
  }

  addGroup('pinned', '置顶', pinned);
  addGroup('today', '今天', today);
  addGroup('yesterday', '昨天', yesterday);
  addGroup('week', '最近 7 天', week);
  addGroup('earlier', '更早', earlier);
  addGroup('archived', '已归档', archived);
  return groups;
}
