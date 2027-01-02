import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'app/system_window_chrome.dart';
import 'core/bridge/bridge_client.dart';
import 'core/state/bridge_client_adapter.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 生产装配：真实 BridgeClient.initialize() 内建 Rust bootstrap（读取真实
  // 数据目录/库路径），经 BridgeClientAdapter 注入根 ProviderScope；能力与
  // 设置（主题/首次引导）由 AppBootstrapper 读真实值，不再使用测试替身。
  final AppBootstrapper bootstrapper = AppBootstrapper(
    initializeBridge: () async =>
        BridgeClientAdapter(await BridgeClient.initialize()),
  );
  final AppBootstrapData boot = await bootstrapper.bootstrap();

  final WindowChromeController chrome =
      await SystemWindowChromeController.initialize(
        lifecycle: BridgeClientLifecycle(boot.bridgeClient),
      );

  runApp(
    TeaApp(
      capabilities: boot.capabilities,
      windowChrome: chrome,
      initialThemeMode: boot.initialThemeMode,
      tutorialPromptHandled: boot.tutorialPromptHandled,
      bridgeClient: boot.bridgeClient,
      settingsGateway: boot.settingsGateway,
    ),
  );
}
