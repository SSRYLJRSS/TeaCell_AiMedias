import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/app/app.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';

import 'fake_bridge_client.dart';

/// 三端常用逻辑窗口尺寸；测试按需传入 `pumpTeaApp(size: ...)`。
abstract final class TeaTestViewport {
  static const Size compact = Size(960, 640);
  static const Size standard = Size(1280, 800);
  static const Size laptop = Size(1366, 768);
  static const Size fullHd = Size(1920, 1080);
}

/// 记录窗口控制调用的测试替身，不触碰 `window_manager` 原生通道。
class FakeWindowChrome implements WindowChromeController {
  FakeWindowChrome({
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

/// [pumpTeaApp] / [pumpTeaPage] 的返回值：本次测试注入的替身与能力。
class TeaAppHarness {
  const TeaAppHarness({
    required this.bridge,
    required this.chrome,
    required this.capabilities,
  });

  final FakeBridgeClient bridge;
  final FakeWindowChrome chrome;
  final PlatformCapabilities capabilities;
}

/// 创建测试用 [ProviderScope]：注入 [FakeBridgeClient]，并关闭 Riverpod 3.5
/// 的自动 retry（测试里错误应立即暴露，而不是被退避重试掩盖）。
List<Override> teaTestScopeOverrides(
  FakeBridgeClient bridge, {
  List<Override> extra = const <Override>[],
}) {
  return <Override>[
    bridgeClientProvider.overrideWithValue(bridge),
    ...extra,
  ];
}

Duration? _noRetry(int retryCount, Object error) => null;

void _applyView(WidgetTester tester, Size size, double devicePixelRatio) {
  tester.view.physicalSize = Size(
    size.width * devicePixelRatio,
    size.height * devicePixelRatio,
  );
  tester.view.devicePixelRatio = devicePixelRatio;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

FakeBridgeClient _prepareBridge(
  FakeBridgeClient? bridge,
  bool disposeOnTearDown,
) {
  final FakeBridgeClient resolved = bridge ?? FakeBridgeClient();
  if (disposeOnTearDown) {
    addTearDown(resolved.disposeEventStreams);
  }
  return resolved;
}

/// 统一挂载完整茶馆应用（`TeaApp`）。
///
/// - 默认注入零 FFI 的 [FakeBridgeClient] 并覆盖 [bridgeClientProvider]；
/// - [ProviderScope.retry] 固定为不重试，避免 Riverpod 3.5 退避定时器拖住
///   `pumpAndSettle` 或掩盖 provider 抛出的真实错误；
/// - 默认逻辑窗口 1280×800，可用 [TeaTestViewport] 或自定义 [Size]；
/// - 若未显式传入 [capabilities]，则从 fake 的 `platformCapabilities` 解析，
///   让三端能力差异与 provider 读到的值保持一致；
/// - 通过 [bridge] 预置数据/错误，通过 [overrides] 追加其他 provider 覆盖。
Future<TeaAppHarness> pumpTeaApp(
  WidgetTester tester, {
  FakeBridgeClient? bridge,
  PlatformCapabilities? capabilities,
  FakeWindowChrome? windowChrome,
  ThemeMode initialThemeMode = ThemeMode.light,
  TeaTab initialTab = TeaTab.library,
  bool tutorialPromptHandled = true,
  AppSettingsGateway? settingsGateway,
  Size size = TeaTestViewport.standard,
  double devicePixelRatio = 1.0,
  List<Override> overrides = const <Override>[],
  bool settle = true,
  bool disposeBridgeOnTearDown = true,
}) async {
  final FakeBridgeClient fake = _prepareBridge(
    bridge,
    disposeBridgeOnTearDown,
  );
  final PlatformCapabilities resolvedCapabilities =
      capabilities ??
      PlatformCapabilities.fromBridgeJson(
        Map<String, dynamic>.from(fake.platformCapabilities),
      );
  final FakeWindowChrome resolvedChrome = windowChrome ?? FakeWindowChrome();

  _applyView(tester, size, devicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      retry: _noRetry,
      overrides: teaTestScopeOverrides(fake, extra: overrides),
      child: TeaApp(
        capabilities: resolvedCapabilities,
        windowChrome: resolvedChrome,
        initialThemeMode: initialThemeMode,
        initialTab: initialTab,
        tutorialPromptHandled: tutorialPromptHandled,
        settingsGateway: settingsGateway,
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
  return TeaAppHarness(
    bridge: fake,
    chrome: resolvedChrome,
    capabilities: resolvedCapabilities,
  );
}

/// 用茶馆主题与统一 [ProviderScope] 挂载任意页面/组件（供 features 页面单测）。
///
/// 与 [pumpTeaApp] 共享 fake 注入、关闭 retry、尺寸设置与 teardown 清理；
/// 页面需要 `Scaffold` 时自行提供，这里只挂 `MaterialApp(home: page)`。
Future<TeaAppHarness> pumpTeaPage(
  WidgetTester tester, {
  required Widget page,
  FakeBridgeClient? bridge,
  Size size = TeaTestViewport.standard,
  double devicePixelRatio = 1.0,
  ThemeMode themeMode = ThemeMode.light,
  List<Override> overrides = const <Override>[],
  bool settle = true,
  bool disposeBridgeOnTearDown = true,
}) async {
  final FakeBridgeClient fake = _prepareBridge(
    bridge,
    disposeBridgeOnTearDown,
  );
  final PlatformCapabilities capabilities =
      PlatformCapabilities.fromBridgeJson(
        Map<String, dynamic>.from(fake.platformCapabilities),
      );
  final FakeWindowChrome chrome = FakeWindowChrome();

  _applyView(tester, size, devicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      retry: _noRetry,
      overrides: teaTestScopeOverrides(fake, extra: overrides),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: TeaTheme.light(),
        darkTheme: TeaTheme.dark(),
        themeMode: themeMode,
        home: page,
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
  return TeaAppHarness(
    bridge: fake,
    chrome: chrome,
    capabilities: capabilities,
  );
}
