import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

Map<String, Object?> libraryMap(Object? value, {required String what}) {
  if (value is Map<String, Object?>) return value;
  if (value is Map<Object?, Object?>) {
    final Map<String, Object?> out = <String, Object?>{};
    for (final MapEntry<Object?, Object?> entry in value.entries) {
      if (entry.key is! String) {
        throw BridgeFailure(
          code: TeaErrorCodes.invalidResponse,
          message: '$what 返回了非字符串键的对象',
        );
      }
      out[entry.key as String] = entry.value;
    }
    return out;
  }
  throw BridgeFailure(
    code: TeaErrorCodes.invalidResponse,
    message: '$what 返回了非对象结果: $value',
  );
}

List<Object?> libraryList(Object? value, {required String what}) {
  if (value is List<Object?>) return value;
  if (value is List) return value.cast<Object?>();
  throw BridgeFailure(
    code: TeaErrorCodes.invalidResponse,
    message: '$what 返回了非数组结果: $value',
  );
}

String libraryString(
  Map<String, Object?> json,
  String key, {
  String fallback = '',
}) {
  final Object? value = json[key];
  return value is String ? value : fallback;
}

String? libraryNullableString(Map<String, Object?> json, String key) {
  final Object? value = json[key];
  return value is String ? value : null;
}

