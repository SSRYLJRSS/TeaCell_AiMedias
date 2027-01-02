import 'package:flutter/foundation.dart' show immutable;
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

/// Shared tolerant JSON readers for the settings feature. Every bridge result
/// is decoded structurally so malformed or sparse payloads degrade instead of
/// throwing during build.
Map<String, Object?>? settingsJsonMap(Object? value) {
  if (value is Map<String, Object?>) return value;
  if (value is Map<Object?, Object?>) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in value.entries)
        if (entry.key is String) entry.key as String: entry.value,
    };
  }
  return null;
}

List<Object?> settingsJsonList(Object? value) {
  if (value is List<Object?>) return value;
  if (value is List) return value.cast<Object?>();
  return const <Object?>[];
}

String settingsJsonString(Object? value, [String fallback = '']) {
  if (value is String) return value;
  if (value is num || value is bool) return value.toString();
  return fallback;
}

int settingsJsonInt(Object? value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return fallback;
}

double? settingsJsonDouble(Object? value) {
  if (value is num) return value.toDouble();
  return null;
}

bool settingsJsonBool(Object? value, [bool fallback = false]) {
  if (value is bool) return value;
  return fallback;
}

int? settingsJsonNullableInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return null;
}

String? settingsJsonNullableString(Object? value) {
  if (value is String && value.isNotEmpty) return value;
  return null;
}

List<String> settingsJsonStringList(Object? value) {
  final List<String> out = <String>[];
  for (final Object? item in settingsJsonList(value)) {
    if (item is String) out.add(item);
  }
  return List<String>.unmodifiable(out);
}

// ---------------------------------------------------------------------------
// Library maintenance / migration (A4-05 / A4-06)
// ---------------------------------------------------------------------------

enum MigrationKind {
  migrate(
    'migrate',
    '让软件迁移总仓',
    '软件把已登记的素材复制到新位置、逐个校验后再切换。源目录在核验通过后仍然完整保留，本流程不会删除它。',
  ),
  relocate(
    'relocate',
    '我已经搬好了，重新定位',
    '您已经把整个总仓搬到新位置，这里只核验并切换定位。不会复制、不会清空重导，素材 ID、标签、评分与历史关联全部保留。',
  );

  const MigrationKind(this.wireValue, this.title, this.hint);

  final String wireValue;
  final String title;
  final String hint;

  static MigrationKind fromWire(String? value) {
    return value == 'relocate' ? MigrationKind.relocate : MigrationKind.migrate;
  }
}

@immutable
class MigrationCapabilityCount {
  const MigrationCapabilityCount({
    required this.capability,
    required this.count,
  });

  factory MigrationCapabilityCount.fromJson(Map<String, Object?> json) {
    return MigrationCapabilityCount(
      capability: settingsJsonString(json['capability']),
      count: settingsJsonInt(json['count']),
    );
  }

  final String capability;
  final int count;
}

@immutable
class MigrationTaskImpact {
  const MigrationTaskImpact({
    required this.runningOperations,
    required this.runningByCapability,
    required this.pendingAiBatches,
    required this.importRunning,
    required this.refillRunning,
    required this.runningExports,
    required this.blocking,
    required this.messages,
  });

  factory MigrationTaskImpact.fromJson(Map<String, Object?> json) {
    final List<MigrationCapabilityCount> byCapability =
        <MigrationCapabilityCount>[];
    for (final Object? entry in settingsJsonList(json['runningByCapability'])) {
      final Map<String, Object?>? map = settingsJsonMap(entry);
      if (map != null) {
        byCapability.add(MigrationCapabilityCount.fromJson(map));
      }
    }
    return MigrationTaskImpact(
      runningOperations: settingsJsonInt(json['runningOperations']),
      runningByCapability: List<MigrationCapabilityCount>.unmodifiable(
        byCapability,
      ),
      pendingAiBatches: settingsJsonInt(json['pendingAiBatches']),
      importRunning: settingsJsonBool(json['importRunning']),
      refillRunning: settingsJsonBool(json['refillRunning']),
      runningExports: settingsJsonInt(json['runningExports']),
      blocking: settingsJsonBool(json['blocking']),
      messages: settingsJsonStringList(json['messages']),
    );
  }

  final int runningOperations;
  final List<MigrationCapabilityCount> runningByCapability;
  final int pendingAiBatches;
  final bool importRunning;
  final bool refillRunning;
  final int runningExports;
  final bool blocking;
  final List<String> messages;

  /// Messages that explain a blocker; the trailing suspended-write hint is
  /// informational and never highlighted as a blocker.
  bool isBlockerMessage(int index) => blocking && index < messages.length - 1;
}

@immutable
class MigrationWarning {
  const MigrationWarning({required this.code, required this.message});

  factory MigrationWarning.fromJson(Map<String, Object?> json) {
    return MigrationWarning(
      code: settingsJsonString(json['code']),
      message: settingsJsonString(json['message']),
    );
  }

  final String code;
  final String message;
}

@immutable
class MigrationPreflight {
  const MigrationPreflight({
    required this.runId,
    required this.kind,
    required this.libraryId,
    required this.sourceRoot,
    required this.targetRoot,
    required this.totalItems,
    required this.totalBytes,
    required this.targetFreeBytes,
    required this.notes,
    required this.warnings,
    required this.impact,
  });

  factory MigrationPreflight.fromJson(Map<String, Object?> json) {
    final List<MigrationWarning> warnings = <MigrationWarning>[];
    for (final Object? entry in settingsJsonList(json['warnings'])) {
      final Map<String, Object?>? map = settingsJsonMap(entry);
      if (map != null) warnings.add(MigrationWarning.fromJson(map));
    }
    final Map<String, Object?>? impactMap = settingsJsonMap(json['impact']);
    return MigrationPreflight(
      runId: settingsJsonString(json['runId']),
      kind: settingsJsonString(json['kind'], 'migrate'),
      libraryId: settingsJsonString(json['libraryId']),
      sourceRoot: settingsJsonString(json['sourceRoot']),
      targetRoot: settingsJsonString(json['targetRoot']),
      totalItems: settingsJsonInt(json['totalItems']),
      totalBytes: settingsJsonInt(json['totalBytes']),
      targetFreeBytes: settingsJsonNullableInt(json['targetFreeBytes']),
      notes: settingsJsonStringList(json['notes']),
      warnings: List<MigrationWarning>.unmodifiable(warnings),
      impact: impactMap == null
          ? const MigrationTaskImpact(
              runningOperations: 0,
              runningByCapability: <MigrationCapabilityCount>[],
              pendingAiBatches: 0,
              importRunning: false,
              refillRunning: false,
              runningExports: 0,
              blocking: false,
              messages: <String>[],
            )
          : MigrationTaskImpact.fromJson(impactMap),
    );
  }

  final String runId;
  final String kind;
  final String libraryId;
  final String sourceRoot;
  final String targetRoot;
  final int totalItems;
  final int totalBytes;
  final int? targetFreeBytes;
  final List<String> notes;
  final List<MigrationWarning> warnings;
  final MigrationTaskImpact impact;
}

@immutable
class MigrationItem {
  const MigrationItem({
    required this.itemId,
    required this.relativePath,
    required this.byteSize,
    required this.state,
    required this.errorCode,
  });

