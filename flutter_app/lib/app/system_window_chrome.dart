import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugPrint, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

import '../core/contracts/app_lifecycle_contract.dart';
import 'app_identity.dart';
import 'window_chrome.dart';

/// window_manager（nativeapi）驱动的原生窗口壳：只在 `main.dart` 中接线。
///
/// 三端统一 `TitleBarStyle.hidden`：Windows/Linux 由自绘顶栏接管窗口按钮；
/// macOS 额外保留红绿灯并由顶栏避让 [AppIdentity.macosTrafficLightInset]。
class SystemWindowChromeController implements WindowChromeController {
  SystemWindowChromeController._({
    required Window window,
    required this.showsWindowButtons,
    required this.leadingInset,
    required TeaWindowCloseHandler closeHandler,
  })  : _window = window,
        _closeHandler = closeHandler;

  final Window _window;
  final TeaWindowCloseHandler _closeHandler;
  ListenerId? _listenerId;

  @override
  final bool showsWindowButtons;

  @override
  final double leadingInset;

  @override
  bool get supportsResizeHandles => true;

  /// 初始化原生窗口并挂接关闭拦截：
  /// 初始 1280×800、最小 960×640、无边框、标题「茶馆」。
  static Future<SystemWindowChromeController> initialize({
    required AppLifecycleContract lifecycle,
  }) async {
    final window = WindowManager.instance.getCurrent();
    if (window == null) {
      throw StateError('未找到当前原生窗口，茶馆窗口壳初始化失败');
    }
    final isMacos = defaultTargetPlatform == TargetPlatform.macOS;
    window.title = AppIdentity.windowTitle;
    window.titleBarStyle = TitleBarStyle.hidden;
    if (isMacos) {
      // TitleBarStyle.hidden 会隐藏红绿灯；显式保留以维持 macOS 原生窗口操作。
      window.isWindowControlButtonsVisible = true;
    }
    window.minimumSize = const Size(
      AppIdentity.minWidth,
      AppIdentity.minHeight,
    ).toNative();
    window.contentSize = const Size(
      AppIdentity.initialWidth,
      AppIdentity.initialHeight,
    ).toNative();
    window.center();
    window.show();
    window.focus();

    final controller = SystemWindowChromeController._(
      window: window,
      showsWindowButtons: !isMacos,
      leadingInset: isMacos ? AppIdentity.macosTrafficLightInset : 0,
      closeHandler: TeaWindowCloseHandler(lifecycle: lifecycle),
    );
    controller._attachCloseListener();
    return controller;
  }

  void _attachCloseListener() {
    _listenerId = _window.addListener((WindowEvent event) {
      if (event is WindowCloseRequestedEvent) {
        _handleCloseRequested(event);
      }
    });
  }

  void _handleCloseRequested(WindowCloseRequestedEvent event) {
    final EventDecision? decision =
        event.request.isCancelable ? event.request.defer() : null;
    unawaited(_completeCloseRequest(decision));
  }

  Future<void> _completeCloseRequest(EventDecision? decision) async {
    try {
      await _closeHandler.onWindowClose(
        completeClose: () async {
          decision?.accept();
        },
      );
    } catch (error) {
      // 关停失败仍需放行关窗（completeClose 已在 finally 中执行），这里只记录。
      debugPrint('茶馆关停失败：$error');
    }
  }

  @override
  Future<void> minimize() async {
    _window.minimize();
  }

  @override
  Future<void> toggleMaximize() async {
    if (_window.isMaximized) {
      _window.unmaximize();
    } else {
      _window.maximize();
    }
  }

  @override
  Future<void> close() async {
    _window.close();
  }

  @override
  Future<void> startDragging() async {
    _window.startDragging();
  }

  @override
  Future<void> startResizing(WindowResizeEdge edge) async {
    _window.startResizing(_toNativeEdge(edge));
  }

  @override
  Future<void> setFullScreen(bool fullScreen) async {
    _window.isFullScreen = fullScreen;
  }

  /// 解除原生监听（应用退出前由持有方调用；正常关窗不需要）。
  void dispose() {
    final listenerId = _listenerId;
    if (listenerId != null) {
      _window.removeListener(listenerId);
      _listenerId = null;
    }
  }

  static ResizeEdge _toNativeEdge(WindowResizeEdge edge) => switch (edge) {
        WindowResizeEdge.top => ResizeEdge.top,
        WindowResizeEdge.left => ResizeEdge.left,
        WindowResizeEdge.right => ResizeEdge.right,
        WindowResizeEdge.bottom => ResizeEdge.bottom,
        WindowResizeEdge.topLeft => ResizeEdge.topLeft,
        WindowResizeEdge.topRight => ResizeEdge.topRight,
        WindowResizeEdge.bottomLeft => ResizeEdge.bottomLeft,
        WindowResizeEdge.bottomRight => ResizeEdge.bottomRight,
      };
}