int libraryInt(Map<String, Object?> json, String key, {int fallback = 0}) {
  final Object? value = json[key];
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

int? libraryNullableInt(Map<String, Object?> json, String key) {
  final Object? value = json[key];
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

double? libraryNullableDouble(Map<String, Object?> json, String key) {
  final Object? value = json[key];
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

bool libraryBool(
  Map<String, Object?> json,
  String key, {
  bool fallback = false,
}) {
  final Object? value = json[key];
  if (value is bool) return value;
  if (value is num) return value != 0;
  return fallback;
}

/// 标签 DTO（与 Rust `db::tags::Tag` 的 camelCase 序列化对齐）。
@immutable
class LibraryTag {
  const LibraryTag({
    required this.id,
    required this.name,
    required this.facetKey,
    this.parentId,
    this.status = 'active',
    this.isSystem = false,
    this.assetCount = 0,
    this.totalCount = 0,
    this.aliases = const <String>[],
    this.path = '',
    this.facetEffective = true,
  });

  factory LibraryTag.fromJson(Map<String, Object?> json) {
    final Object? aliases = json['aliases'];
    return LibraryTag(
      id: libraryInt(json, 'id'),
      name: libraryString(json, 'name'),
      facetKey: libraryString(json, 'facetKey', fallback: 'custom'),
      parentId: libraryNullableInt(json, 'parentId'),
      status: libraryString(json, 'status', fallback: 'active'),
      isSystem: libraryBool(json, 'isSystem'),
      assetCount: libraryInt(json, 'assetCount'),
      totalCount: libraryInt(json, 'totalCount'),
      aliases: aliases is List
          ? List<String>.unmodifiable(aliases.whereType<String>())
          : const <String>[],
      path: libraryString(json, 'path'),
      facetEffective: libraryBool(json, 'facetEffective', fallback: true),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'name': name,
    'facetKey': facetKey,
    'parentId': parentId,
    'status': status,
    'isSystem': isSystem,
    'assetCount': assetCount,
    'totalCount': totalCount,
    'aliases': aliases,
    'path': path,
    'facetEffective': facetEffective,
  };

  final int id;
  final String name;
  final String facetKey;
  final int? parentId;
  final String status;
  final bool isSystem;
  final int assetCount;
  final int totalCount;
  final List<String> aliases;
  final String path;
  final bool facetEffective;

  String get displayPath => path.isNotEmpty ? path : name;

  @override
  bool operator ==(Object other) {
    return other is LibraryTag &&
        other.id == id &&
        other.name == name &&
        other.facetKey == facetKey &&
        other.parentId == parentId &&
        other.status == status &&
        other.isSystem == isSystem &&
        other.assetCount == assetCount &&
        other.totalCount == totalCount &&
        other.path == path &&
        other.facetEffective == facetEffective &&
        listEquals(other.aliases, aliases);
  }

  @override
  int get hashCode => Object.hash(
    id,
    name,
    facetKey,
    parentId,
    status,
    isSystem,
    assetCount,
    totalCount,
    Object.hashAll(aliases),
    path,
    facetEffective,
  );
}

@immutable
class LibraryTagNode {
  const LibraryTagNode({
    required this.tag,
    this.children = const <LibraryTagNode>[],
  });

  factory LibraryTagNode.fromJson(Map<String, Object?> json) {
    final List<Object?> children = json['children'] is List
        ? (json['children']! as List).cast<Object?>()
        : const <Object?>[];
    return LibraryTagNode(
      tag: LibraryTag.fromJson(libraryMap(json['tag'], what: 'tagNode.tag')),
      children: List<LibraryTagNode>.unmodifiable(
        children.map(
          (Object? child) =>
              LibraryTagNode.fromJson(libraryMap(child, what: 'tagNode.child')),
        ),
      ),
    );
  }

  final LibraryTag tag;
  final List<LibraryTagNode> children;

  @override
  bool operator ==(Object other) {
    return other is LibraryTagNode &&
        other.tag == tag &&
        listEquals(other.children, children);
  }

  @override
  int get hashCode => Object.hash(tag, Object.hashAll(children));
}

@immutable
class LibraryTagFacet {
  const LibraryTagFacet({
    required this.key,
    required this.displayName,
    this.sortOrder = 0,
    this.isSystem = false,
    this.status = 'active',
  });

  factory LibraryTagFacet.fromJson(Map<String, Object?> json) {
    return LibraryTagFacet(
      key: libraryString(json, 'key'),
      displayName: libraryString(
        json,
        'displayName',
        fallback: libraryString(json, 'key'),
      ),
      sortOrder: libraryInt(json, 'sortOrder'),
      isSystem: libraryBool(json, 'isSystem'),
      status: libraryString(json, 'status', fallback: 'active'),
    );
  }

  final String key;
  final String displayName;
  final int sortOrder;
  final bool isSystem;
  final String status;

  @override
  bool operator ==(Object other) {
    return other is LibraryTagFacet &&
        other.key == key &&
        other.displayName == displayName &&
        other.sortOrder == sortOrder &&
        other.isSystem == isSystem &&
        other.status == status;
  }

  @override
  int get hashCode =>
      Object.hash(key, displayName, sortOrder, isSystem, status);
}

/// 色板单段（后端 `PaletteSegmentDto` 的 camelCase 形态）。
@immutable
class LibraryPaletteSegment {
  const LibraryPaletteSegment({
    required this.hex,
    required this.r,
    required this.g,
    required this.b,
    required this.ratio,
  });

  factory LibraryPaletteSegment.fromJson(Map<String, Object?> json) {
    final int r = libraryInt(json, 'r').clamp(0, 255);
    final int g = libraryInt(json, 'g').clamp(0, 255);
    final int b = libraryInt(json, 'b').clamp(0, 255);
    final String fallbackHex =
        '#${r.toRadixString(16).padLeft(2, '0')}'
        '${g.toRadixString(16).padLeft(2, '0')}'
        '${b.toRadixString(16).padLeft(2, '0')}';
    return LibraryPaletteSegment(
      hex: libraryString(json, 'hex', fallback: fallbackHex),
      r: r,
      g: g,
      b: b,
      ratio: libraryNullableDouble(json, 'ratio') ?? 0,
    );
  }

  final String hex;
  final int r;
  final int g;
  final int b;
  final double ratio;

  @override
  bool operator ==(Object other) {
    return other is LibraryPaletteSegment &&
        other.hex == hex &&
        other.r == r &&
        other.g == g &&
        other.b == b &&
        other.ratio == ratio;
  }

  @override
  int get hashCode => Object.hash(hex, r, g, b, ratio);
}

/// 素材 DTO（与 Rust `db::assets::Asset` 的 camelCase 序列化对齐）。
@immutable
class LibraryAsset {
  const LibraryAsset({
    required this.id,
    required this.filePath,
    required this.fileName,
    required this.fileExt,
    required this.fileSize,
    required this.mimeType,
    this.width,
    this.height,
    this.durationMs,
    this.takenAt,
    required this.createdAt,
    required this.modifiedAt,
    this.placeholderPath,
    this.palette = const <LibraryPaletteSegment>[],
    this.dominantHue,
    this.dominantSat,
    this.dominantLum,
    this.favorite = 0,
    this.rating = 0,
    this.userRotation = 0,
    this.tags = const <LibraryTag>[],
  });

  factory LibraryAsset.fromJson(Map<String, Object?> json) {
    final Object? rawPalette = json['palette'];
    final Object? rawTags = json['tags'];
    return LibraryAsset(
      id: libraryInt(json, 'id'),
      filePath: libraryString(json, 'filePath'),
      fileName: libraryString(json, 'fileName'),
      fileExt: libraryString(json, 'fileExt'),
      fileSize: libraryInt(json, 'fileSize'),
      mimeType: libraryString(json, 'mimeType'),
      width: libraryNullableInt(json, 'width'),
      height: libraryNullableInt(json, 'height'),
      durationMs: libraryNullableInt(json, 'durationMs'),
      takenAt: libraryNullableInt(json, 'takenAt'),
      createdAt: libraryInt(json, 'createdAt'),
      modifiedAt: libraryInt(json, 'modifiedAt'),
      placeholderPath: libraryNullableString(json, 'placeholderPath'),
      palette: rawPalette is List
          ? List<LibraryPaletteSegment>.unmodifiable(
              rawPalette.cast<Object?>().map(
                (Object? item) => LibraryPaletteSegment.fromJson(
                  libraryMap(item, what: 'asset.palette'),
                ),
              ),
            )
          : const <LibraryPaletteSegment>[],
      dominantHue: libraryNullableInt(json, 'dominantHue'),
      dominantSat: libraryNullableInt(json, 'dominantSat'),
      dominantLum: libraryNullableInt(json, 'dominantLum'),
      favorite: libraryInt(json, 'favorite'),
      rating: libraryInt(json, 'rating'),
      userRotation: libraryInt(json, 'userRotation'),
      tags: rawTags is List
          ? List<LibraryTag>.unmodifiable(
              rawTags.cast<Object?>().map(
                (Object? item) =>
                    LibraryTag.fromJson(libraryMap(item, what: 'asset.tags')),
              ),
            )
          : const <LibraryTag>[],
    );
  }

  final int id;
  final String filePath;
  final String fileName;
  final String fileExt;
  final int fileSize;
  final String mimeType;
  final int? width;
  final int? height;
  final int? durationMs;
  final int? takenAt;
  final int createdAt;
  final int modifiedAt;
  final String? placeholderPath;
  final List<LibraryPaletteSegment> palette;
  final int? dominantHue;
  final int? dominantSat;
  final int? dominantLum;
  final int favorite;
  final int rating;
  final int userRotation;
  final List<LibraryTag> tags;

  bool get isVideo {
    if (mimeType.toLowerCase().startsWith('video/')) return true;
    final String ext = fileExt.toLowerCase();
    return const <String>{
      'mp4',
      'mov',
      'm4v',
      'mkv',
      'avi',
      'webm',
      'flv',
      'wmv',
      'mpg',
      'mpeg',
      'ts',
      'mts',
      'm2ts',
    }.contains(ext);
  }

  bool get isFavorite => favorite != 0;

  String get resolutionLabel =>
      width != null && height != null ? '$width×$height' : '';

  LibraryAsset copyWith({
    int? rating,
    int? favorite,
    List<LibraryTag>? tags,
    List<LibraryPaletteSegment>? palette,
    int? dominantHue,
    int? dominantSat,
    int? dominantLum,
  }) {
    return LibraryAsset(
      id: id,
      filePath: filePath,
      fileName: fileName,
      fileExt: fileExt,
      fileSize: fileSize,
      mimeType: mimeType,
      width: width,
      height: height,
      durationMs: durationMs,
      takenAt: takenAt,
      createdAt: createdAt,
      modifiedAt: modifiedAt,
      placeholderPath: placeholderPath,
      palette: palette ?? this.palette,
      dominantHue: dominantHue ?? this.dominantHue,
      dominantSat: dominantSat ?? this.dominantSat,
      dominantLum: dominantLum ?? this.dominantLum,
      favorite: favorite ?? this.favorite,
      rating: rating ?? this.rating,
      userRotation: userRotation,
      tags: tags ?? this.tags,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is LibraryAsset &&
        other.id == id &&
        other.filePath == filePath &&
        other.fileName == fileName &&
        other.fileExt == fileExt &&
        other.fileSize == fileSize &&
        other.mimeType == mimeType &&
        other.width == width &&
        other.height == height &&
        other.durationMs == durationMs &&
        other.takenAt == takenAt &&
        other.createdAt == createdAt &&
        other.modifiedAt == modifiedAt &&
        other.placeholderPath == placeholderPath &&
        listEquals(other.palette, palette) &&
        other.dominantHue == dominantHue &&
        other.dominantSat == dominantSat &&
        other.dominantLum == dominantLum &&
        other.favorite == favorite &&
        other.rating == rating &&
        other.userRotation == userRotation &&
        listEquals(other.tags, tags);
  }

  @override
  int get hashCode => Object.hashAll(<Object?>[
    id,
    filePath,
    fileName,
    fileExt,
    fileSize,
    mimeType,
    width,
    height,
    durationMs,
    takenAt,
    createdAt,
    modifiedAt,
    placeholderPath,
    Object.hashAll(palette),
    dominantHue,
    dominantSat,
    dominantLum,
    favorite,
    rating,
    userRotation,
    Object.hashAll(tags),
  ]);
}

@immutable
class LibraryAssetPage {
  const LibraryAssetPage({
    required this.items,
    required this.total,
    required this.hasMore,
    this.warnings = const <String>[],
  });

  factory LibraryAssetPage.fromJson(Map<String, Object?> json) {
    final Object? rawItems = json['items'];
    final Object? rawWarnings = json['warnings'];
    return LibraryAssetPage(
      items: rawItems is List
          ? List<LibraryAsset>.unmodifiable(
              rawItems.cast<Object?>().map(
                (Object? item) => LibraryAsset.fromJson(
                  libraryMap(item, what: 'assetPage.item'),
                ),
              ),
            )
          : const <LibraryAsset>[],
      total: libraryInt(json, 'total'),
      hasMore: libraryBool(json, 'hasMore'),
      warnings: rawWarnings is List
          ? List<String>.unmodifiable(rawWarnings.whereType<String>())
          : const <String>[],
    );
  }

  final List<LibraryAsset> items;
  final int total;
  final bool hasMore;
  final List<String> warnings;
}

@immutable
class LibraryDirectoryGrant {
  const LibraryDirectoryGrant({
    required this.grantRef,
    this.directoryRef,
    required this.displayName,
    required this.displayPath,
    this.available = true,
  });

  factory LibraryDirectoryGrant.fromJson(Map<String, Object?> json) {
    return LibraryDirectoryGrant(
      grantRef: libraryString(json, 'grantRef'),
      directoryRef: libraryNullableString(json, 'directoryRef'),
      displayName: libraryString(json, 'displayName'),
      displayPath: libraryString(json, 'displayPath'),
      available: libraryBool(json, 'available', fallback: true),
    );
  }

  final String grantRef;
  final String? directoryRef;
  final String displayName;
  final String displayPath;
  final bool available;
}

@immutable
class LibraryExportTask {
  const LibraryExportTask({
    required this.id,
    required this.status,
    required this.total,
    required this.done,
    this.destDir,
    this.warning,
  });

  factory LibraryExportTask.fromJson(Map<String, Object?> json) {
    return LibraryExportTask(
      id: libraryInt(json, 'id'),
      status: libraryString(json, 'status'),
      total: libraryInt(json, 'total'),
      done: libraryInt(json, 'done'),
      destDir: libraryNullableString(json, 'destDir'),
      warning: libraryNullableString(json, 'warning'),
    );
  }

  final int id;
  final String status;
  final int total;
  final int done;
  final String? destDir;
  final String? warning;
}

@immutable
class LibraryExportCounts {
  const LibraryExportCounts({
    required this.copied,
    required this.failed,
    required this.skipped,
  });

  factory LibraryExportCounts.fromJson(Map<String, Object?> json) {
    return LibraryExportCounts(
      copied: libraryInt(json, 'copied'),
      failed: libraryInt(json, 'failed'),
      skipped: libraryInt(json, 'skipped'),
    );
  }

  final int copied;
  final int failed;
  final int skipped;
}

@immutable
class LibraryExportItem {
  const LibraryExportItem({
    required this.id,
    required this.fileName,
    required this.state,
    this.errorCode,
    this.errorMessage,
  });

  factory LibraryExportItem.fromJson(Map<String, Object?> json) {
    return LibraryExportItem(
      id: libraryInt(json, 'id'),
      fileName: libraryString(json, 'fileName'),
      state: libraryString(json, 'state'),
      errorCode: libraryNullableString(json, 'errorCode'),
      errorMessage: libraryNullableString(json, 'errorMessage'),
    );
  }

  final int id;
  final String fileName;
  final String state;
  final String? errorCode;
  final String? errorMessage;

  bool get isFailed => state == 'failed';
  bool get isCopied => state == 'copied';
  bool get isSkipped => state == 'skipped';
}

@immutable
class LibraryExportReport {
  const LibraryExportReport({
    required this.task,
    required this.counts,
    required this.items,
  });

  factory LibraryExportReport.fromJson(Map<String, Object?> json) {
    final Object? rawItems = json['items'];
    return LibraryExportReport(
      task: LibraryExportTask.fromJson(
        libraryMap(json['task'], what: 'exportReport.task'),
      ),
      counts: LibraryExportCounts.fromJson(
        libraryMap(json['counts'], what: 'exportReport.counts'),
      ),
      items: rawItems is List
          ? List<LibraryExportItem>.unmodifiable(
              rawItems.cast<Object?>().map(
                (Object? item) => LibraryExportItem.fromJson(
                  libraryMap(item, what: 'exportReport.item'),
                ),
              ),
            )
          : const <LibraryExportItem>[],
    );
  }

  final LibraryExportTask task;
  final LibraryExportCounts counts;
  final List<LibraryExportItem> items;

  List<LibraryExportItem> get failedItems => items
      .where((LibraryExportItem item) => item.isFailed)
      .toList(growable: false);
}

@immutable
class LibraryMoveTarget {
  const LibraryMoveTarget({
    required this.collectionRef,
    required this.relativePath,
    required this.label,
  });

  factory LibraryMoveTarget.fromJson(Map<String, Object?> json) {
    return LibraryMoveTarget(
      collectionRef: libraryString(json, 'collectionRef'),
      relativePath: libraryString(json, 'relativePath'),
      label: libraryString(json, 'label'),
    );
  }

  final String collectionRef;
  final String relativePath;
  final String label;
}

@immutable
class LibraryMoveItem {
  const LibraryMoveItem({
    required this.itemId,
    required this.assetId,
    required this.fileName,
    required this.state,
    this.errorCode,
  });

  factory LibraryMoveItem.fromJson(Map<String, Object?> json) {
    return LibraryMoveItem(
      itemId: libraryString(json, 'itemId'),
      assetId: libraryInt(json, 'assetId'),
      fileName: libraryString(json, 'fileName'),
      state: libraryString(json, 'state'),
      errorCode: libraryNullableString(json, 'errorCode'),
    );
  }

  final String itemId;
  final int assetId;
  final String fileName;
  final String state;
  final String? errorCode;

  bool get isCommitted => state == 'committed';
  bool get isFailed => state == 'failed';
  bool get isUnknown => state == 'moved';
}

@immutable
class LibraryMoveReport {
  const LibraryMoveReport({
    required this.operationRef,
    required this.collectionPath,
    required this.moved,
    required this.failed,
    required this.unknown,
    required this.skipped,
    required this.cancelled,
    required this.items,
  });

  factory LibraryMoveReport.fromJson(Map<String, Object?> json) {
    final Object? rawItems = json['items'];
    return LibraryMoveReport(
      operationRef: libraryString(json, 'operationRef'),
      collectionPath: libraryString(json, 'collectionPath'),
      moved: libraryInt(json, 'moved'),
      failed: libraryInt(json, 'failed'),
      unknown: libraryInt(json, 'unknown'),
      skipped: libraryInt(json, 'skipped'),
      cancelled: libraryBool(json, 'cancelled'),
      items: rawItems is List
          ? List<LibraryMoveItem>.unmodifiable(
              rawItems.cast<Object?>().map(
                (Object? item) => LibraryMoveItem.fromJson(
                  libraryMap(item, what: 'moveReport.item'),
                ),
              ),
            )
          : const <LibraryMoveItem>[],
    );
  }

  final String operationRef;
  final String collectionPath;
  final int moved;
  final int failed;
  final int unknown;
  final int skipped;
  final bool cancelled;
  final List<LibraryMoveItem> items;

  List<LibraryMoveItem> get failedItems => items
      .where((LibraryMoveItem item) => item.isFailed)
      .toList(growable: false);

  List<LibraryMoveItem> get unknownItems => items
      .where((LibraryMoveItem item) => item.isUnknown)
      .toList(growable: false);

  List<LibraryMoveItem> get unsettledItems => items
      .where((LibraryMoveItem item) => !item.isCommitted)
      .toList(growable: false);

  bool get allCommitted =>
      failed == 0 && unknown == 0 && skipped == 0 && !cancelled;
}

@immutable
class LibraryTagOp {
  const LibraryTagOp({
    required this.id,
    required this.assetId,
    required this.tagId,
    required this.op,
    required this.actor,
    this.batchId,
    required this.tagName,
    required this.assetName,
  });

  factory LibraryTagOp.fromJson(Map<String, Object?> json) {
    return LibraryTagOp(
      id: libraryInt(json, 'id'),
      assetId: libraryInt(json, 'assetId'),
      tagId: libraryInt(json, 'tagId'),
      op: libraryString(json, 'op'),
      actor: libraryString(json, 'actor'),
      batchId: libraryNullableInt(json, 'batchId'),
      tagName: libraryString(json, 'tagName'),
      assetName: libraryString(json, 'assetName'),
    );
  }

  final int id;
  final int assetId;
  final int tagId;
  final String op;
  final String actor;
  final int? batchId;
  final String tagName;
  final String assetName;
}
