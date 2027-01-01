import 'package:material_ui/material_ui.dart' show immutable;

/// 查看器消费的后端数据模型（Asset / Tag / TagFacet / VideoProxy）。
///
/// 字段名与 Rust `#[serde(rename_all = "camelCase")]` 输出一一对应；解析对缺省
/// 字段容错，但类型不匹配时按缺省处理而不是抛异常（坏一条记录不拖垮整个查看器）。

const Set<String> viewerVideoExtensions = <String>{
  'mp4',
  'm4v',
  'mov',
  'avi',
  'mkv',
  'webm',
  'wmv',
  'flv',
  'mpg',
  'mpeg',
  '3gp',
  'ts',
  'vob',
  'rm',
  'rmvb',
};

bool viewerLooksLikeVideo({
  String? mimeType,
  Object? durationMs,
  String? fileExt,
}) {
  if (mimeType != null && mimeType.toLowerCase().startsWith('video/')) {
    return true;
  }
  if (durationMs is num && durationMs > 0) return true;
  final String ext = (fileExt ?? '').toLowerCase().replaceFirst('.', '');
  return ext.isNotEmpty && viewerVideoExtensions.contains(ext);
}

Map<String, Object?> viewerJsonMap(Object? raw, String context) {
  if (raw is Map<String, Object?>) return raw;
  if (raw is Map) {
    final Map<String, Object?> out = <String, Object?>{};
    for (final MapEntry<Object?, Object?> entry in raw.entries) {
      final Object? key = entry.key;
      if (key is String) out[key] = entry.value;
    }
    return out;
  }
  throw FormatException('$context: 期望 JSON 对象，实际为 ${raw.runtimeType}');
}

List<Object?> viewerJsonList(Object? raw) {
  if (raw is List) return raw;
  return const <Object?>[];
}

String? _string(Map<String, Object?> json, String key) {
  final Object? value = json[key];
  return value is String ? value : null;
}

