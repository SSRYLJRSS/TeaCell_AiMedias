import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/library/trash/trash.dart';

import '../../../helpers/pump_tea_app.dart';
import 'support.dart';

const ValueKey<String> _purgeDialogKey = ValueKey<String>('trash-purge-dialog');
const ValueKey<String> _purgeConfirmKey =
    ValueKey<String>('trash-purge-confirm');
const ValueKey<String> _purgeCancelKey = ValueKey<String>('trash-purge-cancel');
const ValueKey<String> _restoreKey = ValueKey<String>('trash-restore');
const ValueKey<String> _purgeSelectedKey =
    ValueKey<String>('trash-purge-selected');
const ValueKey<String> _emptyAllKey = ValueKey<String>('trash-empty-all');

ValueKey<String> _trashRowKey(int id) => ValueKey<String>('trash-entry-$id');
ValueKey<String> _purgeEntryKey(int id) =>
    ValueKey<String>('trash-purge-entry-$id');

Future<TeaAppHarness> _pumpTrash(
  WidgetTester tester,
  FakeTrashGateway fake,
) {
  return pumpTeaPage(
    tester,
    page: const Scaffold(body: TrashView()),
    overrides: <Override>[trashGatewayProvider.overrideWithValue(fake)],
  );
}

Future<void> _selectRows(WidgetTester tester, List<int> ids) async {
  for (final int id in ids) {
    await tester.tap(find.byKey(_trashRowKey(id)));
    await tester.pump();
  }
}

Future<void> _confirmPurgeTwice(WidgetTester tester) async {
  await tester.tap(find.byKey(_purgeConfirmKey));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(_purgeConfirmKey));
  await tester.pumpAndSettle();
}

