import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/features/viewer/viewer.dart';

import '../../helpers/fake_bridge_client.dart';
import '../../helpers/pump_tea_app.dart';

/// 可注入错误、记录调用参数的查看器网关替身。
class FakeViewerGateway implements ViewerGateway {
  final Map<int, ViewerAsset> assets = <int, ViewerAsset>{};
  final List<ViewerAsset> pageItems = <ViewerAsset>[];
  int? pageTotal;
  final List<ViewerTag> tags = <ViewerTag>[];
  final List<ViewerTagFacet> facets = <ViewerTagFacet>[];
  final Map<int, String> hdPaths = <int, String>{};
  final Map<int, Object> hdErrors = <int, Object>{};
  final Map<int, Object> getAssetErrors = <int, Object>{};
  final Map<int, ViewerAsset> rescanResults = <int, ViewerAsset>{};

  Object? listAssetsError;
  Object? getAssetError;
  Object? listTagsError;
  Object? listTagFacetsError;
  Object? createTagError;
  Object? assignTagsError;
  Object? removeTagsError;
  Object? setRatingError;
  Object? setFavoriteError;
  Object? ensureProxyError;
  Object? cancelProxyError;
  Object? rescanError;

  FutureOr<ViewerVideoProxy> Function(int assetId, String variant)?
  onEnsureProxy;
  ViewerTag Function(String name, String facetKey)? onCreateTag;
  Future<String> Function(int assetId, int size)? onHdThumbnail;
  FutureOr<ViewerAsset> Function(int assetId)? onRescan;

  final List<int> getAssetCalls = <int>[];
  final List<({int offset, int limit})> listAssetsCalls =
      <({int offset, int limit})>[];
  final List<({int assetId, int size})> hdThumbnailCalls =
      <({int assetId, int size})>[];
  final List<({int assetId, String variant})> ensureProxyCalls =
      <({int assetId, String variant})>[];
  final List<({int assetId, String variant})> cancelProxyCalls =
      <({int assetId, String variant})>[];
  final List<({List<int> ids, int rating})> setRatingCalls =
      <({List<int> ids, int rating})>[];
  final List<({List<int> ids, bool favorite})> setFavoriteCalls =
      <({List<int> ids, bool favorite})>[];
  final List<({List<int> assetIds, List<int> tagIds})> assignTagsCalls =
      <({List<int> assetIds, List<int> tagIds})>[];
  final List<({List<int> assetIds, List<int> tagIds})> removeTagsCalls =
      <({List<int> assetIds, List<int> tagIds})>[];
  final List<({String name, String facetKey})> createCanonicalTagCalls =
      <({String name, String facetKey})>[];
  final List<int> rescanCalls = <int>[];
  int listTagsCalls = 0;
  int listTagFacetsCalls = 0;
  int _nextTagId = 1000;

  @override
  Future<ViewerAsset> getAsset(int id) async {
    getAssetCalls.add(id);
    final Object? injected = getAssetErrors[id] ?? getAssetError;
    if (injected != null) throw injected;
    final ViewerAsset? asset = assets[id];
    if (asset == null) {
      throw const BridgeFailure(
        code: TeaErrorCodes.notFound,
        message: '素材不存在',
      );
    }
    return asset;
  }

  @override
  Future<ViewerAssetPage> listAssets({int offset = 0, int limit = 200}) async {
    listAssetsCalls.add((offset: offset, limit: limit));
    if (listAssetsError != null) throw listAssetsError!;
    final List<ViewerAsset> source = pageItems.isNotEmpty
        ? pageItems
        : assets.values.toList(growable: false);
    final List<ViewerAsset> slice = source
        .skip(offset)
        .take(limit)
        .toList(growable: false);
    return ViewerAssetPage(
      items: slice,
      total: pageTotal ?? source.length,
      hasMore: offset + slice.length < source.length,
    );
  }

  @override
  Future<String> getHdThumbnailPath(int assetId, {int size = 1920}) async {
    hdThumbnailCalls.add((assetId: assetId, size: size));
    final Object? injected = hdErrors[assetId];
    if (injected != null) throw injected;
    final Future<String> Function(int, int)? handler = onHdThumbnail;
    if (handler != null) return handler(assetId, size);
    return hdPaths[assetId] ?? '/hd/$assetId.jpg';
  }