  factory MigrationItem.fromJson(Map<String, Object?> json) {
    return MigrationItem(
      itemId: settingsJsonString(json['itemId']),
      relativePath: settingsJsonString(json['relativePath']),
      byteSize: settingsJsonInt(json['byteSize']),
      state: settingsJsonString(json['state'], 'pending'),
      errorCode: settingsJsonNullableString(json['errorCode']),
    );
  }

  final String itemId;
  final String relativePath;
  final int byteSize;
  final String state;
  final String? errorCode;

  bool get isFailed => state == 'failed';

  /// `outcome_unknown` is never replayed by resume; it is surfaced as an
  /// explicit result-unknown row for manual verification.
  bool get isOutcomeUnknown => state == 'outcome_unknown';
}

@immutable
class MigrationReport {
  const MigrationReport({
    required this.runId,
    required this.kind,
    required this.phase,
    required this.sourceRoot,
    required this.targetRoot,
    required this.totalItems,
    required this.verifiedItems,
    required this.failedItems,
    required this.errorCode,
    required this.errorMessage,
    required this.failed,
    required this.items,
  });

  factory MigrationReport.fromJson(Map<String, Object?> json) {
    final List<MigrationItem> items = <MigrationItem>[];
    for (final Object? entry in settingsJsonList(json['items'])) {
      final Map<String, Object?>? map = settingsJsonMap(entry);
      if (map != null) items.add(MigrationItem.fromJson(map));
    }
    final List<MigrationItem> failed = <MigrationItem>[];
    for (final Object? entry in settingsJsonList(json['failed'])) {
      final Map<String, Object?>? map = settingsJsonMap(entry);
      if (map != null) failed.add(MigrationItem.fromJson(map));
    }
    return MigrationReport(
      runId: settingsJsonString(json['runId']),
      kind: settingsJsonString(json['kind'], 'migrate'),
      phase: settingsJsonString(json['phase'], 'preparing'),
      sourceRoot: settingsJsonString(json['sourceRoot']),
      targetRoot: settingsJsonString(json['targetRoot']),
      totalItems: settingsJsonInt(json['totalItems']),
      verifiedItems: settingsJsonInt(json['verifiedItems']),
      failedItems: settingsJsonInt(json['failedItems']),
      errorCode: settingsJsonNullableString(json['errorCode']),
      errorMessage: settingsJsonNullableString(json['errorMessage']),
      failed: List<MigrationItem>.unmodifiable(failed),
      items: List<MigrationItem>.unmodifiable(items),
    );
  }

  final String runId;
  final String kind;
  final String phase;
  final String sourceRoot;
  final String targetRoot;
  final int totalItems;
  final int verifiedItems;
  final int failedItems;
  final String? errorCode;
  final String? errorMessage;
  final List<MigrationItem> failed;
  final List<MigrationItem> items;

  bool get isInProgress => phase == 'preparing' || phase == 'copying';

  /// Phases after the locator switch are resumed through
  /// `resume_library_migration`, never by starting a fresh run.
  bool get isResumable => phase == 'switched' || phase == 'cleaning';

  bool get needsFreshRun => phase == 'failed' || phase == 'aborted';

  List<MigrationItem> get unresolvedItems => items
      .where((MigrationItem item) => item.isOutcomeUnknown)
      .toList(growable: false);
}

@immutable
class LibraryMaintenanceStatus {
  const LibraryMaintenanceStatus({
    required this.active,
    required this.reason,
    required this.migration,
  });

  factory LibraryMaintenanceStatus.fromJson(Map<String, Object?> json) {
    final Map<String, Object?>? migrationMap = settingsJsonMap(
      json['migration'],
    );
    return LibraryMaintenanceStatus(
      // `active` is taken verbatim from the backend status; it is never
      // derived from phase or migration presence, so the gate stays closed
      // until startup reconciliation releases it.
      active: json['active'] == true,
      reason: settingsJsonNullableString(json['reason']),
      migration: migrationMap == null
          ? null
          : MigrationReport.fromJson(migrationMap),
    );
  }

  final bool active;
  final String? reason;
  final MigrationReport? migration;

  String get reasonLabel {
    final String? value = reason?.trim();
    return value == null || value.isEmpty ? '总仓维护进行中' : value;
  }
}

String migrationPhaseLabel(String phase) {
  switch (phase) {
    case 'preparing':
      return '准备中';
    case 'copying':
      return '复制中';
    case 'switched':
      return '已切换定位，待收尾';
    case 'cleaning':
      return '收尾中';
    case 'completed':
      return '已完成';
    case 'failed':
      return '失败';
    case 'aborted':
      return '已取消';
    default:
      return phase;
  }
}

String migrationItemErrorLabel(MigrationItem item) {
  switch (item.errorCode) {
    case 'FILE_MISSING':
      return '文件不存在';
    case 'CHECKSUM_MISMATCH':
      return '内容校验不一致';
    case 'PERMISSION_DENIED':
      return '无权限读写';
    case 'IO_ERROR':
      return '读写失败';
    case 'INTERRUPTED':
      return '被中断';
    case 'LIBRARY_CHANGED':
      return '总仓已变化';
  }
  if (item.errorCode != null && item.errorCode!.isNotEmpty) {
    return '${item.errorCode}';
  }
  return '未通过核验';
}

String migrationNextStepHint(MigrationReport report, int failedCount) {
  switch (report.phase) {
    case 'completed':
      return failedCount > 0
          ? '总仓位置已切换，但有文件没通过核验。请在素材库里按「定位未核验」筛选，逐项重新核验后再处置旧目录。'
          : '总仓位置已切换完成。原位置的文件与目录都还在，本应用没有删除它们；确认新位置正常后您可以自行处置旧目录。';
    case 'failed':
      return '总仓位置没有改变，源目录仍然完整可用。请按上面的原因处理后重新检查并开始；已复制的文件会在重试时复用，不必从头再来。';
    case 'aborted':
      return '本次迁移已取消，总仓位置没有改变。您可以重新检查后再次开始。';
    case 'switched':
    case 'cleaning':
      return '定位已经切换，只剩收尾没做完。请点「继续收尾」，不要新建一次迁移。';
    default:
      return '迁移仍在进行中：正在复制的那一个文件会写完再停，不会留下半截文件。';
  }
}

String formatBytes(num? bytes) {
  if (bytes == null || !bytes.isFinite || bytes <= 0) return '0 B';
  const List<String> units = <String>['B', 'KiB', 'MiB', 'GiB', 'TiB'];
  double value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit += 1;
  }
  return unit == 0
      ? '${value.toStringAsFixed(0)} ${units[unit]}'
      : '${value.toStringAsFixed(1)} ${units[unit]}';
}

// ---------------------------------------------------------------------------
// AI connections / bindings / agent proxy
// ---------------------------------------------------------------------------

@immutable
class AiConnection {
  const AiConnection({
    required this.id,
    required this.name,
    required this.deployment,
    required this.protocol,
    required this.baseUrl,
    required this.model,
    required this.maxConcurrency,
    required this.requestsPerMinute,
    required this.requestsPerHour,
    required this.hasKey,
    required this.credentialStatus,
    required this.credentialMessage,
    required this.enabled,
  });

