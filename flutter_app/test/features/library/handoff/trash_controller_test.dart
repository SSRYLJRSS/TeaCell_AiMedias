import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/library/trash/trash.dart';

import 'support.dart';

ProviderContainer _makeContainer(FakeTrashGateway fake) {
  final ProviderContainer container = ProviderContainer(
    retry: (_, _) => null,
    overrides: <Override>[trashGatewayProvider.overrideWithValue(fake)],
  );
  addTearDown(container.dispose);
  return container;
}

void _selectAll(TrashNotifier notifier, List<int> ids) {
  for (final int id in ids) {
    notifier.toggleSelected(id);
  }
}

void main() {
  group('TrashNotifier load 与选择', () {
    test('load 成功拉取条目、清理失效选择；失败保留旧列表并记录 loadError',
        () async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[
          trashEntry(1),
          trashEntry(2),
          trashEntry(3),
        ];
      final ProviderContainer container = _makeContainer(fake);
      final TrashNotifier notifier =
          container.read(trashControllerProvider.notifier);

      expect(container.read(trashControllerProvider).retentionDays, 30);

      await notifier.load();
      TrashUiState state = container.read(trashControllerProvider);
      expect(state.loading, isFalse);
      expect(state.loadError, isNull);
      expect(
        state.entries.map((TrashEntry entry) => entry.assetId),
        <int>[1, 2, 3],
      );
      expect(state.retentionDays, 30);
      expect(fake.listCalls, 1);

      notifier.toggleSelected(1);
      notifier.toggleSelected(2);
      expect(container.read(trashControllerProvider).selectedIds, <int>{1, 2});
      notifier.toggleSelected(1);
      expect(container.read(trashControllerProvider).selectedIds, <int>{2});
      notifier.toggleSelected(1);

      // 后端列表不再包含 id 1：刷新后失效选择被清掉，id 2 仍保留。
      fake.entries = <TrashEntry>[
        trashEntry(2, retentionDays: 7),
        trashEntry(3, retentionDays: 7),
      ];
      await notifier.load();
      state = container.read(trashControllerProvider);
      expect(
        state.entries.map((TrashEntry entry) => entry.assetId),
        <int>[2, 3],
      );
      expect(state.selectedIds, <int>{2});
      expect(state.retentionDays, 7);

      // 加载失败：记录错误、不改旧条目与选择。
      fake.onListTrash = () async => throw const TeaAppError(
        code: TeaErrorCodes.conflict,
        message: '占用中',
        requestId: 'req-load',
        durationMs: 0,
      );
      await notifier.load();
      state = container.read(trashControllerProvider);
      expect(state.loading, isFalse);
      expect(state.loadError, isNotNull);
      expect(state.loadError!.code, TeaErrorCodes.conflict);
      expect(state.loadError!.message, '占用中');
      expect(
        state.entries.map((TrashEntry entry) => entry.assetId),
        <int>[2, 3],
      );
      expect(state.selectedIds, <int>{2});

      // 重试成功清除 loadError；空列表回到默认保留天数 30。
      fake.onListTrash = null;
      fake.entries = <TrashEntry>[];
      await notifier.load();
      state = container.read(trashControllerProvider);
      expect(state.loadError, isNull);
      expect(state.entries, isEmpty);
      expect(state.retentionDays, 30);
      // 空列表刷新清理剩余选择。
      expect(state.selectedIds, isEmpty);
    });

    test('clearSelection 清空选择；busy 时 toggle/clear 被忽略', () async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[trashEntry(1), trashEntry(2)];
      final ProviderContainer container = _makeContainer(fake);
      final TrashNotifier notifier =
          container.read(trashControllerProvider.notifier);
      await notifier.load();

      notifier.toggleSelected(1);
      notifier.toggleSelected(2);
      notifier.clearSelection();
      expect(container.read(trashControllerProvider).selectedIds, isEmpty);

      final Completer<RestoreReport> completer = Completer<RestoreReport>();
      fake.onRestore = (List<int> ids) => completer.future;
      _selectAll(notifier, <int>[1]);
      final Future<void> pending = notifier.restoreSelected();
      expect(container.read(trashControllerProvider).restoring, isTrue);
      expect(container.read(trashControllerProvider).busy, isTrue);

      notifier.toggleSelected(2);
      notifier.clearSelection();
      expect(container.read(trashControllerProvider).selectedIds, <int>{1});

      completer.complete(
        restoreReport(
          items: <RestoreItem>[
            restoreItem(1, fileName: '素材1.jpg', state: 'succeeded'),
          ],
        ),
      );
      await pending;
      expect(container.read(trashControllerProvider).selectedIds, isEmpty);
    });
  });

  group('TrashNotifier restoreSelected', () {
    test('全成功：只移除 succeeded 并清空选择，不触发 emptyTrash', () async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[trashEntry(1), trashEntry(2)];
      final ProviderContainer container = _makeContainer(fake);
      final TrashNotifier notifier =
          container.read(trashControllerProvider.notifier);
      await notifier.load();
      _selectAll(notifier, <int>[1, 2]);

      await notifier.restoreSelected();
      final TrashUiState state = container.read(trashControllerProvider);
      expect(state.restoring, isFalse);
      expect(state.restoreError, isNull);
      expect(state.entries, isEmpty);
      expect(state.selectedIds, isEmpty);
      expect(state.restoreReport, isNotNull);
      expect(state.restoreReport!.restored, 2);
      expect(state.restoreReport!.failed, 0);
      expect(fake.restoreRequests, hasLength(1));
      expect(fake.restoreRequests.single, <int>[1, 2]);
      expect(fake.emptyCalls, 0);

      // 无选中项不再发请求。
      await notifier.restoreSelected();
      expect(fake.restoreCalls, 1);
    });

    test('部分失败 / 结果不明 / 未处理：只移除 succeeded，其余保留并保持选中',
        () async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[
          trashEntry(1),
          trashEntry(2),
          trashEntry(3),
          trashEntry(4),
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
          restoreItem(4, fileName: '素材4.jpg', state: 'skipped'),
        ],
      );
      final ProviderContainer container = _makeContainer(fake);
      final TrashNotifier notifier =
          container.read(trashControllerProvider.notifier);
      await notifier.load();
      _selectAll(notifier, <int>[1, 2, 3, 4]);

      await notifier.restoreSelected();
      final TrashUiState state = container.read(trashControllerProvider);
      expect(state.restoring, isFalse);
      expect(state.restoreError, isNull);
      expect(
        state.entries.map((TrashEntry entry) => entry.assetId),
        <int>[2, 3, 4],
      );
      expect(state.selectedIds, <int>{2, 3, 4});
      expect(state.restoreReport, isNotNull);
      expect(
        restoreReportSummary(state.restoreReport!),
        '已恢复 1 项，1 项失败（仍留在回收站）：素材2.jpg · 文件已不在原位置'
        '，1 项结果不明（可能已恢复，需核对）：需核对：素材3.jpg'
        '，1 项未处理',
      );
      expect(fake.restoreRequests.single, <int>[1, 2, 3, 4]);
      expect(fake.emptyCalls, 0);
    });

    test('后端整体拒绝：原样保留列表与选择，记录 restoreError', () async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[trashEntry(1), trashEntry(2)];
      fake.onRestore = (List<int> ids) async => throw const TeaAppError(
        code: TeaErrorCodes.conflict,
        message: '占用中',
        requestId: 'req-restore',
        durationMs: 0,
      );
      final ProviderContainer container = _makeContainer(fake);
      final TrashNotifier notifier =
          container.read(trashControllerProvider.notifier);
      await notifier.load();
      _selectAll(notifier, <int>[1, 2]);

      await notifier.restoreSelected();
      final TrashUiState state = container.read(trashControllerProvider);
      expect(state.restoring, isFalse);
      expect(
        state.entries.map((TrashEntry entry) => entry.assetId),
        <int>[1, 2],
      );
      expect(state.selectedIds, <int>{1, 2});
      expect(state.restoreReport, isNull);
      expect(state.restoreError, isNotNull);
      expect(state.restoreError!.code, TeaErrorCodes.conflict);
      expect(
        trashErrorText(state.restoreError!),
        '其他长任务正在执行：占用中',
      );
      expect(fake.restoreCalls, 1);
      expect(fake.emptyCalls, 0);
    });

    test('恢复进行中连点只调用一次，并阻止 purge / delete', () async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[trashEntry(1)];
      final Completer<RestoreReport> completer = Completer<RestoreReport>();
      fake.onRestore = (List<int> ids) => completer.future;
      final ProviderContainer container = _makeContainer(fake);
      final TrashNotifier notifier =
          container.read(trashControllerProvider.notifier);
      await notifier.load();
      notifier.toggleSelected(1);

      final Future<void> first = notifier.restoreSelected();
      await notifier.restoreSelected();
      expect(fake.restoreCalls, 1);
      expect(await notifier.purgeIds(<int>[1]), isNull);
      expect(
        await notifier.deleteAssets(<int>[1], DeleteStrategy.removeFromLibrary),
        isNull,
      );
      expect(fake.emptyCalls, 0);
      expect(fake.deleteCalls, 0);

      completer.complete(
        restoreReport(
          items: <RestoreItem>[
            restoreItem(1, fileName: '素材1.jpg', state: 'succeeded'),
          ],
        ),
      );
      await first;
      final TrashUiState state = container.read(trashControllerProvider);
      expect(state.restoring, isFalse);
      expect(state.entries, isEmpty);
      expect(state.selectedIds, isEmpty);
    });
  });

  group('TrashNotifier purgeIds', () {
    test('全成功：移除 succeeded 条目，选择 = 请求 ids 减已移除', () async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[
          trashEntry(1),
          trashEntry(2),
          trashEntry(3),
        ];
      final ProviderContainer container = _makeContainer(fake);
      final TrashNotifier notifier =
          container.read(trashControllerProvider.notifier);
      await notifier.load();
      _selectAll(notifier, <int>[1, 2, 3]);

      final EmptyReport? report = await notifier.purgeIds(<int>[1, 2]);
      final TrashUiState state = container.read(trashControllerProvider);
      expect(report, isNotNull);
      expect(report!.removed, 2);
      expect(state.purging, isFalse);
      expect(state.purgeError, isNull);
      expect(state.purgeReport, same(report));
      expect(state.lastPurgeIds, <int>[1, 2]);
      expect(
        state.entries.map((TrashEntry entry) => entry.assetId),
        <int>[3],
      );
      expect(state.selectedIds, isEmpty);
      expect(fake.emptyRequests, hasLength(1));
      expect(fake.emptyRequests.single, <int>[1, 2]);

      expect(await notifier.purgeIds(const <int>[]), isNull);
      expect(fake.emptyCalls, 1);
    });

    test('部分失败（H-09d）：失败/缺失/结果不明/未处理都保留并保持选中',
        () async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[
          trashEntry(1),
          trashEntry(2),
          trashEntry(3),
          trashEntry(4),
          trashEntry(5),
        ];
      fake.onEmpty = (List<int> ids) async => emptyReport(
        removed: 1,
        failed: 1,
        missing: 1,
        unknown: 1,
        skipped: 1,
        items: <EmptyItem>[
          emptyItem(1, fileName: '素材1.jpg', state: 'succeeded'),
          emptyItem(
            2,
            fileName: '素材2.jpg',
            state: 'failed',
            errorCode: 'PERMISSION_DENIED',
          ),
          emptyItem(3, fileName: '素材3.jpg', state: 'missing'),
          emptyItem(4, fileName: '素材4.jpg', state: 'outcome_unknown'),
          emptyItem(5, fileName: '素材5.jpg', state: 'skipped'),
        ],
      );
      final ProviderContainer container = _makeContainer(fake);
      final TrashNotifier notifier =
          container.read(trashControllerProvider.notifier);
      await notifier.load();
      _selectAll(notifier, <int>[1, 2, 3, 4, 5]);

      final EmptyReport? report =
          await notifier.purgeIds(<int>[1, 2, 3, 4, 5]);
      final TrashUiState state = container.read(trashControllerProvider);
      expect(report, isNotNull);
      expect(
        state.entries.map((TrashEntry entry) => entry.assetId),
        <int>[2, 3, 4, 5],
      );
      expect(state.selectedIds, <int>{2, 3, 4, 5});
      expect(
        emptyReportSummary(state.purgeReport!),
        '已永久删除 1 项，1 项失败（文件仍在），1 项文件本就不在原位置'
        '，1 项结果不明（需人工核对），1 项未处理',
      );
      expect(
        failedEmpties(state.purgeReport!).map((EmptyItem item) => item.assetId),
        <int>[2, 3, 4, 5],
      );
      expect(fake.emptyCalls, 1);
    });

    test('整体拒绝（H-09b APPROVAL_REQUIRED）：不改列表与选择，仅记录错误',
        () async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[trashEntry(1), trashEntry(2)];
      fake.onEmpty = (List<int> ids) async => throw const TeaAppError(
        code: teaErrorApprovalRequired,
        message: '需要单独确认',
        requestId: 'req-empty',
        durationMs: 0,
      );
      final ProviderContainer container = _makeContainer(fake);
      final TrashNotifier notifier =
          container.read(trashControllerProvider.notifier);
      await notifier.load();
      _selectAll(notifier, <int>[1, 2]);

      final EmptyReport? report = await notifier.purgeIds(<int>[1, 2]);
      final TrashUiState state = container.read(trashControllerProvider);
      expect(report, isNull);
      expect(state.purging, isFalse);
      expect(state.purgeReport, isNull);
      expect(state.purgeError, isNotNull);
      expect(state.purgeError!.code, teaErrorApprovalRequired);
      expect(
        trashErrorText(state.purgeError!),
        '永久清空需要单独确认，未执行删除：需要单独确认',
      );
      expect(
        state.entries.map((TrashEntry entry) => entry.assetId),
        <int>[1, 2],
      );
      expect(state.selectedIds, <int>{1, 2});
      expect(fake.emptyCalls, 1);
    });

    test('H-09c：只清请求冻结的 ids，不在请求内的新项保留', () async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[
          trashEntry(1),
          trashEntry(2),
          trashEntry(3),
        ];
      final ProviderContainer container = _makeContainer(fake);
      final TrashNotifier notifier =
          container.read(trashControllerProvider.notifier);
      await notifier.load();
      _selectAll(notifier, <int>[1, 2]);

      // 冻结 ids 为 [1, 2]；即使 id 3 在列表里也不会被带进 emptyTrash。
      final EmptyReport? report = await notifier.purgeIds(<int>[1, 2]);
      final TrashUiState state = container.read(trashControllerProvider);
      expect(report, isNotNull);
      expect(fake.emptyRequests.single, <int>[1, 2]);
      expect(
        state.entries.map((TrashEntry entry) => entry.assetId),
        <int>[3],
      );
      expect(state.selectedIds, isEmpty);
    });

    test('清空进行中连点只调用一次，并阻止 load / delete', () async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[trashEntry(1)];
      final Completer<EmptyReport> completer = Completer<EmptyReport>();
      fake.onEmpty = (List<int> ids) => completer.future;
      final ProviderContainer container = _makeContainer(fake);
      final TrashNotifier notifier =
          container.read(trashControllerProvider.notifier);
      await notifier.load();
      notifier.toggleSelected(1);
      final int listCallsBefore = fake.listCalls;

      final Future<EmptyReport?> first = notifier.purgeIds(<int>[1]);
      expect(container.read(trashControllerProvider).purging, isTrue);
      expect(await notifier.purgeIds(<int>[1]), isNull);
      expect(
        await notifier.deleteAssets(<int>[1], DeleteStrategy.removeFromLibrary),
        isNull,
      );
      await notifier.load();
      expect(fake.emptyCalls, 1);
      expect(fake.deleteCalls, 0);
      expect(fake.listCalls, listCallsBefore);

      completer.complete(
        emptyReport(
          items: <EmptyItem>[
            emptyItem(1, fileName: '素材1.jpg', state: 'succeeded'),
          ],
        ),
      );
      final EmptyReport? report = await first;
      expect(report, isNotNull);
      final TrashUiState state = container.read(trashControllerProvider);
      expect(state.purging, isFalse);
      expect(state.entries, isEmpty);
      expect(state.selectedIds, isEmpty);
    });
  });

  group('TrashNotifier deleteAssets 与反馈清理', () {
    test('成功与部分失败：返回 DeleteResult，不改回收站列表，不触发 emptyTrash',
        () async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[trashEntry(1), trashEntry(2)];
      fake.onDelete = (List<int> ids, DeleteStrategy strategy) async =>
          const DeleteResult(deleted: 1, failedFiles: <int>[2]);
      final ProviderContainer container = _makeContainer(fake);
      final TrashNotifier notifier =
          container.read(trashControllerProvider.notifier);
      await notifier.load();

      final DeleteResult? partial = await notifier.deleteAssets(
        <int>[1, 2],
        DeleteStrategy.deleteFile,
      );
      TrashUiState state = container.read(trashControllerProvider);
      expect(partial, isNotNull);
      expect(partial!.deleted, 1);
      expect(partial.failedFiles, <int>[2]);
      expect(fake.deleteRequests, hasLength(1));
      expect(fake.deleteRequests.single, <int>[1, 2]);
      expect(fake.deleteStrategies.single, DeleteStrategy.deleteFile);
      expect(state.deleting, isFalse);
      expect(state.deleteError, isNull);
      expect(state.deleteResult, same(partial));
      expect(
        state.entries.map((TrashEntry entry) => entry.assetId),
        <int>[1, 2],
      );
      expect(fake.emptyCalls, 0);

      fake.onDelete = (List<int> ids, DeleteStrategy strategy) async =>
          DeleteResult(deleted: ids.length, failedFiles: const <int>[]);
      final DeleteResult? success = await notifier.deleteAssets(
        <int>[1, 2],
        DeleteStrategy.removeFromLibrary,
      );
      state = container.read(trashControllerProvider);
      expect(success, isNotNull);
      expect(success!.deleted, 2);
      expect(success.failedFiles, isEmpty);
      expect(fake.deleteStrategies.last, DeleteStrategy.removeFromLibrary);
      expect(fake.emptyCalls, 0);

      expect(
        await notifier.deleteAssets(const <int>[], DeleteStrategy.deleteFile),
        isNull,
      );
      expect(fake.deleteCalls, 2);
    });

    test('整体拒绝：返回 null，保留 deleteError，不触发 emptyTrash', () async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[trashEntry(1)];
      fake.onDelete = (List<int> ids, DeleteStrategy strategy) async =>
          throw const TeaAppError(
            code: TeaErrorCodes.maintenanceActive,
            message: '维护中',
            requestId: 'req-delete',
            durationMs: 0,
          );
      final ProviderContainer container = _makeContainer(fake);
      final TrashNotifier notifier =
          container.read(trashControllerProvider.notifier);
      await notifier.load();

      final DeleteResult? result = await notifier.deleteAssets(
        <int>[1],
        DeleteStrategy.removeFromLibrary,
      );
      final TrashUiState state = container.read(trashControllerProvider);
      expect(result, isNull);
      expect(state.deleting, isFalse);
      expect(state.deleteResult, isNull);
      expect(state.deleteError, isNotNull);
      expect(state.deleteError!.code, TeaErrorCodes.maintenanceActive);
      expect(fake.deleteCalls, 1);
      expect(fake.emptyCalls, 0);
    });

    test('删除进行中连点只调用一次', () async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[trashEntry(1)];
      final Completer<DeleteResult> completer = Completer<DeleteResult>();
      fake.onDelete = (List<int> ids, DeleteStrategy strategy) =>
          completer.future;
      final ProviderContainer container = _makeContainer(fake);
      final TrashNotifier notifier =
          container.read(trashControllerProvider.notifier);

      final Future<DeleteResult?> first = notifier.deleteAssets(
        <int>[1],
        DeleteStrategy.removeFromLibrary,
      );
      expect(container.read(trashControllerProvider).deleting, isTrue);
      expect(
        await notifier.deleteAssets(
          <int>[1],
          DeleteStrategy.removeFromLibrary,
        ),
        isNull,
      );
      expect(fake.deleteCalls, 1);

      completer.complete(
        const DeleteResult(deleted: 1, failedFiles: <int>[]),
      );
      final DeleteResult? result = await first;
      expect(result, isNotNull);
      expect(container.read(trashControllerProvider).deleting, isFalse);
    });

    test('clearPurgeFeedback / clearDeleteFeedback 清掉反馈但不改列表选择',
        () async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..entries = <TrashEntry>[trashEntry(1), trashEntry(2)];
      final ProviderContainer container = _makeContainer(fake);
      final TrashNotifier notifier =
          container.read(trashControllerProvider.notifier);
      await notifier.load();
      _selectAll(notifier, <int>[1, 2]);

      await notifier.purgeIds(<int>[1]);
      await notifier.deleteAssets(<int>[2], DeleteStrategy.removeFromLibrary);
      TrashUiState state = container.read(trashControllerProvider);
      expect(state.purgeReport, isNotNull);
      expect(state.lastPurgeIds, <int>[1]);
      expect(state.deleteResult, isNotNull);

      notifier.clearPurgeFeedback();
      notifier.clearDeleteFeedback();
      state = container.read(trashControllerProvider);
      expect(state.purgeReport, isNull);
      expect(state.purgeError, isNull);
      expect(state.lastPurgeIds, isEmpty);
      expect(state.deleteResult, isNull);
      expect(state.deleteError, isNull);
      expect(
        state.entries.map((TrashEntry entry) => entry.assetId),
        <int>[2],
      );
      // purge 后选择 = 本次请求 ids 减已移除，其余项不自动选中。
      expect(state.selectedIds, isEmpty);
    });
  });
}
