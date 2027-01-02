import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:teacell_ai_media_manager/core/contracts/ai_tagging_contract.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

/// Decoded JSON helpers that keep the bridge DTO parsing tolerant of missing
/// optional fields while remaining strict about required structures.
Map<String, Object?>? aiJsonMap(Object? value) {
  if (value is! Map) return null;
  final Map<String, Object?> out = <String, Object?>{};
  value.forEach((Object? key, Object? item) {
    if (key is String) out[key] = item;
  });
  return out;
}

List<Object?>? aiJsonList(Object? value) {
  if (value is! List) return null;
  return List<Object?>.of(value);
}

String aiJsonString(Object? value, [String fallback = '']) {
  return value is String ? value : fallback;
}

int aiJsonInt(Object? value, [int fallback = 0]) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

double? aiJsonDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

bool aiJsonBool(Object? value, [bool fallback = false]) {
  return value is bool ? value : fallback;
}

/// Categorized tags wire shape: `{ category: [tag, ...] }`.
typedef CategorizedTags = Map<String, List<String>>;

CategorizedTags aiTagsFromJson(Object? raw) {
  final Map<String, Object?>? map = aiJsonMap(raw);
  if (map == null) return const <String, List<String>>{};
  final Map<String, List<String>> out = <String, List<String>>{};
  map.forEach((String key, Object? value) {
    final List<Object?>? list = aiJsonList(value);
    if (list == null) return;
    final List<String> tags = <String>[
      for (final Object? entry in list)
        if (entry is String && entry.trim().isNotEmpty) entry.trim(),
    ];
    if (tags.isNotEmpty) out[key] = List<String>.unmodifiable(tags);
  });
  return Map<String, List<String>>.unmodifiable(out);
}

Map<String, Object?> aiTagsToJson(CategorizedTags tags) {
  return <String, Object?>{
    for (final MapEntry<String, List<String>> entry in tags.entries)
      if (entry.key.trim().isNotEmpty && entry.value.isNotEmpty)
        entry.key: <String>[
          for (final String tag in entry.value)
            if (tag.trim().isNotEmpty) tag.trim(),
        ],
  };
}

bool aiTagsEqual(CategorizedTags a, CategorizedTags b) {
  if (a.length != b.length) return false;
  for (final MapEntry<String, List<String>> entry in a.entries) {
    final List<String>? other = b[entry.key];
    if (other == null || other.length != entry.value.length) return false;
    for (int i = 0; i < entry.value.length; i++) {
      if (entry.value[i] != other[i]) return false;
    }
  }
  return true;
}

/// Human-readable tag line used by the review cards and edit dialog.
String aiTagsSummary(CategorizedTags tags) {
  if (tags.isEmpty) return '暂无标签';
  return tags.entries
      .map(
        (MapEntry<String, List<String>> entry) =>
            '${entry.key}：${entry.value.join('、')}',
      )
      .join(' · ');
}

/// Serializes tags into the edit dialog's line format `分类: 标签1, 标签2`.
String aiTagsToEditableText(CategorizedTags tags) {
  return tags.entries
      .map(
        (MapEntry<String, List<String>> entry) =>
            '${entry.key}: ${entry.value.join(', ')}',
      )
      .join('\n');
}

CategorizedTags aiTagsFromEditableText(String source) {
  final Map<String, List<String>> out = <String, List<String>>{};
  for (final String rawLine in source.split(RegExp(r'\r?\n'))) {
    final String line = rawLine.trim();
    if (line.isEmpty) continue;
    final int colon = line.indexOf(':');
    final int fullWidthColon = line.indexOf('：');
    int split = colon;
    if (split < 0 || (fullWidthColon >= 0 && fullWidthColon < split)) {
      split = fullWidthColon;
    }
    if (split <= 0) continue;
    final String category = line.substring(0, split).trim();
    final String namesRaw = line.substring(split + 1).trim();
    if (category.isEmpty) continue;
    final List<String> names = <String>[
      for (final String part in namesRaw.split(RegExp(r'[,，、;；]')))
        if (part.trim().isNotEmpty) part.trim(),
    ];
    if (names.isEmpty) continue;
    out[category] = names;
  }
  return Map<String, List<String>>.unmodifiable(out);
}

