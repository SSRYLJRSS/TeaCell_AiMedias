import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/window_chrome.dart'
    show WindowChromeController, windowChromeControllerProvider;
import '../../core/contracts/contracts.dart';
import '../../core/state/state.dart';
import '../../core/theme/tea_theme.dart';
import '../../core/widgets/tea_button.dart';
import '../../core/widgets/tea_dialog.dart';
import '../../core/widgets/tea_focus.dart';
import 'viewer_errors.dart';
import 'viewer_gateway.dart';
import 'viewer_launcher.dart';
import 'viewer_models.dart';
import 'widgets/viewer_filmstrip.dart';
import 'widgets/viewer_info_sidebar.dart';
import 'widgets/viewer_media_viewport.dart';
import 'widgets/viewer_shell.dart';
import 'widgets/viewer_stage_frame.dart';
import 'widgets/viewer_tag_bar.dart';
import 'widgets/viewer_tag_picker_dialog.dart';
import 'widgets/viewer_toolbar.dart';
import 'widgets/viewer_video_player.dart';

/// 打开查看器时把后端平台能力映射成 `ensureVideoProxy` 的 variant 字符串。
/// 只读 `PlatformCapabilities.preferredVideoProxy`，不自行探测操作系统。
String viewerProxyVariantFor(PlatformCapabilities capabilities) {
  return capabilities.preferredVideoProxy == VideoProxyVariant.vp8Webm
      ? 'vp8_webm'
      : 'h264_mp4';
}

/// 素材查看器页面（W2-B）：
/// - 固定底色舞台（图片沉浸纯白 / 视频沉浸纯黑），缩放平移旋转、胶片条、属性栏、标签栏；
/// - 视频经 `media_kit` 播放，原文件失败时按平台能力生成兼容代理；
/// - 评级/收藏/标签写入统一在此页乐观更新与失败回滚播报；
/// - 快捷键：Esc（先退沉浸再关闭）、←/→ 切换、1–5 评级、0 清除、F 收藏；
///   焦点在视频播放器内时屏蔽除 Esc 外的查看器快捷键。
class ViewerPage extends ConsumerStatefulWidget {
  const ViewerPage({super.key, required this.request, required this.onClose});

  final ViewerOpenRequest request;
  final VoidCallback onClose;

  @override
  ConsumerState<ViewerPage> createState() => _ViewerPageState();
}

class _ViewerPageState extends ConsumerState<ViewerPage> {
  final FocusNode _rootFocus = FocusNode(debugLabel: 'viewer-root');
  final FocusNode _videoFocus = FocusNode(debugLabel: 'viewer-video');
  final Map<int, ViewerAsset> _assets = <int, ViewerAsset>{};
  final Set<int> _pendingAssets = <int>{};
  late final WindowChromeController _windowChrome;

  int _requestGeneration = 0;
  List<int> _order = <int>[];
  int _currentId = 0;
  int _currentIndex = 0;
  int _total = 0;
  bool _loadingCurrent = false;
  TeaAppError? _loadError;
  int _preparedAssetId = -1;

  bool _immersive = false;
  bool _windowFullScreen = false;
  bool _detailsOpen = true;
  bool _tagBarCollapsed = false;

  String? _imagePath;
  bool _imageFatal = false;
  int _imageGeneration = 0;

  String? _videoPath;
  bool _proxying = false;
  String? _proxyError;
  bool _proxyAttempted = false;
  int _proxyGeneration = 0;
  String? _activeProxyVariant;

  bool _ratingBusy = false;
  String? _ratingError;
  String? _tagError;
  List<ViewerTag> _undoTags = const <ViewerTag>[];
  String? _undoMessage;

  List<ViewerTagFacet> _facets = const <ViewerTagFacet>[];
  bool _facetsRequested = false;

