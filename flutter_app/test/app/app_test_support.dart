import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/app/app.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';

/// 记录窗口控制调用的测试替身（不触碰 window_manager 原生通道）。
class RecordingWindowChrome implements WindowChromeController {
  RecordingWindowChrome({
    this.showsWindowButtons = true,
    this.leadingInset = 0,
    this.supportsResizeHandles = true,
  });

  @override
  final bool showsWindowButtons;

  @override
  final double leadingInset;

  @override
  final bool supportsResizeHandles;

  final List<String> calls = <String>[];

  @override
  Future<void> minimize() async {
    calls.add('minimize');
  }

  @override
  Future<void> toggleMaximize() async {
    calls.add('toggleMaximize');
  }

  @override
  Future<void> close() async {
    calls.add('close');
  }

  @override
  Future<void> startDragging() async {
    calls.add('startDragging');
  }

  @override
  Future<void> startResizing(WindowResizeEdge edge) async {
    calls.add('resize:${edge.name}');
  }

  @override
  Future<void> setFullScreen(bool fullScreen) async {
    calls.add('fullScreen:$fullScreen');
  }
}

PlatformCapabilities windowsCapabilities({
  bool managedOllama = true,
  bool agentHost = true,
  PrimaryModifier primaryModifier = PrimaryModifier.ctrl,
}) {
  return PlatformCapabilities.placeholder(
    platform: TargetPlatform.windows,
    managedOllama: managedOllama,
    agentHost: agentHost,
    primaryModifier: primaryModifier,
  );
}

PlatformCapabilities macosCapabilities({
  bool managedOllama = false,
  bool agentHost = false,
}) {
  return PlatformCapabilities.placeholder(
    platform: TargetPlatform.macOS,
    managedOllama: managedOllama,
    agentHost: agentHost,
  );
}

/// 以指定逻辑窗口尺寸挂载茶馆应用并等待稳定。
Future<RecordingWindowChrome> pumpTeaApp(
  WidgetTester tester, {
  PlatformCapabilities? capabilities,
  RecordingWindowChrome? chrome,
  ThemeMode initialThemeMode = ThemeMode.light,
  TeaTab initialTab = TeaTab.library,
  Size size = const Size(1280, 800),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final resolvedChrome = chrome ??
      RecordingWindowChrome(
        showsWindowButtons: true,
        supportsResizeHandles: true,
      );
  await tester.pumpWidget(
    TeaApp(
      capabilities: capabilities ?? windowsCapabilities(),
      windowChrome: resolvedChrome,
      initialThemeMode: initialThemeMode,
      initialTab: initialTab,
    ),
  );
  await tester.pumpAndSettle();
  return resolvedChrome;
}

/// 发送主修饰键 + Shift + F。
Future<void> sendSuperSearchShortcut(
  WidgetTester tester, {
  required LogicalKeyboardKey modifier,
}) async {
  await tester.sendKeyDownEvent(modifier);
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyDownEvent(LogicalKeyboardKey.keyF);
  await tester.pump();
  await tester.sendKeyUpEvent(LogicalKeyboardKey.keyF);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await tester.sendKeyUpEvent(modifier);
  await tester.pumpAndSettle();
}

/// 连续两次点击同一控件（不依赖系统双击识别）。
Future<void> doubleTapKey(WidgetTester tester, Key key) async {
  final finder = find.byKey(key);
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 20));
  await tester.tap(finder);
  await tester.pumpAndSettle();
}