@immutable
class AiTaggingBatch {
  const AiTaggingBatch({
    required this.id,
    required this.status,
    required this.mode,
    required this.total,
    required this.processed,
    required this.confirmed,
    this.createdAt = 0,
    this.mergedGroups = 0,
  });

  factory AiTaggingBatch.fromJson(Map<String, Object?> json) {
    return AiTaggingBatch(
      id: aiJsonInt(json['id']),
      status: aiJsonString(json['status'], 'pending'),
      mode: aiJsonString(json['mode'], 'auto'),
      total: aiJsonInt(json['total']),
      processed: aiJsonInt(json['processed']),
      confirmed: aiJsonInt(json['confirmed']),
      createdAt: aiJsonInt(json['createdAt']),
      mergedGroups: aiJsonInt(json['mergedGroups']),
    );
  }

  final int id;
  final String status;
  final String mode;
  final int total;
  final int processed;
  final int confirmed;
  final int createdAt;
  final int mergedGroups;

  bool get isProcessing => status == 'processing';
  bool get isDone => status == 'done';
  bool get isCancelled => status == 'cancelled';

  AiTaggingBatch copyWith({
    String? status,
    int? total,
    int? processed,
    int? confirmed,
  }) {
    return AiTaggingBatch(
      id: id,
      status: status ?? this.status,
      mode: mode,
      total: total ?? this.total,
      processed: processed ?? this.processed,
      confirmed: confirmed ?? this.confirmed,
      createdAt: createdAt,
      mergedGroups: mergedGroups,
    );
  }
}

@immutable
class AiSuggestion {
  const AiSuggestion({
    required this.id,
    required this.batchId,
    required this.assetId,
    required this.assetPath,
    this.mimeType,
    this.suggestedTags = const <String, List<String>>{},
    this.status = 'pending',
    this.confirmedTags = const <String, List<String>>{},
    this.lastError,
    this.createdAt = 0,
    this.suggestedDescription = '',
    this.confirmedDescription,
    this.currentDescription = '',
  });

  factory AiSuggestion.fromJson(Map<String, Object?> json) {
    final Object? confirmedDescription = json['confirmedDescription'];
    final Object? lastError = json['lastError'];
    return AiSuggestion(
      id: aiJsonInt(json['id']),
      batchId: aiJsonInt(json['batchId']),
      assetId: aiJsonInt(json['assetId']),
      assetPath: aiJsonString(json['assetPath']),
      mimeType: json['mimeType'] is String ? json['mimeType'] as String : null,
      suggestedTags: aiTagsFromJson(json['suggestedTags']),
      status: aiJsonString(json['status'], 'pending'),
      confirmedTags: aiTagsFromJson(json['confirmedTags']),
      lastError: lastError is String && lastError.trim().isNotEmpty
          ? lastError
          : null,
      createdAt: aiJsonInt(json['createdAt']),
      suggestedDescription: aiJsonString(json['suggestedDescription']),
      confirmedDescription: confirmedDescription is String
          ? confirmedDescription
          : null,
      currentDescription: aiJsonString(json['currentDescription']),
    );
  }

  final int id;
  final int batchId;
  final int assetId;
  final String assetPath;
  final String? mimeType;
  final CategorizedTags suggestedTags;
  final String status;
  final CategorizedTags confirmedTags;
  final String? lastError;
  final int createdAt;
  final String suggestedDescription;
  final String? confirmedDescription;
  final String currentDescription;

  bool get isPending => status == 'pending';
  bool get isRejected => status == 'rejected';
  bool get isConfirmed => status == 'confirmed' || status == 'modified';