  @override
  void initState() {
    super.initState();
    _windowChrome = ref.read(windowChromeControllerProvider);
    _applyRequestFields(widget.request);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_startCurrentLoad());
      _rootFocus.requestFocus();
    });
  }

  @override
  void didUpdateWidget(covariant ViewerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.request != widget.request) {
      _applyRequestFields(widget.request);
      _applyWindowFullScreen(false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(viewerImmersiveProvider.notifier).setImmersive(false);
        unawaited(_startCurrentLoad());
        _rootFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _applyWindowFullScreen(false);
    _rootFocus.dispose();
    _videoFocus.dispose();
    super.dispose();
  }

  void _applyWindowFullScreen(bool value) {
    if (_windowFullScreen == value) return;
    _windowFullScreen = value;
    unawaited(_windowChrome.setFullScreen(value));
  }

  void _applyRequestFields(ViewerOpenRequest request) {
    _requestGeneration++;
    final List<int> ordered = request.orderedAssetIds;
    final List<int> order = ordered.isNotEmpty
        ? List<int>.of(ordered)
        : <int>[request.assetId];
    int index = order.indexOf(request.assetId);
    if (index < 0) {
      order.insert(0, request.assetId);
      index = 0;
    }
    final int? startIndex = request.startIndex;
    if (startIndex != null &&
        startIndex >= 0 &&
        startIndex < order.length &&
        order[startIndex] == request.assetId) {
      index = startIndex;
    }
    _order = order;
    _total = ordered.isNotEmpty ? order.length : 0;
    _currentIndex = index;
    _currentId = request.assetId;
    _assets.clear();
    _pendingAssets.clear();
    _loadingCurrent = true;
    _loadError = null;
    _preparedAssetId = -1;
    _immersive = false;
    _detailsOpen = true;
    _tagBarCollapsed = false;
    _imagePath = null;
    _imageFatal = false;
    _imageGeneration++;
    _proxyGeneration++;
    _videoPath = null;
    _proxying = false;
    _proxyError = null;
    _proxyAttempted = false;
    _activeProxyVariant = null;
    _ratingBusy = false;
    _ratingError = null;
    _tagError = null;
    _undoTags = const <ViewerTag>[];
    _undoMessage = null;
  }

  ViewerAsset? get _currentAsset => _assets[_currentId];

  Future<void> _startCurrentLoad() async {
    final int gen = _requestGeneration;
    final int id = _currentId;
    if (!_facetsRequested) {
      _facetsRequested = true;
      unawaited(_loadFacets());
    }
    if (widget.request.orderedAssetIds.isEmpty && _total == 0) {
      unawaited(_loadDefaultPage(gen));
    }
    final ViewerAsset? cached = _assets[id];
    if (cached != null) {
      _activateAsset(cached);
      _prefetchNeighbors(id);
      return;
    }
    setState(() {
      _loadingCurrent = true;
      _loadError = null;
    });
    unawaited(_ensureAsset(id));
    _prefetchNeighbors(id);
  }

  Future<void> _loadDefaultPage(int gen) async {
    try {
      final ViewerAssetPage page = await ref
          .read(viewerGatewayProvider)
          .listAssets();
      if (!mounted || gen != _requestGeneration) return;
      setState(() {
        final List<int> ids = page.items.map((ViewerAsset a) => a.id).toList();
        if (!ids.contains(_currentId)) ids.insert(0, _currentId);
        _order = ids;
        _total = page.total > 0 ? page.total : ids.length;
        for (final ViewerAsset a in page.items) {
          _assets.putIfAbsent(a.id, () => a);
        }
        final int idx = _order.indexOf(_currentId);
        if (idx >= 0) _currentIndex = idx;
      });
      final ViewerAsset? loaded = _assets[_currentId];
      if (loaded != null && _loadingCurrent && _preparedAssetId != _currentId) {
        _activateAsset(loaded);
      }
      _prefetchNeighbors(_currentId);
    } catch (_) {
      // 列表加载失败不影响当前素材的独立加载；胶片条保持为空。
    }
  }

  Future<void> _loadFacets() async {
    try {
      final List<ViewerTagFacet> facets = await ref
          .read(viewerGatewayProvider)
          .listTagFacets();
      if (!mounted) return;
      setState(() => _facets = facets);
    } catch (_) {
      // 分面加载失败时标签栏退化为「其他」分组。
    }
  }

  Future<void> _ensureAsset(int id) async {
    if (_assets.containsKey(id) || !_pendingAssets.add(id)) return;
    final int gen = _requestGeneration;
    try {
      final ViewerAsset asset = await ref
          .read(viewerGatewayProvider)
          .getAsset(id);
      if (!mounted) return;
      setState(() {
        _assets[id] = asset;
        if (id == _currentId && gen == _requestGeneration) {
          _loadingCurrent = false;
          _loadError = null;
        }
      });
      if (id == _currentId && gen == _requestGeneration) {
        _activateAsset(asset);
      }
    } catch (error) {
      if (!mounted) return;
      final TeaAppError err = viewerToTeaAppError(error, 'viewer.getAsset');
      if (id == _currentId && gen == _requestGeneration) {
        setState(() {
          _loadingCurrent = false;
          _loadError = err;
        });
      }
    } finally {
      _pendingAssets.remove(id);
    }
  }

  void _prefetchNeighbors(int id) {
    final int idx = _order.indexOf(id);
    if (idx < 0) return;
    for (int offset = 1; offset <= 2; offset++) {
      for (final int candidate in <int>[idx - offset, idx + offset]) {
        if (candidate >= 0 && candidate < _order.length) {
          final int neighborId = _order[candidate];
          if (!_assets.containsKey(neighborId)) {
            unawaited(_ensureAsset(neighborId));
          }
        }
      }
    }
  }

  void _activateAsset(ViewerAsset asset) {
    if (_preparedAssetId == asset.id) return;
    _preparedAssetId = asset.id;
    _imageGeneration++;
    setState(() {
      _loadingCurrent = false;
      _loadError = null;
      _imagePath = null;
      _imageFatal = false;
      _videoPath = asset.isVideo ? asset.filePath : null;
      _proxying = false;
      _proxyError = null;
      _proxyAttempted = false;
      _activeProxyVariant = null;
      _undoTags = const <ViewerTag>[];
      _undoMessage = null;
      _ratingError = null;
      _tagError = null;
    });
    if (!asset.isVideo) {
      unawaited(_loadImage(asset));
    }
  }

  Future<void> _loadImage(ViewerAsset asset) async {
    final int gen = _imageGeneration;
    final int assetId = asset.id;
    String path = asset.filePath;
    if (asset.filePath.isNotEmpty) {
      try {
        final String hdPath = await ref
            .read(viewerGatewayProvider)
            .getHdThumbnailPath(asset.id)
            .timeout(const Duration(seconds: 12));
        if (hdPath.isNotEmpty) path = hdPath;
      } catch (_) {
        path = asset.filePath;
      }
    }
    if (!mounted || gen != _imageGeneration || assetId != _currentId) return;
    setState(() {
      _imagePath = path;
      _imageFatal = false;
    });
  }

  void _onImageError(ViewerAsset asset) {
    if (!mounted) return;
    if (asset.id != _currentId || _imageFatal) return;
    final String? currentPath = _imagePath;
    if (currentPath == null) return;
    if (currentPath != asset.filePath && asset.filePath.isNotEmpty) {
      _imageGeneration++;
      setState(() {
        _imagePath = asset.filePath;
        _imageFatal = false;
      });
      return;
    }
    setState(() => _imageFatal = true);
  }

  void _retryCurrent() {
    final ViewerAsset? asset = _currentAsset;
    if (asset == null) {
      _retryLoad();
      return;
    }
    _imageGeneration++;
    _proxyGeneration++;
    _preparedAssetId = asset.id;
    setState(() {
      _imageFatal = false;
      _imagePath = null;
      _proxying = false;
      _proxyError = null;
      _proxyAttempted = false;
      _activeProxyVariant = null;
      _videoPath = asset.isVideo ? asset.filePath : null;
    });
    if (!asset.isVideo) {
      unawaited(_loadImage(asset));
    }
  }

  void _retryLoad() {
    setState(() {
      _loadError = null;
      _loadingCurrent = true;
    });
    unawaited(_ensureAsset(_currentId));
  }

  Future<void> _handleVideoError() async {
    if (!mounted || _proxyAttempted) return;
    final int id = _currentId;
    final int proxyGen = ++_proxyGeneration;
    _proxyAttempted = true;
    setState(() {
      _proxying = true;
      _proxyError = null;
    });
    try {
      final PlatformCapabilities caps = await ref.read(
        platformCapabilitiesProvider.future,
      );
      final String variant = viewerProxyVariantFor(caps);
      _activeProxyVariant = variant;
      if (!mounted || id != _currentId || proxyGen != _proxyGeneration) return;
      final ViewerVideoProxy proxy = await ref
          .read(viewerGatewayProvider)
          .ensureVideoProxy(id, variant: variant);
      if (!mounted || id != _currentId || proxyGen != _proxyGeneration) return;
      if (proxy.isReady && proxy.path != null && proxy.path!.isNotEmpty) {
        setState(() {
          _videoPath = proxy.path;
          _proxying = false;
          _proxyError = null;
        });
      } else if (proxy.isCancelled) {
        setState(() {
          _proxying = false;
          _proxyError = null;
          _proxyAttempted = false;
        });
      } else {
        setState(() {
          _proxying = false;
          _proxyError =
              (proxy.error != null && proxy.error!.trim().isNotEmpty)
              ? proxy.error!
              : '视频编码不兼容，且没有可用的兼容代理';
        });
      }
    } catch (error) {
      if (!mounted || id != _currentId || proxyGen != _proxyGeneration) return;
      final TeaAppError err = viewerToTeaAppError(
        error,
        'viewer.ensureVideoProxy',
      );
      setState(() {
        _proxying = false;
        if (err.isCancelled) {
          _proxyError = null;
          _proxyAttempted = false;
        } else {
          _proxyError = viewerProxyErrorMessage(err);
        }
      });
    }
  }

  String _currentProxyVariant() {
    final PlatformCapabilities? caps = ref
        .read(platformCapabilitiesProvider)
        .value;
    if (caps == null) return _activeProxyVariant ?? 'h264_mp4';
    return viewerProxyVariantFor(caps);
  }

  Future<void> _cancelProxy() async {
    final int id = _currentId;
    final String variant = _activeProxyVariant ?? _currentProxyVariant();
    _proxyGeneration++;
    setState(() {
      _proxying = false;
      _proxyAttempted = false;
      _proxyError = '已取消生成代理';
    });
    try {
      await ref
          .read(viewerGatewayProvider)
          .cancelVideoProxy(id, variant: variant);
    } catch (_) {
      // 取消失败仍以本地取消状态呈现，避免阻塞用户。
    }
  }

  void _retryProxy() {
    setState(() {
      _proxyAttempted = false;
      _proxyError = null;
      _proxying = false;
    });
    unawaited(_handleVideoError());
  }

  void _jump(int index) {
    if (_order.isEmpty) return;
    final int clamped = index.clamp(0, _order.length - 1);
    if (clamped == _currentIndex && _assets[_currentId] != null) return;
    _imageGeneration++;
    setState(() {
      _currentIndex = clamped;
      _currentId = _order[clamped];
      _preparedAssetId = -1;
      _loadingCurrent = _assets[_currentId] == null;
      _loadError = null;
      _imagePath = null;
      _imageFatal = false;
      _videoPath = null;
      _proxying = false;
      _proxyError = null;
      _proxyAttempted = false;
      _activeProxyVariant = null;
      _undoTags = const <ViewerTag>[];
      _undoMessage = null;
      _ratingError = null;
      _tagError = null;
    });
    unawaited(_startCurrentLoad());
  }

  void _toggleImmersive() {
    _setImmersive(!_immersive, requestRootFocus: true);
  }

  void _exitImmersive() {
    if (!_immersive) return;
    _setImmersive(false, requestRootFocus: true);
  }

  void _setImmersive(bool value, {bool requestRootFocus = false}) {
    if (_immersive != value) {
      setState(() => _immersive = value);
    }
    ref.read(viewerImmersiveProvider.notifier).setImmersive(value);
    _applyWindowFullScreen(value);
    if (requestRootFocus) _rootFocus.requestFocus();
  }

  void _handleClose() {
    if (_immersive) {
      _setImmersive(false);
    } else {
      _windowFullScreen = false;
      unawaited(_windowChrome.setFullScreen(false));
    }
    ref.read(viewerImmersiveProvider.notifier).reset();
    widget.onClose();
  }

  bool _isEditingText() {
    final BuildContext? focusContext =
        FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    if (focusContext.widget is EditableText) return true;
    return focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  KeyEventResult _handleRootKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (_isEditingText()) return KeyEventResult.ignored;
    final LogicalKeyboardKey key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent) {
        if (_immersive) {
          _exitImmersive();
        } else {
          _handleClose();
        }
      }
      return KeyEventResult.handled;
    }
    if (_videoFocus.hasFocus) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (event is KeyDownEvent) _jump(_currentIndex - 1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (event is KeyDownEvent) _jump(_currentIndex + 1);
      return KeyEventResult.handled;
    }
    if (HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isAltPressed) {
      return KeyEventResult.ignored;
    }
    if (!HardwareKeyboard.instance.isShiftPressed) {
      int? rating;
      if (key == LogicalKeyboardKey.digit1) rating = 1;
      if (key == LogicalKeyboardKey.digit2) rating = 2;
      if (key == LogicalKeyboardKey.digit3) rating = 3;
      if (key == LogicalKeyboardKey.digit4) rating = 4;
      if (key == LogicalKeyboardKey.digit5) rating = 5;
      if (key == LogicalKeyboardKey.digit0) rating = 0;
      if (rating != null) {
        if (event is KeyDownEvent) unawaited(_applyRating(rating));
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.keyF) {
      if (event is KeyDownEvent) unawaited(_toggleFavorite());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _applyRating(int value) async {
    final int id = _currentId;
    final ViewerAsset? asset = _assets[id];
    if (asset == null) return;
    final int prevRating = asset.rating;
    final int prevFavorite = asset.favorite;
    setState(() {
      _ratingError = null;
      _ratingBusy = true;
      _assets[id] = asset.copyWith(rating: value);
    });
    try {
      await ref.read(viewerGatewayProvider).setRating(<int>[id], value);
    } catch (error) {
      if (!mounted) return;
      final TeaAppError err = viewerToTeaAppError(error, 'viewer.setRating');
      setState(() {
        final ViewerAsset? current = _assets[id];
        if (current != null) {
          _assets[id] = current.copyWith(
            rating: prevRating,
            favorite: prevFavorite,
          );
        }
        _ratingError = err.message;
      });
    } finally {
      if (mounted) {
        setState(() => _ratingBusy = false);
      }
    }
  }

  Future<void> _toggleFavorite() async {
    final int id = _currentId;
    final ViewerAsset? asset = _assets[id];
    if (asset == null) return;
    final int next = asset.favorite == 1 ? 0 : 1;
    final int prevRating = asset.rating;
    final int prevFavorite = asset.favorite;
    setState(() {
      _ratingError = null;
      _ratingBusy = true;
      _assets[id] = asset.copyWith(favorite: next);
    });
    try {
      await ref
          .read(viewerGatewayProvider)
          .setFavorite(<int>[id], next == 1);
    } catch (error) {
      if (!mounted) return;
      final TeaAppError err = viewerToTeaAppError(error, 'viewer.setFavorite');
      setState(() {
        final ViewerAsset? current = _assets[id];
        if (current != null) {
          _assets[id] = current.copyWith(
            rating: prevRating,
            favorite: prevFavorite,
          );
        }
        _ratingError = err.message;
      });
    } finally {
      if (mounted) {
        setState(() => _ratingBusy = false);
      }
    }
  }

  Future<void> _removeTag(ViewerTag tag) async {
    final int id = _currentId;
    if (_assets[id] == null) return;
    setState(() {
      _tagError = null;
      _undoTags = const <ViewerTag>[];
      _undoMessage = null;
    });
    try {
      await ref
          .read(viewerGatewayProvider)
          .removeTags(<int>[id], <int>[tag.id]);
      if (!mounted) return;
      setState(() {
        final ViewerAsset? current = _assets[id];
        if (current != null) {
          _assets[id] = current.copyWith(
            tags: current.tags
                .where((ViewerTag t) => t.id != tag.id)
                .toList(growable: false),
          );
        }
      });
    } catch (error) {
      if (!mounted) return;
      final TeaAppError err = viewerToTeaAppError(error, 'viewer.removeTags');
      setState(() => _tagError = err.message);
    }
  }

  Future<void> _openTagPicker() async {
    final int id = _currentId;
    final ViewerAsset? asset = _assets[id];
    if (asset == null) return;
    final ViewerTagPickerResult? result =
        await showTeaDialog<ViewerTagPickerResult>(
          context: context,
          builder: (BuildContext context) => ViewerTagPickerDialog(
            assetId: id,
            existingTagIds: asset.tags
                .map((ViewerTag t) => t.id)
                .toList(growable: false),
          ),
        );
    if (!mounted || result == null) return;
    setState(() {
      final ViewerAsset? current = _assets[id];
      if (current != null) {
        final Set<int> existing = current.tags
            .map((ViewerTag t) => t.id)
            .toSet();
        final List<ViewerTag> added = result.tags
            .where((ViewerTag t) => !existing.contains(t.id))
            .toList(growable: false);
        _assets[id] = current.copyWith(
          tags: <ViewerTag>[...current.tags, ...added],
        );
        _undoTags = added;
        _undoMessage = added.isEmpty
            ? null
            : '已添加标签 ${added.map((ViewerTag t) => t.name).join('、')}';
      }
      _tagError = null;
    });
    _rootFocus.requestFocus();
  }

  Future<void> _undoAddedTags() async {
    final List<ViewerTag> tags = _undoTags;
    if (tags.isEmpty) return;
    final int id = _currentId;
    setState(() {
      _undoTags = const <ViewerTag>[];
      _undoMessage = null;
      _tagError = null;
    });
    try {
      await ref
          .read(viewerGatewayProvider)
          .removeTags(
            <int>[id],
            tags.map((ViewerTag t) => t.id).toList(growable: false),
          );
      if (!mounted) return;
      setState(() {
        final ViewerAsset? current = _assets[id];
        if (current != null) {
          final Set<int> removeIds = tags
              .map((ViewerTag t) => t.id)
              .toSet();
          _assets[id] = current.copyWith(
            tags: current.tags
                .where((ViewerTag t) => !removeIds.contains(t.id))
                .toList(growable: false),
          );
        }
      });
    } catch (error) {
      if (!mounted) return;
      final TeaAppError err = viewerToTeaAppError(error, 'viewer.undoTags');
      setState(() => _tagError = err.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final ViewerAsset? asset = _currentAsset;
    final bool showChrome = !_immersive;
    final Widget stage = _buildStage(asset);
    final Widget? toolbar = showChrome
        ? ViewerToolbar(
            fileName: asset?.fileName ?? '',
            position: _order.isEmpty
                ? ''
                : '${_currentIndex + 1} / '
                      '${_total > 0 ? _total : _order.length}',
            detailsOpen: _detailsOpen,
            immersive: _immersive,
            onToggleDetails: () =>
                setState(() => _detailsOpen = !_detailsOpen),
            onToggleImmersive: _toggleImmersive,
            onClose: _handleClose,
          )
        : null;
    final Widget? sidebar = showChrome && _detailsOpen && asset != null
        ? ViewerInfoSidebar(
            asset: asset,
            busy: _ratingBusy,
            onRate: (int value) => unawaited(_applyRating(value)),
            onToggleFavorite: () => unawaited(_toggleFavorite()),
            onRefreshed: (ViewerAsset fresh) {
              if (!mounted) return;
              setState(() => _assets[fresh.id] = fresh);
            },
          )
        : null;
    final Widget? tagBar = showChrome && asset != null
        ? ViewerTagBar(
            tags: asset.tags,
            contentDescription: asset.contentDescription,
            collapsed: _tagBarCollapsed,
            facets: _facets,
            onToggleCollapsed: () =>
                setState(() => _tagBarCollapsed = !_tagBarCollapsed),
            onRemoveTag: (ViewerTag tag) => unawaited(_removeTag(tag)),
            onAddTag: () => unawaited(_openTagPicker()),
          )
        : null;
    final Widget? filmstrip = showChrome
        ? ViewerFilmstrip(
            order: _order,
            assets: _assets,
            currentId: _currentId,
            onJump: _jump,
            onRequestAsset: (int id) => unawaited(_ensureAsset(id)),
          )
        : null;
    final Widget shell = ViewerShell(
      immersive: _immersive,
      toolbar: toolbar,
      sidebar: sidebar,
      stage: stage,
      tagBar: tagBar,
      filmstrip: filmstrip,
    );
    return Focus(
      focusNode: _rootFocus,
      autofocus: true,
      onKeyEvent: _handleRootKey,
      child: Material(
        type: MaterialType.transparency,
        child: ColoredBox(
          key: const Key('viewer-root'),
          color: tea.bg,
          child: Column(
          children: <Widget>[
            if (_ratingError != null)
              _AlertBar(
                key: const Key('viewer-rating-error'),
                text: '评级/收藏没有保存：$_ratingError',
              ),
            if (_tagError != null)
              _AlertBar(
                key: const Key('viewer-tag-error'),
                text: '标签没有删除：$_tagError',
              ),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  shell,
                  if (_undoTags.isNotEmpty)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: _immersive ? 16 : 92,
                      child: Center(
                        child: _ViewerUndoBar(
                          message: _undoMessage ?? '',
                          onUndo: () => unawaited(_undoAddedTags()),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStage(ViewerAsset? asset) {
    final TeaThemeExtension tea = context.tea;
    if (asset == null) {
      final TeaAppError? err = _loadError;
      if (err != null) {
        return ViewerStageFrame(
          surface: ViewerStageSurface.app,
          child: Center(
            child: Column(
              key: const Key('viewer-load-error'),
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  '无法打开当前素材',
                  style: teaTextStyle(
                    context,
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  viewerAssetLoadMessage(err),
                  textAlign: TextAlign.center,
                  style: teaTextStyle(
                    context,
                    fontSize: 13,
                    color: tea.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    TeaButton(label: '重试', onPressed: _retryLoad),
                    const SizedBox(width: 8),
                    TeaButton(
                      label: '返回素材库',
                      variant: TeaButtonVariant.secondary,
                      onPressed: _handleClose,
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      }
      return ViewerStageFrame(
        surface: ViewerStageSurface.app,
        child: Center(
          child: Text(
            '载入中…',
            key: const Key('viewer-loading'),
            style: teaTextStyle(
              context,
              fontSize: 13,
              color: tea.textSecondary,
            ),
          ),
        ),
      );
    }
    if (asset.isVideo) {
      final String videoPath = _videoPath ?? asset.filePath;
      return ViewerMediaViewport(
        assetId: asset.id,
        fileName: asset.fileName,
        isVideo: true,
        immersive: _immersive,
        video: ViewerVideoPlayer(
          key: ValueKey<String>('viewer-video-${asset.id}-$videoPath'),
          filePath: videoPath,
          fileName: asset.fileName,
          immersive: _immersive,
          focusNode: _videoFocus,
          proxying: _proxying,
          proxyError: _proxyError,
          onCancelProxy: () => unawaited(_cancelProxy()),
          onRetryProxy: _retryProxy,
          onError: () => unawaited(_handleVideoError()),
          onToggleImmersive: _toggleImmersive,
        ),
      );
    }
    return ViewerMediaViewport(
      assetId: asset.id,
      fileName: asset.fileName,
      isVideo: false,
      immersive: _immersive,
      imagePath: _imagePath,
      imageWidth: asset.width,
      imageHeight: asset.height,
      fatal: _imageFatal,
      onImageError: () => _onImageError(asset),
      onRetryCurrent: _retryCurrent,
      onBackToLibrary: _handleClose,
    );
  }
}

class _AlertBar extends StatelessWidget {
  const _AlertBar({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        child: Text(
          text,
          style: teaTextStyle(context, fontSize: 12, color: tea.danger),
        ),
      ),
    );
  }
}

class _ViewerUndoBar extends StatelessWidget {
  const _ViewerUndoBar({required this.message, required this.onUndo});

  final String message;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return DecoratedBox(
      key: const Key('viewer-undo-bar'),
      decoration: BoxDecoration(
        color: tea.surfaceRaised,
        borderRadius: BorderRadius.circular(tea.radiusCard),
        border: Border.all(color: tea.border),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: tea.overlay.withValues(alpha: 0.2),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              message,
              key: const Key('viewer-undo-message'),
              style: teaTextStyle(context, fontSize: 12, color: tea.text),
            ),
            const SizedBox(width: 8),
            TeaButton(
              key: const Key('viewer-undo-tag'),
              label: '撤销',
              size: TeaButtonSize.small,
              variant: TeaButtonVariant.ghost,
              onPressed: onUndo,
            ),
          ],
        ),
      ),
    );
  }
}
