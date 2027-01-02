import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_button.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_input.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_switch.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_models.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_widgets.dart';

import 'settings_test_support.dart';

TeaButton _button(WidgetTester tester, String key) =>
    tester.widget<TeaButton>(find.byKey(ValueKey<String>(key)));

bool _buttonEnabled(WidgetTester tester, String key) =>
    _button(tester, key).onPressed != null;

SettingsCheckOption _check(WidgetTester tester, String key) =>
    tester.widget<SettingsCheckOption>(find.byKey(ValueKey<String>(key)));

TeaSwitch _switch(WidgetTester tester) => tester.widget<TeaSwitch>(
  find.byKey(const ValueKey<String>('mcp-enabled-switch')),
);

Future<SettingsHarness> _pump(
  WidgetTester tester,
  FakeSettingsGateway gateway,
) {
  return pumpSettingsPage(
    tester,
    gateway: gateway,
    capabilities: windowsCapabilities(),
    size: const Size(1400, 1200),
  );
}

McpPairing _pairing({
  String connectionId = 'c1',
  String label = '旧客户端',
  List<String> capabilities = const <String>['assets.search', 'operations.get'],
  bool revoked = false,
}) {
  return McpPairing(
    connectionId: connectionId,
    label: label,
    principalId: 'mcp_client_1',
    capabilities: capabilities,
    createdAt: 1000,
    updatedAt: 1000,
    revokedAt: revoked ? 3000 : null,
    lastUsedAt: null,
    revoked: revoked,
  );
}

