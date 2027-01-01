import 'dart:convert';

import 'package:desktop_drop/desktop_drop.dart'
    show DropDirectoryItem, DropFileItem, DropItem;
import 'package:flutter/foundation.dart' show immutable;

Map<String, Object?>? importJsonMap(Object? value) {
  if (value is! Map) return null;
  final Map<String, Object?> out = <String, Object?>{};
  value.forEach((Object? key, Object? item) {
    if (key is String) out[key] = item;
  });
  return out;
}

List<Object?>? importJsonList(Object? value) {
  if (value is! List) return null;
  final List<Object?> out = <Object?>[];
  for (final Object? item in value) {
    out.add(item);
  }
  return out;
}

String importJsonString(Object? value, [String fallback = '']) {
  return value is String ? value : fallback;
}

int importJsonInt(Object? value, [int fallback = 0]) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

bool importJsonBool(Object? value, [bool fallback = false]) {
  return value is bool ? value : fallback;
}

/// A file/directory dropped onto the import page.
///
/// Only concrete local paths are accepted. Provider-backed virtual files
/// without a local path cannot be handed to the Rust importer without a
/// grant, so they are ignored instead of inventing authorization.
List<String> extractDropPaths(Iterable<DropItem> items) {
  final Set<String> seen = <String>{};
  final List<String> paths = <String>[];
  for (final DropItem item in items) {
    final String? path = _dropItemPath(item);
    if (path == null || path.trim().isEmpty) continue;
    if (seen.add(path)) paths.add(path);
  }
  return paths;
}

String? _dropItemPath(DropItem item) {
  if (item is DropFileItem) return item.localPath;
  if (item is DropDirectoryItem) return item.localPath;
  return null;
}

@immutable
class ImportScanItem {
  const ImportScanItem({
    required this.path,
    required this.kind,
    required this.size,
    this.previewStatus = 'ready',
    this.previewMessage,
  });

  final String path;
  final String kind;
  final int size;
  final String previewStatus;
  final String? previewMessage;

  factory ImportScanItem.fromJson(Map<String, Object?> json) {
    return ImportScanItem(
      path: importJsonString(json['path']),
      kind: importJsonString(json['kind'], 'image'),
      size: importJsonInt(json['size']),
      previewStatus: importJsonString(json['previewStatus'], 'ready'),
      previewMessage: json['previewMessage'] as String?,
    );
  }
}

@immutable
class ImportScanResult {
  const ImportScanResult({
    this.items = const <ImportScanItem>[],
    this.warnings = const <String>[],
  });

  final List<ImportScanItem> items;
  final List<String> warnings;

  factory ImportScanResult.fromJson(Map<String, Object?> json) {
    final List<ImportScanItem> items = <ImportScanItem>[];
    for (final Object? entry
        in importJsonList(json['items']) ?? const <Object?>[]) {
      final Map<String, Object?>? map = importJsonMap(entry);
      if (map != null) items.add(ImportScanItem.fromJson(map));
    }
    final List<String> warnings = <String>[];
    for (final Object? entry
        in importJsonList(json['warnings']) ?? const <Object?>[]) {
      if (entry is String && entry.trim().isNotEmpty) warnings.add(entry);
    }
    return ImportScanResult(
      items: List<ImportScanItem>.unmodifiable(items),
      warnings: List<String>.unmodifiable(warnings),
    );
  }
}

@immutable
class ImportPlanItem {
  const ImportPlanItem({
    required this.itemRef,
    required this.displayName,
    required this.kind,
    required this.size,
    required this.modifiedAt,
    required this.previewStatus,
    this.previewMessage,
    required this.renamePreview,
    required this.excluded,
  });

  final String itemRef;
  final String displayName;
  final String kind;
  final int size;
  final int modifiedAt;
  final String previewStatus;
  final String? previewMessage;
  final String renamePreview;
  final bool excluded;

  bool get isVideo => kind == 'video';
  bool get isUnsupported => previewStatus == 'unsupported';
  bool get isReady => previewStatus == 'ready';

  /// RAW/HEIC can be classified as `limited` by older backends; per the v2 UI
  /// contract they are treated as supported and never shown as "可能受限".
  bool get isSupported =>
      previewStatus == 'ready' || previewStatus == 'limited';