int _intOr(Map<String, Object?> json, String key, int fallback) {
  final Object? value = json[key];
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

int? _intOrNull(Map<String, Object?> json, String key) {
  final Object? value = json[key];
  if (value is num) return value.toInt();
  return null;
}

double? _doubleOrNull(Map<String, Object?> json, String key) {
  final Object? value = json[key];
  if (value is num) return value.toDouble();
  return null;
}

bool _boolOr(Map<String, Object?> json, String key, bool fallback) {
  final Object? value = json[key];
  return value is bool ? value : fallback;
}

List<String> _stringList(Object? raw) {
  if (raw is List) return raw.whereType<String>().toList(growable: false);
  return const <String>[];
}

@immutable
class ViewerTag {
  const ViewerTag({
    required this.id,
    required this.name,
    required this.facetKey,
    this.path = '',
    this.aliases = const <String>[],
    this.isSystem = false,
    this.assetCount = 0,
    this.totalCount = 0,
  });

  factory ViewerTag.fromJson(Map<String, Object?> json) {
    final int id = _intOr(json, 'id', 0);
    final String name = _string(json, 'name') ?? _string(json, 'canonicalName') ?? '#$id';
    return ViewerTag(
      id: id,
      name: name,
      facetKey: _string(json, 'facetKey') ?? '',
      path: _string(json, 'path') ?? '',
      aliases: _stringList(json['aliases']),
      isSystem: _boolOr(json, 'isSystem', false),
      assetCount: _intOr(json, 'assetCount', 0),
      totalCount: _intOr(json, 'totalCount', 0),
    );
  }

  final int id;
  final String name;
  final String facetKey;
  final String path;
  final List<String> aliases;
  final bool isSystem;
  final int assetCount;
  final int totalCount;

  String get displayLabel => path.isNotEmpty ? path : name;

  bool matchesQuery(String query) {
    final String q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    if (name.toLowerCase().contains(q)) return true;
    if (path.toLowerCase().contains(q)) return true;
    for (final String alias in aliases) {
      if (alias.toLowerCase().contains(q)) return true;
    }
    return false;
  }

  @override
  bool operator ==(Object other) => other is ViewerTag && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'ViewerTag($id, $name)';
}

@immutable
class ViewerTagFacet {
  const ViewerTagFacet({
    required this.key,
    required this.displayName,
    this.description = '',
    this.selectionMode = '',
    this.inputMode = '',
    this.maxItems,
    this.appliesTo = '',
    this.facetKind = 'tag',
    this.numUnit = '',
    this.numDecimals = 0,
    this.isSystem = false,
    this.sortOrder = 0,
    this.status = 'active',
  });

  factory ViewerTagFacet.fromJson(Map<String, Object?> json) {
    final String key = _string(json, 'key') ?? '';
    return ViewerTagFacet(
      key: key,
      displayName: _string(json, 'displayName') ?? key,
      description: _string(json, 'description') ?? '',
      selectionMode: _string(json, 'selectionMode') ?? '',
      inputMode: _string(json, 'inputMode') ?? '',
      maxItems: _intOrNull(json, 'maxItems'),
      appliesTo: _string(json, 'appliesTo') ?? '',
      facetKind: _string(json, 'facetKind') ?? 'tag',
      numUnit: _string(json, 'numUnit') ?? '',
      numDecimals: _intOr(json, 'numDecimals', 0),
      isSystem: _boolOr(json, 'isSystem', false),
      sortOrder: _intOr(json, 'sortOrder', 0),
      status: _string(json, 'status') ?? 'active',
    );
  }

  final String key;
  final String displayName;
  final String description;
  final String selectionMode;
  final String inputMode;
  final int? maxItems;
  final String appliesTo;
  final String facetKind;
  final String numUnit;
  final int numDecimals;
  final bool isSystem;
  final int sortOrder;
  final String status;

  bool get isActive => status == 'active';
  bool get isTagKind => facetKind != 'number';
}

@immutable
class ViewerPaletteSegment {
  const ViewerPaletteSegment({
    required this.hex,
    required this.r,
    required this.g,
    required this.b,
    required this.ratio,
  });

  factory ViewerPaletteSegment.fromJson(Map<String, Object?> json) {
    return ViewerPaletteSegment(
      hex: _string(json, 'hex') ?? '',
      r: _intOr(json, 'r', 0),
      g: _intOr(json, 'g', 0),
      b: _intOr(json, 'b', 0),
      ratio: _doubleOrNull(json, 'ratio') ?? 0,
    );
  }

  final String hex;
  final int r;
  final int g;
  final int b;
  final double ratio;
}

@immutable
class ViewerAsset {
  const ViewerAsset({
    required this.id,
    this.filePath = '',
    this.fileName = '',
    this.fileExt = '',
    this.fileSize = 0,
    this.mimeType = '',
    this.width,
    this.height,
    this.durationMs,
    this.videoCodec,
    this.audioCodec,
    this.takenAt,
    this.createdAt = 0,
    this.modifiedAt = 0,
    this.hash,
    this.placeholderPath,
    this.hdThumbnailPath,
    this.camera,
    this.lens,
    this.iso,
    this.aperture,
    this.shutter,
    this.focal,
    this.mediaKind,
    this.containerFormat,
    this.videoProfile,
    this.pixelFormat,
    this.bitDepth,
    this.frameRate,
    this.videoBitRate,
    this.colorRange,
    this.colorSpace,
    this.colorTransfer,
    this.colorPrimaries,
    this.audioSampleRate,
    this.audioChannels,
    this.audioLayout,
    this.rotation,
    this.mediaMetadataJson,
    this.metadataVersion,
    this.metadataScannedAt,
    this.metadataError,
    this.palette = const <ViewerPaletteSegment>[],
    this.dominantHue,
    this.dominantSat,
    this.dominantLum,
    this.contentDescription = '',
    this.latitude,
    this.longitude,
    this.favorite = 0,
    this.rating = 0,
    this.userRotation = 0,
    this.phash,
    this.tags = const <ViewerTag>[],
  });

  factory ViewerAsset.fromJson(Map<String, Object?> json) {
    final int id = _intOr(json, 'id', 0);
    final Object? rawPalette = json['palette'];
    final List<ViewerPaletteSegment> palette = rawPalette is List
        ? rawPalette
              .whereType<Map<Object?, Object?>>()
              .map(
                (Map<Object?, Object?> item) => ViewerPaletteSegment.fromJson(
                  viewerJsonMap(item, 'palette'),
                ),
              )
              .toList(growable: false)
        : const <ViewerPaletteSegment>[];
    final Object? rawTags = json['tags'];
    final List<ViewerTag> tags = rawTags is List
        ? rawTags
              .whereType<Map<Object?, Object?>>()
              .map(
                (Map<Object?, Object?> item) =>
                    ViewerTag.fromJson(viewerJsonMap(item, 'tag')),
              )
              .toList(growable: false)
        : const <ViewerTag>[];
    return ViewerAsset(
      id: id,
      filePath: _string(json, 'filePath') ?? '',
      fileName: _string(json, 'fileName') ?? '',
      fileExt: _string(json, 'fileExt') ?? '',
      fileSize: _intOr(json, 'fileSize', 0),
      mimeType: _string(json, 'mimeType') ?? '',
      width: _intOrNull(json, 'width'),
      height: _intOrNull(json, 'height'),
      durationMs: _intOrNull(json, 'durationMs'),
      videoCodec: _string(json, 'videoCodec'),
      audioCodec: _string(json, 'audioCodec'),
      takenAt: _intOrNull(json, 'takenAt'),
      createdAt: _intOr(json, 'createdAt', 0),
      modifiedAt: _intOr(json, 'modifiedAt', 0),
      hash: _string(json, 'hash'),
      placeholderPath: _string(json, 'placeholderPath'),
      hdThumbnailPath: _string(json, 'hdThumbnailPath'),
      camera: _string(json, 'camera'),
      lens: _string(json, 'lens'),
      iso: _intOrNull(json, 'iso'),
      aperture: _doubleOrNull(json, 'aperture'),
      shutter: _string(json, 'shutter'),
      focal: _doubleOrNull(json, 'focal'),
      mediaKind: _string(json, 'mediaKind'),
      containerFormat: _string(json, 'containerFormat'),
      videoProfile: _string(json, 'videoProfile'),
      pixelFormat: _string(json, 'pixelFormat'),
      bitDepth: _intOrNull(json, 'bitDepth'),
      frameRate: _doubleOrNull(json, 'frameRate'),
      videoBitRate: _intOrNull(json, 'videoBitRate'),
      colorRange: _string(json, 'colorRange'),
      colorSpace: _string(json, 'colorSpace'),
      colorTransfer: _string(json, 'colorTransfer'),
      colorPrimaries: _string(json, 'colorPrimaries'),
      audioSampleRate: _intOrNull(json, 'audioSampleRate'),
      audioChannels: _intOrNull(json, 'audioChannels'),
      audioLayout: _string(json, 'audioLayout'),
      rotation: _intOrNull(json, 'rotation'),
      mediaMetadataJson: _string(json, 'mediaMetadataJson'),
      metadataVersion: _intOrNull(json, 'metadataVersion'),
      metadataScannedAt: _intOrNull(json, 'metadataScannedAt'),
      metadataError: _string(json, 'metadataError'),
      palette: palette,
      dominantHue: _intOrNull(json, 'dominantHue'),
      dominantSat: _intOrNull(json, 'dominantSat'),
      dominantLum: _intOrNull(json, 'dominantLum'),
      contentDescription: _string(json, 'contentDescription') ?? '',
      latitude: _doubleOrNull(json, 'latitude'),
      longitude: _doubleOrNull(json, 'longitude'),
      favorite: _intOr(json, 'favorite', 0),
      rating: _intOr(json, 'rating', 0),
      userRotation: _intOr(json, 'userRotation', 0),
      phash: _intOrNull(json, 'phash'),
      tags: tags,
    );
  }

  /// 列表懒加载时的占位素材：仅知 id，等网关补齐元数据。
  factory ViewerAsset.stub(int id) => ViewerAsset(id: id, fileName: '#$id');

  final int id;
  final String filePath;
  final String fileName;
  final String fileExt;
  final int fileSize;
  final String mimeType;
  final int? width;
  final int? height;
  final int? durationMs;
  final String? videoCodec;
  final String? audioCodec;
  final int? takenAt;
  final int createdAt;
  final int modifiedAt;
  final String? hash;
  final String? placeholderPath;
  final String? hdThumbnailPath;
  final String? camera;
  final String? lens;
  final int? iso;
  final double? aperture;
  final String? shutter;
  final double? focal;
  final String? mediaKind;
  final String? containerFormat;
  final String? videoProfile;
  final String? pixelFormat;
  final int? bitDepth;
  final double? frameRate;
  final int? videoBitRate;
  final String? colorRange;
  final String? colorSpace;
  final String? colorTransfer;
  final String? colorPrimaries;
  final int? audioSampleRate;
  final int? audioChannels;
  final String? audioLayout;
  final int? rotation;
  final String? mediaMetadataJson;
  final int? metadataVersion;
  final int? metadataScannedAt;
  final String? metadataError;
  final List<ViewerPaletteSegment> palette;
  final int? dominantHue;
  final int? dominantSat;
  final int? dominantLum;
  final String contentDescription;
  final double? latitude;
  final double? longitude;
  final int favorite;
  final int rating;
  final int userRotation;
  final int? phash;
  final List<ViewerTag> tags;

  bool get isVideo => viewerLooksLikeVideo(
    mimeType: mimeType,
    durationMs: durationMs,
    fileExt: fileExt,
  );

  bool get isFavorite => favorite == 1;

  bool get hasLocation => latitude != null && longitude != null;

  ViewerAsset copyWith({
    int? rating,
    int? favorite,
    List<ViewerTag>? tags,
    String? contentDescription,
    String? placeholderPath,
    String? hdThumbnailPath,
    String? filePath,
    String? fileName,
    String? mediaMetadataJson,
  }) {
    return ViewerAsset(
      id: id,
      filePath: filePath ?? this.filePath,
      fileName: fileName ?? this.fileName,
      fileExt: fileExt,
      fileSize: fileSize,
      mimeType: mimeType,
      width: width,
      height: height,
      durationMs: durationMs,
      videoCodec: videoCodec,
      audioCodec: audioCodec,
      takenAt: takenAt,
      createdAt: createdAt,
      modifiedAt: modifiedAt,
      hash: hash,
      placeholderPath: placeholderPath ?? this.placeholderPath,
      hdThumbnailPath: hdThumbnailPath ?? this.hdThumbnailPath,
      camera: camera,
      lens: lens,
      iso: iso,
      aperture: aperture,
      shutter: shutter,
      focal: focal,
      mediaKind: mediaKind,
      containerFormat: containerFormat,
      videoProfile: videoProfile,
      pixelFormat: pixelFormat,
      bitDepth: bitDepth,
      frameRate: frameRate,
      videoBitRate: videoBitRate,
      colorRange: colorRange,
      colorSpace: colorSpace,
      colorTransfer: colorTransfer,
      colorPrimaries: colorPrimaries,
      audioSampleRate: audioSampleRate,
      audioChannels: audioChannels,
      audioLayout: audioLayout,
      rotation: rotation,
      mediaMetadataJson: mediaMetadataJson ?? this.mediaMetadataJson,
      metadataVersion: metadataVersion,
      metadataScannedAt: metadataScannedAt,
      metadataError: metadataError,
      palette: palette,
      dominantHue: dominantHue,
      dominantSat: dominantSat,
      dominantLum: dominantLum,
      contentDescription: contentDescription ?? this.contentDescription,
      latitude: latitude,
      longitude: longitude,
      favorite: favorite ?? this.favorite,
      rating: rating ?? this.rating,
      userRotation: userRotation,
      phash: phash,
      tags: tags ?? this.tags,
    );
  }
}

@immutable
class ViewerAssetPage {
  const ViewerAssetPage({
    required this.items,
    required this.total,
    required this.hasMore,
    this.warnings = const <String>[],
  });

  factory ViewerAssetPage.fromJson(Map<String, Object?> json) {
    final Object? rawItems = json['items'];
    final List<ViewerAsset> items = rawItems is List
        ? rawItems
              .whereType<Map<Object?, Object?>>()
              .map(
                (Map<Object?, Object?> item) =>
                    ViewerAsset.fromJson(viewerJsonMap(item, 'asset')),
              )
              .toList(growable: false)
        : const <ViewerAsset>[];
    return ViewerAssetPage(
      items: items,
      total: _intOr(json, 'total', items.length),
      hasMore: _boolOr(json, 'hasMore', false),
      warnings: _stringList(json['warnings']),
    );
  }

  final List<ViewerAsset> items;
  final int total;
  final bool hasMore;
  final List<String> warnings;
}

@immutable
class ViewerVideoProxy {
  const ViewerVideoProxy({
    required this.assetId,
    required this.variant,
    required this.status,
    this.path,
    this.error,
    this.updatedAt = 0,
  });

  factory ViewerVideoProxy.fromJson(Map<String, Object?> json) {
    return ViewerVideoProxy(
      assetId: _intOr(json, 'assetId', 0),
      variant: _string(json, 'variant') ?? '',
      status: _string(json, 'status') ?? 'failed',
      path: _string(json, 'path'),
      error: _string(json, 'error'),
      updatedAt: _intOr(json, 'updatedAt', 0),
    );
  }

  final int assetId;
  final String variant;
  final String status;
  final String? path;
  final String? error;
  final int updatedAt;

  bool get isReady => status == 'ready' && path != null && path!.isNotEmpty;
  bool get isCancelled => status == 'canceled' || status == 'cancelled';
}
