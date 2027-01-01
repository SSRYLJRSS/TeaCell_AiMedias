import 'package:flutter/foundation.dart' show immutable;
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

/// 永久清空独立审批错误码（后端要求 `ReviewKind::PermanentTrash`）。
const String teaErrorApprovalRequired = 'APPROVAL_REQUIRED';

/// 删除策略（对应后端 `delete_assets` 的 `strategy`）。
enum DeleteStrategy {
  /// 软删入回收站，保留原文件。
  removeFromLibrary('remove_from_library'),

  /// 连同磁盘上的原始文件一起删除（需二次确认）。
  deleteFile('delete_file');

  const DeleteStrategy(this.wireValue);

  final String wireValue;

  static DeleteStrategy fromWireValue(String value) {
    for (final DeleteStrategy strategy in DeleteStrategy.values) {
      if (strategy.wireValue == value) return strategy;
    }
    throw BridgeFailure(
      code: TeaErrorCodes.invalidResponse,
      message: '未知删除策略: $value',
    );
  }
}

/// 回收站条目：含移入时间与预计自动清理时间（与后端同一公式计算）。
@immutable
class TrashEntry {
  const TrashEntry({
    required this.assetId,
    required this.fileName,
    required this.filePath,
    required this.deletedAt,
    required this.expiresAt,
    required this.retentionDays,
  });

  factory TrashEntry.fromJson(Object? raw) {
    final Map<String, Object?> map = _asMap(raw, 'TrashEntry');
    return TrashEntry(
      assetId: _asInt(map['assetId'], 'TrashEntry.assetId'),
      fileName: _asString(map['fileName'], 'TrashEntry.fileName'),
      filePath: _asString(map['filePath'], 'TrashEntry.filePath'),
      deletedAt: _asInt(map['deletedAt'], 'TrashEntry.deletedAt'),
      expiresAt: _asInt(map['expiresAt'], 'TrashEntry.expiresAt'),
      retentionDays: _asInt(map['retentionDays'], 'TrashEntry.retentionDays'),
    );
  }

  final int assetId;
  final String fileName;
  final String filePath;

  /// 移入回收站时间（Unix 毫秒）。
  final int deletedAt;

  /// 预计自动清理时间（Unix 毫秒）。
  final int expiresAt;

  /// 保留天数。
  final int retentionDays;

  @override
  bool operator ==(Object other) {
    return other is TrashEntry &&
        other.assetId == assetId &&
        other.fileName == fileName &&
        other.filePath == filePath &&
        other.deletedAt == deletedAt &&
        other.expiresAt == expiresAt &&
        other.retentionDays == retentionDays;
  }

  @override
  int get hashCode =>
      Object.hash(assetId, fileName, filePath, deletedAt, expiresAt, retentionDays);
}

/// 恢复逐项结果。
@immutable
class RestoreItem {
  const RestoreItem({
    required this.itemId,
    required this.assetId,
    required this.fileName,
    required this.state,
    this.errorCode,
    this.detail,
  });

  factory RestoreItem.fromJson(Object? raw) {
    final Map<String, Object?> map = _asMap(raw, 'RestoreItem');
    return RestoreItem(
      itemId: _asString(map['itemId'], 'RestoreItem.itemId'),
      assetId: _asInt(map['assetId'], 'RestoreItem.assetId'),
      fileName: _asString(map['fileName'], 'RestoreItem.fileName'),
      state: _asString(map['state'], 'RestoreItem.state'),
      errorCode: _asOptionalString(map['errorCode']),
      detail: _asOptionalString(map['detail']),
    );
  }

  final String itemId;
  final int assetId;
  final String fileName;

  /// succeeded / failed / outcome_unknown / skipped 等。
  final String state;
  final String? errorCode;
  final String? detail;

  bool get succeeded => state == 'succeeded';
  bool get failed => state == 'failed';
  bool get outcomeUnknown => state == 'outcome_unknown';
}