  factory AiConnection.fromJson(Map<String, Object?> json) {
    return AiConnection(
      id: settingsJsonString(json['id']),
      name: settingsJsonString(json['name']),
      deployment: settingsJsonString(json['deployment'], 'cloud'),
      protocol: settingsJsonString(json['protocol'], 'openai_chat'),
      baseUrl: settingsJsonString(json['baseUrl']),
      model: settingsJsonString(json['model']),
      maxConcurrency: settingsJsonInt(json['maxConcurrency']),
      requestsPerMinute: settingsJsonInt(json['requestsPerMinute']),
      requestsPerHour: settingsJsonInt(json['requestsPerHour']),
      hasKey: settingsJsonBool(json['hasKey']),
      credentialStatus: settingsJsonString(json['credentialStatus'], 'missing'),
      credentialMessage: settingsJsonNullableString(json['credentialMessage']),
      enabled: settingsJsonBool(json['enabled'], true),
    );
  }

  final String id;
  final String name;
  final String deployment;
  final String protocol;
  final String baseUrl;
  final String model;
  final int maxConcurrency;
  final int requestsPerMinute;
  final int requestsPerHour;
  final bool hasKey;

  /// Three-state credential status: `configured` | `missing` | `unavailable`.
  final String credentialStatus;
  final String? credentialMessage;
  final bool enabled;

  bool get isCloud => deployment == 'cloud';

  String get deploymentLabel => isCloud ? '在线' : '本地';

  String get protocolLabel =>
      protocol == 'anthropic_messages' ? 'Anthropic Messages' : 'OpenAI 兼容';

  /// Credential status copy; the plaintext key is never part of this DTO.
  String get credentialLabel {
    switch (credentialStatus) {
      case 'configured':
        return '密钥已配置';
      case 'unavailable':
        return '密钥不可用';
      default:
        return hasKey ? '密钥已配置' : '未配置密钥';
    }
  }

  bool get isUsableForBinding =>
      enabled && (!isCloud || credentialStatus == 'configured');
}

@immutable
class AiConnectionDraft {
  const AiConnectionDraft({
    required this.id,
    required this.name,
    required this.deployment,
    required this.protocol,
    required this.baseUrl,
    required this.model,
    this.apiKey,
    this.maxConcurrency,
    this.requestsPerMinute,
    this.requestsPerHour,
  });

  final String id;
  final String name;
  final String deployment;
  final String protocol;
  final String baseUrl;
  final String model;
  final String? apiKey;
  final int? maxConcurrency;
  final int? requestsPerMinute;
  final int? requestsPerHour;
}

@immutable
class AiUsageBindings {
  const AiUsageBindings({this.superSearch, this.tagging, this.agent});

  factory AiUsageBindings.fromJson(Map<String, Object?> json) {
    return AiUsageBindings(
      superSearch: settingsJsonNullableString(json['super_search']),
      tagging: settingsJsonNullableString(json['tagging']),
      agent: settingsJsonNullableString(json['agent']),
    );
  }

  final String? superSearch;
  final String? tagging;
  final String? agent;

  String? forUsage(String usage) {
    switch (usage) {
      case 'super_search':
        return superSearch;
      case 'tagging':
        return tagging;
      case 'agent':
        return agent;
    }
    return null;
  }

  AiUsageBindings withUsage(String usage, String? connectionId) {
    switch (usage) {
      case 'super_search':
        return AiUsageBindings(
          superSearch: connectionId,
          tagging: tagging,
          agent: agent,
        );
      case 'tagging':
        return AiUsageBindings(
          superSearch: superSearch,
          tagging: connectionId,
          agent: agent,
        );
      case 'agent':
        return AiUsageBindings(
          superSearch: superSearch,
          tagging: tagging,
          agent: connectionId,
        );
    }
    return this;
  }
}

@immutable
class SuperSearchServiceResolution {
  const SuperSearchServiceResolution({
    required this.ready,
    required this.source,
    required this.connectionId,
    required this.name,
    required this.model,
    required this.deployment,
    required this.message,
  });

  factory SuperSearchServiceResolution.fromJson(Map<String, Object?> json) {
    return SuperSearchServiceResolution(
      ready: settingsJsonBool(json['ready']),
      source: settingsJsonString(json['source'], 'automaticOnline'),
      connectionId: settingsJsonNullableString(json['connectionId']),
      name: settingsJsonNullableString(json['name']),
      model: settingsJsonNullableString(json['model']),
      deployment: settingsJsonNullableString(json['deployment']),
      message: settingsJsonNullableString(json['message']),
    );
  }

  final bool ready;

  /// `explicitBinding` | `automaticOnline`.
  final String source;
  final String? connectionId;
  final String? name;
  final String? model;
  final String? deployment;
  final String? message;

  bool get isExplicitBinding => source == 'explicitBinding';

  bool get isAutomaticOnline => source == 'automaticOnline';

  String get deploymentLabel => deployment == 'local' ? '本地' : '在线';

  String get effectiveLabel {
    if (!ready) return message ?? '当前不可用';
    final String serviceName = name ?? '未命名服务';
    final String serviceModel = model ?? '未指定模型';
    return '$serviceName · $serviceModel（$deploymentLabel）';
  }
}

@immutable
class AiConnectionTestResult {
  const AiConnectionTestResult({
    required this.ok,
    required this.statusCode,
    required this.latencyMs,
    required this.protocol,
    required this.model,
    required this.message,
  });

  factory AiConnectionTestResult.fromJson(Map<String, Object?> json) {
    return AiConnectionTestResult(
      ok: settingsJsonBool(json['ok']),
      statusCode: settingsJsonNullableInt(json['statusCode']),
      latencyMs: settingsJsonInt(json['latencyMs']),
      protocol: settingsJsonString(json['protocol']),
      model: settingsJsonString(json['model']),
      message: settingsJsonString(json['message']),
    );
  }

  final bool ok;
  final int? statusCode;
  final int latencyMs;
  final String protocol;
  final String model;
  final String message;

  String get summary {
    final String status = statusCode == null ? '' : ' · HTTP $statusCode';
    return '${ok ? '连接成功' : '连接失败'}$status · ${latencyMs}ms · ${message.isEmpty ? (ok ? '可用' : '请检查地址与密钥') : message}';
  }
}

@immutable
class AgentModelProxy {
  const AgentModelProxy({required this.proxy});

  factory AgentModelProxy.fromJson(Map<String, Object?> json) {
    return AgentModelProxy(proxy: settingsJsonString(json['proxy']));
  }

  final String proxy;
}

// ---------------------------------------------------------------------------
// Ollama managed runtime (Windows x64 only)
// ---------------------------------------------------------------------------

@immutable
class OllamaInstallStatus {
  const OllamaInstallStatus({
    required this.installed,
    required this.exePath,
    required this.version,
    required this.running,
    required this.models,
    required this.installerPath,
    required this.installerSize,
  });

  factory OllamaInstallStatus.fromJson(Map<String, Object?> json) {
    return OllamaInstallStatus(
      installed: settingsJsonBool(json['installed']),
      exePath: settingsJsonNullableString(json['exePath']),
      version: settingsJsonNullableString(json['version']),
      running: settingsJsonBool(json['running']),
      models: settingsJsonStringList(json['models']),
      installerPath: settingsJsonNullableString(json['installerPath']),
      installerSize: settingsJsonInt(json['installerSize']),
    );
  }

