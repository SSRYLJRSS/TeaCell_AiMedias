import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/contracts/platform_capabilities.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_button.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_events.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_models.dart';
import 'package:teacell_ai_media_manager/features/settings/widgets/ollama_section.dart';

import '../../helpers/pump_tea_app.dart';
import 'settings_test_support.dart';

TeaButton _button(WidgetTester tester, String key) =>
    tester.widget<TeaButton>(find.byKey(ValueKey<String>(key)));

bool _buttonEnabled(WidgetTester tester, String key) =>
    _button(tester, key).onPressed != null;

Future<SettingsHarness> _pump(
  WidgetTester tester,
  FakeSettingsGateway gateway, {
  PlatformCapabilities? capabilities,
}) {
  return pumpSettingsPage(
    tester,
    gateway: gateway,
    capabilities: capabilities ?? windowsCapabilities(),
    size: const Size(1400, 1200),
  );
}

const OllamaInstallStatus _installedStatus = OllamaInstallStatus(
  installed: true,
  exePath: r'C:\Users\me\AppData\Local\Programs\Ollama\ollama.exe',
  version: '0.6.0',
  running: true,
  models: <String>[],
  installerPath: null,
  installerSize: 0,
);

void main() {
  group('X-06 非 Windows 平台隐藏托管 Ollama 入口', () {
    for (final ({String name, PlatformCapabilities capabilities}) entry
        in <({String name, PlatformCapabilities capabilities})>[
          (name: 'macOS', capabilities: macosCapabilities()),
          (name: 'Linux', capabilities: linuxCapabilities()),
        ]) {
      testWidgets('${entry.name} 能力下入口隐藏、无 Ollama 文案且不发任何 Ollama 命令', (
        WidgetTester tester,
      ) async {
        final FakeSettingsGateway gateway = FakeSettingsGateway();
        final SettingsHarness harness = await _pump(
          tester,
          gateway,
          capabilities: entry.capabilities,
        );

        expect(
          find.byKey(const ValueKey<String>('settings-ollama-section')),
          findsNothing,
        );
        expect(find.text('托管 Ollama'), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('capability-managed-ollama')),
          findsNothing,
        );
        expect(find.textContaining('下载并安装 Ollama'), findsNothing);
        expect(find.textContaining('本地模型'), findsNothing);
        // 平台能力仍如实说明本机助手不可用。
        expect(
          find.byKey(const ValueKey<String>('capability-agent-host-disabled')),
          findsOneWidget,
        );
        // 未订阅事件、未发任何 Ollama 命令。
        expect(gateway.ollamaInstallStatusCalls, 0);
        expect(gateway.ollamaListModelsCalls, isEmpty);
        expect(gateway.ollamaInstallSourceIds, isEmpty);
        expect(gateway.ollamaPullCalls, isEmpty);
        expect(gateway.ollamaDeleteCalls, isEmpty);
        expect(gateway.ollamaStartCalls, 0);
        expect(gateway.ollamaStopCalls, 0);
        expect(gateway.ollamaCancelInstallCalls, 0);

        // 即使事件流推送数据，隐藏入口下也不应表现为已安装/进度 UI。
        harness.events.installProgressController.add(<String, Object?>{
          'phase': 'download',
          'downloaded': 1024,
          'total': 2048,
        });
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('ollama-install-progress')),
          findsNothing,
        );
        expect(find.textContaining('下载中'), findsNothing);
      });
    }

    testWidgets('直接误挂载 OllamaSection（managedOllama=false）也不渲染、不发命令', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      final FakeSettingsEvents events = FakeSettingsEvents();
      addTearDown(events.disposeAll);
      await pumpTeaPage(
        tester,
        page: Scaffold(
          body: SingleChildScrollView(
            child: OllamaSection(
              gateway: gateway,
              managedOllama: false,
              dataEpoch: 0,
            ),
          ),
        ),
        overrides: <Override>[settingsEventsProvider.overrideWithValue(events)],
      );
      expect(find.byType(OllamaSection), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('settings-ollama-section')),
        findsNothing,
      );
      expect(gateway.ollamaInstallStatusCalls, 0);
      expect(tester.takeException(), isNull);
    });
  });

  group('Windows 托管 Ollama：安装 / 取消与三流进度', () {
    testWidgets(
      '未安装时展示下载源，安装中呈现 install-progress 与 install-log 事件，取消走 cancel 命令',
      (WidgetTester tester) async {
        final FakeSettingsGateway gateway = FakeSettingsGateway()
          ..ollamaSources = <OllamaDownloadSource>[
            const OllamaDownloadSource(
              id: 'official',
              label: '官方源',
              url: 'https://ollama.example/download',
            ),
            const OllamaDownloadSource(
              id: 'mirror',
              label: '镜像源',
              url: 'https://mirror.example/download',
            ),
          ];
        final Completer<void> pending = Completer<void>();
        gateway.ollamaDownloadCompleter = pending;
        final SettingsHarness harness = await _pump(tester, gateway);

        expect(gateway.ollamaInstallStatusCalls, 1);
        expect(gateway.ollamaListModelsCalls, isEmpty);
        expect(
          find.byKey(const ValueKey<String>('settings-ollama-section')),
          findsOneWidget,
        );
        expect(find.text('托管 Ollama'), findsOneWidget);
        expect(find.text('托管引擎：未检测到 Ollama 本地引擎'), findsOneWidget);
        expect(find.text('官方源'), findsOneWidget);
        expect(find.text('镜像源'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('ollama-source-auto')),
          findsOneWidget,
        );

        // 选择镜像源后开始安装：命令携带所选下载源。
        await tapVisible(
          tester,
          find.byKey(const ValueKey<String>('ollama-source-mirror')),
        );
        await tapVisible(
          tester,
          find.byKey(const ValueKey<String>('ollama-install-button')),
        );
        expect(gateway.ollamaInstallSourceIds, <String>['mirror']);
        expect(
          find.byKey(const ValueKey<String>('ollama-cancel-install-button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('ollama-install-progress')),
          findsOneWidget,
        );

        // ollama://install-progress 事件。
        harness.events.installProgressController.add(<String, Object?>{
          'phase': 'download',
          'downloaded': 5 * 1024 * 1024,
          'total': 10 * 1024 * 1024,
          'speedBps': 1024 * 1024,
          'sourceIdx': 1,
          'sourceId': 'mirror',
        });
        await tester.pumpAndSettle();
        expect(
          find.textContaining(
            '下载中 · 5.0 MiB / 10.0 MiB · 50% · 1.0 MiB/s · 源 mirror',
          ),
          findsOneWidget,
        );

        // ollama://install-log 事件。
        harness.events.installLogController.add(<String, Object?>{
          't': 1,
          'level': 'info',
          'msg': '正在下载安装包',
        });
        harness.events.installLogController.add(<String, Object?>{
          't': 2,
          'level': 'error',
          'msg': '镜像校验失败，准备重试',
        });
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('ollama-install-log')),
            matching: find.text('[info] 正在下载安装包'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('ollama-install-log')),
            matching: find.text('[error] 镜像校验失败，准备重试'),
          ),
          findsOneWidget,
        );

        // 取消安装。
        await tapVisible(
          tester,
          find.byKey(const ValueKey<String>('ollama-cancel-install-button')),
        );
        expect(gateway.ollamaCancelInstallCalls, 1);
        expect(find.textContaining('已请求取消安装下载。'), findsOneWidget);

        // 后端以 CANCELLED 结束安装：提示已取消，不显示安装失败。
        pending.completeError(
          const BridgeFailure(code: 'CANCELLED', message: '用户取消安装'),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('已取消安装。'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('ollama-install-error')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('ollama-cancel-install-button')),
          findsNothing,
        );
        expect(_buttonEnabled(tester, 'ollama-install-button'), isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('安装失败展示错误码；成功后切换到已安装状态与本地模型区', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..ollamaDownloadInstallError = const BridgeFailure(
          code: 'TIMEOUT',
          message: '下载安装包超时',
        );
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ollama-install-button')),
      );
      final Finder error = find.byKey(
        const ValueKey<String>('ollama-install-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('操作超时（TIMEOUT）：下载安装包超时'),
        ),
        findsOneWidget,
      );
      // 失败后仍显示安装入口，可重新尝试。
      expect(_buttonEnabled(tester, 'ollama-install-button'), isTrue);

      gateway.ollamaDownloadInstallError = null;
      gateway.markInstalledOnDownload = true;
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ollama-install-button')),
      );
      expect(find.textContaining('Ollama 安装完成，服务已就绪。'), findsOneWidget);
      // 安装完成后刷新状态并读取本地模型列表。
      expect(gateway.ollamaListModelsCalls, <String>['http://localhost:11434']);
      expect(find.textContaining('托管引擎：已安装'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('ollama-models-card')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('ollama-stop-button')),
        findsOneWidget,
      );
    });
  });

  group('Windows 托管 Ollama：服务与本地模型', () {
    testWidgets('应用自启动的服务可停止/再启动；外部启动的服务不提供停止', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..ollamaInstall = _installedStatus
        ..ollamaRuntime = const OllamaRuntimeStatus(
          ownership: 'appOwned',
          pid: 4321,
        )
        ..ollamaModels = <OllamaLocalModel>[
          const OllamaLocalModel(
            name: 'qwen2.5vl:7b',
            size: 4 * 1024 * 1024 * 1024,
          ),
        ];
      await _pump(tester, gateway);

      expect(find.text('托管引擎：已安装（0.6.0）'), findsOneWidget);
      expect(find.text('服务运行：应用已启动（PID 4321）'), findsOneWidget);
      expect(
        find.text(
          r'可执行文件：C:\Users\me\AppData\Local\Programs\Ollama\ollama.exe',
        ),
        findsOneWidget,
      );
      expect(find.text('qwen2.5vl:7b · 4.0 GiB'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('ollama-start-button')),
        findsNothing,
      );

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ollama-stop-button')),
      );
      expect(gateway.ollamaStopCalls, 1);
      expect(find.textContaining('Ollama 服务已停止（模型已释放）。'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('ollama-start-button')),
        findsOneWidget,
      );

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ollama-start-button')),
      );
      expect(gateway.ollamaStartCalls, 1);
      expect(find.textContaining('Ollama 服务已就绪。'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('ollama-stop-button')),
        findsOneWidget,
      );
    });

    testWidgets('检测到外部 Ollama 服务时只提示，不显示启动/停止按钮', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..ollamaInstall = _installedStatus
        ..ollamaRuntime = const OllamaRuntimeStatus(
          ownership: 'external',
          pid: 777,
        );
      await _pump(tester, gateway);

      expect(
        find.textContaining('服务运行：检测到外部启动的 Ollama 服务（应用不会停止它）'),
        findsOneWidget,
      );
      expect(
        find.textContaining('检测到外部启动的 Ollama 服务：应用不会停止它，也不会重复启动。'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('ollama-stop-button')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('ollama-start-button')),
        findsNothing,
      );
    });

    testWidgets('拉取模型：空名称校验、ollama://pull-progress 进度与失败事件、网关错误码', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..ollamaInstall = _installedStatus
        ..ollamaRuntime = const OllamaRuntimeStatus(
          ownership: 'appOwned',
          pid: 4321,
        )
        ..ollamaModels = <OllamaLocalModel>[
          const OllamaLocalModel(name: 'qwen2.5vl:7b', size: 1024),
        ];
      final SettingsHarness harness = await _pump(tester, gateway);

      // 空名称不调用网关。
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ollama-pull-button')),
      );
      expect(find.text('请先填写要拉取的模型名称。'), findsOneWidget);
      expect(gateway.ollamaPullCalls, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey<String>('ollama-model-input')),
        'llama3.2:3b',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ollama-pull-button')),
      );
      expect(gateway.ollamaPullCalls, hasLength(1));
      expect(gateway.ollamaPullCalls.single.baseUrl, 'http://localhost:11434');
      expect(gateway.ollamaPullCalls.single.model, 'llama3.2:3b');
      expect(
        find.byKey(const ValueKey<String>('ollama-pull-progress-llama3.2:3b')),
        findsOneWidget,
      );
      expect(find.textContaining('llama3.2:3b · 正在请求拉取…'), findsOneWidget);

      // ollama://pull-progress 进度事件。
      harness.events.pullController.add(<String, Object?>{
        'model': 'llama3.2:3b',
        'status': 'pulling',
        'total': 200,
        'completed': 50,
        'done': false,
      });
      await tester.pumpAndSettle();
      expect(
        find.textContaining('llama3.2:3b · pulling · 25%'),
        findsOneWidget,
      );
      expect(find.textContaining('（50 B / 200 B）'), findsOneWidget);

      // 拉取失败事件：错误显示在对应模型下。
      harness.events.pullController.add(<String, Object?>{
        'model': 'llama3.2:3b',
        'status': 'error',
        'error': '拉取失败：磁盘空间不足',
      });
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(
              find.byKey(
                const ValueKey<String>('ollama-pull-error-llama3.2:3b'),
              ),
            )
            .data,
        '拉取失败：磁盘空间不足',
      );

      // 网关直接返回错误码：按 TeaAppError.code 文案展示在模型进度卡。
      gateway.ollamaPullError = const BridgeFailure(
        code: 'INVALID_ARG',
        message: '模型名非法',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('ollama-model-input')),
        'bad model',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ollama-pull-button')),
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('ollama-pull-error-bad model')),
            )
            .data,
        '参数无效（INVALID_ARG）：模型名非法',
      );
    });

    testWidgets('删除模型需要两次点击确认，第一次不调用网关', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..ollamaInstall = _installedStatus
        ..ollamaRuntime = const OllamaRuntimeStatus(
          ownership: 'appOwned',
          pid: 4321,
        )
        ..ollamaModels = <OllamaLocalModel>[
          const OllamaLocalModel(name: 'qwen2.5vl:7b', size: 1024),
        ];
      await _pump(tester, gateway);

      final Finder deleteButton = find.byKey(
        const ValueKey<String>('ollama-delete-model-qwen2.5vl:7b'),
      );
      await tapVisible(tester, deleteButton);
      expect(gateway.ollamaDeleteCalls, isEmpty);
      expect(tester.widget<TeaButton>(deleteButton).label, '确认删除模型');

      await tapVisible(tester, deleteButton);
      expect(gateway.ollamaDeleteCalls, hasLength(1));
      expect(
        gateway.ollamaDeleteCalls.single.baseUrl,
        'http://localhost:11434',
      );
      expect(gateway.ollamaDeleteCalls.single.model, 'qwen2.5vl:7b');
      expect(find.textContaining('已删除模型 qwen2.5vl:7b。'), findsOneWidget);
      expect(find.text('尚未拉取本地模型。'), findsOneWidget);
    });

    testWidgets('读取 Ollama 状态失败显示错误码，可重试恢复；刷新按钮重新读取状态', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..ollamaInstallStatusError = const BridgeFailure(
          code: 'UNSUPPORTED',
          message: '仅 Windows x64 提供托管 Ollama',
        );
      await _pump(tester, gateway);

      final Finder error = find.byKey(
        const ValueKey<String>('ollama-load-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining(
            '当前平台不支持（UNSUPPORTED）：仅 Windows x64 提供托管 Ollama',
          ),
        ),
        findsOneWidget,
      );

      gateway.ollamaInstallStatusError = null;
      await tapVisible(
        tester,
        find.descendant(of: error, matching: find.text('重试')),
      );
      expect(
        find.byKey(const ValueKey<String>('ollama-load-error')),
        findsNothing,
      );
      expect(find.text('托管引擎：未检测到 Ollama 本地引擎'), findsOneWidget);

      final int before = gateway.ollamaInstallStatusCalls;
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ollama-refresh-button')),
      );
      expect(gateway.ollamaInstallStatusCalls, before + 1);
    });
  });
}