  @override
  Future<ViewerVideoProxy> ensureVideoProxy(
    int assetId, {
    required String variant,
  }) async {
    ensureProxyCalls.add((assetId: assetId, variant: variant));
    if (ensureProxyError != null) throw ensureProxyError!;
    final FutureOr<ViewerVideoProxy> Function(int, String)? handler =
        onEnsureProxy;
    if (handler != null) return handler(assetId, variant);
    final String ext = variant == 'vp8_webm' ? 'webm' : 'mp4';
    return ViewerVideoProxy(
      assetId: assetId,
      variant: variant,
      status: 'ready',
      path: '/proxy/$assetId-$variant.$ext',
    );
  }

  @override
  Future<void> cancelVideoProxy(int assetId, {required String variant}) async {
    cancelProxyCalls.add((assetId: assetId, variant: variant));
    if (cancelProxyError != null) throw cancelProxyError!;
  }

  @override
  Future<int> setRating(List<int> ids, int rating) async {
    setRatingCalls.add((ids: List<int>.of(ids), rating: rating));
    if (setRatingError != null) throw setRatingError!;
    return ids.length;
  }

  @override
  Future<int> setFavorite(List<int> ids, bool favorite) async {
    setFavoriteCalls.add((ids: List<int>.of(ids), favorite: favorite));
    if (setFavoriteError != null) throw setFavoriteError!;
    return ids.length;
  }

  @override
  Future<void> assignTags(List<int> assetIds, List<int> tagIds) async {
    assignTagsCalls.add((
      assetIds: List<int>.of(assetIds),
      tagIds: List<int>.of(tagIds),
    ));
    if (assignTagsError != null) throw assignTagsError!;
  }

  @override
  Future<void> removeTags(List<int> assetIds, List<int> tagIds) async {
    removeTagsCalls.add((
      assetIds: List<int>.of(assetIds),
      tagIds: List<int>.of(tagIds),
    ));
    if (removeTagsError != null) throw removeTagsError!;
  }

  @override
  Future<List<ViewerTag>> listTags() async {
    listTagsCalls += 1;
    if (listTagsError != null) throw listTagsError!;
    return List<ViewerTag>.of(tags);
  }

  @override
  Future<List<ViewerTagFacet>> listTagFacets() async {
    listTagFacetsCalls += 1;
    if (listTagFacetsError != null) throw listTagFacetsError!;
    return List<ViewerTagFacet>.of(facets);
  }

  @override
  Future<ViewerTag> createCanonicalTag({
    required String name,
    required String facetKey,
  }) async {
    createCanonicalTagCalls.add((name: name, facetKey: facetKey));
    if (createTagError != null) throw createTagError!;
    final ViewerTag Function(String, String)? handler = onCreateTag;
    final ViewerTag created =
        handler?.call(name, facetKey) ??
        ViewerTag(
          id: _nextTagId++,
          name: name,
          facetKey: facetKey,
          path: name,
        );
    if (!tags.any((ViewerTag t) => t.id == created.id)) tags.add(created);
    return created;
  }

  @override
  Future<ViewerAsset> rescanMetadataAndPalette(int assetId) async {
    rescanCalls.add(assetId);
    if (rescanError != null) throw rescanError!;
    final FutureOr<ViewerAsset> Function(int)? handler = onRescan;
    if (handler != null) return handler(assetId);
    final ViewerAsset? refreshed = rescanResults[assetId] ?? assets[assetId];
    if (refreshed == null) {
      throw const BridgeFailure(
        code: TeaErrorCodes.notFound,
        message: '素材不存在',
      );
    }
    assets[assetId] = refreshed;
    return refreshed;
  }
}

/// 不依赖原生 libmpv 的播放引擎替身：记录调用并同步发出状态变化。
class FakeViewerVideoEngine implements ViewerVideoEngine {
  FakeViewerVideoEngine({
    this.autoPlay = false,
    this.duration = const Duration(minutes: 2),
    this.openErrorMessage,
    this.autoInitialize = true,
  });