  final bool installed;
  final String? exePath;
  final String? version;
  final bool running;
  final List<String> models;
  final String? installerPath;
  final int installerSize;
}

@immutable
class OllamaRuntimeStatus {
  const OllamaRuntimeStatus({required this.ownership, required this.pid});

  factory OllamaRuntimeStatus.fromJson(Map<String, Object?> json) {
    final Map<String, Object?>? ownership = settingsJsonMap(json['ownership']);
    String kind = 'none';
    int? pid;
    if (ownership != null) {
      kind = settingsJsonString(ownership['kind'], 'none');
      final Map<String, Object?>? detail = settingsJsonMap(ownership['detail']);
      if (detail != null) pid = settingsJsonNullableInt(detail['pid']);
    }
    return OllamaRuntimeStatus(ownership: kind, pid: pid);
  }

  /// `external` | `appOwned` | `none`.
  final String ownership;
  final int? pid;
}

@immutable
class OllamaDownloadSource {
  const OllamaDownloadSource({
    required this.id,
    required this.label,
    required this.url,
  });

  factory OllamaDownloadSource.fromJson(Map<String, Object?> json) {
    return OllamaDownloadSource(
      id: settingsJsonString(json['id']),
      label: settingsJsonString(json['label']),
      url: settingsJsonString(json['url']),
    );
  }

  final String id;
  final String label;
  final String url;
}

@immutable
class OllamaLocalModel {
  const OllamaLocalModel({required this.name, required this.size});

  factory OllamaLocalModel.fromJson(Map<String, Object?> json) {
    return OllamaLocalModel(
      name: settingsJsonString(json['name']),
      size: settingsJsonInt(json['size']),
    );
  }

  final String name;
  final int size;
}

@immutable
class OllamaPullProgress {
  const OllamaPullProgress({
    required this.model,
    required this.status,
    required this.total,
    required this.completed,
    required this.done,
    required this.error,
  });

  factory OllamaPullProgress.fromJson(Map<String, Object?> json) {
    return OllamaPullProgress(
      model: settingsJsonString(json['model']),
      status: settingsJsonString(json['status']),
      total: settingsJsonInt(json['total']),
      completed: settingsJsonInt(json['completed']),
      done: settingsJsonBool(json['done']),
      error: settingsJsonNullableString(json['error']),
    );
  }

  final String model;
  final String status;
  final int total;
  final int completed;
  final bool done;
  final String? error;

  double? get fraction {
    if (total <= 0) return null;
    return (completed / total).clamp(0.0, 1.0).toDouble();
  }
}

@immutable
class OllamaInstallProgress {
  const OllamaInstallProgress({
    required this.phase,
    required this.downloaded,
    required this.total,
    required this.speedBps,
    required this.sourceIdx,
    required this.sourceId,
  });

  factory OllamaInstallProgress.fromJson(Map<String, Object?> json) {
    return OllamaInstallProgress(
      phase: settingsJsonString(json['phase'], 'download'),
      downloaded: settingsJsonInt(json['downloaded']),
      total: settingsJsonInt(json['total']),
      speedBps: settingsJsonInt(json['speedBps']),
      sourceIdx: settingsJsonInt(json['sourceIdx']),
      sourceId: settingsJsonString(json['sourceId']),
    );
  }

  /// `download` | `install` | `verify`.
  final String phase;
  final int downloaded;
  final int total;
  final int speedBps;
  final int sourceIdx;
  final String sourceId;

  String get phaseLabel {
    switch (phase) {
      case 'download':
        return '下载中';
      case 'install':
        return '安装中';
      case 'verify':
        return '校验中';
      default:
        return phase;
    }
  }

  double? get fraction {
    if (total <= 0) return null;
    return (downloaded / total).clamp(0.0, 1.0).toDouble();
  }
}

@immutable
class OllamaInstallLogLine {
  const OllamaInstallLogLine({
    required this.t,
    required this.level,
    required this.msg,
  });

  factory OllamaInstallLogLine.fromJson(Map<String, Object?> json) {
    return OllamaInstallLogLine(
      t: settingsJsonInt(json['t']),
      level: settingsJsonString(json['level'], 'info'),
      msg: settingsJsonString(json['msg']),
    );
  }

  final int t;
  final String level;
  final String msg;
}

// ---------------------------------------------------------------------------
// MCP bridge / pairings (A5-01)
// ---------------------------------------------------------------------------

const List<String> defaultMcpCapabilities = <String>[
  'assets.search',
  'operations.get',
];

const String mcpTrashSubmitCapability = 'assets.trash.submit';

/// Fallback publishable set used only when a sparse status payload omits the
/// `publishable` list; mirrors the frozen MCP contract (query by default,
/// trash submit opt-in; approve/resume/trash.empty never publishable).
const List<McpCapability> fallbackMcpCapabilities = <McpCapability>[
  McpCapability(
    capability: 'assets.search',
    toolName: 'tea_assets_search',
    access: 'query',
    description: '按条件检索素材，只返回脱敏引用，不含本地路径。',
    publishable: true,
  ),
  McpCapability(
    capability: 'operations.get',
    toolName: 'tea_operations_get',
    access: 'query',
    description: '查询本机任务状态与收据。',
    publishable: true,
  ),
  McpCapability(
    capability: 'assets.trash.submit',
    toolName: 'tea_assets_trash_submit',
    access: 'submit',
    description: '提交已在本界面批准的计划；外部调用永远返回 APPROVAL_REQUIRED（本协议没有批准帧）。',
    publishable: true,
  ),
];

@immutable
class McpCapability {
  const McpCapability({
    required this.capability,
    required this.toolName,
    required this.access,
    required this.description,
    required this.publishable,
  });

  factory McpCapability.fromJson(Map<String, Object?> json) {
    return McpCapability(
      capability: settingsJsonString(json['capability']),
      toolName: settingsJsonString(json['toolName']),
      access: settingsJsonString(json['access']),
      description: settingsJsonString(json['description']),
      publishable: settingsJsonBool(json['publishable'], true),
    );
  }

  final String capability;
  final String toolName;
  final String access;
  final String description;
  final bool publishable;

  String get accessLabel {
    switch (access) {
      case 'query':
        return '只读查询';
      case 'prepare':
        return '准备计划（不写入）';
      case 'submit':
        return '提交已批准的计划';
      case 'cancel':
        return '请求取消';
      default:
        return access;
    }
  }
}

@immutable
class McpPairing {
  const McpPairing({
    required this.connectionId,
    required this.label,
    required this.principalId,
    required this.capabilities,
    required this.createdAt,
    required this.updatedAt,
    required this.revokedAt,
    required this.lastUsedAt,
    required this.revoked,
  });

  factory McpPairing.fromJson(Map<String, Object?> json) {
    return McpPairing(
      connectionId: settingsJsonString(json['connectionId']),
      label: settingsJsonString(json['label']),
      principalId: settingsJsonString(json['principalId']),
      capabilities: settingsJsonStringList(json['capabilities']),
      createdAt: settingsJsonNullableInt(json['createdAt']),
      updatedAt: settingsJsonNullableInt(json['updatedAt']),
      revokedAt: settingsJsonNullableInt(json['revokedAt']),
      lastUsedAt: settingsJsonNullableInt(json['lastUsedAt']),
      revoked: settingsJsonBool(json['revoked']),
    );
  }

