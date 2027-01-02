import 'package:cross_file_io/cross_file_io.dart' show CrossFileIO;
import 'package:desktop_drop/src/native_transport.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';

import '../../helpers/pump_tea_app.dart';
import 'onboarding_test_support.dart';

List<String> _mockClipboard(WidgetTester tester) {
  final List<String> writes = <String>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (MethodCall call) async {
      if (call.method == 'Clipboard.setData') {
        final Object? args = call.arguments;
        if (args is Map) {
          writes.add(args['text'] as String? ?? '');
        }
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

void main() {
  setUp(_ensureFakeDesktopDropTransport);

  testWidgets('新安装首次启动进入可跳过的引导向导，并将选择持久化为已处理', (WidgetTester tester) async {
    final FakeOnboardingGateway gateway = FakeOnboardingGateway();
    await pumpTeaApp(
      tester,
      tutorialPromptHandled: false,
      overrides: onboardingOverrides(gateway),
    );

    expect(_key('onboarding-wizard'), findsOneWidget);
    expect(find.text('欢迎使用茶馆'), findsWidgets);
    expect(find.textContaining('第 1 / 3 步'), findsOneWidget);
    expect(find.text('总库位置'), findsOneWidget);
    expect(gateway.loadSettingsCalls, 1);
    expect(gateway.aiCalls, 1);

    await tester.tap(_key('onboarding-skip'));
    await tester.pumpAndSettle();

    expect(_key('onboarding-wizard'), findsNothing);
    expect(gateway.markCalls, 1);
    expect(gateway.settings['tutorialPromptHandled'], isTrue);
    expect(gateway.settings['futureField'], 'keep-me');
    expect(gateway.settings['libraryRoot'], '');
    expect(find.byKey(const ValueKey<String>('page-library')), findsOneWidget);
  });

  testWidgets('跳过引导后手动入口照常可用：底栏还能打开入库，也能回到素材库', (WidgetTester tester) async {
    final FakeOnboardingGateway gateway = FakeOnboardingGateway();
    await pumpTeaApp(
      tester,
      tutorialPromptHandled: false,
      overrides: onboardingOverrides(gateway),
    );
    await tester.tap(_key('onboarding-skip'));
    await tester.pumpAndSettle();
    expect(_key('onboarding-wizard'), findsNothing);

    await tester.tap(_key('nav-import'));
    await tester.pumpAndSettle();
    expect(_key('page-import'), findsOneWidget);

    await tester.tap(_key('nav-library'));
    await tester.pumpAndSettle();
    expect(_key('page-library'), findsOneWidget);
  });

  testWidgets('打开设置只关闭本次提示且不写回 tutorialPromptHandled，下次启动仍邀请', (
    WidgetTester tester,
  ) async {
    final FakeOnboardingGateway gateway = FakeOnboardingGateway();
    await pumpTeaApp(
      tester,
      tutorialPromptHandled: false,
      overrides: onboardingOverrides(gateway),
    );
    await tester.tap(_key('onboarding-next'));
    await tester.pumpAndSettle();
    expect(_key('onboarding-open-settings'), findsOneWidget);

    await tester.ensureVisible(_key('onboarding-open-settings'));
    await tester.pump();
    await tester.tap(_key('onboarding-open-settings'));
    await tester.pumpAndSettle();

    expect(_key('onboarding-wizard'), findsNothing);
    expect(_key('page-settings'), findsOneWidget);
    expect(gateway.markCalls, 0);
    expect(gateway.settings['tutorialPromptHandled'], isFalse);
    expect(gateway.settings['futureField'], 'keep-me');

    // 重新以同一份未处理设置启动，仍应邀请完成或跳过引导。
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await pumpTeaApp(
      tester,
      tutorialPromptHandled: gateway.settings['tutorialPromptHandled'] == true,
      overrides: onboardingOverrides(gateway),
    );
    expect(_key('onboarding-wizard'), findsOneWidget);
  });

  testWidgets('首次引导最后一步说明未配置 AI 也不影响手动流程，执行须由卡片确认', (
    WidgetTester tester,
  ) async {
    final FakeOnboardingGateway gateway = FakeOnboardingGateway();
    await pumpTeaApp(
      tester,
      tutorialPromptHandled: false,
      overrides: onboardingOverrides(gateway),
    );

    await tester.tap(_key('onboarding-next'));
    await tester.pumpAndSettle();
    expect(find.textContaining('第 2 / 3 步'), findsOneWidget);
    expect(find.textContaining('不配置也能用入库、素材库和手动标签'), findsOneWidget);
    expect(find.text('尚未绑定'), findsOneWidget);

    await tester.tap(_key('onboarding-next'));
    await tester.pumpAndSettle();
    expect(find.textContaining('第 3 / 3 步'), findsOneWidget);
    expect(find.textContaining('执行必须由你在卡片上确认'), findsOneWidget);
    expect(_key('onboarding-open-tutorial'), findsOneWidget);
    expect(_key('onboarding-finish'), findsOneWidget);
  });

  testWidgets('AI 连接读取失败时向导给出显式错误但不阻断后续步骤', (WidgetTester tester) async {
    final FakeOnboardingGateway gateway = FakeOnboardingGateway()
      ..aiError = const BridgeFailure(code: 'AI_OFFLINE', message: 'AI 离线');
    await pumpTeaApp(
      tester,
      tutorialPromptHandled: false,
      overrides: onboardingOverrides(gateway),
    );
    await tester.tap(_key('onboarding-next'));
    await tester.pumpAndSettle();

    expect(_key('onboarding-ai-error'), findsOneWidget);
    expect(find.textContaining('读取 AI 服务失败：AI 离线'), findsOneWidget);
    expect(find.textContaining('可到设置页重试'), findsOneWidget);

    await tester.tap(_key('onboarding-next'));
    await tester.pumpAndSettle();
    expect(find.textContaining('第 3 / 3 步'), findsOneWidget);
    expect(_key('onboarding-finish'), findsOneWidget);
  });

  testWidgets('打开新手教程失败时展示文档地址并支持复制', (WidgetTester tester) async {
    const String url =
        'https://my.feishu.cn/wiki/RGLmw1ExbiNcVvkk240cXJxjnmf?from=from_copylink';
    final FakeOnboardingGateway gateway = FakeOnboardingGateway(helpUrl: url)
      ..openHelpError = const BridgeFailure(
        code: 'OPEN_URL',
        message: '无法启动浏览器',
      );
    final List<String> clipboardWrites = _mockClipboard(tester);
    await pumpTeaApp(
      tester,
      tutorialPromptHandled: false,
      overrides: onboardingOverrides(gateway),
    );
    await tester.tap(_key('onboarding-next'));
    await tester.pumpAndSettle();
    await tester.tap(_key('onboarding-next'));
    await tester.pumpAndSettle();

    await tester.tap(_key('onboarding-open-tutorial'));
    await tester.pumpAndSettle();

    expect(_key('onboarding-tutorial-error'), findsOneWidget);
    expect(find.textContaining('无法自动打开新手教程：无法启动浏览器'), findsOneWidget);
    expect(_key('onboarding-tutorial-url'), findsOneWidget);
    expect(find.text(url), findsOneWidget);
    expect(gateway.helpUrlCalls, 1);
    expect(gateway.markCalls, 0);
    expect(_key('onboarding-wizard'), findsOneWidget);

    await tester.tap(_key('onboarding-copy-url'));
    await tester.pumpAndSettle();
    expect(clipboardWrites, <String>[url]);
    expect(find.text('已复制文档地址'), findsOneWidget);
  });

  testWidgets('新手教程打开与文档地址读取都失败时给出可行动提示', (WidgetTester tester) async {
    final FakeOnboardingGateway gateway = FakeOnboardingGateway()
      ..openHelpError = Exception('无法打开')
      ..helpUrlError = Exception('无法读取');
    await pumpTeaApp(
      tester,
      tutorialPromptHandled: false,
      overrides: onboardingOverrides(gateway),
    );
    await tester.tap(_key('onboarding-next'));
    await tester.pumpAndSettle();
    await tester.tap(_key('onboarding-next'));
    await tester.pumpAndSettle();
    await tester.tap(_key('onboarding-open-tutorial'));
    await tester.pumpAndSettle();

    expect(_key('onboarding-tutorial-error'), findsOneWidget);
    expect(find.text('无法自动打开教程，也无法读取文档地址。请稍后在设置中手动打开使用帮助。'), findsOneWidget);
    expect(_key('onboarding-tutorial-url'), findsNothing);
  });

  testWidgets('引导选择持久化失败时如实提示，仍允许继续使用且下次可再次邀请', (WidgetTester tester) async {
    final FakeOnboardingGateway gateway = FakeOnboardingGateway()
      ..markError = const BridgeFailure(code: 'PREFS_IO', message: '设置文件不可写');
    await pumpTeaApp(
      tester,
      tutorialPromptHandled: false,
      overrides: onboardingOverrides(gateway),
    );
    await tester.tap(_key('onboarding-skip'));
    await tester.pumpAndSettle();

    expect(_key('onboarding-wizard'), findsOneWidget);
    expect(_key('onboarding-persist-error'), findsOneWidget);
    expect(find.textContaining('设置文件不可写'), findsOneWidget);
    expect(gateway.settings['tutorialPromptHandled'], isFalse);
    expect(_key('onboarding-continue'), findsOneWidget);

    await tester.tap(_key('onboarding-continue'));
    await tester.pumpAndSettle();
    expect(_key('onboarding-wizard'), findsNothing);
    expect(gateway.settings['tutorialPromptHandled'], isFalse);

    // 下次启动（写回仍失败/未写回）会再次邀请；用同一未处理设置重新挂载。
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await pumpTeaApp(
      tester,
      tutorialPromptHandled: gateway.settings['tutorialPromptHandled'] == true,
      overrides: onboardingOverrides(gateway),
    );
    expect(_key('onboarding-wizard'), findsOneWidget);
  });

  testWidgets('查看新手教程成功时写回已处理并关闭向导', (WidgetTester tester) async {
    final FakeOnboardingGateway gateway = FakeOnboardingGateway();
    await pumpTeaApp(
      tester,
      tutorialPromptHandled: false,
      overrides: onboardingOverrides(gateway),
    );
    await tester.tap(_key('onboarding-next'));
    await tester.pumpAndSettle();
    await tester.tap(_key('onboarding-next'));
    await tester.pumpAndSettle();
    await tester.tap(_key('onboarding-open-tutorial'));
    await tester.pumpAndSettle();

    expect(gateway.openHelpCalls, 1);
    expect(gateway.markCalls, 1);
    expect(gateway.settings['tutorialPromptHandled'], isTrue);
    expect(_key('onboarding-wizard'), findsNothing);
  });

  testWidgets('总库位置选择成功后写回并展示，保留主题与未知字段', (WidgetTester tester) async {
    final FakeOnboardingGateway gateway = FakeOnboardingGateway(
      pickedRoot: 'D:/Materials/Library',
    );
    await pumpTeaApp(
      tester,
      tutorialPromptHandled: false,
      overrides: onboardingOverrides(gateway),
    );
    await tester.tap(_key('onboarding-pick-root'));
    await tester.pumpAndSettle();

    expect(gateway.pickCalls, 1);
    expect(gateway.saveRootCalls, 1);
    expect(gateway.settings['libraryRoot'], 'D:/Materials/Library');
    expect(gateway.settings['theme'], 'light');
    expect(gateway.settings['futureField'], 'keep-me');
    expect(find.text('D:/Materials/Library'), findsOneWidget);
    expect(find.textContaining('还没有配置总库位置'), findsNothing);
  });

  testWidgets('总库位置保存失败时在向导内如实提示但不阻断跳过', (WidgetTester tester) async {
    final FakeOnboardingGateway gateway = FakeOnboardingGateway()
      ..saveRootError = const BridgeFailure(code: 'PREFS_IO', message: '磁盘只读');
    await pumpTeaApp(
      tester,
      tutorialPromptHandled: false,
      overrides: onboardingOverrides(gateway),
    );
    await tester.tap(_key('onboarding-pick-root'));
    await tester.pumpAndSettle();

    expect(find.textContaining('保存总库位置失败：磁盘只读'), findsOneWidget);
    expect(_key('onboarding-wizard'), findsOneWidget);
    await tester.tap(_key('onboarding-skip'));
    await tester.pumpAndSettle();
    expect(_key('onboarding-wizard'), findsNothing);
    expect(gateway.settings['libraryRoot'], '');
  });
}
