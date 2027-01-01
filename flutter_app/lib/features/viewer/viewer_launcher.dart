import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show immutable;

import '../../core/contracts/contracts.dart';

/// 一次查看器打开请求：当前素材 + 来源列表顺序（网格当前筛选结果）。
@immutable
class ViewerOpenRequest {
  const ViewerOpenRequest({
    required this.assetId,
    this.orderedAssetIds = const <int>[],
    this.startIndex,
  });

  final int assetId;
  final List<int> orderedAssetIds;
  final int? startIndex;

  @override
  bool operator ==(Object other) {
    if (other is! ViewerOpenRequest) return false;
    if (other.assetId != assetId || other.startIndex != startIndex) {
      return false;
    }
    if (other.orderedAssetIds.length != orderedAssetIds.length) return false;
    for (int i = 0; i < orderedAssetIds.length; i++) {
      if (other.orderedAssetIds[i] != orderedAssetIds[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    assetId,
    startIndex,
    Object.hashAll(orderedAssetIds),
  );
}

/// 查看器打开状态的单一事实源；同时实现 [ViewerLauncher] 契约。
///
/// 契约语义：`isOpen`、`openChanges`（同步广播：打开→true，关闭→false）、
/// `open` 记录当前素材与顺序列表、`close` 清空并广播 false。
class ViewerLauncherNotifier extends Notifier<ViewerOpenRequest?>
    implements ViewerLauncher {
  final StreamController<bool> _openController =
      StreamController<bool>.broadcast(sync: true);

  @override
  ViewerOpenRequest? build() {
    ref.onDispose(() {
      unawaited(_openController.close());
    });
    return null;
  }

  @override
  bool get isOpen => state != null;

  @override
  Stream<bool> get openChanges => _openController.stream;

  @override
  Future<void> open({
    required int assetId,
    List<int> orderedAssetIds = const <int>[],
    int? startIndex,
  }) async {
    final bool wasOpen = state != null;
    final List<int> ordered = List<int>.unmodifiable(orderedAssetIds);
    int? resolvedIndex = startIndex;
    if (resolvedIndex == null && ordered.isNotEmpty) {
      final int found = ordered.indexOf(assetId);
      if (found >= 0) resolvedIndex = found;
    }
    state = ViewerOpenRequest(
      assetId: assetId,
      orderedAssetIds: ordered,
      startIndex: resolvedIndex,
    );
    if (!wasOpen) _openController.add(true);
  }

  @override
  Future<void> close() async {
    if (state == null) return;
    state = null;
    _openController.add(false);
  }
}

/// 当前打开请求（null = 关闭）；[ViewerHost] 与外壳据此切换页面。
final NotifierProvider<ViewerLauncherNotifier, ViewerOpenRequest?>
viewerOpenRequestProvider =
    NotifierProvider<ViewerLauncherNotifier, ViewerOpenRequest?>(
      ViewerLauncherNotifier.new,
    );

/// 面向调用方的启动器实例（满足 [ViewerLauncher] 契约）。
final Provider<ViewerLauncher> viewerLauncherProvider = Provider<ViewerLauncher>(
  (Ref ref) => ref.watch(viewerOpenRequestProvider.notifier),
);

/// 沉浸浏览状态：开启时外壳应一并隐藏底部导航栏（D-11 / 查看器沉浸模式）。
class ViewerImmersiveNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setImmersive(bool value) {
    if (state != value) state = value;
  }

  void reset() => setImmersive(false);
}

final NotifierProvider<ViewerImmersiveNotifier, bool> viewerImmersiveProvider =
    NotifierProvider<ViewerImmersiveNotifier, bool>(
      ViewerImmersiveNotifier.new,
    );
