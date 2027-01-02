import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_button.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_input.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_models.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_widgets.dart';

import 'settings_test_support.dart';

TeaButton _button(WidgetTester tester, String key) =>
    tester.widget<TeaButton>(find.byKey(ValueKey<String>(key)));

bool _buttonEnabled(WidgetTester tester, String key) =>
    _button(tester, key).onPressed != null;

SettingsChoiceChip _chip(WidgetTester tester, String key) =>
    tester.widget<SettingsChoiceChip>(find.byKey(ValueKey<String>(key)));

Future<SettingsHarness> _pump(
  WidgetTester tester,
  FakeSettingsGateway gateway, {
  bool macos = false,
}) {
  return pumpSettingsPage(
    tester,
    gateway: gateway,
    capabilities: macos ? macosCapabilities() : windowsCapabilities(),
    size: const Size(1400, 1200),
  );
}

void main() {
  group('R-50 超级搜索用途绑定语义', () {
    testWidgets('无绑定只自动选择已启用且可用的在线连接，不回退本机或旧默认', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..connections = <AiConnection>[
          aiConnection(
            id: 'local1',
            name: '本机模型',
            deployment: 'local',
            protocol: 'openai_chat',
            baseUrl: 'http://localhost:11434/v1',
            model: 'qwen2.5vl:7b',
            hasKey: false,
            credentialStatus: 'missing',
          ),
          aiConnection(id: 'cloud_off', name: '停用在线', enabled: false),
          aiConnection(
            id: 'cloud_missing',
            name: '缺密钥在线',
            hasKey: false,
            credentialStatus: 'missing',
          ),
          aiConnection(id: 'cloud_ok', name: '可用在线', model: 'gpt-4o-mini'),
        ];
      await _pump(tester, gateway);

      final Finder resolution = find.byKey(
        const ValueKey<String>('super-search-resolution'),
      );
      expect(resolution, findsOneWidget);
      expect(
        find.descendant(
          of: resolution,
          matching: find.text('当前超级搜索服务：可用在线 · gpt-4o-mini（在线）'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: resolution,
          matching: find.textContaining('来源：自动选择在线连接（不回退旧默认档案或本机模型）'),
        ),
        findsOneWidget,
      );
      // 自动选择不会选中本机或停用/缺密钥的在线连接。
      expect(find.textContaining('当前超级搜索服务：本机模型'), findsNothing);
      expect(
        find.byKey(
          const ValueKey<String>('super-search-resolution-unavailable'),
        ),
        findsNothing,
      );
    });

    testWidgets('没有可用在线连接时失败关闭提示，绝不静默用本机模型兜底', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..connections = <AiConnection>[
          aiConnection(
            id: 'local1',
            name: '本机模型',
            deployment: 'local',
            baseUrl: 'http://localhost:11434/v1',
            model: 'qwen2.5vl:7b',
            hasKey: false,
            credentialStatus: 'missing',
          ),
          aiConnection(
            id: 'cloud_missing',
            name: '缺密钥在线',
            hasKey: false,
            credentialStatus: 'missing',
          ),
        ];
      await _pump(tester, gateway);

      final Finder unavailable = find.byKey(
        const ValueKey<String>('super-search-resolution-unavailable'),
      );
      expect(unavailable, findsOneWidget);
      expect(
        find.descendant(
          of: unavailable,
          matching: find.textContaining('没有可用的在线连接'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: unavailable,
          matching: find.textContaining('未显式绑定时只自动选择已启用且可用的在线连接，不回退旧默认档案或本机模型'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('super-search-resolution')),
        findsNothing,
      );
      // 提示里明确说明不回退本机，但 UI 绝不显示本机为当前服务。
      expect(find.textContaining('当前超级搜索服务：本机模型'), findsNothing);
    });

    testWidgets('显式绑定失效失败关闭：即使有其他可用在线连接也不静默切换', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..connections = <AiConnection>[
          aiConnection(id: 'cloud_ok', name: '可用在线'),
        ]
        ..bindings = const AiUsageBindings(superSearch: 'deleted_conn');
      await _pump(tester, gateway);

      final Finder unavailable = find.byKey(
        const ValueKey<String>('super-search-resolution-unavailable'),
      );
      expect(unavailable, findsOneWidget);
      expect(
        find.descendant(
          of: unavailable,
          matching: find.textContaining('显式绑定的服务不存在'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: unavailable,
          matching: find.textContaining(
            '显式绑定的服务已失效，超级搜索已失败关闭：不会静默切换其他服务或回退本机模型',
          ),
        ),
        findsOneWidget,
      );
      // 可用在线连接仍在列表中，但不会被当成当前超级搜索服务。
      expect(
        find.byKey(const ValueKey<String>('ai-connection-cloud_ok')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('super-search-resolution')),
        findsNothing,
      );
      // 失效绑定不选中任何现有连接，也不落到“自动选择”。
      expect(_chip(tester, 'binding-super_search-auto').selected, isFalse);
      expect(
        _chip(tester, 'binding-super_search-conn-cloud_ok').selected,
        isFalse,
      );
    });

    testWidgets('显式绑定到已停用连接同样失败关闭并给出原因', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..connections = <AiConnection>[
          aiConnection(id: 'c_off', name: '停用服务', enabled: false),
        ]
        ..bindings = const AiUsageBindings(superSearch: 'c_off');
      await _pump(tester, gateway);

      final Finder unavailable = find.byKey(
        const ValueKey<String>('super-search-resolution-unavailable'),
      );
      expect(unavailable, findsOneWidget);
      expect(
        find.descendant(
          of: unavailable,
          matching: find.textContaining('显式绑定的服务「停用服务」不可用'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: unavailable, matching: find.textContaining('失败关闭')),
        findsOneWidget,
      );
    });
  });

  group('AI 连接与用途绑定（设置交互）', () {
    testWidgets('用途绑定芯片调用 setAiUsageBinding，并随绑定结果刷新超级搜索来源', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..connections = <AiConnection>[
          aiConnection(id: 'c1', name: '在线服务', model: 'gpt-4o-mini'),
          aiConnection(
            id: 'c2',
            name: '本机服务',
            deployment: 'local',
            baseUrl: 'http://localhost:11434/v1',
            model: 'qwen2.5vl:7b',
            hasKey: false,
            credentialStatus: 'missing',
          ),
        ];
      await _pump(tester, gateway);

      expect(_chip(tester, 'binding-super_search-auto').selected, isTrue);
      expect(_chip(tester, 'binding-super_search-auto').label, '自动选择可用在线连接');
      expect(_chip(tester, 'binding-tagging-auto').label, '未绑定');
      expect(_chip(tester, 'binding-super_search-conn-c1').selected, isFalse);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('binding-super_search-conn-c1')),
      );
      expect(gateway.bindingCalls, <({String usage, String? connectionId})>[
        (usage: 'super_search', connectionId: 'c1'),
      ]);
      expect(_chip(tester, 'binding-super_search-conn-c1').selected, isTrue);
      expect(_chip(tester, 'binding-super_search-auto').selected, isFalse);
      final Finder resolution = find.byKey(
        const ValueKey<String>('super-search-resolution'),
      );
      expect(
        find.descendant(
          of: resolution,
          matching: find.text('当前超级搜索服务：在线服务 · gpt-4o-mini（在线）'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: resolution,
          matching: find.textContaining('来源：显式绑定'),
        ),
        findsOneWidget,
      );

      // 打标用途独立绑定，不影响超级搜索。
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('binding-tagging-conn-c2')),
      );
      expect(gateway.bindingCalls.last, (usage: 'tagging', connectionId: 'c2'));
      expect(_chip(tester, 'binding-tagging-conn-c2').selected, isTrue);
      expect(_chip(tester, 'binding-super_search-conn-c1').selected, isTrue);
      expect(
        find.textContaining('未绑定或所选服务失效时，打标不会回退旧默认档案或本机模型'),
        findsOneWidget,
      );

      // 解除超级搜索绑定回到自动在线选择。
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('binding-super_search-auto')),
      );
      expect(gateway.bindingCalls.last, (
        usage: 'super_search',
        connectionId: null,
      ));
      expect(_chip(tester, 'binding-super_search-auto').selected, isTrue);
      expect(find.textContaining('来源：自动选择在线连接（不回退旧默认档案或本机模型）'), findsOneWidget);
    });

    testWidgets('绑定到不可用连接返回错误码时如实展示并刷新维护状态', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..connections = <AiConnection>[
          aiConnection(id: 'c1', name: '在线服务'),
          aiConnection(
            id: 'c_missing',
            name: '缺密钥在线',
            hasKey: false,
            credentialStatus: 'missing',
          ),
        ]
        ..setAiUsageBindingError = const BridgeFailure(
          code: 'CONFLICT',
          message: '连接未启用或缺少密钥',
        );
      await _pump(tester, gateway);
      final int before = gateway.maintenanceStatusCalls;

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('binding-super_search-conn-c1')),
      );
      final Finder error = find.byKey(
        const ValueKey<String>('ai-action-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('操作冲突（CONFLICT）：连接未启用或缺少密钥'),
        ),
        findsOneWidget,
      );
      expect(gateway.maintenanceStatusCalls, before);
      expect(_chip(tester, 'binding-super_search-auto').selected, isTrue);
    });

    testWidgets('连接配置显示凭据状态而不回显明文；不可用凭据给出原因', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..connections = <AiConnection>[
          aiConnection(
            id: 'c_ok',
            name: '已配置服务',
            credentialMessage: '密钥已保存到系统凭据',
          ),
          aiConnection(
            id: 'c_bad',
            name: '不可用服务',
            hasKey: true,
            credentialStatus: 'unavailable',
            credentialMessage: '系统凭据读取失败，请重新填写密钥',
          ),
          aiConnection(
            id: 'c_none',
            name: '未配置服务',
            hasKey: false,
            credentialStatus: 'missing',
          ),
        ];
      await _pump(tester, gateway);

      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('ai-credential-c_ok')),
            )
            .data,
        '密钥状态：密钥已配置',
      );
      expect(find.text('密钥已保存到系统凭据'), findsOneWidget);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('ai-credential-c_bad')),
            )
            .data,
        '密钥状态：密钥不可用',
      );
      expect(find.text('系统凭据读取失败，请重新填写密钥'), findsOneWidget);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('ai-credential-c_none')),
            )
            .data,
        '密钥状态：未配置密钥',
      );
      expect(find.text('已停用（不可用于新绑定）'), findsNothing);
    });

    testWidgets('编辑连接：密钥输入框遮蔽，留空保存不传 apiKey（保留原密钥）', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..connections = <AiConnection>[
          aiConnection(
            id: 'c1',
            name: '在线服务',
            baseUrl: 'https://api.example.com/v1',
            model: 'gpt-4o-mini',
          ),
        ];
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-edit-c1')),
      );
      expect(find.text('编辑 AI 连接'), findsOneWidget);
      expect(find.textContaining('已保存的密钥不会回显；留空密钥保留原有密钥'), findsOneWidget);

      final Finder keyField = find.descendant(
        of: find.byKey(const ValueKey<String>('ai-api-key-input')),
        matching: find.byType(TextField),
      );
      expect(keyField, findsOneWidget);
      expect(tester.widget<TextField>(keyField).obscureText, isTrue);
      expect(tester.widget<TextField>(keyField).controller?.text, isEmpty);
      expect(find.textContaining('已保存的密钥不会回显').evaluate().isNotEmpty, isTrue);

      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-name-input')),
        '改名在线',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-editor-save')),
      );

      expect(gateway.savedDrafts, hasLength(1));
      final AiConnectionDraft draft = gateway.savedDrafts.single;
      expect(draft.id, 'c1');
      expect(draft.name, '改名在线');
      expect(draft.baseUrl, 'https://api.example.com/v1');
      expect(draft.model, 'gpt-4o-mini');
      expect(draft.deployment, 'cloud');
      expect(draft.protocol, 'openai_chat');
      // 留空密钥：apiKey 为 null，后端据此保留系统凭据中的原有密钥。
      expect(draft.apiKey, isNull);
      expect(find.textContaining('已保存连接「改名在线」。留空密钥时保留原有密钥。'), findsOneWidget);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('ai-connection-name-c1')),
            )
            .data,
        '改名在线',
      );
    });

    testWidgets('新增连接：校验必填、选择格式与部署、保存后不回显密钥', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      await _pump(tester, gateway);
      expect(find.textContaining('尚未配置 AI 连接'), findsOneWidget);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-add-button')),
      );
      expect(find.text('新增 AI 连接'), findsOneWidget);

      // 必填校验：空名称/地址不提交。
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-editor-save')),
      );
      expect(find.text('服务名称与服务地址为必填项。'), findsOneWidget);
      expect(gateway.savedDrafts, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-name-input')),
        '新在线服务',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-base-url-input')),
        'https://api.new.example/v1',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-api-key-input')),
        'sk-test-secret',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-model-input')),
        'gpt-4o',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-protocol-anthropic')),
      );

      // 本机服务不接收密钥输入（禁用密钥输入框）。
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-deployment-local')),
      );
      expect(
        tester
            .widget<TeaInput>(
              find.byKey(const ValueKey<String>('ai-api-key-input')),
            )
            .enabled,
        isFalse,
      );
      // 改回在线服务后密钥框恢复可用。
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-deployment-cloud')),
      );
      expect(
        tester
            .widget<TeaInput>(
              find.byKey(const ValueKey<String>('ai-api-key-input')),
            )
            .enabled,
        isTrue,
      );

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-advanced-toggle')),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-max-concurrency-input')),
        '4',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-rpm-input')),
        '60',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-rph-input')),
        '1000',
      );

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-editor-save')),
      );
      expect(gateway.savedDrafts, hasLength(1));
      final AiConnectionDraft draft = gateway.savedDrafts.single;
      expect(draft.id, startsWith('conn_'));
      expect(draft.name, '新在线服务');
      expect(draft.protocol, 'anthropic_messages');
      expect(draft.deployment, 'cloud');
      expect(draft.baseUrl, 'https://api.new.example/v1');
      expect(draft.model, 'gpt-4o');
      expect(draft.apiKey, 'sk-test-secret');
      expect(draft.maxConcurrency, 4);
      expect(draft.requestsPerMinute, 60);
      expect(draft.requestsPerHour, 1000);

      // 保存后界面显示连接卡片与凭据状态，但绝不回显明文密钥。
      final Finder cardName = find.byKey(
        ValueKey<String>('ai-connection-name-${draft.id}'),
      );
      expect(cardName, findsOneWidget);
      expect(tester.widget<Text>(cardName).data, '新在线服务');
      expect(find.text('密钥状态：密钥已配置'), findsOneWidget);
      expect(find.textContaining('sk-test-secret'), findsNothing);
      expect(find.textContaining('密钥只保存在系统凭据中，不会回显'), findsOneWidget);
    });

    testWidgets('O-4/R-49 限流输入拒绝负数与非整数；留空或 0 一律视为不限', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-add-button')),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-name-input')),
        '限流测试连接',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-base-url-input')),
        'https://api.limit.example/v1',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-advanced-toggle')),
      );
      expect(
        find.byKey(const ValueKey<String>('ai-limits-hint')),
        findsOneWidget,
      );
      expect(find.textContaining('留空或 0 表示不限'), findsWidgets);
      expect(
        find.textContaining('限流（R-49）：最大并发、每分钟与每小时请求数留空或 0 表示不限，不能为负数或小数。'),
        findsOneWidget,
      );

      // 负数：逐字段拒绝，不保存草稿。
      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-max-concurrency-input')),
        '-1',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-editor-save')),
      );
      expect(find.textContaining('最大并发不能为负数（留空或 0 表示不限）'), findsOneWidget);
      expect(gateway.savedDrafts, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-max-concurrency-input')),
        '4',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-rpm-input')),
        '-5',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-editor-save')),
      );
      expect(find.textContaining('每分钟请求数不能为负数（留空或 0 表示不限）'), findsOneWidget);
      expect(gateway.savedDrafts, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-rpm-input')),
        '60',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-rph-input')),
        '-2',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-editor-save')),
      );
      expect(find.textContaining('每小时请求数不能为负数（留空或 0 表示不限）'), findsOneWidget);
      expect(gateway.savedDrafts, isEmpty);

      // 非整数同样拒绝。
      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-rph-input')),
        '1.5',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-editor-save')),
      );
      expect(find.textContaining('每小时请求数必须是非负整数'), findsOneWidget);
      expect(gateway.savedDrafts, isEmpty);

      // 留空或 0 = 不限（草稿字段为 null）；正值按原值提交。
      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-max-concurrency-input')),
        '0',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-rpm-input')),
        '',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('ai-rph-input')),
        '0',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-editor-save')),
      );
      expect(gateway.savedDrafts, hasLength(1));
      final AiConnectionDraft draft = gateway.savedDrafts.single;
      expect(draft.maxConcurrency, isNull);
      expect(draft.requestsPerMinute, isNull);
      expect(draft.requestsPerHour, isNull);
      expect(
        find.byKey(const ValueKey<String>('ai-editor-save')),
        findsNothing,
      );
    });

    testWidgets('删除连接需确认；取消不调用，确认后调用并给出通知；失败展示错误码', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..connections = <AiConnection>[
          aiConnection(id: 'c1', name: '在线服务'),
          aiConnection(id: 'c2', name: '保留服务'),
        ];
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-delete-c1')),
      );
      expect(find.text('删除 AI 连接'), findsOneWidget);
      expect(find.textContaining('绑定该连接的用途若未重新绑定将失效，并按失败关闭处理'), findsOneWidget);
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-delete-cancel-button')),
      );
      expect(gateway.deleteAiConnectionCalls, isEmpty);
      expect(
        find.byKey(const ValueKey<String>('ai-connection-c1')),
        findsOneWidget,
      );

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-delete-c1')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-delete-confirm-button')),
      );
      expect(gateway.deleteAiConnectionCalls, <String>['c1']);
      expect(find.textContaining('已删除连接「在线服务」。'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('ai-connection-c1')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('ai-connection-c2')),
        findsOneWidget,
      );

      // 失败分支：删除失败时不假装成功。
      gateway.deleteAiConnectionError = const BridgeFailure(
        code: 'MAINTENANCE_ACTIVE',
        message: '总仓维护中不能删除连接',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-delete-c2')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-delete-confirm-button')),
      );
      final Finder error = find.byKey(
        const ValueKey<String>('ai-action-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining(
            '总仓维护中（MAINTENANCE_ACTIVE）：总仓维护中不能删除连接',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('ai-connection-c2')),
        findsOneWidget,
      );
      expect(find.textContaining('已删除连接「保留服务」'), findsNothing);
    });

    testWidgets('测试连接显示结果摘要；失败结果如实显示', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..connections = <AiConnection>[aiConnection(id: 'c1', name: '在线服务')];
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-test-c1')),
      );
      expect(gateway.testCalls, <String>['c1']);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('ai-test-result-c1')),
            )
            .data,
        '连接成功 · HTTP 200 · 42ms · 可用',
      );

      gateway.testAiConnectionResult = const AiConnectionTestResult(
        ok: false,
        statusCode: 401,
        latencyMs: 18,
        protocol: 'openai_chat',
        model: 'gpt-4o-mini',
        message: '密钥无效',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-test-c1')),
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('ai-test-result-c1')),
            )
            .data,
        '连接失败 · HTTP 401 · 18ms · 密钥无效',
      );
      expect(gateway.testCalls, <String>['c1', 'c1']);
    });

    testWidgets('助手模型代理：回填已有值、保存与清空均调用 setAgentModelProxy', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..agentProxy = 'http://127.0.0.1:7890';
      await _pump(tester, gateway);

      final TeaInput input = tester.widget<TeaInput>(
        find.byKey(const ValueKey<String>('agent-proxy-input')),
      );
      expect(input.controller?.text, 'http://127.0.0.1:7890');

      await tester.enterText(
        find.byKey(const ValueKey<String>('agent-proxy-input')),
        'http://127.0.0.1:8080',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('agent-proxy-save-button')),
      );
      expect(gateway.setProxyCalls, <String>['http://127.0.0.1:8080']);
      expect(find.textContaining('已保存助手模型代理。'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('agent-proxy-input')),
        '   ',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('agent-proxy-save-button')),
      );
      expect(gateway.setProxyCalls.last, '');
      expect(find.textContaining('已清空代理，助手将直连模型服务。'), findsOneWidget);
    });

    testWidgets('非 Windows 能力下助手绑定与代理给出不生效说明', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      await _pump(tester, gateway, macos: true);

      expect(
        find.textContaining('当前平台或安装包不包含 Agent 运行资源，本机助手的绑定设置不会生效。'),
        findsOneWidget,
      );
      expect(
        find.textContaining('当前平台或安装包不包含 Agent 运行资源，代理设置不会生效。'),
        findsOneWidget,
      );
    });

    testWidgets('读取 AI 设置失败时显示错误码并可重试', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..listAiConnectionsError = const BridgeFailure(
          code: 'UNSUPPORTED',
          message: '设置域桥接不可用',
        );
      await _pump(tester, gateway);

      final Finder error = find.byKey(const ValueKey<String>('ai-load-error'));
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('当前平台不支持（UNSUPPORTED）：设置域桥接不可用'),
        ),
        findsOneWidget,
      );

      // 清掉错误后点重试恢复。
      gateway.listAiConnectionsError = null;
      gateway.connections = <AiConnection>[
        aiConnection(id: 'c9', name: '恢复服务'),
      ];
      await tapVisible(
        tester,
        find.descendant(of: error, matching: find.text('重试')),
      );
      expect(find.byKey(const ValueKey<String>('ai-load-error')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('ai-connection-c9')),
        findsOneWidget,
      );
    });
  });

  group('I-51 维护门（AI 区）', () {
    testWidgets('维护门锁定写操作（新增/编辑/删除/绑定/代理），读取与连接测试仍可用', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..maintenanceStatus = const LibraryMaintenanceStatus(
          active: true,
          reason: '总仓迁移进行中',
          migration: null,
        )
        ..connections = <AiConnection>[aiConnection(id: 'c1', name: '在线服务')];
      await _pump(tester, gateway);

      expect(find.byKey(const ValueKey<String>('ai-load-error')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('ai-connection-c1')),
        findsOneWidget,
      );
      expect(_buttonEnabled(tester, 'ai-add-button'), isFalse);
      expect(_buttonEnabled(tester, 'ai-edit-c1'), isFalse);
      expect(_buttonEnabled(tester, 'ai-delete-c1'), isFalse);
      expect(_buttonEnabled(tester, 'ai-test-c1'), isTrue);
      expect(_buttonEnabled(tester, 'agent-proxy-save-button'), isFalse);
      expect(_chip(tester, 'binding-super_search-auto').enabled, isFalse);
      expect(_chip(tester, 'binding-super_search-conn-c1').enabled, isFalse);
      expect(find.textContaining('总仓维护中：新增、编辑、删除连接与修改用途绑定已暂停'), findsOneWidget);

      // 读取类操作——测试连接仍然可用。
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('ai-test-c1')),
      );
      expect(gateway.testCalls, <String>['c1']);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('ai-test-result-c1')),
            )
            .data,
        '连接成功 · HTTP 200 · 42ms · 可用',
      );
      expect(gateway.savedDrafts, isEmpty);
      expect(gateway.bindingCalls, isEmpty);
    });

    testWidgets('维护门拒绝绑定写入时显示 MAINTENANCE_ACTIVE 并刷新维护状态', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..connections = <AiConnection>[aiConnection(id: 'c1', name: '在线服务')]
        ..setAiUsageBindingError = const BridgeFailure(
          code: 'MAINTENANCE_ACTIVE',
          message: '维护期间禁止写入',
        );
      await _pump(tester, gateway);
      final int before = gateway.maintenanceStatusCalls;

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('binding-super_search-conn-c1')),
      );
      final Finder error = find.byKey(
        const ValueKey<String>('ai-action-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('总仓维护中（MAINTENANCE_ACTIVE）：维护期间禁止写入'),
        ),
        findsOneWidget,
      );
      expect(gateway.maintenanceStatusCalls, greaterThan(before));
    });
  });
}
