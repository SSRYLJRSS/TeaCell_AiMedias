import 'package:flutter/foundation.dart' show immutable;
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

Map<String, Object?> superSearchMap(Object? value, {String what = '结果'}) {
  if (value is Map<String, Object?>) {
    return value;
  }
  if (value is Map) {
    final Map<String, Object?> out = <String, Object?>{};
    for (final MapEntry<Object?, Object?> entry in value.entries) {
      final Object? key = entry.key;
      if (key is! String) {
        throw BridgeFailure(
          code: TeaErrorCodes.invalidResponse,
          message: '$what 返回了非字符串键的对象',
        );
      }
      out[key] = entry.value;
    }
    return out;
  }
  throw BridgeFailure(
    code: TeaErrorCodes.invalidResponse,
    message: '$what 不是对象',
  );
}

List<Object?> superSearchList(Object? value, {String what = '结果'}) {
  if (value is List<Object?>) {
    return value;
  }
  if (value is List) {
    return value.cast<Object?>();
  }
  throw BridgeFailure(
    code: TeaErrorCodes.invalidResponse,
    message: '$what 不是数组',
  );
}

Map<String, Object?>? superSearchNullableMap(Object? value) {
  if (value == null) {
    return null;
  }
  return superSearchMap(value);
}

String superSearchString(
  Map<String, Object?> map,
  String key, {
  String fallback = '',
}) {
  final Object? value = map[key];
  return value is String ? value : fallback;
}

int superSearchInt(Map<String, Object?> map, String key, {int fallback = 0}) {
  final Object? value = map[key];
  if (value is num) {
    return value.toInt();
  }
  if (value is String) {
    return int.tryParse(value) ?? fallback;
  }
  return fallback;
}

int? superSearchNullableInt(Map<String, Object?> map, String key) {
  final Object? value = map[key];
  if (value is num) {
    return value.toInt();
  }
  if (value is String) {
    return int.tryParse(value);
  }
  return null;
}

double? superSearchNullableDouble(Map<String, Object?> map, String key) {
  final Object? value = map[key];
  if (value is num) {
    return value.toDouble();
  }
  if (value is String) {
    return double.tryParse(value);
  }
  return null;
}

bool superSearchBool(
  Map<String, Object?> map,
  String key, {
  bool fallback = false,
}) {
  final Object? value = map[key];
  if (value is bool) {
    return value;
  }
  if (value is num) {
    return value != 0;
  }
  return fallback;
}

@immutable
class SearchWarningModel {
  const SearchWarningModel({
    required this.source,
    required this.message,
    this.zone,
  });

  factory SearchWarningModel.fromJson(Object? raw) {
    if (raw is String) {
      return SearchWarningModel(source: 'plan', message: raw);
    }
    final Map<String, Object?> map = superSearchMap(raw, what: 'warning');
    final Object? zone = map['zone'];
    return SearchWarningModel(
      source: superSearchString(map, 'source', fallback: 'plan'),
      message: superSearchString(map, 'message'),
      zone: zone is String && zone.isNotEmpty ? zone : null,
    );
  }

  final String source;
  final String? zone;
  final String message;

  String get zoneLabel {
    switch (zone) {
      case 'filter':
        return '必须';
      case 'should':
        return '优先';
      case 'mustNot':
        return '排除';
      default:
        return '';
    }
  }

  String get displayText {
    final String prefix = zoneLabel;
    return prefix.isEmpty ? message : '[$prefix] $message';
  }
}

List<SearchWarningModel> superSearchWarnings(Object? raw) {
  if (raw == null) {
    return const <SearchWarningModel>[];
  }
  return superSearchList(raw, what: 'warnings')
      .map(SearchWarningModel.fromJson)
      .toList(growable: false);
}

@immutable
class ResolvedTagModel {
  const ResolvedTagModel({
    required this.facetKey,
    required this.text,
    required this.tagId,
    required this.path,
  });

  factory ResolvedTagModel.fromJson(Object? raw) {
    final Map<String, Object?> map = superSearchMap(raw, what: 'resolvedTag');
    return ResolvedTagModel(
      facetKey: superSearchString(map, 'facetKey'),
      text: superSearchString(map, 'text'),
      tagId: superSearchInt(map, 'tagId'),
      path: superSearchString(map, 'path'),
    );
  }

  final String facetKey;
  final String text;
  final int tagId;
  final String path;
}

@immutable
class SuperSearchAsset {
  const SuperSearchAsset({
    required this.id,
    required this.fileName,
    required this.filePath,
    this.fileExt,
    this.mimeType,
    this.width,
    this.height,
    this.durationMs,
    this.fileSize,
    this.rating = 0,
    this.favorite = false,
    this.placeholderPath,
  });