  final String connectionId;
  final String label;
  final String principalId;
  final List<String> capabilities;
  final int? createdAt;
  final int? updatedAt;
  final int? revokedAt;
  final int? lastUsedAt;
  final bool revoked;
}

@immutable
class McpBridgeStatus {
  const McpBridgeStatus({
    required this.enabled,
    required this.running,
    required this.platformSupported,
    required this.instance,
    required this.pipeName,
    required this.endpointPath,
    required this.sessionCount,
    required this.maxSessions,
    required this.connections,
    required this.publishable,
    required this.lastError,
  });

  factory McpBridgeStatus.fromJson(Map<String, Object?> json) {
    final List<McpPairing> connections = <McpPairing>[];
    for (final Object? entry in settingsJsonList(json['connections'])) {
      final Map<String, Object?>? map = settingsJsonMap(entry);
      if (map != null) connections.add(McpPairing.fromJson(map));
    }
    final List<McpCapability> publishable = <McpCapability>[];
    for (final Object? entry in settingsJsonList(json['publishable'])) {
      final Map<String, Object?>? map = settingsJsonMap(entry);
      if (map != null) publishable.add(McpCapability.fromJson(map));
    }
    return McpBridgeStatus(
      enabled: settingsJsonBool(json['enabled']),
      running: settingsJsonBool(json['running']),
      platformSupported: settingsJsonBool(json['platformSupported'], true),
      instance: settingsJsonString(json['instance']),
      pipeName: settingsJsonString(json['pipeName']),
      endpointPath: settingsJsonString(json['endpointPath']),
      sessionCount: settingsJsonInt(json['sessionCount']),
      maxSessions: settingsJsonInt(json['maxSessions'], 8),
      connections: List<McpPairing>.unmodifiable(connections),
      publishable: List<McpCapability>.unmodifiable(publishable),
      lastError: settingsJsonNullableString(json['lastError']),
    );
  }

  final bool enabled;
  final bool running;
  final bool platformSupported;
  final String instance;
  final String pipeName;
  final String endpointPath;
  final int sessionCount;
  final int maxSessions;
  final List<McpPairing> connections;
  final List<McpCapability> publishable;
  final String? lastError;

  List<String> get defaultSelection {
    final Set<String> publishableIds = <String>{
      for (final McpCapability capability in publishable) capability.capability,
    };
    final Iterable<String> available = publishableIds.isEmpty
        ? fallbackMcpCapabilities.map((McpCapability item) => item.capability)
        : publishableIds;
    return defaultMcpCapabilities
        .where(available.contains)
        .toList(growable: false);
  }

  /// Reorder selected capabilities by the authoritative publishable order.
  List<String> orderCapabilities(Iterable<String> selected) {
    final Set<String> wanted = selected.toSet();
    final Iterable<McpCapability> source = publishable.isEmpty
        ? fallbackMcpCapabilities
        : publishable;
    final List<String> known = source
        .map((McpCapability item) => item.capability)
        .where(wanted.contains)
        .toList(growable: false);
    final List<String> extra = wanted
        .where((String id) => !known.contains(id))
        .toList();
    return <String>[...known, ...extra];
  }
}

/// Publishable capability rows for the status; never includes approve,
/// resume or trash.empty even if a malformed payload listed them.
List<McpCapability> effectiveMcpPublishable(McpBridgeStatus status) {
  final Iterable<McpCapability> source = status.publishable.isEmpty
      ? fallbackMcpCapabilities
      : status.publishable;
  return source
      .where(
        (McpCapability item) =>
            item.publishable &&
            !isNeverPublishableMcpCapability(item.capability),
      )
      .toList(growable: false);
}

bool isNeverPublishableMcpCapability(String capability) {
  return capability == 'plans.approve' ||
      capability == 'operations.resume' ||
      capability.startsWith('trash.empty.');
}

// ---------------------------------------------------------------------------
// Tag governance
// ---------------------------------------------------------------------------

@immutable
class TagFacet {
  const TagFacet({
    required this.key,
    required this.displayName,
    required this.description,
    required this.selectionMode,
    required this.maxItems,
    required this.sortOrder,
    required this.isSystem,
    required this.status,
    required this.appliesTo,
    required this.inputMode,
    this.cfgVisibleInNavigation = true,
    this.cfgManualAssignable = true,
    this.cfgAiAssignable = false,
    this.cfgSearchable = true,
    this.facetKind = 'tag',
    this.numMin,
    this.numMax,
    this.numUnit = '',
    this.numDecimals = 0,
    this.numStep = 1,
  });

  factory TagFacet.fromJson(Map<String, Object?> json) {
    final String inputMode = settingsJsonString(
      json['inputMode'],
      'manual_only',
    );
    final bool cfgAi = settingsJsonBool(
      json['cfgAiAssignable'],
      inputMode == 'ai_and_manual',
    );
    return TagFacet(
      key: settingsJsonString(json['key']),
      displayName: settingsJsonString(json['displayName']),
      description: settingsJsonString(json['description']),
      selectionMode: settingsJsonString(json['selectionMode'], 'single'),
      maxItems: settingsJsonNullableInt(json['maxItems']),
      sortOrder: settingsJsonInt(json['sortOrder']),
      isSystem: settingsJsonBool(json['isSystem']),
      status: settingsJsonString(json['status'], 'active'),
      appliesTo: settingsJsonString(json['appliesTo'], 'all'),
      inputMode: inputMode,
      cfgVisibleInNavigation: settingsJsonBool(
        json['cfgVisibleInNavigation'],
        true,
      ),
      cfgManualAssignable: settingsJsonBool(json['cfgManualAssignable'], true),
      cfgAiAssignable: cfgAi,
      cfgSearchable: settingsJsonBool(json['cfgSearchable'], true),
      facetKind: settingsJsonString(json['facetKind'], 'tag'),
      numMin: settingsJsonDouble(json['numMin']),
      numMax: settingsJsonDouble(json['numMax']),
      numUnit: settingsJsonString(json['numUnit']),
      numDecimals: settingsJsonInt(json['numDecimals']),
      numStep: settingsJsonDouble(json['numStep']) ?? 1,
    );
  }

  final String key;
  final String displayName;
  final String description;
  final String selectionMode;
  final int? maxItems;
  final int sortOrder;
  final bool isSystem;
  final String status;
  final String appliesTo;
  final String inputMode;
  final bool cfgVisibleInNavigation;
  final bool cfgManualAssignable;
  final bool cfgAiAssignable;
  final bool cfgSearchable;
  final String facetKind;
  final double? numMin;
  final double? numMax;
  final String numUnit;
  final int numDecimals;
  final double numStep;

  bool get isActive => status == 'active';

  bool get isNumberFacet => facetKind == 'number';

  /// 画面摘要（description）不属于分类筛选，不参与分面管理操作。
  bool get isSummaryFacet => key == 'description';

  /// `color` / `custom` 是内部兼容分类，管理 UI 不显示。
  bool get isInternalFacet => isInternalTagFacetKey(key);