  /// Mirrors the backend confirm-all eligibility filter: pending suggestions
  /// that actually carry AI output (tags or a non-empty description).
  bool get hasSuggestion =>
      suggestedTags.isNotEmpty || suggestedDescription.trim().isNotEmpty;

  bool get isVideo =>
      (mimeType ?? '').startsWith('video/') ||
      RegExp(
        r'\.(mp4|mov|avi|mkv|webm|m4v|wmv|flv|mpg|mpeg|3gp|ts|rm|rmvb)$',
        caseSensitive: false,
      ).hasMatch(assetPath);

  String get displayName {
    final String normalized = assetPath.replaceAll('\\', '/');
    final int slash = normalized.lastIndexOf('/');
    return slash < 0 ? normalized : normalized.substring(slash + 1);
  }

  AiSuggestion copyWith({
    String? status,
    CategorizedTags? suggestedTags,
    CategorizedTags? confirmedTags,
    String? suggestedDescription,
    Object? confirmedDescription = _unset,
    String? currentDescription,
    Object? lastError = _unset,
    bool clearLastError = false,
  }) {
    return AiSuggestion(
      id: id,
      batchId: batchId,
      assetId: assetId,
      assetPath: assetPath,
      mimeType: mimeType,
      suggestedTags: suggestedTags ?? this.suggestedTags,
      status: status ?? this.status,
      confirmedTags: confirmedTags ?? this.confirmedTags,
      lastError: clearLastError
          ? null
          : identical(lastError, _unset)
          ? this.lastError
          : lastError as String?,
      createdAt: createdAt,
      suggestedDescription: suggestedDescription ?? this.suggestedDescription,
      confirmedDescription: identical(confirmedDescription, _unset)
          ? this.confirmedDescription
          : confirmedDescription as String?,
      currentDescription: currentDescription ?? this.currentDescription,
    );
  }
}

const Object _unset = Object();

@immutable
class AiSuggestionItem {
  const AiSuggestionItem({
    required this.id,
    required this.suggestionId,
    required this.facetKey,
    required this.rawName,
    required this.normalizedName,
    this.tagId,
    this.confidence,
    this.decision = 'pending',
    this.decisionReason,
    this.createdAt = 0,
    this.itemKind = 'tag',
    this.numValue,
  });

  factory AiSuggestionItem.fromJson(Map<String, Object?> json) {
    final Object? tagId = json['tagId'];
    final Object? decisionReason = json['decisionReason'];
    return AiSuggestionItem(
      id: aiJsonInt(json['id']),
      suggestionId: aiJsonInt(json['suggestionId']),
      facetKey: aiJsonString(json['facetKey']),
      rawName: aiJsonString(json['rawName']),
      normalizedName: aiJsonString(json['normalizedName']),
      tagId: tagId is num ? tagId.toInt() : null,
      confidence: aiJsonDouble(json['confidence']),
      decision: aiJsonString(json['decision'], 'pending'),
      decisionReason: decisionReason is String ? decisionReason : null,
      createdAt: aiJsonInt(json['createdAt']),
      itemKind: aiJsonString(json['itemKind'], 'tag'),
      numValue: aiJsonDouble(json['numValue']),
    );
  }

  final int id;
  final int suggestionId;
  final String facetKey;
  final String rawName;
  final String normalizedName;
  final int? tagId;
  final double? confidence;
  final String decision;
  final String? decisionReason;
  final int createdAt;
  final String itemKind;
  final double? numValue;

  bool get isNumberItem => itemKind == 'number';
  String get displayName =>
      rawName.trim().isNotEmpty ? rawName : normalizedName;

  AiSuggestionItem copyWith({String? decision, Object? decisionReason = _unset}) {
    return AiSuggestionItem(
      id: id,
      suggestionId: suggestionId,
      facetKey: facetKey,
      rawName: rawName,
      normalizedName: normalizedName,
      tagId: tagId,
      confidence: confidence,
      decision: decision ?? this.decision,
      decisionReason: identical(decisionReason, _unset)
          ? this.decisionReason
          : decisionReason as String?,
      createdAt: createdAt,
      itemKind: itemKind,
      numValue: numValue,
    );
  }
}

