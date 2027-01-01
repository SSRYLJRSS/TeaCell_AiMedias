import 'package:flutter/foundation.dart' show immutable;
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

/// 交接快照创建结果（后端 `snapshot_selection`）。
@immutable
class SelectionView {
  const SelectionView({
    required this.selectionRef,
    required this.total,
    required this.truncated,
  });

  factory SelectionView.fromJson(Object? raw) {
    final Map<String, Object?> map = _asObject(raw, 'snapshot_selection');
    return SelectionView(
      selectionRef: _asString(map['selectionRef'], 'snapshot_selection.selectionRef'),
      total: _asInt(map['total'], 'snapshot_selection.total'),
      truncated: map['truncated'] == true,
    );
  }

  final String selectionRef;
  final int total;
  final bool truncated;
}

/// 快照计数（后端 `summary_selection`，不加载素材行）。
@immutable
class SelectionSummary {
  const SelectionSummary({
    required this.selectionRef,
    required this.total,
    required this.truncated,
    required this.snapshot,
    required this.available,
    required this.missing,
    required this.query,
  });

  factory SelectionSummary.fromJson(Object? raw) {
    final Map<String, Object?> map = _asObject(raw, 'summary_selection');
    return SelectionSummary(
      selectionRef: _asString(map['selectionRef'], 'summary_selection.selectionRef'),
      total: _asInt(map['total'], 'summary_selection.total'),
      truncated: map['truncated'] == true,
      snapshot: _asInt(map['snapshot'], 'summary_selection.snapshot'),
      available: _asInt(map['available'], 'summary_selection.available'),
      missing: _asInt(map['missing'], 'summary_selection.missing'),
      query: _asString(map['query'], 'summary_selection.query'),
    );
  }

  final String selectionRef;
  final int total;
  final bool truncated;
  final int snapshot;
  final int available;
  final int missing;
  final String query;
}

/// 结果视图里展示的只读素材摘要。
@immutable
class SelectionAsset {
  const SelectionAsset({
    required this.id,
    required this.fileName,
    required this.filePath,
    this.fileExt,
    this.mimeType,
    this.width,
    this.height,
    this.durationMs,
    this.fileSize,
  });

  factory SelectionAsset.fromJson(Object? raw) {
    final Map<String, Object?> map = _asObject(raw, 'selection_page.items');
    return SelectionAsset(
      id: _asInt(map['id'], 'asset.id'),
      fileName: _asString(map['fileName'], 'asset.fileName'),
      filePath: _asString(map['filePath'], 'asset.filePath'),
      fileExt: _asOptionalString(map['fileExt']),
      mimeType: _asOptionalString(map['mimeType']),
      width: _asOptionalInt(map['width']),
      height: _asOptionalInt(map['height']),
      durationMs: _asOptionalInt(map['durationMs']),
      fileSize: _asOptionalInt(map['fileSize']),
    );
  }

  final int id;
  final String fileName;
  final String filePath;
  final String? fileExt;
  final String? mimeType;
  final int? width;
  final int? height;
  final int? durationMs;
  final int? fileSize;

  bool get isVideo => (mimeType?.startsWith('video/') ?? false) ||
      (durationMs != null && durationMs! > 0);

  String get metaLabel {
    final List<String> parts = <String>[];
    final int? widthValue = width;
    final int? heightValue = height;
    if (widthValue != null && heightValue != null) {
      parts.add('${widthValue}×$heightValue');
    }
    final int? duration = durationMs;
    if (duration != null && duration > 0) {
      final int totalSeconds = duration ~/ 1000;
      final int minutes = totalSeconds ~/ 60;
      final int seconds = totalSeconds % 60;
      final String clock =
          '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
      parts.add(clock);
    }
    final int? size = fileSize;
    if (size != null && size > 0) {
      parts.add(_formatBytes(size));
    }
    if (parts.isEmpty) {
      final String? ext = fileExt;
      if (ext != null && ext.isNotEmpty) parts.add(ext.toUpperCase());
    }
    return parts.join(' · ');
  }
}

/// `page_selection` 的一页：`available`/`missing` 描述整个快照，不随翻页变化。
@immutable
class SelectionPage {
  const SelectionPage({
    required this.selectionRef,
    required this.total,
    required this.truncated,
    required this.snapshot,
    required this.available,
    required this.missing,
    required this.query,
    required this.items,
    this.nextOffset,
  });