  /// 仅五个公开内置 AI 分面（`subject` / `scene` / `composition` /
  /// `lighting` / `people`）可在分面管理里编辑、停用与恢复。
  bool get isPublicSystemAiFacet =>
      isSystem && coreSystemAiFacetKeys.contains(key);

  bool get isManagedByBackendInternally => isSystem && !isPublicSystemAiFacet;

  TagFacet copyWith({
    String? key,
    String? displayName,
    String? description,
    String? selectionMode,
    Object? maxItems = _unsetTagFacet,
    int? sortOrder,
    bool? isSystem,
    String? status,
    String? appliesTo,
    String? inputMode,
    bool? cfgVisibleInNavigation,
    bool? cfgManualAssignable,
    bool? cfgAiAssignable,
    bool? cfgSearchable,
    String? facetKind,
    Object? numMin = _unsetTagFacet,
    Object? numMax = _unsetTagFacet,
    String? numUnit,
    int? numDecimals,
    double? numStep,
  }) {
    return TagFacet(
      key: key ?? this.key,
      displayName: displayName ?? this.displayName,
      description: description ?? this.description,
      selectionMode: selectionMode ?? this.selectionMode,
      maxItems: identical(maxItems, _unsetTagFacet)
          ? this.maxItems
          : maxItems as int?,
      sortOrder: sortOrder ?? this.sortOrder,
      isSystem: isSystem ?? this.isSystem,
      status: status ?? this.status,
      appliesTo: appliesTo ?? this.appliesTo,
      inputMode: inputMode ?? this.inputMode,
      cfgVisibleInNavigation:
          cfgVisibleInNavigation ?? this.cfgVisibleInNavigation,
      cfgManualAssignable: cfgManualAssignable ?? this.cfgManualAssignable,
      cfgAiAssignable: cfgAiAssignable ?? this.cfgAiAssignable,
      cfgSearchable: cfgSearchable ?? this.cfgSearchable,
      facetKind: facetKind ?? this.facetKind,
      numMin: identical(numMin, _unsetTagFacet)
          ? this.numMin
          : numMin as double?,
      numMax: identical(numMax, _unsetTagFacet)
          ? this.numMax
          : numMax as double?,
      numUnit: numUnit ?? this.numUnit,
      numDecimals: numDecimals ?? this.numDecimals,
      numStep: numStep ?? this.numStep,
    );
  }
}

const Object _unsetTagFacet = Object();

const Set<String> coreSystemAiFacetKeys = <String>{
  'subject',
  'scene',
  'composition',
  'lighting',
  'people',
};

bool isInternalTagFacetKey(String key) => key == 'color' || key == 'custom';

bool isReservedTagFacetKey(String key) =>
    key == 'description' ||
    isInternalTagFacetKey(key) ||
    coreSystemAiFacetKeys.contains(key);

/// 与 Rust `FacetSaveInput` 对齐的原子保存/创建请求。
@immutable
class FacetSaveRequest {
  const FacetSaveRequest({
    required this.key,
    required this.displayName,
    required this.description,
    required this.inputMode,
    required this.selectionMode,
    required this.maxItems,
    required this.appliesTo,
    required this.facetKind,
    required this.numMin,
    required this.numMax,
    required this.numUnit,
    required this.numDecimals,
    required this.numStep,
  });

  final String key;
  final String displayName;
  final String description;
  final String inputMode;
  final String selectionMode;
  final int? maxItems;
  final String appliesTo;
  final String facetKind;
  final double? numMin;
  final double? numMax;
  final String numUnit;
  final int numDecimals;
  final double numStep;

  Map<String, Object?> toJson() => <String, Object?>{
    'key': key,
    'displayName': displayName,
    'description': description,
    'inputMode': inputMode,
    'selectionMode': selectionMode,
    'maxItems': maxItems,
    'appliesTo': appliesTo,
    'facetKind': facetKind,
    'numMin': numMin,
    'numMax': numMax,
    'numUnit': numUnit,
    'numDecimals': numDecimals,
    'numStep': numStep,
  };
}

@immutable
class FacetImpact {
  const FacetImpact({
    required this.tagCount,
    required this.assetCount,
    required this.aiSuggestionItemCount,
    required this.tagOpCount,
    required this.aliasCount,
    required this.numberCount,
  });

  factory FacetImpact.fromJson(Map<String, Object?> json) {
    return FacetImpact(
      tagCount: settingsJsonInt(json['tagCount']),
      assetCount: settingsJsonInt(json['assetCount']),
      aiSuggestionItemCount: settingsJsonInt(json['aiSuggestionItemCount']),
      tagOpCount: settingsJsonInt(json['tagOpCount']),
      aliasCount: settingsJsonInt(json['aliasCount']),
      numberCount: settingsJsonInt(json['numberCount']),
    );
  }

  final int tagCount;
  final int assetCount;
  final int aiSuggestionItemCount;
  final int tagOpCount;
  final int aliasCount;
  final int numberCount;
}

@immutable
class FacetDeleteReport {
  const FacetDeleteReport({
    required this.tagsDeleted,
    required this.unlinked,
    required this.opsDeleted,
    required this.itemsDeleted,
    required this.numbersDeleted,
  });

  factory FacetDeleteReport.fromJson(Map<String, Object?> json) {
    return FacetDeleteReport(
      tagsDeleted: settingsJsonInt(json['tagsDeleted']),
      unlinked: settingsJsonInt(json['unlinked']),
      opsDeleted: settingsJsonInt(json['opsDeleted']),
      itemsDeleted: settingsJsonInt(json['itemsDeleted']),
      numbersDeleted: settingsJsonInt(json['numbersDeleted']),
    );
  }

  final int tagsDeleted;
  final int unlinked;
  final int opsDeleted;
  final int itemsDeleted;
  final int numbersDeleted;

  String get summary {
    final List<String> parts = <String>[
      '标签 $tagsDeleted 个',
      '素材关联 $unlinked 条',
    ];
    if (opsDeleted > 0) parts.add('操作流水 $opsDeleted 条');
    if (itemsDeleted > 0) parts.add('AI 候选 $itemsDeleted 条');
    if (numbersDeleted > 0) parts.add('数值记录 $numbersDeleted 条');
    return parts.join('、');
  }
}

@immutable
class FacetConvertedValue {
  const FacetConvertedValue({
    required this.tagId,
    required this.name,
    required this.value,
  });

  factory FacetConvertedValue.fromJson(Map<String, Object?> json) {
    return FacetConvertedValue(
      tagId: settingsJsonInt(json['tagId']),
      name: settingsJsonString(json['name']),
      value: settingsJsonDouble(json['value']) ?? 0,
    );
  }

  final int tagId;
  final String name;
  final double value;
}

@immutable
class FacetAmbiguousEntry {
  const FacetAmbiguousEntry({
    required this.tagId,
    required this.name,
    required this.reason,
  });

  factory FacetAmbiguousEntry.fromJson(Map<String, Object?> json) {
    return FacetAmbiguousEntry(
      tagId: settingsJsonInt(json['tagId']),
      name: settingsJsonString(json['name']),
      reason: settingsJsonString(json['reason']),
    );
  }

  final int tagId;
  final String name;
  final String reason;
}