@immutable
class TagFacet {
  const TagFacet({
    required this.key,
    required this.displayName,
    this.description = '',
    this.selectionMode = 'single',
    this.maxItems,
    this.sortOrder = 0,
    this.isSystem = false,
    this.status = 'active',
    this.appliesTo = 'both',
    this.inputMode = 'ai_and_manual',
    this.cfgVisibleInNavigation = true,
    this.cfgManualAssignable = true,
    this.cfgAiAssignable = true,
    this.cfgSearchable = true,
    this.facetKind = 'tag',
    this.numUnit = '',
    this.numDecimals = 0,
    this.numStep = 1,
  });

  factory TagFacet.fromJson(Map<String, Object?> json) {
    final Object? maxItems = json['maxItems'];
    return TagFacet(
      key: aiJsonString(json['key']),
      displayName: aiJsonString(json['displayName']),
      description: aiJsonString(json['description']),
      selectionMode: aiJsonString(json['selectionMode'], 'single'),
      maxItems: maxItems is num ? maxItems.toInt() : null,
      sortOrder: aiJsonInt(json['sortOrder']),
      isSystem: aiJsonBool(json['isSystem']),
      status: aiJsonString(json['status'], 'active'),
      appliesTo: aiJsonString(json['appliesTo'], 'both'),
      inputMode: aiJsonString(json['inputMode'], 'ai_and_manual'),
      cfgVisibleInNavigation: aiJsonBool(json['cfgVisibleInNavigation'], true),
      cfgManualAssignable: aiJsonBool(json['cfgManualAssignable'], true),
      cfgAiAssignable: aiJsonBool(json['cfgAiAssignable'], true),
      cfgSearchable: aiJsonBool(json['cfgSearchable'], true),
      facetKind: aiJsonString(json['facetKind'], 'tag'),
      numUnit: aiJsonString(json['numUnit']),
      numDecimals: aiJsonInt(json['numDecimals']),
      numStep: aiJsonDouble(json['numStep']) ?? 1,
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
  final String numUnit;
  final int numDecimals;
  final double numStep;

  bool get isActive => status == 'active';
  bool get supportsAi => cfgAiAssignable && facetKind != 'number';
  String get selectionLabel => selectionMode == 'multi' ? '多选' : '单选';
  String get kindLabel => facetKind == 'number' ? '数值' : '标签';
  String get appliesToLabel => switch (appliesTo) {
    'image' => '图片',
    'video' => '视频',
    _ => '图片与视频',
  };

  TagFacet copyWith({String? status}) {
    return TagFacet(
      key: key,
      displayName: displayName,
      description: description,
      selectionMode: selectionMode,
      maxItems: maxItems,
      sortOrder: sortOrder,
      isSystem: isSystem,
      status: status ?? this.status,
      appliesTo: appliesTo,
      inputMode: inputMode,
      cfgVisibleInNavigation: cfgVisibleInNavigation,
      cfgManualAssignable: cfgManualAssignable,
      cfgAiAssignable: cfgAiAssignable,
      cfgSearchable: cfgSearchable,
      facetKind: facetKind,
      numUnit: numUnit,
      numDecimals: numDecimals,
      numStep: numStep,
    );
  }
}

@immutable
class AiConnection {
  const AiConnection({
    required this.id,
    required this.name,
    required this.deployment,
    this.protocol = 'openai_chat',
    this.baseUrl = '',
    this.model = '',
    this.hasKey = false,
    this.credentialStatus = '',
    this.credentialMessage,
    this.enabled = true,
  });

  factory AiConnection.fromJson(Map<String, Object?> json) {
    final Object? message = json['credentialMessage'];
    return AiConnection(
      id: aiJsonString(json['id']),
      name: aiJsonString(json['name']),
      deployment: aiJsonString(json['deployment'], 'cloud'),
      protocol: aiJsonString(json['protocol'], 'openai_chat'),
      baseUrl: aiJsonString(json['baseUrl']),
      model: aiJsonString(json['model']),
      hasKey: aiJsonBool(json['hasKey']),
      credentialStatus: aiJsonString(json['credentialStatus']),
      credentialMessage: message is String && message.trim().isNotEmpty
          ? message
          : null,
      enabled: aiJsonBool(json['enabled'], true),
    );
  }

  final String id;
  final String name;
  final String deployment;
  final String protocol;
  final String baseUrl;
  final String model;
  final bool hasKey;
  final String credentialStatus;
  final String? credentialMessage;
  final bool enabled;

  bool get isLocal => deployment == 'local';
  String get deploymentLabel => isLocal ? '本机' : '在线';

  /// A local connection does not require an API key; a cloud connection needs
  /// a configured credential (or an explicit key flag).
  bool get credentialReady {
    if (isLocal) return true;
    return credentialStatus == 'configured' ||
        (credentialStatus.isEmpty && hasKey);
  }

  bool get isReadyForTagging => enabled && credentialReady;
}

@immutable
class AiUsageBindings {
  const AiUsageBindings({this.tagging, this.superSearch, this.agent});

  factory AiUsageBindings.fromJson(Map<String, Object?> json) {
    final Object? tagging = json['tagging'];
    final Object? superSearch = json['super_search'];
    final Object? agent = json['agent'];
    return AiUsageBindings(
      tagging: tagging is String && tagging.isNotEmpty ? tagging : null,
      superSearch: superSearch is String && superSearch.isNotEmpty
          ? superSearch
          : null,
      agent: agent is String && agent.isNotEmpty ? agent : null,
    );
  }

  final String? tagging;
  final String? superSearch;
  final String? agent;

  AiUsageBindings copyWith({Object? tagging = _unset}) {
    return AiUsageBindings(
      tagging: identical(tagging, _unset) ? this.tagging : tagging as String?,
      superSearch: superSearch,
      agent: agent,
    );
  }
}

@immutable
class PlanPreview {
  const PlanPreview({
    required this.planId,
    required this.reviewRef,
    required this.itemCount,
    required this.summary,
    this.reviewStatus = 'pending',
    this.capability = '',
    this.expiresAtUnixSeconds = 0,
  });

  factory PlanPreview.fromJson(Map<String, Object?> json) {
    return PlanPreview(
      planId: aiJsonString(json['planId']),
      reviewRef: aiJsonString(json['reviewRef']),
      itemCount: aiJsonInt(json['itemCount']),
      summary: aiJsonString(json['summary']),
      reviewStatus: aiJsonString(json['reviewStatus'], 'pending'),
      capability: aiJsonString(json['capability']),
      expiresAtUnixSeconds: aiJsonInt(json['expiresAtUnixSeconds']),
    );
  }

  final String planId;
  final String reviewRef;
  final int itemCount;
  final String summary;
  final String reviewStatus;
  final String capability;
  final int expiresAtUnixSeconds;
}

@immutable
class TaggingOperation {
  const TaggingOperation({
    required this.operationId,
    required this.stepId,
    required this.batchId,
    this.requestLimit = 0,
    this.requestsAttempted = 0,
  });

  factory TaggingOperation.fromJson(Map<String, Object?> json) {
    return TaggingOperation(
      operationId: aiJsonString(json['operationId']),
      stepId: aiJsonString(json['stepId']),
      batchId: aiJsonInt(json['batchId']),
      requestLimit: aiJsonInt(json['requestLimit']),
      requestsAttempted: aiJsonInt(json['requestsAttempted']),
    );
  }

  final String operationId;
  final String stepId;
  final int batchId;
  final int requestLimit;
  final int requestsAttempted;
}

@immutable
class TaggingPreparation {
  const TaggingPreparation({
    required this.requiresApproval,
    required this.summary,
    this.preview,
    this.operation,
  });

  factory TaggingPreparation.fromJson(Map<String, Object?> json) {
    final Map<String, Object?>? preview = aiJsonMap(json['preview']);
    final Map<String, Object?>? operation = aiJsonMap(json['operation']);
    return TaggingPreparation(
      requiresApproval: aiJsonBool(json['requiresApproval']),
      summary: aiJsonString(json['summary']),
      preview: preview == null ? null : PlanPreview.fromJson(preview),
      operation: operation == null
          ? null
          : TaggingOperation.fromJson(operation),
    );
  }

  final bool requiresApproval;
  final String summary;
  final PlanPreview? preview;
  final TaggingOperation? operation;
}

/// Internal projection of the currently prepared tagging plan. The public
/// [AiTaggingPlan] stays frozen by the contract; review/step metadata used to
/// execute approval and start lives here.
@immutable
class PreparedTaggingPlan {
  const PreparedTaggingPlan({
    required this.plan,
    this.reviewRef = '',
    this.stepId = '',
    this.approved = false,
    required this.limit,
    required this.mode,
  });

  final AiTaggingPlan plan;
  final String reviewRef;
  final String stepId;
  final bool approved;
  final int limit;
  final AiTaggingMode mode;

  bool get needsApproval => plan.requiresApproval && !approved;
  bool get operationReady =>
      plan.operationId.isNotEmpty && stepId.isNotEmpty && !needsApproval;

  PreparedTaggingPlan copyWith({
    AiTaggingPlan? plan,
    String? reviewRef,
    String? stepId,
    bool? approved,
  }) {
    return PreparedTaggingPlan(
      plan: plan ?? this.plan,
      reviewRef: reviewRef ?? this.reviewRef,
      stepId: stepId ?? this.stepId,
      approved: approved ?? this.approved,
      limit: limit,
      mode: mode,
    );
  }
}

@immutable
class AiProgressEvent {
  const AiProgressEvent({
    required this.batchId,
    required this.processed,
    required this.total,
    this.currentAssetId,
  });

  /// Parses the `ai://progress` payload. Malformed events return `null` so a
  /// bad bridge frame can never crash the page.
  static AiProgressEvent? tryParse(String payload) {
    try {
      final Object? decoded = jsonDecode(payload);
      final Map<String, Object?>? map = aiJsonMap(decoded);
      if (map == null) return null;
      final Object? batchId = map['batchId'];
      final Object? processed = map['processed'];
      final Object? total = map['total'];
      if (batchId is! num || processed is! num || total is! num) return null;
      final Object? currentAssetId = map['currentAssetId'];
      return AiProgressEvent(
        batchId: batchId.toInt(),
        processed: processed.toInt(),
        total: total.toInt(),
        currentAssetId: currentAssetId is num ? currentAssetId.toInt() : null,
      );
    } catch (_) {
      return null;
    }
  }

  final int batchId;
  final int processed;
  final int total;
  final int? currentAssetId;
}

enum AiTaggingRecovery { retryPrepare, openServiceSettings, refresh }

@immutable
class AiTaggingRecoveryInfo {
  const AiTaggingRecoveryInfo({required this.label, required this.action});

  final String label;
  final AiTaggingRecovery action;
}

const String _approvalRequiredCode = 'APPROVAL_REQUIRED';

/// Maps a machine error code into actionable Chinese copy. Never branches on
/// the localized backend message; the message is only used as a last-resort
/// fallback for unknown codes.
String describeAiTaggingErrorCode(String code, String fallbackMessage) {
  switch (code) {
    case TeaErrorCodes.invalidArg:
    case 'INVALID_INPUT':
      return '请求参数无效或打标范围为空，请检查后重试。';
    case TeaErrorCodes.notFound:
      return '目标批次、建议或计划已不存在，请刷新后重试。';
    case TeaErrorCodes.conflict:
    case 'RESOURCE_CONFLICT':
    case 'IDEMPOTENCY_CONFLICT':
      return '当前存在冲突的操作或任务，请刷新状态后再试。';
    case TeaErrorCodes.cancelled:
      return '操作已取消，已完成的建议会保留。';
    case TeaErrorCodes.timeout:
      return '请求超时，请检查 AI 服务连接后重试。';
    case TeaErrorCodes.fileLocked:
      return '素材文件正被占用，请关闭占用程序后重试。';
    case TeaErrorCodes.unauthorized:
      return 'AI 服务授权无效或凭据不足，请打开服务设置检查后重试。';
    case TeaErrorCodes.grantRevoked:
      return '素材库授权或许可已被撤回，请重新授权后刷新并重试。';
    case 'UNSUPPORTED':
    case 'UNSUPPORTED_CAPABILITY':
    case 'UNSUPPORTED_PLATFORM':
    case 'UNSUPPORTED_PROTOCOL':
      return '当前平台或版本不支持该打标操作。';
    case TeaErrorCodes.maintenanceActive:
      return '素材库正在维护中，暂时不能开始打标，请稍后再试。';
    case TeaErrorCodes.planChanged:
    case 'PLAN_EXPIRED':
    case _approvalRequiredCode:
    case 'REFERENCE_EXPIRED':
      return '打标计划已变更、过期或尚未获批，请重新准备并确认计划。';
    case 'SERVICE_UNAVAILABLE':
      return 'AI 服务暂不可用，请检查打标服务配置后重试。';
    case 'BUDGET_EXCEEDED':
      return '本轮打标已达到请求预算上限，请重新准备计划。';
    case 'OUTCOME_UNKNOWN':
      return '打标结果暂不确定，请刷新批次核对已写入的建议。';
    case 'LIBRARY_CHANGED':
    case 'LIBRARY_OFFLINE':
      return '素材库状态已变化或不可用，请刷新后重试。';
    case TeaErrorCodes.invalidResponse:
      return '后端返回了无法解析的数据，请重试或查看日志。';
    case TeaErrorCodes.unexpected:
    case TeaErrorCodes.internal:
      return '发生未预期错误，请刷新后重试。';
    default:
      final String fallback = fallbackMessage.trim();
      return fallback.isEmpty ? '操作失败，请重试。' : fallback;
  }
}

/// Recovery action derived from the same machine code used for the message.
AiTaggingRecoveryInfo describeAiTaggingRecovery(String? code) {
  switch (code) {
    case TeaErrorCodes.planChanged:
    case 'PLAN_EXPIRED':
    case _approvalRequiredCode:
    case 'REFERENCE_EXPIRED':
    case 'IDEMPOTENCY_CONFLICT':
    case 'BUDGET_EXCEEDED':
    case TeaErrorCodes.invalidArg:
    case 'INVALID_INPUT':
    case 'UNSUPPORTED':
    case 'UNSUPPORTED_CAPABILITY':
    case 'UNSUPPORTED_PLATFORM':
    case 'UNSUPPORTED_PROTOCOL':
      return const AiTaggingRecoveryInfo(
        label: '重新准备计划',
        action: AiTaggingRecovery.retryPrepare,
      );
    case TeaErrorCodes.unauthorized:
    case 'SERVICE_UNAVAILABLE':
      return const AiTaggingRecoveryInfo(
        label: '打开服务设置',
        action: AiTaggingRecovery.openServiceSettings,
      );
    case TeaErrorCodes.grantRevoked:
      // GRANT_REVOKED is a library authorization/license revocation, not an AI
      // service configuration problem. There is no executable re-grant API in
      // this feature yet, so offer the executable refresh/retry path.
      return const AiTaggingRecoveryInfo(
        label: '刷新并重试',
        action: AiTaggingRecovery.refresh,
      );
    default:
      return const AiTaggingRecoveryInfo(
        label: '刷新批次',
        action: AiTaggingRecovery.refresh,
      );
  }
}