/// 一次恢复的逐项报告。
@immutable
class RestoreReport {
  const RestoreReport({
    required this.operationRef,
    required this.restored,
    required this.failed,
    required this.unknown,
    required this.skipped,
    required this.cancelled,
    required this.items,
  });

  factory RestoreReport.fromJson(Object? raw) {
    final Map<String, Object?> map = _asMap(raw, 'RestoreReport');
    return RestoreReport(
      operationRef: _asString(map['operationRef'], 'RestoreReport.operationRef'),
      restored: _asInt(map['restored'], 'RestoreReport.restored'),
      failed: _asInt(map['failed'], 'RestoreReport.failed'),
      unknown: _asInt(map['unknown'], 'RestoreReport.unknown'),
      skipped: _asInt(map['skipped'], 'RestoreReport.skipped'),
      cancelled: map['cancelled'] == true,
      items: List<RestoreItem>.unmodifiable(
        _asList(map['items'], 'RestoreReport.items').map(RestoreItem.fromJson),
      ),
    );
  }

  final String operationRef;
  final int restored;
  final int failed;
  final int unknown;
  final int skipped;
  final bool cancelled;
  final List<RestoreItem> items;
}

/// 永久清空的逐项结果。
@immutable
class EmptyItem {
  const EmptyItem({
    required this.itemId,
    required this.assetId,
    required this.fileName,
    required this.state,
    this.errorCode,
    this.detail,
  });

  factory EmptyItem.fromJson(Object? raw) {
    final Map<String, Object?> map = _asMap(raw, 'EmptyItem');
    return EmptyItem(
      itemId: _asString(map['itemId'], 'EmptyItem.itemId'),
      assetId: _asInt(map['assetId'], 'EmptyItem.assetId'),
      fileName: _asString(map['fileName'], 'EmptyItem.fileName'),
      state: _asString(map['state'], 'EmptyItem.state'),
      errorCode: _asOptionalString(map['errorCode']),
      detail: _asOptionalString(map['detail']),
    );
  }

  final String itemId;
  final int assetId;
  final String fileName;

  /// succeeded / failed / outcome_unknown / skipped 等。
  final String state;
  final String? errorCode;
  final String? detail;

  bool get succeeded => state == 'succeeded';
}

/// 一次永久清空的逐项报告。
@immutable
class EmptyReport {
  const EmptyReport({
    required this.operationRef,
    required this.removed,
    required this.failed,
    required this.missing,
    required this.unknown,
    required this.skipped,
    required this.cancelled,
    required this.items,
  });

  factory EmptyReport.fromJson(Object? raw) {
    final Map<String, Object?> map = _asMap(raw, 'EmptyReport');
    return EmptyReport(
      operationRef: _asString(map['operationRef'], 'EmptyReport.operationRef'),
      removed: _asInt(map['removed'], 'EmptyReport.removed'),
      failed: _asInt(map['failed'], 'EmptyReport.failed'),
      missing: _asInt(map['missing'], 'EmptyReport.missing'),
      unknown: _asInt(map['unknown'], 'EmptyReport.unknown'),
      skipped: _asInt(map['skipped'], 'EmptyReport.skipped'),
      cancelled: map['cancelled'] == true,
      items: List<EmptyItem>.unmodifiable(
        _asList(map['items'], 'EmptyReport.items').map(EmptyItem.fromJson),
      ),
    );
  }

  final String operationRef;
  final int removed;
  final int failed;
  final int missing;
  final int unknown;
  final int skipped;
  final bool cancelled;
  final List<EmptyItem> items;
}

/// `delete_assets` 返回：已从库移除数 + 磁盘删除失败的 asset id。
@immutable
class DeleteResult {
  const DeleteResult({required this.deleted, required this.failedFiles});

