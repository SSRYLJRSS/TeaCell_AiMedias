import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/features/library/handoff/handoff.dart';

import '../../../helpers/pump_tea_app.dart';
import 'support.dart';

const ValueKey<String> _confirmKey = ValueKey<String>('handoff-confirm');
const ValueKey<String> _cancelKey = ValueKey<String>('handoff-cancel');

Widget _hostDialog({
  required SelectionSnapshot snapshot,
  required VoidCallback onClose,
  required ValueChanged<HandoffResult> onHandedOff,
  String query = '',
  String? activeConversationRef,
  bool activeConversationArchived = false,
}) {
  return Scaffold(
    body: HandoffDialog(
      snapshot: snapshot,
      query: query,
      activeConversationRef: activeConversationRef,
      activeConversationArchived: activeConversationArchived,
      onClose: onClose,
      onHandedOff: onHandedOff,
    ),
  );
}

void main() {
  group('HandoffDialog', () {
    testWidgets('展示条数、截断告警与说明；取消不调用后端', (tester) async {
      final FakeHandoffGateway fake = FakeHandoffGateway();
      int closeCalls = 0;
      HandoffResult? result;
      await pumpTeaPage(
        tester,
        page: _hostDialog(
          snapshot: SelectionSnapshot(
            selected: <int>{1, 2, 3},
            truncated: true,
            selectionTotal: 9000,
          ),
          onClose: () => closeCalls += 1,
          onHandedOff: (HandoffResult value) => result = value,
        ),
        overrides: <Override>[handoffGatewayProvider.overrideWithValue(fake)],
      );

      expect(find.textContaining('将把 3 项素材交给助手'), findsOneWidget);
      expect(find.textContaining('交接是固定快照'), findsOneWidget);
      expect(find.textContaining('当前条件共匹配 9000 项，但只加载了 3 项'), findsOneWidget);
      expect(find.textContaining('只包含这 3 项'), findsOneWidget);
      expect(find.textContaining('交接不会移动、导出或删除任何文件'), findsOneWidget);
      expect(find.textContaining('任务卡上确认'), findsOneWidget);

      // 截断条件不隐藏「只包含已加载项」的告警。
      await tester.tap(find.byKey(_cancelKey));
      await tester.pumpAndSettle();
      expect(closeCalls, 1);
      expect(fake.snapshotCalls, 0);
      expect(result, isNull);
    });

    testWidgets('确认：提交已加载 ids 与匹配总数，新建会话并链接 selection 快照',
        (tester) async {
      final FakeHandoffGateway fake = FakeHandoffGateway();
      HandoffResult? result;
      await pumpTeaPage(
        tester,
        page: _hostDialog(
          snapshot: SelectionSnapshot(
            selected: <int>{1, 2, 3},
            truncated: true,
            selectionTotal: 9000,
          ),
          query: ' 猫 ',
          onClose: () {},
          onHandedOff: (HandoffResult value) => result = value,
        ),
        overrides: <Override>[handoffGatewayProvider.overrideWithValue(fake)],
      );

      await tester.tap(find.byKey(_confirmKey));
      await tester.pumpAndSettle();

      expect(fake.snapshotCalls, 1);
      expect(fake.snapshotRequests.single.assetIds, <int>[1, 2, 3]);
      expect(fake.snapshotRequests.single.total, 9000);
      expect(fake.snapshotRequests.single.query, '搜索「猫」的结果');

      expect(fake.createdTitles, <String>['素材库交接']);
      expect(fake.linkCalls, 1);
      expect(fake.linkRequests.single.conversationRef, 'conv_created');
      expect(fake.linkRequests.single.kind, 'selection');
      expect(fake.linkRequests.single.reference, 'sel_1');

      expect(result, isNotNull);
      expect(result!.conversationRef, 'conv_created');
      expect(result!.selectionRef, 'sel_1');
      expect(result!.query, '搜索「猫」的结果');
      // 标题口径 = 真正进入快照的已加载项数，不是截断前的 9000。
      expect(result!.snapshot, 3);
      expect(result!.toResultTarget().title, '交接的 3 项');
    });

    testWidgets('有活动且未归档会话时复用，不新建', (tester) async {
      final FakeHandoffGateway fake = FakeHandoffGateway();
      HandoffResult? result;
      await pumpTeaPage(
        tester,
        page: _hostDialog(
          snapshot: SelectionSnapshot(selected: <int>{5, 6}),
          query: '',
          activeConversationRef: 'conv_active',
          onClose: () {},
          onHandedOff: (HandoffResult value) => result = value,
        ),
        overrides: <Override>[handoffGatewayProvider.overrideWithValue(fake)],
      );

      await tester.tap(find.byKey(_confirmKey));
      await tester.pumpAndSettle();

      expect(fake.snapshotRequests.single.query, '素材库中的选择');
      // 未截断时 total = 已选数，不受 selectionTotal 影响。
      expect(fake.snapshotRequests.single.total, 2);
      expect(fake.createdTitles, isEmpty);
      expect(fake.linkRequests.single.conversationRef, 'conv_active');
      expect(fake.linkRequests.single.reference, 'sel_1');
      expect(result!.conversationRef, 'conv_active');
      expect(result!.snapshot, 2);
      expect(find.textContaining('当前条件共匹配'), findsNothing);
    });

    testWidgets('活动会话已归档时新建会话承接交接', (tester) async {
      final FakeHandoffGateway fake = FakeHandoffGateway();
      HandoffResult? result;
      await pumpTeaPage(
        tester,
        page: _hostDialog(
          snapshot: SelectionSnapshot(selected: <int>{9}),
          activeConversationRef: 'conv_archived',
          activeConversationArchived: true,
          onClose: () {},
          onHandedOff: (HandoffResult value) => result = value,
        ),
        overrides: <Override>[handoffGatewayProvider.overrideWithValue(fake)],
      );

      await tester.tap(find.byKey(_confirmKey));
      await tester.pumpAndSettle();

      expect(fake.createdTitles, <String>['素材库交接']);
      expect(fake.linkRequests.single.conversationRef, 'conv_created');
      expect(result!.conversationRef, 'conv_created');
    });

    testWidgets('空选择时确认按钮禁用，不调用后端', (tester) async {
      final FakeHandoffGateway fake = FakeHandoffGateway();
      await pumpTeaPage(
        tester,
        page: _hostDialog(
          snapshot: SelectionSnapshot.empty,
          onClose: () {},
          onHandedOff: (_) => fail('空选择不应交接'),
        ),
        overrides: <Override>[handoffGatewayProvider.overrideWithValue(fake)],
      );

      await tester.tap(find.byKey(_confirmKey), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(fake.snapshotCalls, 0);
      expect(find.textContaining('将把 0 项素材交给助手'), findsOneWidget);
    });

    testWidgets('失败按 code 显示错误、不回调、不新建/链接会话，可重试成功后回调',
        (tester) async {
      final FakeHandoffGateway fake = FakeHandoffGateway()
        ..onSnapshot = (
          String query,
          List<int> ids,
          int total,
        ) async {
          throw const BridgeFailure(
            code: 'CONFLICT',
            message: '长任务占用中',
          );
        };
      HandoffResult? result;
      await pumpTeaPage(
        tester,
        page: _hostDialog(
          snapshot: SelectionSnapshot(selected: <int>{1, 2}),
          activeConversationRef: 'conv_active',
          onClose: () {},
          onHandedOff: (HandoffResult value) => result = value,
        ),
        overrides: <Override>[handoffGatewayProvider.overrideWithValue(fake)],
      );

      await tester.tap(find.byKey(_confirmKey));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('handoff-error')), findsOneWidget);
      expect(find.textContaining('交接失败：其他长任务正在执行：长任务占用中'), findsOneWidget);
      expect(result, isNull);
      expect(fake.createCalls, 0);
      expect(fake.linkCalls, 0);
      expect(
        find.descendant(
          of: find.byKey(_confirmKey),
          matching: find.text('交给助手'),
        ),
        findsOneWidget,
      );
      expect(find.text('交给助手'), findsNWidgets(2));

      fake.onSnapshot = (String query, List<int> ids, int total) async =>
          const SelectionView(
            selectionRef: 'sel_retry',
            total: 2,
            truncated: false,
          );
      await tester.tap(find.byKey(_confirmKey));
      await tester.pumpAndSettle();
      expect(fake.snapshotCalls, 2);
      expect(result, isNotNull);
      expect(result!.selectionRef, 'sel_retry');
      expect(find.byKey(const ValueKey<String>('handoff-error')), findsNothing);
    });

    testWidgets('连点确认只提交一次；进行中取消按钮禁用', (tester) async {
      final Completer<SelectionView> completer = Completer<SelectionView>();
      final FakeHandoffGateway fake = FakeHandoffGateway()
        ..onSnapshot = (String query, List<int> ids, int total) =>
            completer.future;
      HandoffResult? result;
      int closeCalls = 0;
      await pumpTeaPage(
        tester,
        page: _hostDialog(
          snapshot: SelectionSnapshot(selected: <int>{1}),
          onClose: () => closeCalls += 1,
          onHandedOff: (HandoffResult value) => result = value,
        ),
        overrides: <Override>[handoffGatewayProvider.overrideWithValue(fake)],
      );

      // 同一帧连续两次点击：同步 _busy 守卫保证只调用一次后端。
      await tester.tap(find.byKey(_confirmKey));
      await tester.tap(find.byKey(_confirmKey), warnIfMissed: false);
      await tester.pump();
      expect(fake.snapshotCalls, 1);
      expect(find.text('正在固定集合…'), findsOneWidget);

      await tester.tap(find.byKey(_cancelKey), warnIfMissed: false);
      expect(closeCalls, 0);

      completer.complete(
        const SelectionView(
          selectionRef: 'sel_1',
          total: 1,
          truncated: false,
        ),
      );
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(fake.linkCalls, 1);
      expect(closeCalls, 0);
    });
  });
}