@immutable
class FacetUnparseableEntry {
  const FacetUnparseableEntry({
    required this.tagId,
    required this.name,
    required this.assetCount,
  });

  factory FacetUnparseableEntry.fromJson(Map<String, Object?> json) {
    return FacetUnparseableEntry(
      tagId: settingsJsonInt(json['tagId']),
      name: settingsJsonString(json['name']),
      assetCount: settingsJsonInt(json['assetCount']),
    );
  }

  final int tagId;
  final String name;
  final int assetCount;
}

@immutable
class FacetConflictCandidate {
  const FacetConflictCandidate({
    required this.tagId,
    required this.value,
    required this.reviewState,
  });

  final int tagId;
  final double value;
  final String reviewState;
}

@immutable
class FacetConflictEntry {
  const FacetConflictEntry({required this.assetId, required this.candidates});

  factory FacetConflictEntry.fromJson(Map<String, Object?> json) {
    final List<FacetConflictCandidate> candidates = <FacetConflictCandidate>[];
    for (final Object? raw in settingsJsonList(json['candidates'])) {
      final List<Object?> tuple = settingsJsonList(raw);
      if (tuple.isEmpty) continue;
      candidates.add(
        FacetConflictCandidate(
          tagId: settingsJsonInt(tuple.isNotEmpty ? tuple[0] : null),
          value: tuple.length > 1 ? settingsJsonDouble(tuple[1]) ?? 0 : 0,
          reviewState: tuple.length > 2 ? settingsJsonString(tuple[2]) : '',
        ),
      );
    }
    return FacetConflictEntry(
      assetId: settingsJsonInt(json['assetId']),
      candidates: List<FacetConflictCandidate>.unmodifiable(candidates),
    );
  }

  final int assetId;
  final List<FacetConflictCandidate> candidates;
}

@immutable
class FacetConversionReport {
  const FacetConversionReport({
    required this.facetKey,
    required this.parsed,
    required this.ambiguous,
    required this.unparseable,
    required this.conflicts,
    required this.hierarchyLoss,
    required this.aliasLoss,
    required this.pendingRejected,
  });

  factory FacetConversionReport.fromJson(Map<String, Object?> json) {
    return FacetConversionReport(
      facetKey: settingsJsonString(json['facetKey']),
      parsed: <FacetConvertedValue>[
        for (final Object? item in settingsJsonList(json['parsed']))
          if (settingsJsonMap(item) case final Map<String, Object?> map)
            FacetConvertedValue.fromJson(map),
      ],
      ambiguous: <FacetAmbiguousEntry>[
        for (final Object? item in settingsJsonList(json['ambiguous']))
          if (settingsJsonMap(item) case final Map<String, Object?> map)
            FacetAmbiguousEntry.fromJson(map),
      ],
      unparseable: <FacetUnparseableEntry>[
        for (final Object? item in settingsJsonList(json['unparseable']))
          if (settingsJsonMap(item) case final Map<String, Object?> map)
            FacetUnparseableEntry.fromJson(map),
      ],
      conflicts: <FacetConflictEntry>[
        for (final Object? item in settingsJsonList(json['conflicts']))
          if (settingsJsonMap(item) case final Map<String, Object?> map)
            FacetConflictEntry.fromJson(map),
      ],
      hierarchyLoss: settingsJsonInt(json['hierarchyLoss']),
      aliasLoss: settingsJsonInt(json['aliasLoss']),
      pendingRejected: settingsJsonInt(json['pendingRejected']),
    );
  }

  final String facetKey;
  final List<FacetConvertedValue> parsed;
  final List<FacetAmbiguousEntry> ambiguous;
  final List<FacetUnparseableEntry> unparseable;
  final List<FacetConflictEntry> conflicts;
  final int hierarchyLoss;
  final int aliasLoss;
  final int pendingRejected;

  bool get blocked => conflicts.isNotEmpty || ambiguous.isNotEmpty;
}

@immutable
class TagGovernanceRow {
  const TagGovernanceRow({
    required this.facetKey,
    required this.tagCount,
    required this.activeTagCount,
    required this.deprecatedTagCount,
    required this.linkedAssetCount,
    required this.aliasCount,
    required this.pendingAiItemCount,
  });

  factory TagGovernanceRow.fromJson(Map<String, Object?> json) {
    return TagGovernanceRow(
      facetKey: settingsJsonString(json['facetKey']),
      tagCount: settingsJsonInt(json['tagCount']),
      activeTagCount: settingsJsonInt(json['activeTagCount']),
      deprecatedTagCount: settingsJsonInt(json['deprecatedTagCount']),
      linkedAssetCount: settingsJsonInt(json['linkedAssetCount']),
      aliasCount: settingsJsonInt(json['aliasCount']),
      pendingAiItemCount: settingsJsonInt(json['pendingAiItemCount']),
    );
  }

  final String facetKey;
  final int tagCount;
  final int activeTagCount;
  final int deprecatedTagCount;
  final int linkedAssetCount;
  final int aliasCount;
  final int pendingAiItemCount;
}

@immutable
class DuplicateMember {
  const DuplicateMember({
    required this.tagId,
    required this.name,
    required this.assetCount,
  });

  factory DuplicateMember.fromJson(Map<String, Object?> json) {
    return DuplicateMember(
      tagId: settingsJsonInt(json['tagId']),
      name: settingsJsonString(json['name']),
      assetCount: settingsJsonInt(json['assetCount']),
    );
  }

  final int tagId;
  final String name;
  final int assetCount;
}

@immutable
class DuplicateGroup {
  const DuplicateGroup({required this.facetKey, required this.members});

  factory DuplicateGroup.fromJson(Map<String, Object?> json) {
    final List<DuplicateMember> members = <DuplicateMember>[];
    for (final Object? entry in settingsJsonList(json['members'])) {
      final Map<String, Object?>? map = settingsJsonMap(entry);
      if (map != null) members.add(DuplicateMember.fromJson(map));
    }
    return DuplicateGroup(
      facetKey: settingsJsonString(json['facetKey']),
      members: List<DuplicateMember>.unmodifiable(members),
    );
  }

  final String facetKey;
  final List<DuplicateMember> members;
}

// ---------------------------------------------------------------------------
// Backup / reset
// ---------------------------------------------------------------------------

@immutable
class ResetSelection {
  const ResetSelection({
    this.assets = false,
    this.assetFiles = false,
    this.exportTasks = false,
    this.tags = false,
    this.aiTasks = false,
    this.aiConnections = false,
    this.preferences = false,
    this.searchState = false,
    this.caches = false,
    this.logs = false,
  });

  final bool assets;
  final bool assetFiles;
  final bool exportTasks;
  final bool tags;
  final bool aiTasks;
  final bool aiConnections;
  final bool preferences;
  final bool searchState;
  final bool caches;
  final bool logs;

  bool get any =>
      assets ||
      assetFiles ||
      exportTasks ||
      tags ||
      aiTasks ||
      aiConnections ||
      preferences ||
      searchState ||
      caches ||
      logs;

  bool get allSelected =>
      assets &&
      assetFiles &&
      exportTasks &&
      tags &&
      aiTasks &&
      aiConnections &&
      preferences &&
      searchState &&
      caches &&
      logs;

  bool get destructive => assetFiles || allSelected;