  final bool autoPlay;
  final Duration duration;
  final String? openErrorMessage;
  final bool autoInitialize;

  final ValueNotifier<ViewerVideoPlaybackState> _state =
      ValueNotifier<ViewerVideoPlaybackState>(
        const ViewerVideoPlaybackState(),
      );
  final List<String> openedPaths = <String>[];
  final List<String> operations = <String>[];
  final List<({String path, bool play})> openCalls =
      <({String path, bool play})>[];
  final List<Duration> seeks = <Duration>[];
  final List<double> rates = <double>[];
  final List<bool> mutedCalls = <bool>[];
  final List<double> volumes = <double>[];
  bool disposed = false;

  @override
  ViewerVideoPlaybackState get state => _state.value;

  @override
  Listenable get changes => _state;

  void setPlayback(ViewerVideoPlaybackState next) {
    _state.value = next;
  }

  void emitError(String message) {
    _state.value = _state.value.copyWith(
      initialized: true,
      playing: false,
      error: message,
    );
  }

  @override
  Widget buildSurface(
    BuildContext context, {
    required Color fill,
    required BoxFit fit,
  }) {
    return ColoredBox(
      key: const Key('fake-video-surface'),
      color: fill,
      child: const SizedBox.expand(),
    );
  }

  @override
  Future<void> open(String path, {bool play = true}) async {
    openedPaths.add(path);
    openCalls.add((path: path, play: play));
    operations.add('open');
    final String? message = openErrorMessage;
    if (!autoInitialize) {
      _state.value = ViewerVideoPlaybackState(error: message);
      return;
    }
    _state.value = ViewerVideoPlaybackState(
      initialized: message == null,
      playing: play && autoPlay && message == null,
      duration: message == null ? duration : Duration.zero,
      volume: 1,
      muted: true,
      rate: 1,
      error: message,
    );
  }

  @override
  Future<void> stop() async {
    operations.add('stop');
  }

  @override
  Future<void> play() async {
    operations.add('play');
    _state.value = _state.value.copyWith(playing: true, clearError: true);
  }

  @override
  Future<void> pause() async {
    operations.add('pause');
    _state.value = _state.value.copyWith(playing: false);
  }

  @override
  Future<void> seek(Duration position) async {
    operations.add('seek');
    seeks.add(position);
    _state.value = _state.value.copyWith(position: position);
  }

  @override
  Future<void> setRate(double rate) async {
    operations.add('setRate');
    rates.add(rate);
    _state.value = _state.value.copyWith(rate: rate);
  }

  @override
  Future<void> setMuted(bool muted) async {
    operations.add('setMuted');
    mutedCalls.add(muted);
    _state.value = _state.value.copyWith(muted: muted);
  }

  @override
  Future<void> setVolume(double volume) async {
    operations.add('setVolume');
    volumes.add(volume);
    _state.value = _state.value.copyWith(
      volume: volume,
      muted: volume <= 0,
    );
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    operations.add('dispose');
  }
}

/// 测试用图片构建器：模拟成功渲染或按路径表模拟解码失败。
ViewerImageWidgetBuilder testImageViewerBuilder({
  Set<String> failingPaths = const <String>{},
  List<String>? renderedPaths,
}) {
  return ({
    required BuildContext context,
    required String path,
    required String semanticLabel,
    required BoxFit fit,
    required VoidCallback onError,
  }) {
    renderedPaths?.add(path);
    if (failingPaths.contains(path)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) onError();
      });
      return const SizedBox.expand(key: Key('viewer-image-failed'));
    }
    return Semantics(
      image: true,
      label: semanticLabel,
      child: const SizedBox.expand(key: Key('viewer-image')),
    );
  };
}