  factory DeleteResult.fromJson(Object? raw) {
    final Map<String, Object?> map = _asMap(raw, 'DeleteResult');
    return DeleteResult(
      deleted: _asInt(map['deleted'], 'DeleteResult.deleted'),
      failedFiles: List<int>.unmodifiable(
        _asList(map['failedFiles'], 'DeleteResult.failedFiles').map((Object? item) {
          if (item is int) return item;
          if (item is num) return item.toInt();
          throw BridgeFailure(
            code: TeaErrorCodes.invalidResponse,
            message: 'DeleteResult.failedFiles 含有非整数: $item',
          );
        }),
      ),
    );
  }

  final int deleted;
  final List<int> failedFiles;
}

const Map<String, String> _restoreErrorText = <String, String>{
  'FILE_MISSING': '文件已不在原位置',
  'FILE_CHANGED': '原位置已被其他文件替换',
  'OUTSIDE_LIBRARY': '不在当前总仓内',
  'LIBRARY_CHANGED': '总仓或定位证据已变化',
  'NOT_IN_TRASH': '已被其他操作处理',
  'PERMISSION_DENIED': '没有读取权限',
  'INTERRUPTED': '上次恢复被中断',
};

/// 把恢复失败码翻成可读原因；未知码原样回显，便于对着日志排查。
String restoreErrorLabel(RestoreItem item) {
  final String? code = item.errorCode;
  if (code == null || code.isEmpty) return item.detail ?? '恢复失败';
  final String reason = _restoreErrorText[code] ?? code;
  final String? detail = item.detail;
  return detail != null && detail.isNotEmpty ? '$reason：$detail' : reason;
}

/// 只列前若干条失败项，其余折叠成计数（摘要不刷屏）。
List<RestoreItem> failedRestores(RestoreReport report, {int limit = 5}) {
  return report.items
      .where((RestoreItem item) => item.state == 'failed')
      .take(limit)
      .toList(growable: false);
}

/// 效果不确定的恢复项：需要用户核对回收站与素材库，不能按失败重试。
List<RestoreItem> unknownRestores(RestoreReport report, {int limit = 5}) {
  return report.items
      .where((RestoreItem item) => item.state == 'outcome_unknown')
      .take(limit)
      .toList(growable: false);
}

const Map<String, String> _emptyErrorText = <String, String>{
  'FILE_MISSING': '文件本来就不在原位置，记录已保留',
  'FILE_CHANGED': '原位置已不是原来的那个文件，未删除',
  'NOT_IN_TRASH': '已被其他操作恢复或清理',
  'PERMISSION_DENIED': '没有删除权限，文件仍在原位置',
  'OWNERSHIP_UNVERIFIED': '定位证据已失效，未删除',
  'INTERRUPTED': '上次执行被中断，需人工核对',
  'IO_ERROR': '删除文件时出错',
};

/// 把永久删除的失败码翻成可读原因；未知码原样回显。
String emptyErrorLabel(EmptyItem item) {
  final String? code = item.errorCode;
  if (code == null || code.isEmpty) return item.detail ?? '清空失败';
  final String reason = _emptyErrorText[code] ?? code;
  final String? detail = item.detail;
  return detail != null && detail.isNotEmpty ? '$reason：$detail' : reason;
}

/// 未成功的项：`outcome_unknown` 也在这里，因为用户必须看到它。
List<EmptyItem> failedEmpties(EmptyReport report, {int limit = 5}) {
  return report.items
      .where((EmptyItem item) => item.state != 'succeeded')
      .take(limit)
      .toList(growable: false);
}

/// 恢复摘要文案：逐项失败必须留在回收站，结果不明必须提示核对。
String restoreReportSummary(RestoreReport report) {
  final StringBuffer out = StringBuffer('已恢复 ${report.restored} 项');
  if (report.failed > 0) {
    out.write('，${report.failed} 项失败（仍留在回收站）：');
    out.write(
      failedRestores(report)
          .map(
            (RestoreItem item) =>
                '${item.fileName} · ${restoreErrorLabel(item)}',
          )
          .join('；'),
    );
  }
  if (report.unknown > 0) {
    out.write('，${report.unknown} 项结果不明（可能已恢复，需核对）：');
    out.write(
      unknownRestores(report)
          .map((RestoreItem item) => '需核对：${item.fileName}')
          .join('；'),
    );
  }
  if (report.skipped > 0) {
    out.write('，${report.skipped} 项未处理${report.cancelled ? '（已取消）' : ''}');
  }
  return out.toString();
}