  /// Required typed confirmation phrase for destructive selections.
  String? get requiredPhrase {
    if (allSelected) return '恢复出厂设置';
    if (assetFiles) return '删除原文件';
    return null;
  }

  /// Whether the local `ui_prefs.json` should be cleared through the F5
  /// preferences contract after a successful reset.
  bool get clearsUiPrefs => preferences || searchState || tags;

  ResetSelection copyWith({
    bool? assets,
    bool? assetFiles,
    bool? exportTasks,
    bool? tags,
    bool? aiTasks,
    bool? aiConnections,
    bool? preferences,
    bool? searchState,
    bool? caches,
    bool? logs,
  }) {
    return ResetSelection(
      assets: assets ?? this.assets,
      assetFiles: assetFiles ?? this.assetFiles,
      exportTasks: exportTasks ?? this.exportTasks,
      tags: tags ?? this.tags,
      aiTasks: aiTasks ?? this.aiTasks,
      aiConnections: aiConnections ?? this.aiConnections,
      preferences: preferences ?? this.preferences,
      searchState: searchState ?? this.searchState,
      caches: caches ?? this.caches,
      logs: logs ?? this.logs,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'assets': assets,
    'assetFiles': assetFiles,
    'exportTasks': exportTasks,
    'tags': tags,
    'aiTasks': aiTasks,
    'aiConnections': aiConnections,
    'preferences': preferences,
    'searchState': searchState,
    'caches': caches,
    'logs': logs,
  };

  static ResetSelection all() => const ResetSelection(
    assets: true,
    assetFiles: true,
    exportTasks: true,
    tags: true,
    aiTasks: true,
    aiConnections: true,
    preferences: true,
    searchState: true,
    caches: true,
    logs: true,
  );
}

@immutable
class ResetReport {
  const ResetReport({
    required this.assetsDeleted,
    required this.assetFilesDeleted,
    required this.assetFilesFailed,
    required this.exportTasksDeleted,
    required this.tagsDeleted,
    required this.aiTasksDeleted,
    required this.connectionsDeleted,
    required this.preferencesReset,
    required this.searchStateReset,
    required this.cacheFilesDeleted,
    required this.logFilesDeleted,
  });

  factory ResetReport.fromJson(Map<String, Object?> json) {
    return ResetReport(
      assetsDeleted: settingsJsonInt(json['assetsDeleted']),
      assetFilesDeleted: settingsJsonInt(json['assetFilesDeleted']),
      assetFilesFailed: settingsJsonInt(json['assetFilesFailed']),
      exportTasksDeleted: settingsJsonInt(json['exportTasksDeleted']),
      tagsDeleted: settingsJsonInt(json['tagsDeleted']),
      aiTasksDeleted: settingsJsonInt(json['aiTasksDeleted']),
      connectionsDeleted: settingsJsonInt(json['connectionsDeleted']),
      preferencesReset: settingsJsonBool(json['preferencesReset']),
      searchStateReset: settingsJsonBool(json['searchStateReset']),
      cacheFilesDeleted: settingsJsonInt(json['cacheFilesDeleted']),
      logFilesDeleted: settingsJsonInt(json['logFilesDeleted']),
    );
  }

  final int assetsDeleted;
  final int assetFilesDeleted;
  final int assetFilesFailed;
  final int exportTasksDeleted;
  final int tagsDeleted;
  final int aiTasksDeleted;
  final int connectionsDeleted;
  final bool preferencesReset;
  final bool searchStateReset;
  final int cacheFilesDeleted;
  final int logFilesDeleted;

  String get summary {
    final List<String> parts = <String>[];
    if (assetsDeleted > 0) parts.add('素材 $assetsDeleted 条');
    if (assetFilesDeleted > 0) parts.add('原始文件 $assetFilesDeleted 个');
    if (assetFilesFailed > 0) {
      parts.add('原始文件删除失败 $assetFilesFailed 个（记录已保留）');
    }
    if (exportTasksDeleted > 0) parts.add('导出任务记录 $exportTasksDeleted 条');
    if (tagsDeleted > 0) parts.add('标签 $tagsDeleted 条');
    if (aiTasksDeleted > 0) parts.add('AI 任务记录 $aiTasksDeleted 条');
    if (connectionsDeleted > 0) parts.add('AI 服务配置 $connectionsDeleted 个');
    if (preferencesReset) parts.add('设置已恢复默认');
    if (searchStateReset) parts.add('搜索条件已清除');
    if (cacheFilesDeleted > 0) parts.add('缓存文件 $cacheFilesDeleted 个');
    if (logFilesDeleted > 0) parts.add('诊断日志 $logFilesDeleted 个');
    return parts.isEmpty ? '重置完成：所选数据本来就是空的' : '重置完成：已清除${parts.join('，')}';
  }
}

// ---------------------------------------------------------------------------
// Error presentation (branch on TeaAppError.code only)
// ---------------------------------------------------------------------------

String describeSettingsError(Object error) {
  final TeaAppError normalized = _normalizeSettingsError(error);
  switch (normalized.code) {
    case TeaErrorCodes.maintenanceActive:
      return '总仓维护中（MAINTENANCE_ACTIVE）：${normalized.message}';
    case pairingRevokedCode:
      return '配对已撤销（PAIRING_REVOKED）：${normalized.message}';
    case TeaErrorCodes.unsupported:
      return '当前平台不支持（UNSUPPORTED）：${normalized.message}';
    case TeaErrorCodes.conflict:
      return '操作冲突（CONFLICT）：${normalized.message}';
    case TeaErrorCodes.notFound:
      return '未找到（NOT_FOUND）：${normalized.message}';
    case TeaErrorCodes.invalidArg:
      return '参数无效（INVALID_ARG）：${normalized.message}';
    case TeaErrorCodes.cancelled:
      return '已取消（CANCELLED）：${normalized.message}';
    case TeaErrorCodes.timeout:
      return '操作超时（TIMEOUT）：${normalized.message}';
    case TeaErrorCodes.fileLocked:
      return '文件被占用（FILE_LOCKED）：${normalized.message}';
    case TeaErrorCodes.unauthorized:
      return '未授权（UNAUTHORIZED）：${normalized.message}';
    default:
      return '${normalized.message}（${normalized.code}）';
  }
}

const String pairingRevokedCode = 'PAIRING_REVOKED';

TeaAppError _normalizeSettingsError(Object error) {
  if (error is TeaAppError) return error;
  if (error is BridgeFailure) {
    return TeaAppError.from(error, requestId: 'settings', durationMs: 0);
  }
  return TeaAppError.from(error, requestId: 'settings', durationMs: 0);
}

String? settingsErrorCode(Object? error) {
  if (error == null) return null;
  if (error is TeaAppError) return error.code;
  if (error is BridgeFailure) return error.code;
  return null;
}

bool isMaintenanceActiveError(Object? error) =>
    settingsErrorCode(error) == TeaErrorCodes.maintenanceActive;

bool isUnsupportedError(Object? error) =>
    settingsErrorCode(error) == TeaErrorCodes.unsupported;

String formatPercent(double? fraction) {
  if (fraction == null || !fraction.isFinite) return '--';
  return '${(fraction.clamp(0.0, 1.0) * 100).round()}%';
}