  factory ImportPlanItem.fromJson(Map<String, Object?> json) {
    return ImportPlanItem(
      itemRef: importJsonString(json['itemRef']),
      displayName: importJsonString(json['displayName']),
      kind: importJsonString(json['kind'], 'image'),
      size: importJsonInt(json['size']),
      modifiedAt: importJsonInt(json['modifiedAt']),
      previewStatus: importJsonString(json['previewStatus'], 'ready'),
      previewMessage: json['previewMessage'] as String?,
      renamePreview: importJsonString(json['renamePreview']),
      excluded: importJsonBool(json['excluded']),
    );
  }
}

@immutable
class ImportPlan {
  const ImportPlan({
    required this.planRef,
    this.sourceRef,
    this.targetCollection,
    this.renamePattern,
    required this.itemCount,
    required this.readyCount,
    required this.limitedCount,
    required this.unsupportedCount,
    required this.totalSize,
    required this.expiresAtUnixSeconds,
    required this.items,
  });

  final String planRef;
  final String? sourceRef;
  final String? targetCollection;
  final String? renamePattern;
  final int itemCount;
  final int readyCount;
  final int limitedCount;
  final int unsupportedCount;
  final int totalSize;
  final int expiresAtUnixSeconds;
  final List<ImportPlanItem> items;

  List<ImportPlanItem> get activeItems => items
      .where((ImportPlanItem item) => !item.excluded)
      .toList(growable: false);

  List<ImportPlanItem> get unsupportedItems => items
      .where((ImportPlanItem item) => !item.excluded && item.isUnsupported)
      .toList(growable: false);

  bool matchesOptions(String collection, String pattern) {
    final String planCollection = (targetCollection ?? '').trim();
    final String planPattern = (renamePattern ?? '').trim();
    return planCollection == collection.trim() && planPattern == pattern.trim();
  }

  factory ImportPlan.fromJson(Map<String, Object?> json) {
    final List<ImportPlanItem> items = <ImportPlanItem>[];
    for (final Object? entry
        in importJsonList(json['items']) ?? const <Object?>[]) {
      final Map<String, Object?>? map = importJsonMap(entry);
      if (map != null) items.add(ImportPlanItem.fromJson(map));
    }
    return ImportPlan(
      planRef: importJsonString(json['planRef']),
      sourceRef: json['sourceRef'] as String?,
      targetCollection: json['targetCollection'] as String?,
      renamePattern: json['renamePattern'] as String?,
      itemCount: importJsonInt(json['itemCount']),
      readyCount: importJsonInt(json['readyCount']),
      limitedCount: importJsonInt(json['limitedCount']),
      unsupportedCount: importJsonInt(json['unsupportedCount']),
      totalSize: importJsonInt(json['totalSize']),
      expiresAtUnixSeconds: importJsonInt(json['expiresAtUnixSeconds']),
      items: List<ImportPlanItem>.unmodifiable(items),
    );
  }
}

@immutable
class ImportSubmissionResult {
  const ImportSubmissionResult({
    required this.operation,
    required this.replayed,
  });

  final OperationSnapshot operation;
  final bool replayed;

  factory ImportSubmissionResult.fromJson(Map<String, Object?> json) {
    final Map<String, Object?>? operationMap = importJsonMap(json['operation']);
    return ImportSubmissionResult(
      operation: OperationSnapshot.fromJson(
        operationMap ?? const <String, Object?>{},
      ),
      replayed: importJsonBool(json['replayed']),
    );
  }
}

