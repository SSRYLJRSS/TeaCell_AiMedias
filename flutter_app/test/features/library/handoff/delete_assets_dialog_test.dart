import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/library/trash/trash.dart';

import '../../../helpers/pump_tea_app.dart';
import 'support.dart';

const ValueKey<String> _dialogKey = ValueKey<String>('delete-assets-dialog');
const ValueKey<String> _confirmKey = ValueKey<String>('delete-assets-confirm');
const ValueKey<String> _cancelKey = ValueKey<String>('delete-assets-cancel');
const ValueKey<String> _removeKey = ValueKey<String>('delete-strategy-remove');
const ValueKey<String> _fileKey = ValueKey<String>('delete-strategy-file');
const ValueKey<String> _errorKey = ValueKey<String>('delete-assets-error');
const ValueKey<String> _secondConfirmKey =
    ValueKey<String>('delete-assets-second-confirm');

Widget _hostDialog({
  required List<int> assetIds,
  required ValueChanged<List<int>> onDeleted,
  required VoidCallback onClose,
  DeleteStrategy initialStrategy = DeleteStrategy.removeFromLibrary,
}) {
  return Scaffold(
    body: DeleteAssetsDialog(
      assetIds: assetIds,
      initialStrategy: initialStrategy,
      onDeleted: onDeleted,
      onClose: onClose,
    ),
  );
}

Future<void> _pumpDialog(
  WidgetTester tester,
  FakeTrashGateway fake, {
  required List<int> assetIds,
  required ValueChanged<List<int>> onDeleted,
  required VoidCallback onClose,
  DeleteStrategy initialStrategy = DeleteStrategy.removeFromLibrary,
}) {
  return pumpTeaPage(
    tester,
    page: _hostDialog(
      assetIds: assetIds,
      onDeleted: onDeleted,
      onClose: onClose,
      initialStrategy: initialStrategy,
    ),
    overrides: <Override>[trashGatewayProvider.overrideWithValue(fake)],
  );
}