  factory SelectionPage.fromJson(Object? raw) {
    final Map<String, Object?> map = _asObject(raw, 'page_selection');
    final Object? rawItems = map['items'];
    final List<SelectionAsset> items = rawItems is List
        ? rawItems.map(SelectionAsset.fromJson).toList(growable: false)
        : (rawItems == null
            ? const <SelectionAsset>[]
            : throw const BridgeFailure(
                code: TeaErrorCodes.invalidResponse,
                message: 'page_selection.items 不是数组',
              ));
    return SelectionPage(
      selectionRef: _asString(map['selectionRef'], 'page_selection.selectionRef'),
      total: _asInt(map['total'], 'page_selection.total'),
      truncated: map['truncated'] == true,
      snapshot: _asInt(map['snapshot'], 'page_selection.snapshot'),
      available: _asInt(map['available'], 'page_selection.available'),
      missing: _asInt(map['missing'], 'page_selection.missing'),
      query: _asString(map['query'], 'page_selection.query'),
      items: items,
      nextOffset: _asOptionalInt(map['nextOffset']),
    );
  }

  final String selectionRef;
  final int total;
  final bool truncated;
  final int snapshot;
  final int available;
  final int missing;
  final String query;
  final List<SelectionAsset> items;
  final int? nextOffset;
}

/// 交接成功后的结果：会话引用 + 快照引用 + 后端确认口径。
@immutable
class HandoffResult {
  const HandoffResult({
    required this.conversationRef,
    required this.selectionRef,
    required this.query,
    required this.snapshot,
  });

  final String conversationRef;
  final String selectionRef;

  /// 结果视图标题使用的固定来源描述。
  final String query;

  /// 实际进入快照的项数（截断时等于提交的已加载选中项，而不是匹配总数）。
  final int snapshot;

  SelectionResultTarget toResultTarget() {
    return SelectionResultTarget(
      selectionRef: selectionRef,
      title: '交接的 $snapshot 项',
      query: query,
      conversationRef: conversationRef,
    );
  }
}

/// 素材库「本次结果视图」的全局单槽目标。
@immutable
class SelectionResultTarget {
  const SelectionResultTarget({
    required this.selectionRef,
    required this.title,
    required this.query,
    this.conversationRef,
  });

  final String selectionRef;
  final String title;
  final String query;

  /// 快照归属的会话；用于提示「来自另一个会话」。
  final String? conversationRef;

  @override
  bool operator ==(Object other) {
    return other is SelectionResultTarget &&
        other.selectionRef == selectionRef &&
        other.title == title &&
        other.query == query &&
        other.conversationRef == conversationRef;
  }

  @override
  int get hashCode => Object.hash(selectionRef, title, query, conversationRef);
}

/// 结果视图的浏览位置（已加载页数 + 滚动偏移）。
@immutable
class SelectionProgress {
  const SelectionProgress({required this.loadedPages, required this.scrollTop});

  /// 至少为 1（首屏）。
  final int loadedPages;
  final double scrollTop;

  @override
  bool operator ==(Object other) {
    return other is SelectionProgress &&
        other.loadedPages == loadedPages &&
        other.scrollTop == scrollTop;
  }

  @override
  int get hashCode => Object.hash(loadedPages, scrollTop);
}

/// 用当时筛选条件给快照起可读来源名（与旧前端 `describeQuery` 一致）。
String describeHandoffQuery(String search) {
  final String trimmed = search.trim();
  return trimmed.isEmpty ? '素材库中的选择' : '搜索「$trimmed」的结果';
}

/// 交接流程错误文案：先按 [TeaAppError.code] 判别，未知码回退原 message。
String handoffErrorText(TeaAppError error) {
  switch (error.code) {
    case TeaErrorCodes.conflict:
      return '其他长任务正在执行：${error.message}';
    case TeaErrorCodes.maintenanceActive:
      return '总仓维护中，暂时不能交接：${error.message}';
    case TeaErrorCodes.invalidResponse:
      return '后端返回了无法解析的快照数据：${error.message}';
    default:
      return error.message;
  }
}

/// 结果视图读取失败文案：先按 [TeaAppError.code] 判别，保留原 message。
String selectionResultErrorText(TeaAppError error) {
  switch (error.code) {
    case TeaErrorCodes.notFound:
      return '这份快照已不存在或已失效：${error.message}';
    case TeaErrorCodes.invalidResponse:
      return '后端返回了无法解析的快照数据：${error.message}';
    case TeaErrorCodes.maintenanceActive:
      return '总仓维护中，暂时无法读取快照：${error.message}';
    default:
      return error.message.isEmpty
          ? '操作失败（${error.code}）'
          : error.message;
  }
}

Map<String, Object?> _asObject(Object? raw, String field) {
  if (raw is Map<String, Object?>) return raw;
  if (raw is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in raw.entries)
        if (entry.key is String) entry.key as String: entry.value,
    };
  }
  throw BridgeFailure(
    code: TeaErrorCodes.invalidResponse,
    message: '$field 返回的不是对象',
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

int? _asOptionalInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return null;
}

String _formatBytes(int bytes) {
  if (bytes >= 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '$bytes B';
}
