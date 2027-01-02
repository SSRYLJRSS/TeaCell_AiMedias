import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/app/pages/settings_page.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_button.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_switch.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_models.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_widgets.dart';

import 'settings_test_support.dart';

TeaButton _button(WidgetTester tester, String key) =>
    tester.widget<TeaButton>(find.byKey(ValueKey<String>(key)));

bool _buttonEnabled(WidgetTester tester, String key) =>
    _button(tester, key).onPressed != null;

McpPairing _pairing({
  String connectionId = 'c1',
  String label = '测试客户端',
  bool revoked = false,
}) {
  return McpPairing(
    connectionId: connectionId,
    label: label,
    principalId: 'mcp_client_1',
    capabilities: const <String>['assets.search', 'operations.get'],
    createdAt: 1000,
    updatedAt: 1000,
    revokedAt: revoked ? 3000 : null,
    lastUsedAt: null,
    revoked: revoked,
  );
}

/// 装满数据以压测布局（长文本、多个分区卡片在同一页面）。
FakeSettingsGateway _populatedGateway() {
  return FakeSettingsGateway()
    ..connections = <AiConnection>[
      aiConnection(id: 'c1', name: '我的在线模型服务（用于超级搜索与打标）', model: 'gpt-4o-mini'),
    ]
    ..bindings = const AiUsageBindings(superSearch: 'c1', tagging: 'c1')
    ..agentProxy = 'http://127.0.0.1:7890'
    ..facets = <TagFacet>[
      tagFacet(
        key: 'style',
        displayName: '风格',
        description: '用来描述画面风格，例如日系、写实、胶片、水彩等，用于给 AI 提供分类语义。',
      ),
      tagFacet(
        key: 'mood',
        displayName: '氛围',
        description: '描述画面的情绪基调，例如安静、热烈、怀旧。',
        selectionMode: 'multiple',
        maxItems: 3,
        isSystem: false,
      ),
    ]
    ..governance = <TagGovernanceRow>[
      const TagGovernanceRow(
        facetKey: 'style',
        tagCount: 12,
        activeTagCount: 10,
        deprecatedTagCount: 2,
        linkedAssetCount: 34,
        aliasCount: 3,
        pendingAiItemCount: 1,
      ),
    ]
    ..mcp = mcpStatus(
      enabled: true,
      running: true,
      publishable: testMcpPublishable,
      connections: <McpPairing>[
        _pairing(),
        _pairing(connectionId: 'c2', label: '历史客户端', revoked: true),
      ],
    )
    ..ollamaSources = <OllamaDownloadSource>[
      const OllamaDownloadSource(
        id: 'official',
        label: '官方源',
        url: 'https://ollama.example/download',
      ),
    ];
}

