import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/assistant/assistant_page.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';

import '../../../helpers/fake_bridge_client.dart';
import '../../../helpers/pump_tea_app.dart';
import 'assistant_test_support.dart';

Future<TeaAppHarness> _pumpAssistant(
  WidgetTester tester, {
  required FakeAssistantGateway gateway,
  FakeBridgeClient? bridge,
  Size size = TeaTestViewport.standard,
  ThemeMode mode = ThemeMode.light,
  AssistantRightPanelBuilder? panel,
}) {
  return pumpTeaPage(
    tester,
    page: AssistantPage(rightPanelBuilder: panel),
    bridge: bridge,
    size: size,
    themeMode: mode,
    overrides: [
      assistantGatewayProvider.overrideWithValue(gateway),
      assistantRetryDelayProvider.overrideWithValue(Duration.zero),
    ],
  );
}

FakeAssistantGateway _gatewayWithConversation({String ref = 'c1', String title = '导出方案'}) {
  final FakeAssistantGateway gateway = FakeAssistantGateway();
  gateway.conversations.add(summaryOf(ref, title: title));
  gateway.views[ref] = viewOf(ref, title: title);
  return gateway;
}

String _allText(WidgetTester tester) {
  final Iterable<RichText> rich = tester.widgetList<RichText>(
    find.byType(RichText),
  );
  return rich.map((RichText item) => item.text.toPlainText()).join('\n');
}

Future<void> _emitFrame(
  WidgetTester tester,
  TeaAppHarness harness,
  String frame,
) async {
  harness.bridge.emitEvent(EventChannels.agentHostEvent, frame);
  await tester.pumpAndSettle();
}

TeaButton _button(WidgetTester tester, String key) {
  return tester.widget<TeaButton>(find.byKey(Key(key)));
}

