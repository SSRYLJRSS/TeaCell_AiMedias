import 'dart:io';

import 'package:cross_file_io/cross_file_io.dart' show CrossFileIO;
import 'package:desktop_drop/src/native_transport.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey, MethodCall;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/app/app.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';

import '../helpers/fake_bridge_client.dart';

Duration? _noRetry(int retryCount, Object error) => null;

/// `ImportPage` 的 `DropTarget` 需要 desktop_drop 官方测试传输，避免在纯
/// widget 测试里加载原生插件库。
void _ensureFakeDesktopDropTransport() {
  if (NativeTransport.debugOverride != null) return;
  CrossFileIO.registerWith();
  final NativeTransport transport = NativeTransport.testing();
  transport.invokeHandler = (MethodCall call) async => <String, Object?>{
    'view': 0,
    'generation': 7,
  };
  NativeTransport.debugOverride = transport;
  addTearDown(() {
    transport.invokeHandler = null;
    NativeTransport.debugOverride = null;
  });
}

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
  List<Override> overrides = const <Override>[],
  FakeBridgeClient? bridge,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  _ensureFakeDesktopDropTransport();

  final resolvedChrome = chrome ??
      RecordingWindowChrome(
        showsWindowButtons: true,
        supportsResizeHandles: true,
      );
  final Directory tempDir = Directory.systemTemp.createTempSync(
    'tea_app_shell_',
  );
  addTearDown(() {
    try {
      tempDir.deleteSync(recursive: true);
    } catch (_) {
      // Best-effort cleanup of the temp prefs directory.
    }
  });
  final FakeBridgeClient fake =
      bridge ?? FakeBridgeClient(dataDir: tempDir.path);
  if (bridge == null) {
    addTearDown(fake.disposeEventStreams);
  }
  await tester.pumpWidget(
    ProviderScope(
      retry: _noRetry,
      overrides: <Override>[
        bridgeClientProvider.overrideWithValue(fake),
        ...overrides,
      ],
      child: TeaApp(
        capabilities: capabilities ?? windowsCapabilities(),
        windowChrome: resolvedChrome,
        initialThemeMode: initialThemeMode,
        initialTab: initialTab,
      ),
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