void main() {
  group('SettingsPage 委托与七区渲染', () {
    testWidgets('保留页头返回与标题；七区 + 平台能力 + 关于全部挂载在 SettingsView 中', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = _populatedGateway();
      final SettingsHarness harness = await pumpSettingsPage(
        tester,
        gateway: gateway,
        capabilities: windowsCapabilities(),
        size: const Size(1400, 1000),
      );

      // 页头（SettingsPage 自身壳）保持原有类名/构造行为。
      expect(
        find.byKey(const ValueKey<String>('settings-back-button')),
        findsOneWidget,
      );
      expect(find.text('设置'), findsOneWidget);
      expect(find.byType(SettingsPage), findsOneWidget);

      // 七大分区。
      for (final String key in <String>[
        'settings-migration-section',
        'settings-ai-section',
        'settings-ollama-section',
        'settings-tags-section',
        'settings-mcp-section',
        'settings-backup-section',
      ]) {
        expect(find.byKey(ValueKey<String>(key)), findsOneWidget, reason: key);
      }
      // 外观区没有 section key，但分段控件在页内。
      expect(
        find.byKey(const ValueKey<String>('settings-theme-light')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('settings-theme-dark')),
        findsOneWidget,
      );
      expect(find.text('外观'), findsOneWidget);
      expect(find.text('总仓迁移'), findsOneWidget);
      expect(find.text('AI 连接与代理'), findsOneWidget);
      expect(find.text('Ollama 托管'), findsOneWidget);
      expect(find.text('标签治理'), findsOneWidget);
      expect(find.text('MCP 配对'), findsOneWidget);
      expect(find.text('备份与重置'), findsOneWidget);

      // 末尾平台能力与关于。
      expect(
        find.byKey(const ValueKey<String>('settings-capabilities-section')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('settings-about-section')),
        findsOneWidget,
      );

      // 外观分段回调透传 ThemeMode。
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('settings-theme-dark')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('settings-theme-light')),
      );
      expect(harness.themeModes, <ThemeMode>[ThemeMode.dark, ThemeMode.light]);

      // 返回按钮回调。
      await tester.tap(
        find.byKey(const ValueKey<String>('settings-back-button')),
      );
      await tester.pumpAndSettle();
      expect(harness.backCalls, 1);
    });

    testWidgets('深色主题下页面正常渲染（语义 Token 驱动）', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = _populatedGateway();
      await pumpSettingsPage(
        tester,
        gateway: gateway,
        capabilities: windowsCapabilities(),
        themeMode: ThemeMode.dark,
        size: const Size(1280, 800),
      );
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey<String>('settings-migration-section')),
        findsOneWidget,
      );
      final BuildContext context = tester.element(
        find.byKey(const ValueKey<String>('settings-back-button')),
      );
      expect(Theme.of(context).brightness, Brightness.dark);
    });

    testWidgets(
      '平台能力区域按 PlatformCapabilities 显示三端差异（macOS/Linux 隐藏托管 Ollama）',
      (WidgetTester tester) async {
        // Windows x64：托管 Ollama 与 Agent Host 可用。
        final FakeSettingsGateway win = FakeSettingsGateway();
        await pumpSettingsPage(
          tester,
          gateway: win,
          capabilities: windowsCapabilities(),
        );
        expect(
          find.byKey(const ValueKey<String>('capability-managed-ollama')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('capability-agent-host-enabled')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('capability-agent-host-disabled')),
          findsNothing,
        );
        expect(find.text('当前平台不可用'), findsNothing);
        expect(find.text('Windows'), findsOneWidget);
        expect(find.text('Ctrl'), findsOneWidget);
        expect(find.text('H.264 / MP4'), findsOneWidget);
        expect(win.ollamaInstallStatusCalls, 1);

        // macOS：无托管 Ollama、Agent Host 禁用、meta 修饰键。
        final FakeSettingsGateway mac = FakeSettingsGateway();
        await pumpSettingsPage(
          tester,
          gateway: mac,
          capabilities: macosCapabilities(),
        );
        expect(
          find.byKey(const ValueKey<String>('capability-managed-ollama')),
          findsNothing,
        );
        expect(find.text('托管 Ollama'), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('capability-agent-host-disabled')),
          findsOneWidget,
        );
        expect(find.textContaining('当前平台不可用'), findsOneWidget);
        expect(find.text('macOS'), findsOneWidget);
        expect(find.text('⌘'), findsOneWidget);
        expect(mac.ollamaInstallStatusCalls, 0);

        // Linux：无托管 Ollama、Agent Host 禁用、VP8/WebM 首选代理。
        final FakeSettingsGateway linux = FakeSettingsGateway();
        await pumpSettingsPage(
          tester,
          gateway: linux,
          capabilities: linuxCapabilities(),
        );
        expect(
          find.byKey(const ValueKey<String>('capability-managed-ollama')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('capability-agent-host-disabled')),
          findsOneWidget,
        );
        expect(find.text('Linux'), findsOneWidget);
        expect(find.text('Ctrl'), findsOneWidget);
        expect(find.text('VP8 / WebM'), findsOneWidget);
        expect(linux.ollamaInstallStatusCalls, 0);
      },
    );
  });

  group('I-51 维护门（页面级）', () {
    testWidgets('维护激活时显示原因横幅、禁用所有写入口，读取内容照常可用；后端释放后才解锁', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = _populatedGateway()
        ..maintenanceStatus = const LibraryMaintenanceStatus(
          active: true,
          reason: '正在复制总仓文件（run_1）',
          migration: null,
        );
      await pumpSettingsPage(
        tester,
        gateway: gateway,
        capabilities: windowsCapabilities(),
        size: const Size(1400, 1200),
      );

      final Finder banner = find.byKey(
        const ValueKey<String>('maintenance-active-banner'),
      );
      expect(banner, findsOneWidget);
      expect(
        find.descendant(
          of: banner,
          matching: find.textContaining('总仓维护进行中：正在复制总仓文件（run_1）'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: banner, matching: find.textContaining('维护期间只挡写入')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: banner,
          matching: find.textContaining('浏览、搜索与读取照常可用'),
        ),
        findsOneWidget,
      );
      // 界面绝不根据本地状态自行解除：横幅明说只由后端释放。
      expect(
        find.descendant(of: banner, matching: find.textContaining('界面不会自行解除')),
        findsOneWidget,
      );

      // 读取内容照常加载：任务影响、连接、标签、MCP 状态都可见。
      expect(
        find.byKey(const ValueKey<String>('migration-impact-card')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('ai-connection-c1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('tag-facet-style')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('mcp-bridge-state-text')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey<String>('ai-load-error')), findsNothing);

      // 挡写不挡读：目录选择是只读的原生选择器，仍可用；真正写入的
      // “检查目标 / 开始迁移”被维护门禁用。选中目标后“检查目标”仍禁用，
      // 证明锁定来自维护门而不是“没选目录”。
      expect(_buttonEnabled(tester, 'migration-pick-button'), isTrue);
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-pick-button')),
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('migration-target-value')),
            )
            .data,
        r'E:\new-library',
      );
      expect(_buttonEnabled(tester, 'migration-preflight-button'), isFalse);
      expect(_buttonEnabled(tester, 'migration-start-button'), isFalse);
      expect(_buttonEnabled(tester, 'ai-add-button'), isFalse);
      expect(_buttonEnabled(tester, 'ai-edit-c1'), isFalse);
      expect(_buttonEnabled(tester, 'ai-delete-c1'), isFalse);
      expect(_buttonEnabled(tester, 'tag-facet-edit-style'), isFalse);
      expect(
        tester
            .widget<TeaSwitch>(
              find.byKey(const ValueKey<String>('mcp-enabled-switch')),
            )
            .onChanged,
        isNull,
      );
      expect(_buttonEnabled(tester, 'mcp-create-button'), isFalse);
      expect(_buttonEnabled(tester, 'backup-button'), isFalse);
      expect(_buttonEnabled(tester, 'restore-pick-button'), isFalse);
      expect(_buttonEnabled(tester, 'reset-run-button'), isFalse);
      // 读取/测试操作仍可用。
      expect(_buttonEnabled(tester, 'ai-test-c1'), isTrue);
      expect(_buttonEnabled(tester, 'tags-scan-duplicates-button'), isTrue);
      expect(_buttonEnabled(tester, 'open-data-dir-button'), isTrue);

      // 后端仍报告维护中：点击“重新检查维护状态”不会解锁。
      await tapVisible(
        tester,
        find.descendant(of: banner, matching: find.text('重新检查维护状态')),
      );
      expect(
        find.byKey(const ValueKey<String>('maintenance-active-banner')),
        findsOneWidget,
      );
      expect(_buttonEnabled(tester, 'migration-preflight-button'), isFalse);

      // 后端释放维护门后，刷新才解除锁定。
      gateway.maintenanceStatus = const LibraryMaintenanceStatus(
        active: false,
        reason: null,
        migration: null,
      );
      await tapVisible(
        tester,
        find.descendant(
          of: find.byKey(const ValueKey<String>('maintenance-active-banner')),
          matching: find.text('重新检查维护状态'),
        ),
      );
      expect(
        find.byKey(const ValueKey<String>('maintenance-active-banner')),
        findsNothing,
      );
      expect(_buttonEnabled(tester, 'migration-pick-button'), isTrue);
      // 目标目录已在维护期间选好；门释放后“检查目标”立即可用。
      expect(_buttonEnabled(tester, 'migration-preflight-button'), isTrue);
      expect(_buttonEnabled(tester, 'ai-add-button'), isTrue);
      expect(_buttonEnabled(tester, 'backup-button'), isTrue);
      expect(_buttonEnabled(tester, 'reset-run-button'), isFalse); // 仍未选分类
    });

    testWidgets('维护状态读取失败时保守锁定写操作并可重试；读取失败不假装可写', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = _populatedGateway()
        ..maintenanceStatusError = const BridgeFailure(
          code: 'INTERNAL',
          message: '维护状态读取失败',
        );
      await pumpSettingsPage(
        tester,
        gateway: gateway,
        capabilities: windowsCapabilities(),
        size: const Size(1400, 1200),
      );

      final Finder error = find.byKey(
        const ValueKey<String>('maintenance-error-banner'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('维护状态读取失败（INTERNAL）'),
        ),
        findsOneWidget,
      );
      // 状态未知 => 保守锁定写操作。
      expect(
        find.byKey(const ValueKey<String>('maintenance-active-banner')),
        findsNothing,
      );
      // 选择目录是读取类操作仍可用；预检（写入门禁）在目标选好后仍被锁。
      expect(_buttonEnabled(tester, 'migration-pick-button'), isTrue);
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-pick-button')),
      );
      expect(_buttonEnabled(tester, 'migration-preflight-button'), isFalse);
      expect(_buttonEnabled(tester, 'ai-add-button'), isFalse);
      expect(_buttonEnabled(tester, 'ai-edit-c1'), isFalse);
      expect(_buttonEnabled(tester, 'backup-button'), isFalse);
      // 其他读取区域照常可用。
      expect(
        find.byKey(const ValueKey<String>('ai-connection-c1')),
        findsOneWidget,
      );

      // 修正读取后点重试解除锁定。
      gateway.maintenanceStatusError = null;
      gateway.maintenanceStatus = const LibraryMaintenanceStatus(
        active: false,
        reason: null,
        migration: null,
      );
      await tapVisible(
        tester,
        find.descendant(of: error, matching: find.text('重新检查维护状态')),
      );
      expect(
        find.byKey(const ValueKey<String>('maintenance-error-banner')),
        findsNothing,
      );
      expect(_buttonEnabled(tester, 'migration-pick-button'), isTrue);
      expect(_buttonEnabled(tester, 'migration-preflight-button'), isTrue);
      expect(_buttonEnabled(tester, 'ai-add-button'), isTrue);
    });

    testWidgets('已读到的维护态在后续读取失败时保持锁定，不因读取失败而误解锁', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = _populatedGateway()
        ..maintenanceStatus = const LibraryMaintenanceStatus(
          active: true,
          reason: '迁移进行中',
          migration: null,
        );
      await pumpSettingsPage(
        tester,
        gateway: gateway,
        capabilities: windowsCapabilities(),
        size: const Size(1400, 1200),
      );
      expect(_buttonEnabled(tester, 'ai-add-button'), isFalse);
      expect(_buttonEnabled(tester, 'backup-button'), isFalse);
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-pick-button')),
      );
      expect(_buttonEnabled(tester, 'migration-preflight-button'), isFalse);

      // 后续刷新失败：维持上一次已知的“维护中”，并显示错误横幅。
      gateway.maintenanceStatusError = const BridgeFailure(
        code: 'TIMEOUT',
        message: '读取维护状态超时',
      );
      await tapVisible(
        tester,
        find.descendant(
          of: find.byKey(const ValueKey<String>('maintenance-active-banner')),
          matching: find.text('重新检查维护状态'),
        ),
      );
      expect(
        find.byKey(const ValueKey<String>('maintenance-error-banner')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('maintenance-active-banner')),
        findsOneWidget,
      );
      expect(_buttonEnabled(tester, 'migration-preflight-button'), isFalse);
      expect(_buttonEnabled(tester, 'ai-add-button'), isFalse);
    });

    testWidgets('维护门不从迁移阶段推断：active=false 时即使有 switched 迁移也不自行加锁', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = _populatedGateway()
        ..maintenanceStatus = LibraryMaintenanceStatus(
          active: false,
          reason: null,
          migration: completedReport(phase: 'switched'),
        );
      await pumpSettingsPage(
        tester,
        gateway: gateway,
        capabilities: windowsCapabilities(),
        size: const Size(1400, 1200),
      );

      expect(
        find.byKey(const ValueKey<String>('maintenance-active-banner')),
        findsNothing,
      );
      // 后端已释放写门：新增连接等写入可用（迁移向导内部仍只允许收尾）。
      expect(_buttonEnabled(tester, 'ai-add-button'), isTrue);
      expect(_buttonEnabled(tester, 'backup-button'), isTrue);
      expect(
        find.byKey(const ValueKey<String>('migration-resume-button')),
        findsOneWidget,
      );
      expect(_buttonEnabled(tester, 'migration-start-button'), isFalse);
    });
  });

  group('可访问性语义与键盘激活', () {
    testWidgets('外观分段、复选项与选择芯片暴露按钮/选中/勾选语义', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      await pumpSettingsPage(
        tester,
        gateway: gateway,
        capabilities: windowsCapabilities(),
        size: const Size(1400, 1000),
      );

      final Semantics darkChoice = tester.widget<Semantics>(
        find
            .descendant(
              of: find.byKey(const ValueKey<String>('settings-theme-dark')),
              matching: find.byType(Semantics),
            )
            .first,
      );
      expect(darkChoice.properties.button, isTrue);
      expect(darkChoice.properties.label, '深色');
      expect(darkChoice.properties.selected, isFalse);
      expect(darkChoice.properties.onTap, isNotNull);

      final Semantics selectAll = tester.widget<Semantics>(
        find
            .descendant(
              of: find.byKey(const ValueKey<String>('reset-select-all')),
              matching: find.byType(Semantics),
            )
            .first,
      );
      expect(selectAll.properties.checked, isFalse);
      expect(selectAll.properties.enabled, isTrue);
      expect(selectAll.properties.label, '全选（恢复出厂设置）');
      expect(selectAll.properties.onTap, isNotNull);

      final Semantics kindChip = tester.widget<Semantics>(
        find
            .descendant(
              of: find.byKey(const ValueKey<String>('migration-kind-migrate')),
              matching: find.byType(Semantics),
            )
            .first,
      );
      expect(kindChip.properties.button, isTrue);
      expect(kindChip.properties.selected, isTrue);
      expect(kindChip.properties.enabled, isTrue);
      expect(kindChip.properties.label, '让软件迁移总仓');
    });

    testWidgets('迁移类型选择芯片可用键盘聚焦后 Enter 激活', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      await pumpSettingsPage(
        tester,
        gateway: gateway,
        capabilities: windowsCapabilities(),
        size: const Size(1400, 1000),
      );
      final Finder relocateChip = find.byKey(
        const ValueKey<String>('migration-kind-relocate'),
      );
      final BuildContext labelContext = tester.element(
        find.text('我已经搬好了，重新定位'),
      );
      final FocusNode focusNode = Focus.of(labelContext);
      focusNode.requestFocus();
      await tester.pump();
      expect(focusNode.hasFocus, isTrue, reason: '迁移类型芯片应可获得键盘焦点');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      // 激活后选择切换到“重新定位”，说明文案同步变化。
      final SettingsChoiceChip chip = tester.widget<SettingsChoiceChip>(
        relocateChip,
      );
      expect(chip.selected, isTrue);
      expect(find.textContaining('您已经把整个总仓搬到新位置'), findsOneWidget);
    });

    testWidgets('外观主题分段可键盘聚焦并分别用 Enter/空格激活（O-7）', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      final SettingsHarness harness = await pumpSettingsPage(
        tester,
        gateway: gateway,
        capabilities: windowsCapabilities(),
        size: const Size(1400, 1000),
      );

      final BuildContext darkContext = tester.element(
        find.descendant(
          of: find.byKey(const ValueKey<String>('settings-theme-dark')),
          matching: find.text('深色'),
        ),
      );
      final FocusNode darkFocus = Focus.of(darkContext);
      darkFocus.requestFocus();
      await tester.pump();
      expect(darkFocus.hasFocus, isTrue, reason: '深色主题选项应可获得键盘焦点');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(harness.themeModes, contains(ThemeMode.dark));

      final BuildContext lightContext = tester.element(
        find.descendant(
          of: find.byKey(const ValueKey<String>('settings-theme-light')),
          matching: find.text('浅色'),
        ),
      );
      final FocusNode lightFocus = Focus.of(lightContext);
      lightFocus.requestFocus();
      await tester.pump();
      expect(lightFocus.hasFocus, isTrue, reason: '浅色主题选项应可获得键盘焦点');
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(harness.themeModes, contains(ThemeMode.light));
      expect(harness.themeModes, <ThemeMode>[ThemeMode.dark, ThemeMode.light]);
    });
  });

  group('三档窗口尺寸与内容密集布局无 overflow', () {
    for (final Size size in const <Size>[
      Size(960, 640),
      Size(1366, 768),
      Size(1920, 1080),
    ]) {
      testWidgets('${size.width.toInt()}×${size.height.toInt()} 密集设置内容无异常', (
        WidgetTester tester,
      ) async {
        final FakeSettingsGateway gateway = _populatedGateway()
          ..ollamaInstall = const OllamaInstallStatus(
            installed: true,
            exePath: r'C:\Users\me\AppData\Local\Programs\Ollama\ollama.exe',
            version: '0.6.0',
            running: true,
            models: <String>[],
            installerPath: null,
            installerSize: 0,
          )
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
        await pumpSettingsPage(
          tester,
          gateway: gateway,
          capabilities: windowsCapabilities(),
          size: size,
        );
        expect(tester.takeException(), isNull);
        // 滚到底部确认尾部区域也能布局。
        await tester.drag(
          find.byType(SingleChildScrollView).first,
          Offset(0, -size.height * 2.5),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });
}
