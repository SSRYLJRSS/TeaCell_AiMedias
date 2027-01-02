import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/features/onboarding/onboarding_gateway.dart';

import '../onboarding/onboarding_test_support.dart';
import 'settings_test_support.dart';

List<String> _mockClipboard(WidgetTester tester) {
  final List<String> writes = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (MethodCall call) async {
      if (call.method == 'Clipboard.setData') {
        final Object? args = call.arguments;
        if (args is Map) writes.add(args['text'] as String? ?? '');
      }
      return null;
    },
  );
  addTearDown(() {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    );
  });
  return writes;
}

Finder _key(String value) => find.byKey(ValueKey<String>(value));

void main() {
  testWidgets('设置关于区提供使用帮助入口，打开成功时调用 openHelpPage', (
    WidgetTester tester,
  ) async {
    final FakeOnboardingGateway onboarding = FakeOnboardingGateway();
    await pumpSettingsPage(
      tester,
      extraOverrides: <Override>[
        onboardingGatewayProvider.overrideWithValue(onboarding),
      ],
    );
    await tapVisible(tester, _key('settings-help-button'));
    expect(onboarding.openHelpCalls, 1);
    expect(_key('settings-help-error'), findsNothing);
    expect(_key('settings-help-url'), findsNothing);
  });

  testWidgets('设置关于区提供使用帮助入口，失败展示地址并支持复制', (WidgetTester tester) async {
    const String url =
        'https://my.feishu.cn/wiki/RGLmw1ExbiNcVvkk240cXJxjnmf?from=from_copylink';
    final FakeOnboardingGateway onboarding = FakeOnboardingGateway(helpUrl: url)
      ..openHelpError = const BridgeFailure(
        code: 'OPEN_URL',
        message: '无法启动浏览器',
      );
    final List<String> writes = _mockClipboard(tester);
    await pumpSettingsPage(
      tester,
      extraOverrides: <Override>[
        onboardingGatewayProvider.overrideWithValue(onboarding),
      ],
    );
    expect(_key('settings-about-section'), findsOneWidget);
    await tapVisible(tester, _key('settings-help-button'));

    expect(onboarding.openHelpCalls, 1);
    expect(onboarding.helpUrlCalls, 1);
    expect(_key('settings-help-error'), findsOneWidget);
    expect(find.textContaining('无法自动打开使用帮助：无法启动浏览器'), findsOneWidget);
    expect(_key('settings-help-url'), findsOneWidget);
    expect(find.text(url), findsOneWidget);

    await tapVisible(tester, _key('settings-help-copy'));
    expect(writes, <String>[url]);
    expect(find.text('已复制文档地址'), findsOneWidget);
  });

  testWidgets('设置使用帮助打开与地址读取都失败时给出可行动提示', (WidgetTester tester) async {
    final FakeOnboardingGateway onboarding = FakeOnboardingGateway()
      ..openHelpError = Exception('无法打开')
      ..helpUrlError = Exception('无法读取');
    await pumpSettingsPage(
      tester,
      extraOverrides: <Override>[
        onboardingGatewayProvider.overrideWithValue(onboarding),
      ],
    );
    await tapVisible(tester, _key('settings-help-button'));
    expect(find.text('无法自动打开使用帮助，也无法读取文档地址。请稍后在浏览器中手动打开。'), findsOneWidget);
    expect(_key('settings-help-url'), findsNothing);
  });
}