void main() {
  group('三栏根壳与空态', () {
    testWidgets('默认渲染左/中/右三栏与空态，右栏空态在无 builder 时显示', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      await _pumpAssistant(tester, gateway: gateway);
      expect(find.byKey(const Key('assistant-shell')), findsOneWidget);
      expect(find.byKey(const Key('assistant-sidebar')), findsOneWidget);
      expect(find.byKey(const Key('assistant-chat-header')), findsOneWidget);
      expect(find.byKey(const Key('assistant-right-panel')), findsOneWidget);
      expect(find.byKey(const Key('assistant-right-panel-empty')), findsOneWidget);
      expect(find.byKey(const Key('assistant-chat-title')), findsOneWidget);
      expect(find.text('对话'), findsOneWidget);
      expect(find.byKey(const Key('assistant-empty')), findsOneWidget);
      expect(find.byKey(const Key('assistant-empty-new')), findsOneWidget);
      expect(find.byKey(const Key('assistant-sidebar-empty')), findsOneWidget);
      expect(find.byKey(const Key('assistant-unsupported')), findsNothing);
      expect(find.byKey(const Key('assistant-composer-input')), findsNothing);
      expect(gateway.callsOf('listConversations').length, 1);
      expect(gateway.callsOf('agentHostStart').length, 1);
      expect(gateway.callsOf('openAgentConversation'), isEmpty);
      expect(gateway.lastCallOf('agentHostStart')!.args['recoverStrandedHost'], isFalse);
    });

    testWidgets('自定义右栏 builder 收到共享 slot 上下文（会话与待审计划）', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.conversations.add(summaryOf('c1', title: '导出方案'));
      gateway.views['c1'] = viewOf('c1', title: '导出方案');
      gateway.works['c1'] = ConversationWork(
        plans: <PlanPreview>[planOf('p1')],
        operations: <OperationSnapshot>[],
      );
      await _pumpAssistant(
        tester,
        gateway: gateway,
        panel: (
          BuildContext context,
          AssistantRightPanelSlotContext slot,
        ) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('slot-has:${slot.hasConversation}'),
            Text('slot-ref:${slot.conversationRef ?? 'none'}'),
            Text('slot-pending:${slot.pendingPlans.length}'),
            Text('slot-linked-plans:${slot.linkedPlanIds.join(',')}'),
            Text('slot-title:${slot.activeConversation?.title ?? ''}'),
          ],
        ),
      );
      expect(find.text('slot-has:true'), findsOneWidget);
      expect(find.text('slot-ref:c1'), findsOneWidget);
      expect(find.text('slot-pending:1'), findsOneWidget);
      expect(find.text('slot-linked-plans:p1'), findsOneWidget);
      expect(find.text('slot-title:导出方案'), findsOneWidget);
      expect(find.byKey(const Key('assistant-right-panel-empty')), findsNothing);
    });
  });

  group('会话恢复与新建', () {
    testWidgets('启动后自动选中并恢复最近未归档会话（resume + standard）', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = _gatewayWithConversation();
      await _pumpAssistant(tester, gateway: gateway);
      expect(find.byKey(const Key('assistant-empty')), findsNothing);
      expect(find.text('导出方案'), findsWidgets);
      expect(
        find.byKey(const Key('assistant-conversation-c1')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('assistant-conversation-title-c1')),
            )
            .data,
        '导出方案',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-chat-title'))).data,
        '导出方案',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-chat-subtitle'))).data,
        '就绪',
      );
      expect(find.byKey(const Key('assistant-composer-input')), findsOneWidget);
      expect(find.byKey(const Key('assistant-chat-empty')), findsOneWidget);
      final AssistantCall open = gateway.lastCallOf('openAgentConversation')!;
      expect(open.args['conversationRef'], 'c1');
      expect(open.args['mode'], 'resume');
      expect(open.args['permission'], 'standard');
      expect(
        gateway
            .callsOf('getConversation')
            .where((AssistantCall c) => c.args['conversationRef'] == 'c1')
            .length,
        greaterThanOrEqualTo(2),
      );
    });

    testWidgets('空态点新建对话：create → select → open(new) 并出现输入区', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      await _pumpAssistant(tester, gateway: gateway);
      await tester.tap(find.byKey(const Key('assistant-empty-new')));
      await tester.pumpAndSettle();
      expect(
        gateway.callsOf('createConversation').single.args['title'],
        '新对话',
      );
      final AssistantCall open = gateway.lastCallOf('openAgentConversation')!;
      expect(open.args['conversationRef'], 'conv-created-1');
      expect(open.args['mode'], 'new');
      expect(open.args['permission'], 'standard');
      expect(find.byKey(const Key('assistant-empty')), findsNothing);
      expect(
        find.byKey(const Key('assistant-conversation-conv-created-1')),
        findsOneWidget,
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-chat-title'))).data,
        '新对话',
      );
      expect(find.byKey(const Key('assistant-composer-input')), findsOneWidget);
      expect(find.byKey(const Key('assistant-sidebar-empty')), findsNothing);
    });

    testWidgets('左栏新建对话按钮走同一流程并监听 open 失败横幅', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      await _pumpAssistant(tester, gateway: gateway);
      gateway.failNext(
        'openAgentConversation',
        const BridgeFailure(code: 'AGENT_SERVICE_UNBOUND', message: '未绑定'),
      );
      await tester.tap(find.byKey(const Key('assistant-new-conversation')));
      await tester.pumpAndSettle();
      expect(gateway.callsOf('createConversation').length, 1);
      expect(gateway.callsOf('openAgentConversation').length, 1);
      expect(
        find.byKey(const Key('assistant-conversation-conv-created-1')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('assistant-composer-error')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-composer-error'))).data,
        contains('设置 → AI 服务'),
      );
    });
  });

  group('左栏操作', () {
    testWidgets('重命名更新标题与工具提示，置顶后进入 pinned 组', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = _gatewayWithConversation(
        title: '整理素材',
      );
      gateway.conversations.add(
        summaryOf('c2', title: '打标任务', updatedAtUnixSeconds: 90),
      );
      await _pumpAssistant(tester, gateway: gateway);
      await tester.tap(find.byTooltip('重命名 整理素材'));
      await tester.pumpAndSettle();
      expect(find.text('重命名对话'), findsOneWidget);
      final Finder dialogField = find.descendant(
        of: find.byType(TeaDialog),
        matching: find.byType(TextField),
      );
      expect(dialogField, findsOneWidget);
      await tester.enterText(dialogField, '新标题');
      await tester.pump();
      await tester.tap(find.byKey(const Key('assistant-rename-save')));
      await tester.pumpAndSettle();
      expect(
        gateway.callsOf('renameConversation').single.args,
        <String, Object?>{'conversationRef': 'c1', 'title': '新标题'},
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('assistant-conversation-title-c1')),
            )
            .data,
        '新标题',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-chat-title'))).data,
        '新标题',
      );

      await tester.tap(find.byTooltip('置顶 新标题'));
      await tester.pumpAndSettle();
      expect(
        gateway.callsOf('setConversationPinned').single.args,
        <String, Object?>{'conversationRef': 'c1', 'pinned': true},
      );
      expect(find.byKey(const Key('assistant-group-pinned')), findsOneWidget);
      expect(find.byTooltip('取消置顶 新标题'), findsOneWidget);
    });

    testWidgets('归档当前会话清空活动并关闭 Host 表项；显示已归档后展开可见', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = _gatewayWithConversation();
      gateway.conversations.add(
        summaryOf('c2', title: '打标任务', updatedAtUnixSeconds: 90),
      );
      await _pumpAssistant(tester, gateway: gateway);
      await tester.tap(find.byTooltip('归档 导出方案'));
      await tester.pumpAndSettle();
      expect(
        gateway.callsOf('setConversationArchived').single.args,
        <String, Object?>{'conversationRef': 'c1', 'archived': true},
      );
      expect(gateway.callsOf('closeAgentConversation').length, 1);
      expect(find.byKey(const Key('assistant-empty')), findsOneWidget);
      expect(find.byKey(const Key('assistant-composer-input')), findsNothing);
      expect(find.byKey(const Key('assistant-conversation-c1')), findsNothing);
      expect(find.byKey(const Key('assistant-chat-title')), findsOneWidget);

      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      expect(
        gateway.lastCallOf('listConversations')!.args['includeArchived'],
        isTrue,
      );
      expect(
        find.byKey(const Key('assistant-group-archived-toggle')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('assistant-conversation-c1')), findsNothing);
      await tester.tap(find.byKey(const Key('assistant-group-archived-toggle')));
      await tester.pump();
      expect(find.byKey(const Key('assistant-conversation-c1')), findsOneWidget);
      expect(find.text('已归档'), findsOneWidget);
      expect(find.byTooltip('恢复 导出方案'), findsOneWidget);
    });

    testWidgets('搜索 300ms 防抖后按 query 刷新列表', (WidgetTester tester) async {
      final FakeAssistantGateway gateway = _gatewayWithConversation();
      gateway.conversations.add(
        summaryOf('c2', title: '打标任务', updatedAtUnixSeconds: 90),
      );
      await _pumpAssistant(tester, gateway: gateway);
      await tester.enterText(
        find.byKey(const Key('assistant-conversation-search')),
        '导出',
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      final AssistantCall list = gateway.lastCallOf('listConversations')!;
      expect(list.args['query'], '导出');
      expect(list.args['includeArchived'], isFalse);
      expect(list.args['offset'], 0);
      expect(find.byKey(const Key('assistant-conversation-c1')), findsOneWidget);
      expect(find.byKey(const Key('assistant-conversation-c2')), findsNothing);
    });

    testWidgets('第一页 50 条时显示加载更多，点击按 offset=50 拉取并去重', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.conversations.addAll(<ConversationSummary>[
        for (int i = 0; i < 50; i++)
          summaryOf(
            'c-${i.toString().padLeft(2, '0')}',
            title: '对话 $i',
            updatedAtUnixSeconds: 100,
          ),
      ]);
      await _pumpAssistant(tester, gateway: gateway);
      expect(find.byKey(const Key('assistant-conversation-load-more')), findsOneWidget);
      gateway.listHandler = ({
        required bool includeArchived,
        required String? query,
        required int limit,
        required int offset,
      }) async {
        if (offset != 50) return const <ConversationSummary>[];
        return <ConversationSummary>[
          summaryOf('c-00', title: '对话 0', updatedAtUnixSeconds: 100),
          summaryOf('c-extra', title: '追加对话', updatedAtUnixSeconds: 999),
        ];
      };
      await tester.tap(
        find.byKey(const Key('assistant-conversation-load-more')),
      );
      await tester.pumpAndSettle();
      final AssistantCall list = gateway.lastCallOf('listConversations')!;
      expect(list.args['offset'], 50);
      expect(list.args['limit'], 50);
      expect(find.byKey(const Key('assistant-conversation-c-extra')), findsOneWidget);
      expect(find.byKey(const Key('assistant-conversation-c-00')), findsOneWidget);
      expect(
        find.byKey(const Key('assistant-conversation-load-more')),
        findsNothing,
      );
    });

    testWidgets('删除冲突显示固定中文且保留行；再次确认删除移除会话', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = _gatewayWithConversation(
        title: '待删对话',
      );
      await _pumpAssistant(tester, gateway: gateway);
      gateway.failNext(
        'deleteConversation',
        const BridgeFailure(code: 'RESOURCE_CONFLICT', message: '仍有任务'),
      );
      await tester.tap(find.byTooltip('删除 待删对话'));
      await tester.pumpAndSettle();
      expect(find.text('删除对话'), findsOneWidget);
      await tester.tap(find.byKey(const Key('assistant-delete-confirm')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assistant-sidebar-error')), findsOneWidget);
      expect(
        tester.widget<Text>(
          find.descendant(
            of: find.byKey(const Key('assistant-sidebar-error')),
            matching: find.byType(Text),
          ),
        ).data,
        agentDeleteConflictMessage,
      );
      expect(find.byKey(const Key('assistant-conversation-c1')), findsOneWidget);
      expect(find.byKey(const Key('assistant-composer-input')), findsOneWidget);

      await tester.tap(find.byTooltip('删除 待删对话'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('assistant-delete-confirm')));
      await tester.pumpAndSettle();
      expect(gateway.callsOf('deleteConversation').length, 2);
      expect(find.byKey(const Key('assistant-conversation-c1')), findsNothing);
      expect(find.byKey(const Key('assistant-empty')), findsOneWidget);
      expect(find.byKey(const Key('assistant-composer-input')), findsNothing);
      expect(find.byKey(const Key('assistant-sidebar-empty')), findsOneWidget);
    });
  });

  group('输入区与流式回答', () {
    testWidgets('草稿 600ms 自动保存；发送清空并保存空草稿、写活动时间；delta/settled 流式更新', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = _gatewayWithConversation();
      final TeaAppHarness harness = await _pumpAssistant(tester, gateway: gateway);
      await tester.enterText(
        find.byKey(const Key('assistant-composer-input')),
        '帮我整理 10 张图',
      );
      await tester.pump(const Duration(milliseconds: 650));
      expect(
        gateway.callsOf('saveConversationDraft').last.args,
        <String, Object?>{
          'conversationRef': 'c1',
          'kind': 'assistant',
          'payload': <String, Object?>{'text': '帮我整理 10 张图'},
        },
      );
      await tester.tap(find.byKey(const Key('assistant-composer-send')));
      await tester.pumpAndSettle();
      expect(
        gateway.callsOf('sendAgentMessage').single.args,
        <String, Object?>{'conversationRef': 'c1', 'text': '帮我整理 10 张图'},
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('assistant-composer-input')))
            .controller!
            .text,
        isEmpty,
      );
      expect(
        gateway.callsOf('saveConversationDraft').last.args['payload'],
        <String, Object?>{'text': ''},
      );
      expect(gateway.callsOf('touchConversationActivity').length, 1);
      expect(find.text('帮我整理 10 张图'), findsOneWidget);
      expect(find.text('正在回答…'), findsOneWidget);
      expect(find.byKey(const Key('assistant-composer-stop')), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-chat-subtitle'))).data,
        '正在回答',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-composer-hint'))).data,
        '回答进行中，请先停止或等待完成。',
      );
      expect(_button(tester, 'assistant-composer-send').onPressed, isNull);

      await _emitFrame(
        tester,
        harness,
        agentFrameJson(
          conversationId: 'c1',
          runId: 'run-1',
          sequence: 1,
          text: '**好的**，我先看素材。',
        ),
      );
      expect(_allText(tester), contains('好的'));
      expect(find.text('正在回答…'), findsOneWidget);

      await _emitFrame(
        tester,
        harness,
        agentFrameJson(
          conversationId: 'c1',
          runId: 'run-1',
          sequence: 2,
          type: 'settled',
        ),
      );
      expect(find.text('正在回答…'), findsNothing);
      expect(find.byKey(const Key('assistant-message-status-assistant_run-1')), findsNothing);
      expect(find.byKey(const Key('assistant-composer-stop')), findsNothing);
      expect(_allText(tester), contains('好的'));
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-chat-subtitle'))).data,
        '就绪',
      );
      expect(
        gateway
            .callsOf('getConversation')
            .where((AssistantCall c) => c.args['conversationRef'] == 'c1')
            .length,
        greaterThanOrEqualTo(2),
      );
    });

    testWidgets('Shift+Enter 不发送、保留文本；普通 Enter 发送', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = _gatewayWithConversation();
      await _pumpAssistant(tester, gateway: gateway);
      final Finder input = find.byKey(const Key('assistant-composer-input'));
      await tester.enterText(input, '第一行');
      await tester.pump(const Duration(milliseconds: 650));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(gateway.callsOf('sendAgentMessage'), isEmpty);
      expect(
        tester.widget<TextField>(input).controller!.text,
        '第一行',
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(gateway.callsOf('sendAgentMessage').length, 1);
      expect(gateway.callsOf('sendAgentMessage').single.args['text'], '第一行');
    });

    testWidgets('超过 4096 UTF-8 字节禁用发送并提示，恢复长度后可用', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = _gatewayWithConversation();
      await _pumpAssistant(tester, gateway: gateway);
      final Finder input = find.byKey(const Key('assistant-composer-input'));
      await tester.enterText(input, 'a' * 4097);
      await tester.pump();
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-composer-hint'))).data,
        '已超出长度上限，请缩短后再发送',
      );
      expect(_button(tester, 'assistant-composer-send').onPressed, isNull);
      expect(find.byTooltip('已超出长度上限，请缩短后再发送'), findsOneWidget);

      await tester.enterText(input, '中' * 1366);
      await tester.pump();
      expect(_button(tester, 'assistant-composer-send').onPressed, isNull);

      await tester.enterText(input, 'a' * 4096);
      await tester.pump();
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-composer-hint'))).data,
        'Enter 发送 · Shift+Enter 换行',
      );
      expect(_button(tester, 'assistant-composer-send').onPressed, isNotNull);
      await tester.pump(const Duration(milliseconds: 650));
    });

    testWidgets('停止中按钮禁用显示停止中…，完成后释放 run 并标已停止回答', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = _gatewayWithConversation();
      await _pumpAssistant(tester, gateway: gateway);
      await tester.enterText(
        find.byKey(const Key('assistant-composer-input')),
        '写一轮长回答',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('assistant-composer-send')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assistant-composer-stop')), findsOneWidget);
      final Completer<void> gate = gateway.holdNext('cancelAgentRun');
      await tester.tap(find.byKey(const Key('assistant-composer-stop')));
      await tester.pump();
      expect(find.text('停止中…'), findsOneWidget);
      expect(_button(tester, 'assistant-composer-stop').onPressed, isNull);
      expect(gateway.callsOf('cancelAgentRun').length, 1);
      gate.complete();
      await tester.pumpAndSettle();
      expect(gateway.callsOf('cancelAgentRun').single.args['runId'], 'run-1');
      expect(find.byKey(const Key('assistant-composer-stop')), findsNothing);
      expect(find.text('已停止回答'), findsOneWidget);
      expect(find.text('停止中…'), findsNothing);
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-chat-subtitle'))).data,
        '就绪',
      );
      expect(
        gateway
            .methods()
            .where((String m) => m.contains('Operation'))
            .toList(),
        isEmpty,
      );
    });

    testWidgets('错误帧显示异常横幅、失败状态文案并结束本轮', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = _gatewayWithConversation();
      final TeaAppHarness harness = await _pumpAssistant(tester, gateway: gateway);
      await tester.enterText(
        find.byKey(const Key('assistant-composer-input')),
        '整理素材',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('assistant-composer-send')));
      await tester.pumpAndSettle();
      expect(gateway.callsOf('sendAgentMessage').length, 1);
      expect(find.text('正在回答…'), findsOneWidget);
      await _emitFrame(
        tester,
        harness,
        agentFrameJson(
          conversationId: 'c1',
          runId: 'run-1',
          sequence: 1,
          type: 'error',
          code: 'RUN_FAILED',
          gatewayCode: 'UPSTREAM_HTTP',
        ),
      );
      expect(
        find.byKey(const Key('assistant-anomaly-anomaly_1')),
        findsOneWidget,
      );
      expect(find.text(gatewayFailureText['UPSTREAM_HTTP']!), findsWidgets);
      expect(find.text('本轮未能完成'), findsWidgets);
      expect(find.byKey(const Key('assistant-composer-stop')), findsNothing);
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-chat-subtitle'))).data,
        '就绪',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-composer-hint'))).data,
        'Enter 发送 · Shift+Enter 换行',
      );
    });

    testWidgets('OUTCOME_UNKNOWN 显示发送结果未知横幅、禁发并可用精确停止释放', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway unknownGateway = _gatewayWithConversation();
      unknownGateway.dispatchQueue.add(
        const AgentRunDispatch(
          runId: 'run-u',
          state: AgentRunDispatchState.outcomeUnknown,
        ),
      );
      await _pumpAssistant(tester, gateway: unknownGateway);
      await tester.enterText(
        find.byKey(const Key('assistant-composer-input')),
        '核对这批素材',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('assistant-composer-send')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('assistant-anomaly-anomaly_1')),
        findsOneWidget,
      );
      expect(find.text('发送结果未知'), findsOneWidget);
      expect(find.text(agentOutcomeUnknownAnomalyMessage), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-chat-subtitle'))).data,
        '结果待核实',
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-composer-hint'))).data,
        '回答进行中，请先停止或等待完成。',
      );
      expect(_button(tester, 'assistant-composer-send').onPressed, isNull);
      expect(find.text('停止回答'), findsOneWidget);
      await tester.tap(find.byKey(const Key('assistant-composer-stop')));
      await tester.pumpAndSettle();
      expect(unknownGateway.callsOf('cancelAgentRun').single.args['runId'], 'run-u');
      expect(find.byKey(const Key('assistant-composer-stop')), findsNothing);
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-chat-subtitle'))).data,
        '就绪',
      );
      expect(
        find.byKey(const Key('assistant-anomaly-anomaly_1')),
        findsOneWidget,
      );
    });
  });

  group('权限选择器', () {
    testWidgets('打开菜单、切换回读档走 close→open(resume, read)；升完全权限需二次确认；Esc 关闭', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = _gatewayWithConversation();
      await _pumpAssistant(tester, gateway: gateway);
      await tester.tap(find.byKey(const Key('assistant-permission-trigger')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assistant-permission-menu')), findsOneWidget);
      expect(
        find.byKey(const Key('assistant-permission-option-read')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('assistant-permission-option-standard')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('assistant-permission-option-full')),
        findsOneWidget,
      );
      expect(find.text('切换后本会话会重新打开；无论哪一档，计划都要由你批准。'), findsOneWidget);

      await tester.tap(find.byKey(const Key('assistant-permission-option-read')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assistant-permission-menu')), findsNothing);
      expect(gateway.callsOf('closeAgentConversation').length, 1);
      final List<AssistantCall> opens = gateway.callsOf('openAgentConversation');
      expect(opens.last.args['mode'], 'resume');
      expect(opens.last.args['permission'], 'read');
      expect(
        find.descendant(
          of: find.byKey(const Key('assistant-permission-trigger')),
          matching: find.text('仅阅读'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('assistant-permission-trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('assistant-permission-option-full')));
      await tester.pumpAndSettle();
      expect(find.text('切换到「完全权限」？'), findsOneWidget);
      expect(find.text(agentPermissionFullConfirmText), findsOneWidget);
      expect(
        find.byKey(const Key('assistant-permission-confirm-apply')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('assistant-permission-confirm-cancel')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('assistant-permission-option-full')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('assistant-permission-confirm-apply')),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('assistant-permission-option-full')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('assistant-permission-confirm-apply')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assistant-permission-menu')), findsNothing);
      expect(
        gateway.callsOf('openAgentConversation').last.args['permission'],
        'full',
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('assistant-permission-trigger')),
          matching: find.text('完全权限'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('assistant-permission-trigger')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assistant-permission-menu')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assistant-permission-menu')), findsNothing);
    });

    testWidgets('回答进行中权限选择器锁定并给出忙碌原因', (WidgetTester tester) async {
      final FakeAssistantGateway gateway = _gatewayWithConversation();
      await _pumpAssistant(tester, gateway: gateway);
      await tester.enterText(
        find.byKey(const Key('assistant-composer-input')),
        '开始回答',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('assistant-composer-send')));
      await tester.pumpAndSettle();
      expect(_button(tester, 'assistant-permission-trigger').onPressed, isNull);
      expect(find.byTooltip(agentPermissionBusyMessage), findsOneWidget);
      await tester.tap(
        find.byKey(const Key('assistant-permission-trigger')),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assistant-permission-menu')), findsNothing);
    });
  });

  group('Host 横幅与非 Windows 禁用', () {
    testWidgets('Host 中断显示恢复横幅，点击恢复带 recoverStrandedHost=true 并重开活动会话', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = _gatewayWithConversation();
      final TeaAppHarness harness = await _pumpAssistant(tester, gateway: gateway);
      await _emitFrame(
        tester,
        harness,
        agentFrameJson(
          type: 'host.status',
          instance: 'host-1',
          state: 'interrupted',
        ),
      );
      expect(find.byKey(const Key('assistant-host-banner')), findsOneWidget);
      expect(find.text('Agent 服务已中断'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-chat-subtitle'))).data,
        'Agent 已中断',
      );
      final int opensBefore = gateway.callsOf('openAgentConversation').length;
      await tester.tap(find.text('恢复 Agent 服务'));
      await tester.pumpAndSettle();
      expect(gateway.callsOf('agentHostStart').length, 2);
      expect(
        gateway.callsOf('agentHostStart').last.args['recoverStrandedHost'],
        isTrue,
      );
      expect(find.byKey(const Key('assistant-host-banner')), findsNothing);
      expect(
        gateway.callsOf('openAgentConversation').length,
        greaterThan(opensBefore),
      );
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-chat-subtitle'))).data,
        '就绪',
      );
    });

    testWidgets('Host 启动失败显示重试横幅与不可新建；重试后恢复空态新建按钮', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      gateway.failNext(
        'agentHostStart',
        const BridgeFailure(code: 'INTERNAL', message: '启动失败'),
      );
      await _pumpAssistant(tester, gateway: gateway);
      expect(find.byKey(const Key('assistant-host-banner')), findsOneWidget);
      expect(find.text('Agent 启动失败'), findsWidgets);
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-empty-message'))).data,
        agentHostErrorEmptyText,
      );
      expect(find.byKey(const Key('assistant-empty-new')), findsNothing);
      expect(gateway.callsOf('agentHostStart').length, 1);

      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(gateway.callsOf('agentHostStart').length, 2);
      expect(
        gateway.callsOf('agentHostStart').last.args['recoverStrandedHost'],
        isFalse,
      );
      expect(find.byKey(const Key('assistant-host-banner')), findsNothing);
      expect(find.byKey(const Key('assistant-empty-new')), findsOneWidget);
    });

    testWidgets('Host 启动中显示 info 横幅与等待提示，就绪后消失', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = FakeAssistantGateway();
      final Completer<void> gate = gateway.holdNext('agentHostStart');
      await _pumpAssistant(tester, gateway: gateway);
      expect(find.byKey(const Key('assistant-host-banner')), findsOneWidget);
      expect(find.text('正在启动 Agent 服务'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('assistant-empty-message'))).data,
        'Agent 服务正在启动，请稍候…',
      );
      expect(find.byKey(const Key('assistant-empty-new')), findsNothing);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assistant-host-banner')), findsNothing);
      expect(find.byKey(const Key('assistant-empty-new')), findsOneWidget);
    });

    testWidgets('hydrate 部分失败显示横幅且保留输入区；重试成功后横幅消失', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = _gatewayWithConversation();
      gateway.failNext(
        'agentHostConversationHistory',
        const BridgeFailure(code: 'INTERNAL', message: '历史坏了'),
      );
      await _pumpAssistant(tester, gateway: gateway);
      expect(find.byKey(const Key('assistant-hydrate-error')), findsOneWidget);
      expect(find.text('部分内容读取失败'), findsOneWidget);
      expect(find.textContaining('历史坏了'), findsWidgets);
      expect(find.byKey(const Key('assistant-composer-input')), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('assistant-hydrate-error')),
          matching: find.text('重试'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assistant-hydrate-error')), findsNothing);
    });

    testWidgets('非 Windows（agentHost=false）显式禁用中栏并给清晰提示，不调用任何 Host 命令', (
      WidgetTester tester,
    ) async {
      final FakeAssistantGateway gateway = _gatewayWithConversation();
      await _pumpAssistant(
        tester,
        gateway: gateway,
        bridge: unsupportedHostBridge(),
      );
      expect(find.byKey(const Key('assistant-unsupported')), findsOneWidget);
      expect(find.text(agentHostUnsupportedTitle), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('assistant-unsupported-message')))
            .data,
        agentHostUnsupportedMessage,
      );
      expect(find.textContaining('当前平台：'), findsOneWidget);
      expect(find.byKey(const Key('assistant-composer-input')), findsNothing);
      expect(find.byKey(const Key('assistant-empty-new')), findsNothing);
      expect(find.byKey(const Key('assistant-sidebar')), findsOneWidget);
      expect(
        _button(tester, 'assistant-new-conversation').onPressed,
        isNull,
      );
      expect(gateway.methods(), <String>['listConversations']);
      expect(gateway.callsOf('agentHostStart'), isEmpty);
      expect(gateway.callsOf('openAgentConversation'), isEmpty);
      expect(gateway.callsOf('sendAgentMessage'), isEmpty);
      expect(gateway.callsOf('agentHostConversationHistory'), isEmpty);
      expect(gateway.callsOf('closeAgentConversation'), isEmpty);
    });
  });

  group('主题与紧凑窗口冒烟', () {
    Future<void> smoke(WidgetTester tester, ThemeMode mode) async {
      final FakeAssistantGateway gateway = _gatewayWithConversation();
      await _pumpAssistant(
        tester,
        gateway: gateway,
        size: TeaTestViewport.compact,
        mode: mode,
      );
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('assistant-sidebar')), findsOneWidget);
      expect(find.byKey(const Key('assistant-right-panel')), findsOneWidget);
      expect(find.byKey(const Key('assistant-chat-header')), findsOneWidget);
      expect(find.byKey(const Key('assistant-composer-input')), findsOneWidget);
      await tester.tap(find.byKey(const Key('assistant-permission-trigger')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('assistant-permission-menu')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('assistant-permission-menu')), findsNothing);
    }

    testWidgets('浅色主题与 960x640 紧凑窗口渲染无异常', (WidgetTester tester) async {
      await smoke(tester, ThemeMode.light);
    });

    testWidgets('深色主题与 960x640 紧凑窗口渲染无异常', (WidgetTester tester) async {
      await smoke(tester, ThemeMode.dark);
    });
  });
}