void main() {
  group('MCP 配对 · 默认关闭与权限范围', () {
    testWidgets('默认关闭且不监听；新建配对默认只勾选查询类能力', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      await _pump(tester, gateway);

      expect(
        find.byKey(const ValueKey<String>('settings-mcp-section')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('mcp-bridge-state-text')),
            )
            .data,
        '未启用：不会创建端点文件，也不会监听管道',
      );
      expect(_switch(tester).value, isFalse);
      expect(_switch(tester).onChanged, isNotNull);
      expect(
        find.textContaining(
          '默认只勾选查询类（assets.search、operations.get）；写入类必须显式勾选。',
        ),
        findsOneWidget,
      );
      expect(_check(tester, 'mcp-capability-assets.search').value, isTrue);
      expect(_check(tester, 'mcp-capability-operations.get').value, isTrue);
      expect(
        _check(tester, 'mcp-capability-assets.trash.submit').value,
        isFalse,
      );
      // 外部工具表永不出现 approve / resume / trash.empty.*。
      expect(find.textContaining('plans.approve'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('mcp-capability-plans.approve')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('mcp-capability-operations.resume')),
        findsNothing,
      );
      expect(find.textContaining('APPROVAL_REQUIRED（本协议没有批准帧）'), findsWidgets);
      expect(gateway.mcpStatusCalls, 1);
    });

    testWidgets(
      '显式勾选 assets.trash.submit 时说明 APPROVAL_REQUIRED、无批准帧、永久删除不可发布',
      (WidgetTester tester) async {
        final FakeSettingsGateway gateway = FakeSettingsGateway();
        await _pump(tester, gateway);

        await tapVisible(
          tester,
          find.byKey(
            const ValueKey<String>('mcp-capability-assets.trash.submit'),
          ),
        );
        expect(
          _check(tester, 'mcp-capability-assets.trash.submit').value,
          isTrue,
        );
        expect(
          find.textContaining(
            '外部调用永远返回 APPROVAL_REQUIRED（本协议没有批准帧），永久删除不在可发布范围。',
          ),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const ValueKey<String>('mcp-pairing-label-input')),
          '外部客户端',
        );
        await tapVisible(
          tester,
          find.byKey(const ValueKey<String>('mcp-create-button')),
        );
        expect(gateway.createMcpCalls, hasLength(1));
        expect(gateway.createMcpCalls.single.capabilities, <String>[
          'assets.search',
          'operations.get',
          'assets.trash.submit',
        ]);
        expect(
          gateway.createMcpCalls.single.capabilities.where(
            (String c) =>
                c == 'plans.approve' ||
                c == 'operations.resume' ||
                c.startsWith('trash.empty.'),
          ),
          isEmpty,
        );
      },
    );

    testWidgets('创建连接要求非空名称；默认查询类仅提交两项并按权威顺序排列', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('mcp-create-button')),
      );
      expect(find.text('请填写连接名称。'), findsOneWidget);
      expect(gateway.createMcpCalls, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey<String>('mcp-pairing-label-input')),
        'Claude Desktop',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('mcp-create-button')),
      );
      expect(gateway.createMcpCalls, hasLength(1));
      expect(gateway.createMcpCalls.single.label, 'Claude Desktop');
      expect(gateway.createMcpCalls.single.capabilities, <String>[
        'assets.search',
        'operations.get',
      ]);
      expect(
        find.textContaining('已创建连接「Claude Desktop」，connectionId：conn_1。'),
        findsOneWidget,
      );
      expect(find.textContaining('不要把令牌写进配置或分享'), findsNothing);
      expect(find.textContaining('令牌由桥接进程从端点文件读取，不要写进配置或分享'), findsOneWidget);
      final Finder pairing = find.byKey(
        const ValueKey<String>('mcp-pairing-conn_1'),
      );
      expect(pairing, findsOneWidget);
      expect(
        find.descendant(
          of: pairing,
          matching: find.text('connectionId：conn_1'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('启用/关闭切换调用 setMcpBridgeEnabled 并刷新状态', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('mcp-enabled-switch')),
      );
      expect(gateway.setMcpEnabledCalls, 1);
      expect(gateway.lastMcpEnabledArg, isTrue);
      expect(_switch(tester).value, isTrue);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('mcp-bridge-state-text')),
            )
            .data,
        '已启用，正在监听',
      );
      expect(
        find.textContaining('已启用本机 MCP 接入：宿主会创建端点文件并开始监听管道。'),
        findsOneWidget,
      );
      expect(find.textContaining('实例 inst-1'), findsOneWidget);
      expect(
        find.textContaining(r'端点文件：C:\data\mcp\endpoint.json'),
        findsOneWidget,
      );

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('mcp-enabled-switch')),
      );
      expect(gateway.setMcpEnabledCalls, 2);
      expect(gateway.lastMcpEnabledArg, isFalse);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('mcp-bridge-state-text')),
            )
            .data,
        '未启用：不会创建端点文件，也不会监听管道',
      );
      expect(
        find.textContaining('已关闭本机 MCP 接入：端点文件已删除，所有外部会话已断开。'),
        findsOneWidget,
      );
    });

    testWidgets('状态里的 lastError 如实展示；已启用未监听给出提示', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..mcp = mcpStatus(
          enabled: true,
          running: false,
          publishable: testMcpPublishable,
          lastError: '管道监听失败：地址被占用',
        );
      await _pump(tester, gateway);

      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('mcp-bridge-state-text')),
            )
            .data,
        '已启用，但当前没有在监听（重启应用后重试）',
      );
      expect(
        find.byKey(const ValueKey<String>('mcp-last-error')),
        findsOneWidget,
      );
      expect(find.text('管道监听失败：地址被占用'), findsOneWidget);
    });
  });

  group('MCP 配对 · 不支持平台与维护门', () {
    testWidgets('platformSupported=false 时展示不支持横幅并禁用全部控件', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..mcp = mcpStatus(
          platformSupported: false,
          publishable: testMcpPublishable,
          connections: <McpPairing>[_pairing()],
        );
      await _pump(tester, gateway);

      final Finder banner = find.byKey(
        const ValueKey<String>('mcp-unsupported-banner'),
      );
      expect(banner, findsOneWidget);
      expect(
        find.descendant(of: banner, matching: find.text('当前平台不支持本机外部接入')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: banner,
          matching: find.textContaining('本机外部接入（MCP）目前只在 Windows x64 提供（命名管道）'),
        ),
        findsOneWidget,
      );
      expect(_switch(tester).onChanged, isNull);
      expect(
        tester
            .widget<TeaInput>(
              find.byKey(const ValueKey<String>('mcp-pairing-label-input')),
            )
            .enabled,
        isFalse,
      );
      expect(_check(tester, 'mcp-capability-assets.search').enabled, isFalse);
      expect(_buttonEnabled(tester, 'mcp-create-button'), isFalse);
      expect(_buttonEnabled(tester, 'mcp-edit-c1'), isFalse);
      expect(_buttonEnabled(tester, 'mcp-revoke-c1'), isFalse);
      expect(gateway.setMcpEnabledCalls, 0);
    });

    testWidgets('读取状态返回 UNSUPPORTED 视为不支持平台，而不是错误可重试', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..mcpStatusError = const BridgeFailure(
          code: 'UNSUPPORTED',
          message: '本平台没有命名管道',
        );
      await _pump(tester, gateway);

      expect(
        find.byKey(const ValueKey<String>('mcp-unsupported-banner')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('mcp-load-error')),
        findsNothing,
      );
      expect(_switch(tester).onChanged, isNull);
      expect(_buttonEnabled(tester, 'mcp-create-button'), isFalse);
    });

    testWidgets('I-51 维护中禁用开关/创建/编辑/撤销，状态与连接列表仍可读取', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..maintenanceStatus = const LibraryMaintenanceStatus(
          active: true,
          reason: '总仓迁移中',
          migration: null,
        )
        ..mcp = mcpStatus(
          enabled: true,
          running: true,
          publishable: testMcpPublishable,
          connections: <McpPairing>[_pairing()],
        );
      await _pump(tester, gateway);

      expect(
        find.byKey(const ValueKey<String>('mcp-pairing-c1')),
        findsOneWidget,
      );
      expect(_switch(tester).onChanged, isNull);
      expect(
        tester
            .widget<TeaInput>(
              find.byKey(const ValueKey<String>('mcp-pairing-label-input')),
            )
            .enabled,
        isFalse,
      );
      expect(_check(tester, 'mcp-capability-assets.search').enabled, isFalse);
      expect(_buttonEnabled(tester, 'mcp-create-button'), isFalse);
      expect(_buttonEnabled(tester, 'mcp-edit-c1'), isFalse);
      expect(_buttonEnabled(tester, 'mcp-revoke-c1'), isFalse);
      expect(
        find.textContaining('总仓维护中：启用/关闭、创建/修改/撤销配对等写操作已暂停；状态查看仍可用。'),
        findsOneWidget,
      );
      expect(gateway.mcpStatusCalls, 1);
      expect(gateway.setMcpEnabledCalls, 0);
      expect(gateway.createMcpCalls, isEmpty);
      expect(gateway.revokeMcpCalls, isEmpty);
    });

    testWidgets('切换失败返回 MAINTENANCE_ACTIVE 时显示错误码并刷新维护状态', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..setMcpEnabledError = const BridgeFailure(
          code: 'MAINTENANCE_ACTIVE',
          message: '维护期间禁止切换 MCP',
        );
      await _pump(tester, gateway);
      final int before = gateway.maintenanceStatusCalls;

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('mcp-enabled-switch')),
      );
      final Finder error = find.byKey(
        const ValueKey<String>('mcp-action-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining(
            '总仓维护中（MAINTENANCE_ACTIVE）：维护期间禁止切换 MCP',
          ),
        ),
        findsOneWidget,
      );
      expect(gateway.maintenanceStatusCalls, greaterThan(before));
      expect(_switch(tester).value, isFalse);
    });
  });

  group('MCP 配对 · 编辑与撤销（I-33 / I-35）', () {
    testWidgets('I-35 编辑名称与权限：保存后调用 updateMcpPairing，名称立即同步', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..mcp = mcpStatus(
          enabled: true,
          running: true,
          publishable: testMcpPublishable,
          connections: <McpPairing>[_pairing()],
        );
      await _pump(tester, gateway);

      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('mcp-pairing-label-c1')),
            )
            .data,
        '旧客户端',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('mcp-edit-c1')),
      );
      expect(find.text('编辑配对连接'), findsOneWidget);
      expect(find.textContaining('修改名称后外部计划的发起方显示会立即同步为新名字'), findsOneWidget);

      // 空名称校验。
      await tester.enterText(
        find.byKey(const ValueKey<String>('mcp-edit-label-input')),
        '   ',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('mcp-edit-save-button')),
      );
      expect(find.text('请填写连接名称。'), findsOneWidget);
      expect(gateway.updateMcpCalls, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey<String>('mcp-edit-label-input')),
        '新客户端',
      );
      expect(_check(tester, 'mcp-edit-capability-assets.search').value, isTrue);
      expect(
        _check(tester, 'mcp-edit-capability-operations.get').value,
        isTrue,
      );
      expect(
        _check(tester, 'mcp-edit-capability-assets.trash.submit').value,
        isFalse,
      );
      await tapVisible(
        tester,
        find.byKey(
          const ValueKey<String>('mcp-edit-capability-assets.trash.submit'),
        ),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('mcp-edit-save-button')),
      );
      expect(gateway.updateMcpCalls, hasLength(1));
      expect(gateway.updateMcpCalls.single.connectionId, 'c1');
      expect(gateway.updateMcpCalls.single.label, '新客户端');
      expect(gateway.updateMcpCalls.single.capabilities, <String>[
        'assets.search',
        'operations.get',
        'assets.trash.submit',
      ]);
      expect(find.textContaining('已保存「新客户端」的名称与权限范围。'), findsOneWidget);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('mcp-pairing-label-c1')),
            )
            .data,
        '新客户端',
      );
    });

    testWidgets('I-33 撤销需二次确认；撤销立即生效 PAIRING_REVOKED，已入队任务不回滚不重放，重新启用需新建配对', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..mcp = mcpStatus(
          enabled: true,
          running: true,
          publishable: testMcpPublishable,
          connections: <McpPairing>[
            _pairing(
              capabilities: const <String>[
                'assets.search',
                'operations.get',
                'assets.trash.submit',
              ],
            ),
          ],
        );
      await _pump(tester, gateway);

      // 含 trash submit 的连接也展示无批准帧说明。
      expect(
        find.textContaining(
          '含 assets.trash.submit：外部调用永远返回 APPROVAL_REQUIRED（本协议没有批准帧）',
        ),
        findsOneWidget,
      );

      // 第一次点击打开撤销确认对话框；取消不调用。
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('mcp-revoke-c1')),
      );
      expect(find.text('撤销本机接入连接'), findsOneWidget);
      expect(
        find.textContaining('撤销「旧客户端」立即生效（PAIRING_REVOKED）'),
        findsOneWidget,
      );
      expect(find.textContaining('已经进入队列的写任务不会因此回滚或重放'), findsOneWidget);
      expect(find.textContaining('重新启用需要新建配对'), findsOneWidget);
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('mcp-revoke-cancel-button')),
      );
      expect(gateway.revokeMcpCalls, isEmpty);
      expect(find.byKey(const ValueKey<String>('mcp-edit-c1')), findsOneWidget);

      // 再次撤销并确认。
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('mcp-revoke-c1')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('mcp-revoke-confirm-button')),
      );
      expect(gateway.revokeMcpCalls, <String>['c1']);
      final Finder notice = find.byKey(const ValueKey<String>('mcp-notice'));
      expect(notice, findsOneWidget);
      expect(
        find.descendant(
          of: notice,
          matching: find.textContaining('已撤销连接「旧客户端」。撤销立即生效（PAIRING_REVOKED）'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: notice,
          matching: find.textContaining('已进入队列的任务不会回滚也不重放。重新启用需要新建配对。'),
        ),
        findsOneWidget,
      );

      // 已撤销的连接只剩历史查看：显示“已撤销”，没有编辑/撤销按钮。
      final Finder pairing = find.byKey(
        const ValueKey<String>('mcp-pairing-c1'),
      );
      expect(pairing, findsOneWidget);
      expect(
        find.descendant(of: pairing, matching: find.text('已撤销')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: pairing,
          matching: find.textContaining('该连接已撤销（PAIRING_REVOKED）：不能再握手'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: pairing,
          matching: find.textContaining('已入队任务不回滚不重放；重新启用需新建配对'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey<String>('mcp-edit-c1')), findsNothing);
      expect(find.byKey(const ValueKey<String>('mcp-revoke-c1')), findsNothing);
      // 已撤销连接不提供“重连/恢复”按钮，重新启用只能新建配对。
      expect(find.textContaining('重新连接'), findsNothing);
      expect(find.textContaining('恢复连接'), findsNothing);
    });

    testWidgets('撤销失败返回 PAIRING_REVOKED 时显示错误码，连接保持有效', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..mcp = mcpStatus(
          enabled: true,
          running: true,
          publishable: testMcpPublishable,
          connections: <McpPairing>[_pairing()],
        )
        ..revokeMcpError = const BridgeFailure(
          code: 'PAIRING_REVOKED',
          message: '该配对已被撤销',
        );
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('mcp-revoke-c1')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('mcp-revoke-confirm-button')),
      );
      final Finder error = find.byKey(
        const ValueKey<String>('mcp-action-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('配对已撤销（PAIRING_REVOKED）：该配对已被撤销'),
        ),
        findsOneWidget,
      );
      expect(gateway.revokeMcpCalls, <String>['c1']);
      // 失败时不把本地状态伪造成已撤销。
      expect(
        find.byKey(const ValueKey<String>('mcp-revoke-c1')),
        findsOneWidget,
      );
    });

    testWidgets('读取状态失败（非 UNSUPPORTED）显示错误码并可重试恢复', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..mcpStatusError = const BridgeFailure(
          code: 'INTERNAL',
          message: '桥接状态读取失败',
        );
      await _pump(tester, gateway);

      final Finder error = find.byKey(const ValueKey<String>('mcp-load-error'));
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('桥接状态读取失败（INTERNAL）'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('mcp-unsupported-banner')),
        findsNothing,
      );

      gateway.mcpStatusError = null;
      await tapVisible(
        tester,
        find.descendant(of: error, matching: find.text('重试')),
      );
      expect(
        find.byKey(const ValueKey<String>('mcp-load-error')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('mcp-bridge-state-text')),
        findsOneWidget,
      );
    });
  });
}