void main() {
  group('TrashView 列表与选择', () {
    testWidgets('加载列表展示保留天数、时间与条目；选择/取消；空回收站空态',
        (tester) async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[
          trashEntry(1, fileName: '猫.jpg', retentionDays: 7),
          trashEntry(2, fileName: '狗.mp4', retentionDays: 7),
        ];
      await _pumpTrash(tester, fake);

      expect(fake.listCalls, 1);
      expect(
        find.byKey(const ValueKey<String>('trash-retention-label')),
        findsOneWidget,
      );
      expect(
        find.text('回收站 · 保留 7 天后自动清理（可在设置中调整）'),
        findsOneWidget,
      );
      expect(find.byKey(_trashRowKey(1)), findsOneWidget);
      expect(find.byKey(_trashRowKey(2)), findsOneWidget);
      final TrashEntry first = fake.entries.first;
      expect(
        find.descendant(
          of: find.byKey(_trashRowKey(1)),
          matching: find.text(
            '移入 ${formatTrashTimestamp(first.deletedAt)} · '
            '预计清理 ${formatTrashTimestamp(first.expiresAt)}',
          ),
        ),
        findsOneWidget,
      );
      expect(find.byKey(_emptyAllKey), findsOneWidget);
      expect(find.byKey(_restoreKey), findsNothing);
      expect(find.byKey(_purgeSelectedKey), findsNothing);

      await _selectRows(tester, <int>[1]);
      expect(
        find.byKey(const ValueKey<String>('trash-selected-count')),
        findsOneWidget,
      );
      expect(find.text('已选中 1 项'), findsOneWidget);
      expect(find.byKey(_restoreKey), findsOneWidget);
      expect(find.byKey(_purgeSelectedKey), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('trash-cancel-selection')),
        findsOneWidget,
      );
      expect(find.byKey(_emptyAllKey), findsNothing);

      // 再次点击同一行取消选择。
      await _selectRows(tester, <int>[1]);
      expect(
        find.byKey(const ValueKey<String>('trash-retention-label')),
        findsOneWidget,
      );
      expect(find.byKey(_emptyAllKey), findsOneWidget);

      await _selectRows(tester, <int>[2]);
      expect(find.text('已选中 1 项'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('trash-cancel-selection')),
      );
      await tester.pump();
      expect(find.text('已选中 1 项'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('trash-retention-label')),
        findsOneWidget,
      );
    });

    testWidgets('空回收站显示空态与默认保留 30 天，不显示清空按钮', (tester) async {
      final FakeTrashGateway fake = FakeTrashGateway();
      await _pumpTrash(tester, fake);

      expect(find.text('回收站是空的。'), findsOneWidget);
      expect(
        find.text('回收站 · 保留 30 天后自动清理（可在设置中调整）'),
        findsOneWidget,
      );
      expect(find.byKey(_emptyAllKey), findsNothing);
      expect(find.byKey(_trashRowKey(1)), findsNothing);
    });

    testWidgets('加载失败显示错误与重试，不冒充空态；重试成功', (tester) async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..onListTrash = () async => throw const TeaAppError(
          code: TeaErrorCodes.maintenanceActive,
          message: '维护中',
          requestId: 'req-list',
          durationMs: 0,
        );
      await _pumpTrash(tester, fake);

      expect(
        find.byKey(const ValueKey<String>('trash-load-error')),
        findsOneWidget,
      );
      expect(
        find.text('回收站加载失败：总仓维护中，暂时不能操作回收站：维护中'),
        findsOneWidget,
      );
      expect(find.text('回收站暂时读不出来，请重试。'), findsOneWidget);
      expect(find.text('回收站是空的。'), findsNothing);

      fake.onListTrash = null;
      fake.entries = <TrashEntry>[trashEntry(1, fileName: '猫.jpg')];
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('trash-load-error')),
        findsNothing,
      );
      expect(find.byKey(_trashRowKey(1)), findsOneWidget);
      expect(fake.listCalls, 2);
    });
  });

  group('TrashView 恢复', () {
    testWidgets('恢复全部成功：条目移除，不显示未落定汇总，不调用 emptyTrash',
        (tester) async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[trashEntry(1), trashEntry(2)];
      await _pumpTrash(tester, fake);
      await _selectRows(tester, <int>[1, 2]);

      await tester.tap(find.byKey(_restoreKey));
      await tester.pumpAndSettle();

      expect(fake.restoreRequests, hasLength(1));
      expect(fake.restoreRequests.single, <int>[1, 2]);
      expect(fake.emptyCalls, 0);
      expect(find.byKey(_trashRowKey(1)), findsNothing);
      expect(find.byKey(_trashRowKey(2)), findsNothing);
      expect(find.text('回收站是空的。'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('trash-restore-summary')),
        findsNothing,
      );
      expect(find.text('已选中 2 项'), findsNothing);
    });

    testWidgets('恢复部分失败/结果不明：显示汇总，失败与结果不明项保留并保持选中',
        (tester) async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[
          trashEntry(1),
          trashEntry(2),
          trashEntry(3),
        ];
      fake.onRestore = (List<int> ids) async => restoreReport(
        items: <RestoreItem>[
          restoreItem(1, fileName: '素材1.jpg', state: 'succeeded'),
          restoreItem(
            2,
            fileName: '素材2.jpg',
            state: 'failed',
            errorCode: 'FILE_MISSING',
          ),
          restoreItem(3, fileName: '素材3.jpg', state: 'outcome_unknown'),
        ],
      );
      await _pumpTrash(tester, fake);
      await _selectRows(tester, <int>[1, 2, 3]);

      await tester.tap(find.byKey(_restoreKey));
      await tester.pumpAndSettle();

      expect(fake.emptyCalls, 0);
      expect(find.byKey(_trashRowKey(1)), findsNothing);
      expect(find.byKey(_trashRowKey(2)), findsOneWidget);
      expect(find.byKey(_trashRowKey(3)), findsOneWidget);
      expect(find.text('已选中 2 项'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('trash-restore-summary')),
        findsOneWidget,
      );
      expect(
        find.text(
          '已恢复 1 项，1 项失败（仍留在回收站）：素材2.jpg · 文件已不在原位置'
          '，1 项结果不明（可能已恢复，需核对）：需核对：素材3.jpg',
        ),
        findsOneWidget,
      );
    });

    testWidgets('恢复整体拒绝：显示恢复失败 banner，保留列表与选择', (tester) async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[trashEntry(1), trashEntry(2)];
      fake.onRestore = (List<int> ids) async => throw const TeaAppError(
        code: TeaErrorCodes.conflict,
        message: '占用中',
        requestId: 'req-restore-all',
        durationMs: 0,
      );
      await _pumpTrash(tester, fake);
      await _selectRows(tester, <int>[1, 2]);

      await tester.tap(find.byKey(_restoreKey));
      await tester.pumpAndSettle();

      expect(fake.restoreCalls, 1);
      expect(fake.emptyCalls, 0);
      expect(
        find.byKey(const ValueKey<String>('trash-restore-error')),
        findsOneWidget,
      );
      expect(
        find.text('恢复失败：其他长任务正在执行：占用中'),
        findsOneWidget,
      );
      expect(find.byKey(_trashRowKey(1)), findsOneWidget);
      expect(find.byKey(_trashRowKey(2)), findsOneWidget);
      expect(find.text('已选中 2 项'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('trash-restore-summary')),
        findsNothing,
      );
    });
  });

  group('TrashView 彻底删除（A4-04）', () {
    testWidgets('彻底删除选中项：两次确认前不调用 emptyTrash，成功后关闭弹窗并移除条目',
        (tester) async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[trashEntry(1), trashEntry(2)];
      await _pumpTrash(tester, fake);
      await _selectRows(tester, <int>[1]);

      await tester.tap(find.byKey(_purgeSelectedKey));
      await tester.pumpAndSettle();

      expect(find.byKey(_purgeDialogKey), findsOneWidget);
      expect(find.text('永久清空 1 项素材'), findsOneWidget);
      expect(find.byKey(_purgeEntryKey(1)), findsOneWidget);
      expect(find.byKey(_purgeEntryKey(2)), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('trash-purge-second-confirm')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(_purgeConfirmKey),
          matching: find.text('确认删除'),
        ),
        findsOneWidget,
      );

      // 第一次点击只进入二次确认态，不调用后端。
      await tester.tap(find.byKey(_purgeConfirmKey));
      await tester.pumpAndSettle();
      expect(fake.emptyCalls, 0);
      expect(
        find.byKey(const ValueKey<String>('trash-purge-second-confirm')),
        findsOneWidget,
      );
      expect(
        find.text('二次确认：即将永久删除 1 个原始文件，此操作不可恢复！'),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(_purgeConfirmKey),
          matching: find.text('永久清空这 1 项'),
        ),
        findsOneWidget,
      );

      // 第二次点击才真正调用 emptyTrash。
      await tester.tap(find.byKey(_purgeConfirmKey));
      await tester.pumpAndSettle();
      expect(fake.emptyCalls, 1);
      expect(fake.emptyRequests.single, <int>[1]);
      expect(find.byKey(_purgeDialogKey), findsNothing);
      expect(find.byKey(_trashRowKey(1)), findsNothing);
      expect(find.byKey(_trashRowKey(2)), findsOneWidget);
      expect(find.text('已选中 1 项'), findsNothing);
    });

    testWidgets('取消彻底删除不调用 emptyTrash，保留条目与选择', (tester) async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[trashEntry(1)];
      await _pumpTrash(tester, fake);
      await _selectRows(tester, <int>[1]);

      await tester.tap(find.byKey(_purgeSelectedKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_purgeCancelKey));
      await tester.pumpAndSettle();

      expect(fake.emptyCalls, 0);
      expect(find.byKey(_purgeDialogKey), findsNothing);
      expect(find.byKey(_trashRowKey(1)), findsOneWidget);
      expect(find.text('已选中 1 项'), findsOneWidget);
    });

    testWidgets('清空回收站冻结 N 项：打开后新进项不被带入（H-09c）',
        (tester) async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[trashEntry(1), trashEntry(2)];
      await _pumpTrash(tester, fake);

      await tester.tap(find.byKey(_emptyAllKey));
      await tester.pumpAndSettle();
      expect(find.byKey(_purgeDialogKey), findsOneWidget);
      expect(find.text('永久清空 2 项素材'), findsOneWidget);
      expect(find.byKey(_purgeEntryKey(1)), findsOneWidget);
      expect(find.byKey(_purgeEntryKey(2)), findsOneWidget);

      // 弹窗打开期间，回收站新增了 id 3；弹窗冻结的是打开时的 [1, 2]。
      fake.entries = <TrashEntry>[
        trashEntry(1),
        trashEntry(2),
        trashEntry(3),
      ];
      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(find.byKey(const ValueKey<String>('trash-view'))),
        listen: false,
      );
      await container.read(trashControllerProvider.notifier).load();
      await tester.pumpAndSettle();
      expect(find.byKey(_trashRowKey(3)), findsOneWidget);
      expect(find.byKey(_purgeEntryKey(3)), findsNothing);

      await _confirmPurgeTwice(tester);

      expect(fake.emptyRequests, hasLength(1));
      expect(fake.emptyRequests.single, <int>[1, 2]);
      expect(find.byKey(_purgeDialogKey), findsNothing);
      expect(find.byKey(_trashRowKey(1)), findsNothing);
      expect(find.byKey(_trashRowKey(2)), findsNothing);
      // 新进项 3 保留在回收站。
      expect(find.byKey(_trashRowKey(3)), findsOneWidget);
    });

    testWidgets('部分失败（H-09d）：弹窗保留并展示摘要与失败行，失败项留在列表并保持选中；重试只提交剩余项',
        (tester) async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[
          trashEntry(1),
          trashEntry(2),
          trashEntry(3),
        ];
      fake.onEmpty = (List<int> ids) async => emptyReport(
        removed: 1,
        failed: 1,
        missing: 1,
        items: <EmptyItem>[
          emptyItem(1, fileName: '素材1.jpg', state: 'succeeded'),
          emptyItem(
            2,
            fileName: '素材2.jpg',
            state: 'failed',
            errorCode: 'PERMISSION_DENIED',
          ),
          emptyItem(
            3,
            fileName: '素材3.jpg',
            state: 'missing',
            errorCode: 'FILE_MISSING',
          ),
        ],
      );
      await _pumpTrash(tester, fake);
      await _selectRows(tester, <int>[1, 2, 3]);

      await tester.tap(find.byKey(_purgeSelectedKey));
      await tester.pumpAndSettle();
      await _confirmPurgeTwice(tester);

      expect(fake.emptyCalls, 1);
      expect(find.byKey(_purgeDialogKey), findsOneWidget);
      expect(find.byKey(_purgeEntryKey(1)), findsNothing);
      expect(find.byKey(_purgeEntryKey(2)), findsOneWidget);
      expect(find.byKey(_purgeEntryKey(3)), findsOneWidget);
      expect(find.text('永久清空 2 项素材'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(_purgeConfirmKey),
          matching: find.text('永久清空这 2 项'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('trash-purge-summary')),
        findsOneWidget,
      );
      expect(
        find.text('已永久删除 1 项，1 项失败（文件仍在），1 项文件本就不在原位置'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('trash-purge-failed-empty_2')),
        findsOneWidget,
      );
      expect(
        find.text('素材2.jpg · 没有删除权限，文件仍在原位置'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('trash-purge-failed-empty_3')),
        findsOneWidget,
      );
      expect(
        find.text('素材3.jpg · 文件本来就不在原位置，记录已保留'),
        findsOneWidget,
      );
      // 失败与缺失项都留在回收站列表并保持选中。
      expect(find.byKey(_trashRowKey(1)), findsNothing);
      expect(find.byKey(_trashRowKey(2)), findsOneWidget);
      expect(find.byKey(_trashRowKey(3)), findsOneWidget);
      expect(find.text('已选中 2 项'), findsOneWidget);

      // 重试只提交剩余项 [2, 3]；全部成功后关闭弹窗并移除。
      fake.onEmpty = null;
      await tester.tap(find.byKey(_purgeConfirmKey));
      await tester.pumpAndSettle();
      expect(fake.emptyCalls, 2);
      expect(fake.emptyRequests.last, <int>[2, 3]);
      expect(find.byKey(_purgeDialogKey), findsNothing);
      expect(find.byKey(_trashRowKey(2)), findsNothing);
      expect(find.byKey(_trashRowKey(3)), findsNothing);
      expect(find.text('回收站是空的。'), findsOneWidget);
    });

    testWidgets('整体拒绝（H-09b APPROVAL_REQUIRED）：弹窗显示错误，保留记录与选择',
        (tester) async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[trashEntry(1), trashEntry(2)];
      fake.onEmpty = (List<int> ids) async => throw const TeaAppError(
        code: teaErrorApprovalRequired,
        message: '需要独立审批',
        requestId: 'req-empty-approval',
        durationMs: 0,
      );
      await _pumpTrash(tester, fake);
      await _selectRows(tester, <int>[1, 2]);

      await tester.tap(find.byKey(_purgeSelectedKey));
      await tester.pumpAndSettle();
      await _confirmPurgeTwice(tester);

      expect(fake.emptyCalls, 1);
      expect(find.byKey(_purgeDialogKey), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('trash-purge-error')),
        findsOneWidget,
      );
      expect(
        find.text('彻底删除失败：永久清空需要单独确认，未执行删除：需要独立审批'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('trash-purge-summary')),
        findsNothing,
      );
      expect(find.text('永久清空 2 项素材'), findsOneWidget);
      expect(find.byKey(_purgeEntryKey(1)), findsOneWidget);
      expect(find.byKey(_purgeEntryKey(2)), findsOneWidget);
      expect(find.byKey(_trashRowKey(1)), findsOneWidget);
      expect(find.byKey(_trashRowKey(2)), findsOneWidget);
      expect(find.text('已选中 2 项'), findsOneWidget);
    });

    testWidgets('彻底删除进行中连点只调用一次 emptyTrash', (tester) async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[trashEntry(1)];
      final Completer<EmptyReport> completer = Completer<EmptyReport>();
      fake.onEmpty = (List<int> ids) => completer.future;
      await _pumpTrash(tester, fake);
      await _selectRows(tester, <int>[1]);

      await tester.tap(find.byKey(_purgeSelectedKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_purgeConfirmKey));
      await tester.pumpAndSettle();

      // 第二次点击提交后立刻再点：同步守卫保证只调用一次后端。
      await tester.tap(find.byKey(_purgeConfirmKey));
      await tester.tap(find.byKey(_purgeConfirmKey), warnIfMissed: false);
      await tester.pump();
      expect(fake.emptyCalls, 1);
      expect(
        find.descendant(
          of: find.byKey(_purgeConfirmKey),
          matching: find.text('清空中…'),
        ),
        findsOneWidget,
      );

      completer.complete(
        emptyReport(
          items: <EmptyItem>[
            emptyItem(1, fileName: '素材1.jpg', state: 'succeeded'),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(_purgeDialogKey), findsNothing);
      expect(find.text('回收站是空的。'), findsOneWidget);
      expect(fake.emptyCalls, 1);
    });
  });
}