@immutable
class OperationSnapshot {
  const OperationSnapshot({
    required this.operationId,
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

  final String operationId;
  final int revision;
  final String state;
  final String phase;
  final int completed;
  final int failed;
  final int? total;
  final String? resultSelectionRef;
  final String? errorCode;
  final bool canCancel;
  final bool canResume;

  bool get isRunning => state == 'queued' || state == 'running';
  bool get isTerminal => !isRunning;
  bool get isOutcomeUnknown => state == 'outcome_unknown';

  factory OperationSnapshot.fromJson(Map<String, Object?> json) {
    final Object? rawTotal = json['total'];
    return OperationSnapshot(
      operationId: importJsonString(json['operationId']),
      revision: importJsonInt(json['revision']),
      state: importJsonString(json['state'], 'queued'),
      phase: importJsonString(json['phase'], 'ready'),
      completed: importJsonInt(json['completed']),
      failed: importJsonInt(json['failed']),
      total: rawTotal is num ? rawTotal.toInt() : null,
      resultSelectionRef: json['resultSelectionRef'] as String?,
      errorCode: json['errorCode'] as String?,
      canCancel: importJsonBool(json['canCancel']),
      canResume: importJsonBool(json['canResume']),
    );
  }
}

@immutable
class ImportDuplicateView {
  const ImportDuplicateView({required this.itemRef, required this.displayName});

  final String itemRef;
  final String displayName;

  factory ImportDuplicateView.fromJson(Map<String, Object?> json) {
    return ImportDuplicateView(
      itemRef: importJsonString(json['itemRef']),
      displayName: importJsonString(json['displayName']),
    );
  }
}

@immutable
class ImportFailureView {
  const ImportFailureView({
    required this.itemRef,
    required this.displayName,
    required this.state,
    this.errorCode,
  });

  final String itemRef;
  final String displayName;
  final String state;
  final String? errorCode;

  bool get isOutcomeUnknown => state == 'outcome_unknown';

  factory ImportFailureView.fromJson(Map<String, Object?> json) {
    return ImportFailureView(
      itemRef: importJsonString(json['itemRef']),
      displayName: importJsonString(json['displayName']),
      state: importJsonString(json['state'], 'failed'),
      errorCode: json['errorCode'] as String?,
    );
  }
}

@immutable
class ImportResultView {
  const ImportResultView({
    required this.sourceStepRef,
    required this.imported,
    required this.duplicateItems,
    required this.duplicates,
    required this.failed,
    required this.failures,
  });

  final String sourceStepRef;
  final int imported;
  final List<ImportDuplicateView> duplicateItems;
  final int duplicates;
  final int failed;
  final List<ImportFailureView> failures;

  factory ImportResultView.fromJson(Map<String, Object?> json) {
    final List<ImportDuplicateView> duplicateItems = <ImportDuplicateView>[];
    for (final Object? entry
        in importJsonList(json['duplicateItems']) ?? const <Object?>[]) {
      final Map<String, Object?>? map = importJsonMap(entry);
      if (map != null) duplicateItems.add(ImportDuplicateView.fromJson(map));
    }
    final List<ImportFailureView> failures = <ImportFailureView>[];
    for (final Object? entry
        in importJsonList(json['failures']) ?? const <Object?>[]) {
      final Map<String, Object?>? map = importJsonMap(entry);
      if (map != null) failures.add(ImportFailureView.fromJson(map));
    }
    return ImportResultView(
      sourceStepRef: importJsonString(json['sourceStepRef']),
      imported: importJsonInt(json['imported']),
      duplicateItems: List<ImportDuplicateView>.unmodifiable(duplicateItems),
      duplicates: importJsonInt(json['duplicates']),
      failed: importJsonInt(json['failed']),
      failures: List<ImportFailureView>.unmodifiable(failures),
    );
  }
}

@immutable
class DirectoryGrant {
  const DirectoryGrant({
    required this.grantRef,
    this.directoryRef,
    required this.displayName,
    required this.displayPath,
    required this.purpose,
    required this.available,
  });

  final String grantRef;
  final String? directoryRef;
  final String displayName;
  final String displayPath;
  final String purpose;
  final bool available;

  factory DirectoryGrant.fromJson(Map<String, Object?> json) {
    return DirectoryGrant(
      grantRef: importJsonString(json['grantRef']),
      directoryRef: json['directoryRef'] as String?,
      displayName: importJsonString(json['displayName']),
      displayPath: importJsonString(json['displayPath']),
      purpose: importJsonString(json['purpose']),
      available: importJsonBool(json['available']),
    );
  }
}

@immutable
class ConversationSummary {
  const ConversationSummary({
    required this.conversationRef,
    required this.title,
  });

  final String conversationRef;
  final String title;

  factory ConversationSummary.fromJson(Map<String, Object?> json) {
    return ConversationSummary(
      conversationRef: importJsonString(json['conversationRef']),
      title: importJsonString(json['title']),
    );
  }
}

@immutable
class ConversationDraftView {
  const ConversationDraftView({required this.kind, this.payload});

  final String kind;
  final Object? payload;
}

@immutable
class ConversationView {
  const ConversationView({required this.conversationRef, required this.drafts});

  final String conversationRef;
  final List<ConversationDraftView> drafts;

  factory ConversationView.fromJson(Map<String, Object?> json) {
    final List<ConversationDraftView> drafts = <ConversationDraftView>[];
    for (final Object? entry
        in importJsonList(json['drafts']) ?? const <Object?>[]) {
      final Map<String, Object?>? map = importJsonMap(entry);
      if (map == null) continue;
      drafts.add(
        ConversationDraftView(
          kind: importJsonString(map['kind']),
          payload: map['payload'],
        ),
      );
    }
    return ConversationView(
      conversationRef: importJsonString(json['conversationRef']),
      drafts: List<ConversationDraftView>.unmodifiable(drafts),
    );
  }
}

@immutable
class PendingPlanEntry {
  const PendingPlanEntry({required this.planRef, this.idempotencyKey});

  final String planRef;
  final String? idempotencyKey;

  PendingPlanEntry withIdempotencyKey(String? key) =>
      PendingPlanEntry(planRef: planRef, idempotencyKey: key);

  Map<String, Object?> toJson() => <String, Object?>{
    'planRef': planRef,
    if (idempotencyKey != null && idempotencyKey!.isNotEmpty)
      'idempotencyKey': idempotencyKey,
  };
}

@immutable
class ImportDraftParseResult {
  const ImportDraftParseResult({
    required this.draft,
    required this.invalid,
    required this.sanitized,
  });

  final ImportDraft draft;
  final bool invalid;
  final bool sanitized;
}

/// Path-free, serializable workbench draft. Only plan/operation pointers and
/// user options are persisted; local source paths and raw scan errors never
/// leave the in-memory session.
@immutable
class ImportDraft {
  const ImportDraft({
    required this.collection,
    required this.renamePattern,
    required this.warnings,
    required this.pendingPlans,
    required this.recentOperationRefs,
  });

  static const int schemaVersion = 1;
  static const int maxPendingPlans = 100;
  static const int maxRecentOperations = 50;
  static const int maxWarnings = 500;
  static const int maxDraftWarningBytes = 12 * 1024;

  static const ImportDraft empty = ImportDraft(
    collection: '',
    renamePattern: '',
    warnings: <String>[],
    pendingPlans: <PendingPlanEntry>[],
    recentOperationRefs: <String>[],
  );

  final String collection;
  final String renamePattern;
  final List<String> warnings;
  final List<PendingPlanEntry> pendingPlans;
  final List<String> recentOperationRefs;

  ImportDraft copyWith({
    String? collection,
    String? renamePattern,
    List<String>? warnings,
    List<PendingPlanEntry>? pendingPlans,
    List<String>? recentOperationRefs,
  }) {
    return ImportDraft(
      collection: collection ?? this.collection,
      renamePattern: renamePattern ?? this.renamePattern,
      warnings: warnings ?? this.warnings,
      pendingPlans: pendingPlans ?? this.pendingPlans,
      recentOperationRefs: recentOperationRefs ?? this.recentOperationRefs,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'schemaVersion': schemaVersion,
    'collection': collection,
    'renamePattern': renamePattern,
    'warnings': warnings,
    'pendingPlanRefs': pendingPlans
        .map((PendingPlanEntry entry) => entry.toJson())
        .toList(growable: false),
    'recentOperationRefs': recentOperationRefs,
  };

  static List<String> safeWarningEntries(int count) {
    final int bounded = count < 0
        ? 0
        : (count > maxWarnings ? maxWarnings : count);
    return List<String>.unmodifiable(
      List<String>.generate(
        bounded,
        (int index) => '扫描提示 ${index + 1}：有文件无法读取或已跳过',
      ),
    );
  }

  static List<String> mergeWarnings(
    List<String> previous,
    List<String> incoming,
  ) {
    int count = previous.length + incoming.length;
    if (count > maxWarnings) count = maxWarnings;
    List<String> result = safeWarningEntries(count).toList();
    while (result.isNotEmpty &&
        utf8.encode(jsonEncode(result)).length > maxDraftWarningBytes) {
      count -= 1;
      result = safeWarningEntries(count).toList();
    }
    return List<String>.unmodifiable(result);
  }

  static ImportDraftParseResult parse(Object? raw) {
    final Map<String, Object?>? map = importJsonMap(raw);
    if (map == null) {
      return const ImportDraftParseResult(
        draft: ImportDraft.empty,
        invalid: true,
        sanitized: false,
      );
    }
    final Object? version = map['schemaVersion'];
    final Object? collection = map['collection'];
    final Object? renamePattern = map['renamePattern'];
    final List<Object?>? rawWarnings = map.containsKey('warnings')
        ? importJsonList(map['warnings'])
        : const <Object?>[];
    final List<Object?>? rawPending = importJsonList(map['pendingPlanRefs']);
    final List<Object?>? rawRecent = importJsonList(map['recentOperationRefs']);
    if (version is! num ||
        version.toInt() != schemaVersion ||
        collection is! String ||
        renamePattern is! String ||
        rawWarnings == null ||
        rawPending == null ||
        rawRecent == null) {
      return const ImportDraftParseResult(
        draft: ImportDraft.empty,
        invalid: true,
        sanitized: false,
      );
    }
    for (final Object? warning in rawWarnings) {
      if (warning is! String) {
        return const ImportDraftParseResult(
          draft: ImportDraft.empty,
          invalid: true,
          sanitized: false,
        );
      }
    }
    final List<PendingPlanEntry> pending = <PendingPlanEntry>[];
    for (final Object? entry in rawPending) {
      final Map<String, Object?>? entryMap = importJsonMap(entry);
      if (entryMap == null) {
        return const ImportDraftParseResult(
          draft: ImportDraft.empty,
          invalid: true,
          sanitized: false,
        );
      }
      final Object? planRef = entryMap['planRef'];
      final Object? key = entryMap['idempotencyKey'];
      if (planRef is! String ||
          planRef.trim().isEmpty ||
          (key != null && key is! String)) {
        return const ImportDraftParseResult(
          draft: ImportDraft.empty,
          invalid: true,
          sanitized: false,
        );
      }
      pending.add(
        PendingPlanEntry(
          planRef: planRef,
          idempotencyKey: key is String && key.isNotEmpty ? key : null,
        ),
      );
    }
    final List<String> recent = <String>[];
    for (final Object? entry in rawRecent) {
      if (entry is! String) {
        return const ImportDraftParseResult(
          draft: ImportDraft.empty,
          invalid: true,
          sanitized: false,
        );
      }
      recent.add(entry);
    }

    bool sanitized = false;
    final List<String> warnings = safeWarningEntries(rawWarnings.length)
        .toList();
    if (warnings.length != rawWarnings.length) {
      sanitized = true;
    } else {
      for (var index = 0; index < warnings.length; index++) {
        if (warnings[index] != rawWarnings[index]) {
          sanitized = true;
          break;
        }
      }
    }
    final List<PendingPlanEntry> boundedPending =
        pending.length > maxPendingPlans
        ? pending.sublist(0, maxPendingPlans)
        : pending;
    if (boundedPending.length != pending.length) sanitized = true;
    final List<String> boundedRecent = recent.length > maxRecentOperations
        ? recent.sublist(0, maxRecentOperations)
        : recent;
    if (boundedRecent.length != recent.length) sanitized = true;
    return ImportDraftParseResult(
      draft: ImportDraft(
        collection: collection,
        renamePattern: renamePattern,
        warnings: List<String>.unmodifiable(warnings),
        pendingPlans: List<PendingPlanEntry>.unmodifiable(boundedPending),
        recentOperationRefs: List<String>.unmodifiable(boundedRecent),
      ),
      invalid: false,
      sanitized: sanitized,
    );
  }
}

@immutable
class ImportHandoff {
  const ImportHandoff({
    required this.conversationRef,
    required this.kind,
    required this.reference,
  });

  final String conversationRef;

  /// `plan` or `operation`, matching conversation link kinds.
  final String kind;
  final String reference;
}

@immutable
class PendingImportItem {
  const PendingImportItem({
    required this.planRef,
    required this.item,
    required this.path,
  });

  final String planRef;
  final ImportPlanItem item;
  final String path;
}

String formatImportSize(int bytes) {
  if (bytes >= 1 << 30) {
    return '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';
  }
  if (bytes >= 1 << 20) {
    return '${(bytes / (1 << 20)).toStringAsFixed(1)} MB';
  }
  if (bytes < 0) return '0 KB';
  return '${(bytes / 1024).round()} KB';
}

String importBasename(String path) {
  if (path.isEmpty) return path;
  // Windows paths contain drive letters/backslashes; Unix treats `\` as a
  // legal filename character. Split on both only when the string looks like a
  // Windows path (drive prefix or UNC), otherwise only on `/`.
  final bool windowsLike =
      path.startsWith(r'\\') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path);
  final RegExp separator = windowsLike ? RegExp(r'[\\/]') : RegExp(r'/');
  final List<String> parts = path.split(separator);
  for (int index = parts.length - 1; index >= 0; index--) {
    if (parts[index].isNotEmpty) return parts[index];
  }
  return path;
}

String importStem(String displayName) {
  final int dot = displayName.lastIndexOf('.');
  if (dot <= 0 || dot == displayName.length - 1) return displayName;
  return displayName.substring(0, dot);
}

String importExtension(String displayName) {
  final int dot = displayName.lastIndexOf('.');
  if (dot <= 0 || dot == displayName.length - 1) return '';
  return displayName.substring(dot + 1);
}

/// Human-readable, actionable failure reasons (QA A-07/A-08). Branching is
/// on the machine code only; localized backend text is never parsed.
String describeImportFailureCode(String? code) {
  switch (code) {
    case 'UNSUPPORTED':
    case 'UNSUPPORTED_FORMAT':
    case 'UNSUPPORTED_CAPABILITY':
      return '文件内容损坏或格式不受支持，请检查文件后重新导入';
    case 'FILE_LOCKED':
      return '文件正被其他程序占用，请关闭后重试';
    case 'IO_ERROR':
    case 'FILE_IO':
    case 'DISK_IO':
      return '读写文件失败，请检查磁盘空间与目录权限后重试';
    case 'OUTCOME_UNKNOWN':
      return '执行结果未确认，请核对后再继续';
    case 'HASH_MISMATCH':
    case 'CONTENT_CHANGED':
      return '文件内容在入库前发生变化，请重新预检';
    case 'LIBRARY_OFFLINE':
      return '素材总库当前不可用，请检查总库位置';
    case 'GRANT_REVOKED':
      return '目录读取授权已失效，请重新授权该目录';
    case 'INVALID_INPUT':
    case 'INVALID_ARG':
      return '文件为空或内容无效，请更换文件后重试';
    default:
      return '文件无法读取或整理，请检查文件后重试';
  }
}

/// User-facing error copy for bridge/state errors, keyed by machine code.
String describeImportErrorCode(String code, String fallbackMessage) {
  switch (code) {
    case 'INVALID_ARG':
    case 'INVALID_INPUT':
      return '输入不完整或格式不正确，请检查分库名称与文件后重试。';
    case 'NOT_FOUND':
      return '目标记录不存在或已被清理，请重新预检。';
    case 'UNAUTHORIZED':
      return '当前会话无权执行此操作。';
    case 'GRANT_REVOKED':
      return '目录读取授权已失效，请重新选择或授权该目录。';
    case 'REFERENCE_EXPIRED':
      return '相关引用已过期，请重新预检后再试。';
    case 'LIBRARY_CHANGED':
    case 'PLAN_CHANGED':
      return '文件或素材库内容已变化，请重新预检后再确认。';
    case 'PLAN_EXPIRED':
      return '待入库计划已过期，请重新预检。';
    case 'LIBRARY_OFFLINE':
      return '素材总库当前不可用，请检查总库位置后重试。';
    case 'IDEMPOTENCY_CONFLICT':
      return '同一提交标识已用于其他计划，请重新预检后提交。';
    case 'MAINTENANCE_ACTIVE':
      return '素材总库正在维护，请稍后再试。';
    case 'CANCELLED':
      return '操作已取消。';
    case 'TIMEOUT':
      return '操作超时，结果尚未确认；请重试并核对受理，不会重复入库。';
    case 'UNSUPPORTED':
    case 'UNSUPPORTED_CAPABILITY':
      return '当前版本不支持该操作。';
    case 'FILE_LOCKED':
      return '文件正被其他程序占用，请关闭后重试。';
    case 'CONFLICT':
      return '操作与当前状态冲突，请刷新后重试。';
    default:
      return fallbackMessage.trim().isNotEmpty
          ? fallbackMessage.trim()
          : '操作失败，请稍后重试。';
  }
}

const List<String> importFileExtensions = <String>[
  'jpg',
  'jpeg',
  'png',
  'gif',
  'webp',
  'bmp',
  'tga',
  'tif',
  'tiff',
  'heic',
  'heif',
  'raw',
  'cr2',
  'cr3',
  'crw',
  'nef',
  'nrw',
  'arw',
  'srf',
  'sr2',
  'dng',
  'raf',
  'orf',
  'rw2',
  'pef',
  'srw',
  'x3f',
  'mrw',
  'iiq',
  '3fr',
  'fff',
  'kdc',
  'dcr',
  'mos',
  'mef',
  'erf',
  'mp4',
  'mov',
  'avi',
  'mkv',
  'webm',
  'm4v',
  'mts',
  'm2ts',
];
