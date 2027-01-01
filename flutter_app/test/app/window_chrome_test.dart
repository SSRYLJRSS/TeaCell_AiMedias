import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/app/app.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';

import '../helpers/pump_tea_app.dart' as helpers;
import 'app_test_support.dart';

void main() {
  test('NoopWindowChromeController.setFullScreen 为空实现且可安全完成', () async {
    const NoopWindowChromeController noop = NoopWindowChromeController();
    await noop.setFullScreen(true);
    await noop.setFullScreen(false);
  });

  testWidgets('TeaApp 将注入的 WindowChromeController 暴露给页面 provider 覆盖', (
    WidgetTester tester,
  ) async {
    final RecordingWindowChrome chrome = RecordingWindowChrome();
    await pumpTeaApp(tester, chrome: chrome);
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(TeaShell)),
    );
    expect(container.read(windowChromeControllerProvider), same(chrome));
  });

  testWidgets('TeaApp 内层 provider 作用域仍继承外层 bridge / windowChrome 覆盖', (
    WidgetTester tester,
  ) async {
    final helpers.TeaAppHarness harness = await helpers.pumpTeaApp(tester);
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(TeaShell)),
    );
    expect(container.read(windowChromeControllerProvider), same(harness.chrome));
    expect(container.read(bridgeClientProvider), same(harness.bridge));
  });
}
