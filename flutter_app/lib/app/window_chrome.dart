import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/contracts/app_lifecycle_contract.dart';

/// 无边框窗口的缩放边。
enum WindowResizeEdge {
  top,
  left,
  right,
  bottom,
  topLeft,
  topRight,
  bottomLeft,
  bottomRight,
}

/// 原生关窗确认（延迟关闭决策 accept / 旧式 destroy）。
typedef CloseCompletion = Future<void> Function();

/// 窗口关闭链路：只依赖 [AppLifecycleContract]，不感知桥接实现。
///
/// 原生关闭请求到达时先等待 `lifecycle.shutdown()`，完成（或失败）后再
/// 放行关窗；重复的关闭请求共享同一次关停，且每个请求都会收到完成回调。
class TeaWindowCloseHandler {
  TeaWindowCloseHandler({required this.lifecycle});

  final AppLifecycleContract lifecycle;
  Future<void>? _shutdown;

  bool get isShutdownStarted => _shutdown != null;

  Future<void> onWindowClose({required CloseCompletion completeClose}) async {
    final shutdown = _shutdown ??= Future<void>.sync(lifecycle.shutdown);
    try {
      await shutdown;
    } finally {
      await completeClose();
    }
  }
}

/// 自绘标题栏依赖的窗口控制抽象；真实实现由 `SystemWindowChromeController`
/// 提供（仅 `main.dart` 引入 window_manager），测试注入空实现或记录替身。
abstract interface class WindowChromeController {
  /// Win/Linux 自绘最小化 / 最大化 / 关闭按钮；macOS 保留原生红绿灯为 false。
  bool get showsWindowButtons;

  /// 顶栏左侧避让（macOS 红绿灯安全区）。
  double get leadingInset;

  /// 是否叠加无边框缩放热区。
  bool get supportsResizeHandles;

  Future<void> minimize();

  Future<void> toggleMaximize();

  /// 发起关闭请求；真实实现会经过 `TeaWindowCloseHandler` 与
  /// [AppLifecycleContract.shutdown]。
  Future<void> close();

  Future<void> startDragging();

  Future<void> startResizing(WindowResizeEdge edge);

  /// 切换原生窗口全屏（查看器沉浸联动）；真实实现经 `window_manager` 驱动，
  /// 无原生窗口环境为空实现。
  Future<void> setFullScreen(bool fullScreen);
}

/// 测试 / 无原生窗口环境使用的空实现。
class NoopWindowChromeController implements WindowChromeController {
  const NoopWindowChromeController({
    this.showsWindowButtons = false,
    this.leadingInset = 0,
  });

  @override
  final bool showsWindowButtons;

  @override
  final double leadingInset;

  @override
  bool get supportsResizeHandles => false;

  @override
  Future<void> minimize() async {}

  @override
  Future<void> toggleMaximize() async {}

  @override
  Future<void> close() async {}

  @override
  Future<void> startDragging() async {}

  @override
  Future<void> startResizing(WindowResizeEdge edge) async {}

  @override
  Future<void> setFullScreen(bool fullScreen) async {}
}

/// 页面驱动原生窗口全屏的注入点：应用根用真实 [WindowChromeController]
/// 覆盖；测试默认无操作替身。
final Provider<WindowChromeController> windowChromeControllerProvider =
    Provider<WindowChromeController>(
      (Ref ref) => const NoopWindowChromeController(),
    );