/// 图片素材构造器。
ViewerAsset testImageAsset(
  int id, {
  String? fileName,
  String? filePath,
  int width = 1920,
  int height = 1080,
  String? placeholderPath,
  int rating = 0,
  int favorite = 0,
  List<ViewerTag> tags = const <ViewerTag>[],
  String contentDescription = '',
  double? latitude,
  double? longitude,
  String? mediaMetadataJson,
  String? camera,
  String? lens,
  int? iso,
  double? aperture,
  String? shutter,
  double? focal,
  String? colorSpace,
  int? takenAt,
  String? mimeType,
  String? fileExt,
  String? metadataError,
  int? metadataScannedAt,
  int metadataVersion = 1,
}) {
  return ViewerAsset(
    id: id,
    filePath: filePath ?? 'C:/media/$id.jpg',
    fileName: fileName ?? '照片$id.jpg',
    fileExt: fileExt ?? 'jpg',
    fileSize: 2 * 1024 * 1024,
    mimeType: mimeType ?? 'image/jpeg',
    width: width,
    height: height,
    takenAt: takenAt,
    createdAt: DateTime(2026, 1, 2, 3, 4).millisecondsSinceEpoch,
    modifiedAt: DateTime(2026, 1, 3, 4, 5).millisecondsSinceEpoch,
    hash: 'hash$id',
    placeholderPath: placeholderPath,
    camera: camera,
    lens: lens,
    iso: iso,
    aperture: aperture,
    shutter: shutter,
    focal: focal,
    colorSpace: colorSpace,
    mediaMetadataJson: mediaMetadataJson,
    metadataVersion: metadataVersion,
    metadataScannedAt: metadataScannedAt,
    metadataError: metadataError,
    contentDescription: contentDescription,
    latitude: latitude,
    longitude: longitude,
    favorite: favorite,
    rating: rating,
    tags: tags,
  );
}

/// 按 Tooltip 文案定位：`material_ui` 的 [Tooltip] 与 flutter_test 内置
/// `find.byTooltip` 识别的类型不同，因此用本项目的类型做谓词匹配。
Finder findViewerTooltip(String message) {
  return find.byWidgetPredicate(
    (Widget widget) => widget is Tooltip && widget.message == message,
  );
}

/// 视频素材构造器。
ViewerAsset testVideoAsset(
  int id, {
  String? fileName,
  String? filePath,
  int width = 1280,
  int height = 720,
  int durationMs = 65000,
  String? placeholderPath,
  String? videoCodec = 'h264',
  String? audioCodec = 'aac',
  String? containerFormat = 'mp4',
  String? videoProfile = 'High',
  String? pixelFormat = 'yuv420p',
  double? frameRate = 29.97,
  int? videoBitRate = 4500000,
  String? colorRange = 'tv',
  String? colorSpace = 'bt709',
  String? colorTransfer = 'bt709',
  String? colorPrimaries = 'bt709',
  int? audioSampleRate = 48000,
  int? audioChannels = 2,
  String audioLayout = 'stereo',
  int? metadataScannedAt,
  String? metadataError,
  List<ViewerTag> tags = const <ViewerTag>[],
  String contentDescription = '',
  int rating = 0,
  int favorite = 0,
  String? mediaMetadataJson,
}) {
  return ViewerAsset(
    id: id,
    filePath: filePath ?? 'C:/media/$id.mp4',
    fileName: fileName ?? '视频$id.mp4',
    fileExt: 'mp4',
    fileSize: 12 * 1024 * 1024,
    mimeType: 'video/mp4',
    width: width,
    height: height,
    durationMs: durationMs,
    videoCodec: videoCodec,
    audioCodec: audioCodec,
    containerFormat: containerFormat,
    videoProfile: videoProfile,
    pixelFormat: pixelFormat,
    frameRate: frameRate,
    videoBitRate: videoBitRate,
    colorRange: colorRange,
    colorSpace: colorSpace,
    colorTransfer: colorTransfer,
    colorPrimaries: colorPrimaries,
    audioSampleRate: audioSampleRate,
    audioChannels: audioChannels,
    audioLayout: audioLayout,
    createdAt: DateTime(2026, 1, 2, 3, 4).millisecondsSinceEpoch,
    modifiedAt: DateTime(2026, 1, 3, 4, 5).millisecondsSinceEpoch,
    hash: 'vhash$id',
    placeholderPath: placeholderPath,
    metadataVersion: 1,
    metadataScannedAt:
        metadataScannedAt ?? DateTime(2026, 1, 2).millisecondsSinceEpoch,
    metadataError: metadataError,
    mediaMetadataJson: mediaMetadataJson,
    contentDescription: contentDescription,
    rating: rating,
    favorite: favorite,
    tags: tags,
  );
}