/// 永久清空摘要文案：失败 / 文件本就不在 / 结果不明 / 未处理分开显示。
String emptyReportSummary(EmptyReport report) {
  final StringBuffer out = StringBuffer('已永久删除 ${report.removed} 项');
  if (report.failed > 0) out.write('，${report.failed} 项失败（文件仍在）');
  if (report.missing > 0) out.write('，${report.missing} 项文件本就不在原位置');
  if (report.unknown > 0) out.write('，${report.unknown} 项结果不明（需人工核对）');
  if (report.skipped > 0) {
    out.write('，${report.skipped} 项未处理${report.cancelled ? '（已取消）' : ''}');
  }
  return out.toString();
}

/// 回收站界面错误文案：按 [TeaAppError.code] 判别并保留原始 message。
String trashErrorText(TeaAppError error) {
  switch (error.code) {
    case TeaErrorCodes.conflict:
      return '其他长任务正在执行：${error.message}';
    case TeaErrorCodes.maintenanceActive:
      return '总仓维护中，暂时不能操作回收站：${error.message}';
    case TeaErrorCodes.planChanged:
      return '操作计划已变化，请刷新后重试：${error.message}';
    case TeaErrorCodes.invalidResponse:
      return '后端返回了无法解析的回收站数据：${error.message}';
    case teaErrorApprovalRequired:
      return error.message.isEmpty
          ? '永久清空需要单独确认，未执行删除'
          : '永久清空需要单独确认，未执行删除：${error.message}';
    case TeaErrorCodes.notFound:
      return '目标已不存在或已被处理：${error.message}';
    case TeaErrorCodes.invalidArg:
      return '参数无效：${error.message}';
    case TeaErrorCodes.cancelled:
      return '操作已取消：${error.message}';
    default:
      return error.message.isEmpty ? '操作失败（${error.code}）' : error.message;
  }
}

/// 格式化回收站时间戳（本地时区 `yyyy-MM-dd HH:mm`）。
String formatTrashTimestamp(int millis) {
  if (millis <= 0) return '未知时间';
  try {
    final DateTime time =
        DateTime.fromMillisecondsSinceEpoch(millis).toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${time.year}-${two(time.month)}-${two(time.day)} '
        '${two(time.hour)}:${two(time.minute)}';
  } catch (_) {
    return '未知时间';
  }
}

Map<String, Object?> _asMap(Object? raw, String what) {
  if (raw is Map<String, Object?>) return raw;
  if (raw is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in raw.entries)
        if (entry.key is String) entry.key as String: entry.value,
    };
  }
  throw BridgeFailure(
    code: TeaErrorCodes.invalidResponse,
    message: '$what 返回的不是对象: $raw',
  );
}

List<Object?> _asList(Object? raw, String field) {
  if (raw is List<Object?>) return raw;
  if (raw is List) return raw.cast<Object?>();
  throw BridgeFailure(
    code: TeaErrorCodes.invalidResponse,
    message: '$field 缺失或不是数组: $raw',
  );
}

String _asString(Object? value, String field) {
  if (value is String) return value;
  throw BridgeFailure(
    code: TeaErrorCodes.invalidResponse,
    message: '$field 缺失或不是字符串',
  );
}

String? _asOptionalString(Object? value) {
  if (value == null) return null;
  return value is String ? value : null;
}

int _asInt(Object? value, String field) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  throw BridgeFailure(
    code: TeaErrorCodes.invalidResponse,
    message: '$field 缺失或不是数字',
  );
}