  factory SuperSearchAsset.fromJson(Object? raw) {
    final Map<String, Object?> map = superSearchMap(raw, what: 'asset');
    final int id = superSearchInt(map, 'id', fallback: -1);
    if (id < 0) {
      throw const BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: '素材缺少 id',
      );
    }
    return SuperSearchAsset(
      id: id,
      fileName: superSearchString(map, 'fileName'),
      filePath: superSearchString(map, 'filePath'),
      fileExt: map['fileExt'] is String ? map['fileExt']! as String : null,
      mimeType: map['mimeType'] is String ? map['mimeType']! as String : null,
      width: superSearchNullableInt(map, 'width'),
      height: superSearchNullableInt(map, 'height'),
      durationMs: superSearchNullableInt(map, 'durationMs'),
      fileSize: superSearchNullableInt(map, 'fileSize'),
      rating: superSearchInt(map, 'rating'),
      favorite: superSearchBool(map, 'favorite'),
      placeholderPath: map['placeholderPath'] is String
          ? map['placeholderPath']! as String
          : null,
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
  final int rating;
  final bool favorite;
  final String? placeholderPath;

  bool get isVideo {
    final String mime = mimeType ?? '';
    if (mime.startsWith('video/')) {
      return true;
    }
    final int? duration = durationMs;
    return duration != null && duration > 0;
  }

  String get metaLabel {
    final List<String> parts = <String>[];
    final int? w = width;
    final int? h = height;
    if (w != null && h != null && w > 0 && h > 0) {
      parts.add('$w×$h');
    }
    final int? duration = durationMs;
    if (duration != null && duration > 0) {
      final int totalSeconds = duration ~/ 1000;
      final int minutes = totalSeconds ~/ 60;
      final int seconds = totalSeconds % 60;
      parts.add(
        '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}',
      );
    }
    final int? size = fileSize;
    if (size != null && size > 0) {
      if (size >= 1024 * 1024) {
        parts.add('${(size / (1024 * 1024)).toStringAsFixed(1)} MB');
      } else if (size >= 1024) {
        parts.add('${(size / 1024).toStringAsFixed(1)} KB');
      } else {
        parts.add('$size B');
      }
    }
    if (parts.isEmpty) {
      final String? ext = fileExt;
      if (ext != null && ext.isNotEmpty) {
        parts.add(ext.toUpperCase());
      }
    }
    return parts.join(' · ');
  }
}

@immutable
class PlanAssetPageModel {
  const PlanAssetPageModel({
    required this.items,
    required this.total,
    required this.hasMore,
    required this.warnings,
  });

  factory PlanAssetPageModel.fromJson(Object? raw) {
    final Map<String, Object?> map = superSearchMap(raw, what: 'listAssetsByPlan');
    final List<SuperSearchAsset> items = superSearchList(
      map['items'] ?? const <Object?>[],
      what: 'listAssetsByPlan.items',
    ).map(SuperSearchAsset.fromJson).toList(growable: false);
    return PlanAssetPageModel(
      items: items,
      total: superSearchInt(map, 'total', fallback: items.length),
      hasMore: superSearchBool(map, 'hasMore'),
      warnings: superSearchWarnings(map['warnings']),
    );
  }

  final List<SuperSearchAsset> items;
  final int total;
  final bool hasMore;
  final List<SearchWarningModel> warnings;
}

@immutable
class PlanIdsResultModel {
  const PlanIdsResultModel({
    required this.ids,
    required this.total,
    required this.truncated,
    required this.warnings,
  });

  factory PlanIdsResultModel.fromJson(Object? raw) {
    final Map<String, Object?> map = superSearchMap(raw, what: 'listAssetIdsByPlan');
    final List<int> ids = superSearchList(
      map['ids'] ?? const <Object?>[],
      what: 'listAssetIdsByPlan.ids',
    ).map((Object? value) {
      if (value is num) {
        return value.toInt();
      }
      if (value is String) {
        return int.tryParse(value) ?? 0;
      }
      return 0;
    }).toList(growable: false);
    return PlanIdsResultModel(
      ids: ids,
      total: superSearchInt(map, 'total', fallback: ids.length),
      truncated: superSearchBool(map, 'truncated'),
      warnings: superSearchWarnings(map['warnings']),
    );
  }

  final List<int> ids;
  final int total;
  final bool truncated;
  final List<SearchWarningModel> warnings;
}

@immutable
class LeafDiagnosticModel {
  const LeafDiagnosticModel({
    required this.zone,
    required this.path,
    required this.planRevision,
    required this.label,
    required this.selfCount,
    required this.resultCount,
    required this.countWithoutLeaf,
    required this.delta,
  });