ViewerTag testTag(
  int id,
  String name, {
  String facetKey = 'custom',
  String? path,
  List<String> aliases = const <String>[],
  bool isSystem = false,
}) {
  return ViewerTag(
    id: id,
    name: name,
    facetKey: facetKey,
    path: path ?? name,
    aliases: aliases,
    isSystem: isSystem,
  );
}

ViewerTagFacet testFacet(
  String key,
  String displayName, {
  String status = 'active',
  String facetKind = 'tag',
}) {
  return ViewerTagFacet(
    key: key,
    displayName: displayName,
    status: status,
    facetKind: facetKind,
  );
}

/// [pumpViewer] 返回值：可检查引擎、关闭调用与图片渲染路径。
class ViewerFixture {
  ViewerFixture({
    required this.gateway,
    required this.engines,
    required this.bridge,
    required this.closeCalls,
    required this.renderedImagePaths,
  });

  final FakeViewerGateway gateway;
  final List<FakeViewerVideoEngine> engines;
  final FakeBridgeClient bridge;
  final List<int> closeCalls;
  final List<String> renderedImagePaths;
}

/// 统一挂载 [ViewerPage]：注入假网关、假播放引擎、假图片构建器与平台能力桥。
Future<ViewerFixture> pumpViewer(
  WidgetTester tester, {
  required FakeViewerGateway gateway,
  ViewerOpenRequest? request,
  FakeViewerVideoEngine Function()? engineFactory,
  ViewerImageWidgetBuilder? imageBuilder,
  FakeBridgeClient? bridge,
  String os = 'windows',
  String preferredVideoProxy = 'h264_mp4',
  Size size = TeaTestViewport.standard,
  ThemeMode themeMode = ThemeMode.light,
  VoidCallback? onClose,
  bool settle = true,
  List<Override> extraOverrides = const <Override>[],
}) async {
  final List<FakeViewerVideoEngine> engines = <FakeViewerVideoEngine>[];
  final FakeViewerVideoEngine Function() factory =
      engineFactory ?? () => FakeViewerVideoEngine();
  FakeViewerVideoEngine create() {
    final FakeViewerVideoEngine engine = factory();
    engines.add(engine);
    return engine;
  }

  final FakeBridgeClient resolvedBridge =
      bridge ??
      FakeBridgeClient(
        platformCapabilities: FakeBridgeClient.defaultPlatformCapabilities(
          os: os,
          preferredVideoProxy: preferredVideoProxy,
        ),
      );
  final List<String> renderedImagePaths = <String>[];
  final ViewerImageWidgetBuilder resolvedImageBuilder =
      imageBuilder ?? testImageViewerBuilder(renderedPaths: renderedImagePaths);
  final ViewerOpenRequest openRequest =
      request ?? const ViewerOpenRequest(assetId: 1);
  final List<int> closeCalls = <int>[];

  await pumpTeaPage(
    tester,
    page: ViewerPage(
      request: openRequest,
      onClose: () {
        closeCalls.add(closeCalls.length + 1);
        onClose?.call();
      },
    ),
    bridge: resolvedBridge,
    size: size,
    themeMode: themeMode,
    settle: settle,
    overrides: <Override>[
      viewerGatewayProvider.overrideWithValue(gateway),
      viewerVideoEngineFactoryProvider.overrideWithValue(create),
      viewerImageBuilderProvider.overrideWithValue(resolvedImageBuilder),
      ...extraOverrides,
    ],
  );
  return ViewerFixture(
    gateway: gateway,
    engines: engines,
    bridge: resolvedBridge,
    closeCalls: closeCalls,
    renderedImagePaths: renderedImagePaths,
  );
}