void main() {
  group('DeleteAssetsDialog 策略与二次确认', () {
    testWidgets('默认移入回收站：点击确认直接调用 deleteAssets(remove_from_library)，不触发 emptyTrash',
        (tester) async {
      final FakeTrashGateway fake = FakeTrashGateway();
      final List<List<int>> deleted = <List<int>>[];
      int closeCalls = 0;
      await _pumpDialog(
        tester,
        fake,
        assetIds: <int>[1, 2],
        onDeleted: deleted.add,
        onClose: () => closeCalls += 1,
      );

      expect(find.byKey(_dialogKey), findsOneWidget);
      expect(find.text('删除 2 项素材'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(_confirmKey),
          matching: find.text('确认删除'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(_secondConfirmKey), findsNothing);

      await tester.tap(find.byKey(_confirmKey));
      await tester.pumpAndSettle();

      expect(fake.deleteCalls, 1);
      expect(fake.deleteRequests.single, <int>[1, 2]);
      expect(fake.deleteStrategies.single, DeleteStrategy.removeFromLibrary);
      expect(fake.emptyCalls, 0);
      expect(deleted, <List<int>>[
        <int>[1, 2],
      ]);
      expect(closeCalls, 1);
      expect(find.byKey(_errorKey), findsNothing);
    });

    testWidgets('删除文件需二次确认：第一次只切确认态不调后端，切回策略会复位确认态',
        (tester) async {
      final FakeTrashGateway fake = FakeTrashGateway();
      final List<List<int>> deleted = <List<int>>[];
      int closeCalls = 0;
      await _pumpDialog(
        tester,
        fake,
        assetIds: <int>[1, 2],
        onDeleted: deleted.add,
        onClose: () => closeCalls += 1,
      );

      await tester.tap(find.byKey(_fileKey));
      await tester.pump();
      await tester.tap(find.byKey(_confirmKey));
      await tester.pump();

      expect(fake.deleteCalls, 0);
      expect(find.byKey(_secondConfirmKey), findsOneWidget);
      expect(
        find.text('二次确认：即将永久删除 2 个原始文件，此操作不可恢复！'),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(_confirmKey),
          matching: find.text('确认永久删除'),
        ),
        findsOneWidget,
      );

      // 切换回移入回收站：二次确认文案消失，按钮回到普通确认。
      await tester.tap(find.byKey(_removeKey));
      await tester.pump();
      expect(find.byKey(_secondConfirmKey), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(_confirmKey),
          matching: find.text('确认删除'),
        ),
        findsOneWidget,
      );
      expect(fake.deleteCalls, 0);

      // 再次选删除文件并完成两次确认后才调用 delete_file。
      await tester.tap(find.byKey(_fileKey));
      await tester.pump();
      await tester.tap(find.byKey(_confirmKey));
      await tester.pump();
      expect(fake.deleteCalls, 0);
      expect(find.byKey(_secondConfirmKey), findsOneWidget);

      await tester.tap(find.byKey(_confirmKey));
      await tester.pumpAndSettle();
      expect(fake.deleteCalls, 1);
      expect(fake.deleteStrategies.single, DeleteStrategy.deleteFile);
      expect(deleted, <List<int>>[
        <int>[1, 2],
      ]);
      expect(closeCalls, 1);
      expect(fake.emptyCalls, 0);
    });

    testWidgets('initialStrategy=deleteFile 时首击仍需二次确认', (tester) async {
      final FakeTrashGateway fake = FakeTrashGateway();
      final List<List<int>> deleted = <List<int>>[];
      int closeCalls = 0;
      await _pumpDialog(
        tester,
        fake,
        assetIds: <int>[7],
        onDeleted: deleted.add,
        onClose: () => closeCalls += 1,
        initialStrategy: DeleteStrategy.deleteFile,
      );

      await tester.tap(find.byKey(_confirmKey));
      await tester.pump();
      expect(fake.deleteCalls, 0);
      expect(find.byKey(_secondConfirmKey), findsOneWidget);

      await tester.tap(find.byKey(_confirmKey));
      await tester.pumpAndSettle();
      expect(fake.deleteCalls, 1);
      expect(fake.deleteRequests.single, <int>[7]);
      expect(fake.deleteStrategies.single, DeleteStrategy.deleteFile);
      expect(deleted, <List<int>>[
        <int>[7],
      ]);
      expect(closeCalls, 1);
    });
  });

  group('DeleteAssetsDialog 失败语义', () {
    testWidgets('H-05 部分文件删除失败：只回调成功 ids，失败项留在弹窗，重试只提交失败 ids',
        (tester) async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..onDelete = (List<int> ids, DeleteStrategy strategy) async =>
            const DeleteResult(deleted: 2, failedFiles: <int>[2]);
      final List<List<int>> deleted = <List<int>>[];
      int closeCalls = 0;
      await _pumpDialog(
        tester,
        fake,
        assetIds: <int>[1, 2, 3],
        onDeleted: deleted.add,
        onClose: () => closeCalls += 1,
        initialStrategy: DeleteStrategy.deleteFile,
      );

      await tester.tap(find.byKey(_confirmKey));
      await tester.pump();
      await tester.tap(find.byKey(_confirmKey));
      await tester.pumpAndSettle();

      expect(fake.deleteCalls, 1);
      expect(fake.deleteRequests.single, <int>[1, 2, 3]);
      expect(fake.deleteStrategies.single, DeleteStrategy.deleteFile);
      // 只有成功移除的 [1, 3] 回调给列表；失败的 2 不在里面。
      expect(deleted, <List<int>>[
        <int>[1, 3],
      ]);
      expect(closeCalls, 0);
      expect(find.byKey(_dialogKey), findsOneWidget);
      expect(find.byKey(_errorKey), findsOneWidget);
      expect(
        find.text('1 个文件删除失败（可能被占用），已从库中移除其余 2 项'),
        findsOneWidget,
      );
      expect(fake.emptyCalls, 0);

      // 重试只提交失败项 2；成功后回调并关闭。
      fake.onDelete = (List<int> ids, DeleteStrategy strategy) async =>
          DeleteResult(deleted: ids.length, failedFiles: const <int>[]);
      await tester.tap(find.byKey(_confirmKey));
      await tester.pumpAndSettle();

      expect(fake.deleteCalls, 2);
      expect(fake.deleteRequests.last, <int>[2]);
      expect(deleted, <List<int>>[
        <int>[1, 3],
        <int>[2],
      ]);
      expect(closeCalls, 1);
      expect(find.byKey(_errorKey), findsNothing);
      expect(fake.emptyCalls, 0);
    });

    testWidgets('整体拒绝：按 code 显示错误，不回调 onDeleted 不关闭，可重试成功',
        (tester) async {
      final FakeTrashGateway fake = FakeTrashGateway()
        ..onDelete = (List<int> ids, DeleteStrategy strategy) async =>
            throw const TeaAppError(
              code: TeaErrorCodes.conflict,
              message: '占用中',
              requestId: 'req-delete-all',
              durationMs: 0,
            );
      final List<List<int>> deleted = <List<int>>[];
      int closeCalls = 0;
      await _pumpDialog(
        tester,
        fake,
        assetIds: <int>[1, 2],
        onDeleted: deleted.add,
        onClose: () => closeCalls += 1,
      );

      await tester.tap(find.byKey(_confirmKey));
      await tester.pumpAndSettle();

      expect(fake.deleteCalls, 1);
      expect(deleted, isEmpty);
      expect(closeCalls, 0);
      expect(find.byKey(_dialogKey), findsOneWidget);
      expect(find.byKey(_errorKey), findsOneWidget);
      expect(find.text('其他长任务正在执行：占用中'), findsOneWidget);
      expect(fake.emptyCalls, 0);

      fake.onDelete = (List<int> ids, DeleteStrategy strategy) async =>
          DeleteResult(deleted: ids.length, failedFiles: const <int>[]);
      await tester.tap(find.byKey(_confirmKey));
      await tester.pumpAndSettle();
      expect(fake.deleteCalls, 2);
      expect(deleted, <List<int>>[
        <int>[1, 2],
      ]);
      expect(closeCalls, 1);
      expect(find.byKey(_errorKey), findsNothing);
    });

    testWidgets('删除进行中连点只调用一次，取消与策略切换被禁用', (tester) async {
      final FakeTrashGateway fake = FakeTrashGateway();
      final Completer<DeleteResult> completer = Completer<DeleteResult>();
      fake.onDelete = (List<int> ids, DeleteStrategy strategy) =>
          completer.future;
      final List<List<int>> deleted = <List<int>>[];
      int closeCalls = 0;
      await _pumpDialog(
        tester,
        fake,
        assetIds: <int>[1],
        onDeleted: deleted.add,
        onClose: () => closeCalls += 1,
      );

      await tester.tap(find.byKey(_confirmKey));
      await tester.tap(find.byKey(_confirmKey), warnIfMissed: false);
      await tester.pump();
      expect(fake.deleteCalls, 1);
      expect(
        find.descendant(
          of: find.byKey(_confirmKey),
          matching: find.text('删除中…'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(_cancelKey), warnIfMissed: false);
      await tester.tap(find.byKey(_fileKey), warnIfMissed: false);
      await tester.pump();
      expect(closeCalls, 0);
      expect(find.byKey(_dialogKey), findsOneWidget);

      completer.complete(
        const DeleteResult(deleted: 1, failedFiles: <int>[]),
      );
      await tester.pumpAndSettle();
      expect(fake.deleteCalls, 1);
      expect(fake.deleteStrategies.single, DeleteStrategy.removeFromLibrary);
      expect(closeCalls, 1);
      expect(deleted, <List<int>>[
        <int>[1],
      ]);
    });
  });

  group('showDeleteAssetsDialog helper', () {
    testWidgets('取消关闭弹窗不删除；确认后删除并回调', (tester) async {
      final FakeTrashGateway fake = FakeTrashGateway();
      final List<List<int>> deleted = <List<int>>[];
      late BuildContext hostContext;
      await pumpTeaPage(
        tester,
        page: Builder(
          builder: (BuildContext context) {
            hostContext = context;
            return const Scaffold(body: SizedBox.shrink());
          },
        ),
        overrides: <Override>[trashGatewayProvider.overrideWithValue(fake)],
      );

      unawaited(
        showDeleteAssetsDialog(
          context: hostContext,
          assetIds: <int>[4],
          onDeleted: deleted.add,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(_dialogKey), findsOneWidget);
      expect(find.text('删除 1 项素材'), findsOneWidget);

      await tester.tap(find.byKey(_cancelKey));
      await tester.pumpAndSettle();
      expect(find.byKey(_dialogKey), findsNothing);
      expect(fake.deleteCalls, 0);
      expect(deleted, isEmpty);

      unawaited(
        showDeleteAssetsDialog(
          context: hostContext,
          assetIds: <int>[4],
          onDeleted: deleted.add,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(_confirmKey));
      await tester.pumpAndSettle();

      expect(find.byKey(_dialogKey), findsNothing);
      expect(fake.deleteCalls, 1);
      expect(fake.deleteStrategies.single, DeleteStrategy.removeFromLibrary);
      expect(deleted, <List<int>>[
        <int>[4],
      ]);
      expect(fake.emptyCalls, 0);
    });
  });
}