  factory LeafDiagnosticModel.fromJson(Object? raw) {
    final Map<String, Object?> map = superSearchMap(raw, what: 'leafDiagnostic');
    return LeafDiagnosticModel(
      zone: superSearchString(map, 'zone', fallback: 'filter'),
      path: superSearchList(
        map['path'] ?? const <Object?>[],
        what: 'leafDiagnostic.path',
      ).map((Object? v) {
        if (v is num) {
          return v.toInt();
        }
        return int.tryParse(v.toString()) ?? 0;
      }).toList(growable: false),
      planRevision: superSearchInt(map, 'planRevision'),
      label: superSearchString(map, 'label'),
      selfCount: superSearchInt(map, 'selfCount'),
      resultCount: superSearchInt(map, 'resultCount'),
      countWithoutLeaf: superSearchInt(map, 'countWithoutLeaf'),
      delta: superSearchInt(map, 'delta'),
    );
  }

  final String zone;
  final List<int> path;
  final int planRevision;
  final String label;
  final int selfCount;
  final int resultCount;
  final int countWithoutLeaf;
  final int delta;

  bool get isZeroing => delta > 0 && resultCount == 0;
}

@immutable
class ShouldDiagnosticModel {
  const ShouldDiagnosticModel({
    required this.index,
    required this.planRevision,
    required this.label,
    required this.hitCount,
    required this.totalCount,
  });

  factory ShouldDiagnosticModel.fromJson(Object? raw) {
    final Map<String, Object?> map = superSearchMap(raw, what: 'shouldDiagnostic');
    return ShouldDiagnosticModel(
      index: superSearchInt(map, 'index'),
      planRevision: superSearchInt(map, 'planRevision'),
      label: superSearchString(map, 'label'),
      hitCount: superSearchInt(map, 'hitCount'),
      totalCount: superSearchInt(map, 'totalCount'),
    );
  }

  final int index;
  final int planRevision;
  final String label;
  final int hitCount;
  final int totalCount;
}

@immutable
class PlanDiagnosticsModel {
  const PlanDiagnosticsModel({
    required this.leaves,
    required this.should,
    required this.warnings,
  });

  factory PlanDiagnosticsModel.fromJson(Object? raw) {
    final Map<String, Object?> map = superSearchMap(raw, what: 'diagnoseSearchPlan');
    return PlanDiagnosticsModel(
      leaves: superSearchList(
        map['leaves'] ?? const <Object?>[],
        what: 'diagnoseSearchPlan.leaves',
      ).map(LeafDiagnosticModel.fromJson).toList(growable: false),
      should: superSearchList(
        map['should'] ?? const <Object?>[],
        what: 'diagnoseSearchPlan.should',
      ).map(ShouldDiagnosticModel.fromJson).toList(growable: false),
      warnings: superSearchWarnings(map['warnings']),
    );
  }

  final List<LeafDiagnosticModel> leaves;
  final List<ShouldDiagnosticModel> should;
  final List<SearchWarningModel> warnings;
}

@immutable
class AiSearchParseResultModel {
  const AiSearchParseResultModel({
    required this.intent,
    required this.expr,
    required this.plan,
    required this.sortBy,
    required this.sortDir,
    required this.explanation,
    required this.warnings,
    required this.resolvedTags,
    required this.parseStatus,
  });

  factory AiSearchParseResultModel.fromJson(Object? raw) {
    final Map<String, Object?> map = superSearchMap(raw, what: 'aiParseSearchQuery');
    final Object? rawPlan = map['plan'];
    final Object? rawExpr = map['expr'];
    final List<String> warnings = superSearchList(
      map['warnings'] ?? const <Object?>[],
      what: 'aiParseSearchQuery.warnings',
    ).map((Object? item) {
      if (item is String) {
        return item;
      }
      if (item is Map) {
        return superSearchString(
          superSearchMap(item),
          'message',
          fallback: item.toString(),
        );
      }
      return item.toString();
    }).toList(growable: false);
    final String status = superSearchString(map, 'parseStatus', fallback: 'full');
    return AiSearchParseResultModel(
      intent: map['intent'],
      expr: rawExpr is Map ? superSearchMap(rawExpr) : null,
      plan: rawPlan is Map ? superSearchMap(rawPlan) : null,
      sortBy: superSearchString(map, 'sortBy', fallback: 'created_at'),
      sortDir: superSearchString(map, 'sortDir', fallback: 'desc'),
      explanation: superSearchString(map, 'explanation'),
      warnings: warnings,
      resolvedTags: superSearchList(
        map['resolvedTags'] ?? const <Object?>[],
        what: 'aiParseSearchQuery.resolvedTags',
      ).map(ResolvedTagModel.fromJson).toList(growable: false),
      parseStatus: switch (status) {
        'partial' => 'partial',
        'keyword' => 'keyword',
        _ => 'full',
      },
    );
  }

  final Object? intent;
  final Map<String, Object?>? expr;
  final Map<String, Object?>? plan;
  final String sortBy;
  final String sortDir;
  final String explanation;
  final List<String> warnings;
  final List<ResolvedTagModel> resolvedTags;
  final String parseStatus;
}
