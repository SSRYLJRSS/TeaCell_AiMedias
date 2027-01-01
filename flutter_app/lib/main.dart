import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'app/system_window_chrome.dart';
import 'core/contracts/contracts.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // F2 提供桥接实现后替换该测试替身；关闭链路（TeaWindowCloseHandler /
  // onWindowClose）只依赖 AppLifecycleContract。
  final AppLifecycleContract lifecycle = FakeAppLifecycleContract();
  final PlatformCapabilities capabilities = PlatformCapabilities.placeholder();
  final WindowChromeController chrome =
      await SystemWindowChromeController.initialize(lifecycle: lifecycle);

  runApp(
    TeaApp(
      capabilities: capabilities,
      windowChrome: chrome,
    ),
  );
}
