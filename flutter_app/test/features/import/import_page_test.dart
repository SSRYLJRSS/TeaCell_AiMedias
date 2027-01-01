import 'dart:async';

import 'package:cross_file/cross_file.dart' show FileSystemXDirectory;
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/features/import/import_models.dart';
import 'package:teacell_ai_media_manager/features/import/import_page.dart';

import '../../helpers/pump_tea_app.dart';
import 'import_test_support.dart';

Key _key(String value) => ValueKey<String>(value);

Future<void> _openConfirmDialog(WidgetTester tester) async {
  await tester.tap(find.byKey(_key('import-start-button')));
  await tester.pumpAndSettle();
  expect(find.byKey(_key('import-confirm-dialog')), findsOneWidget);
}

Future<void> _confirmImport(WidgetTester tester) async {
  await _openConfirmDialog(tester);
  await tester.tap(find.byKey(_key('import-confirm-submit')));
  await tester.pumpAndSettle();
  expect(find.byKey(_key('import-confirm-dialog')), findsNothing);
}

void main() {
  useFakeDesktopDropTransport();

  group('empty state and settings guidance', () {
    testWidgets(
      'renders left settings, drop zone, and actionable settings entry',
      (WidgetTester tester) async {
        final FakeImportGateway gateway = FakeImportGateway(libraryRoot: '');
        final List<String> calls = <String>[];
        await pumpImportPage(
          tester,
          gateway: gateway,
          onOpenSettings: () => calls.add('settings'),
        );
        expect(find.byType(ImportPage), findsOneWidget);
        expect(find.byKey(_key('import-drop-zone')), findsOneWidget);
        expect(find.text('把图片 / 视频拖到这里'), findsOneWidget);
        expect(find.text('支持文件夹递归，先入清单再确认；重复文件按内容识别，不会覆盖原素材。'), findsOneWidget);
        expect(find.byKey(_key('import-library-root-missing')), findsOneWidget);
        expect(find.text('请先设置素材总库位置，再选择或导入文件。'), findsOneWidget);
        expect(find.text('前往设置'), findsOneWidget);
        await tester.tap(find.text('前往设置'));
        await tester.pump();
        expect(calls, <String>['settings']);
        expect(find.text('图片 0 张'), findsOneWidget);
        expect(find.text('视频 0 个'), findsOneWidget);
        expect(find.text('共 0 项 · 0 KB'), findsOneWidget);
        expect(find.byKey(_key('import-collection-input')), findsOneWidget);
        expect(find.text('分库名称（需先在设置里配置总库）'), findsOneWidget);
        expect(find.text('等待添加文件'), findsOneWidget);
        expect(find.text('开始入库（0）'), findsOneWidget);
        expect(find.byKey(_key('import-handoff-plan')), findsNothing);
        expect(gateway.prepareCalls, isEmpty);
        expect(gateway.confirmCalls, isEmpty);
      },
    );

    testWidgets('does not render a dead settings button without a shell hook', (
      WidgetTester tester,
    ) async {
      final FakeImportGateway gateway = FakeImportGateway(libraryRoot: '');
      await pumpImportPage(tester, gateway: gateway);
      expect(find.byKey(_key('import-library-root-missing')), findsOneWidget);
      expect(find.text('前往设置'), findsNothing);
      expect(find.text('请先设置素材总库位置，再选择或导入文件。'), findsOneWidget);
    });

    testWidgets('settings read failure is readable and retry reloads it', (
      WidgetTester tester,
    ) async {
      final FakeImportGateway gateway = FakeImportGateway()
        ..libraryRootError = const BridgeFailure(
          code: 'INTERNAL',
          message: '设置文件损坏',
        );
      await pumpImportPage(tester, gateway: gateway);
      expect(find.byKey(_key('import-settings-error')), findsOneWidget);
      expect(find.textContaining('设置读取失败：'), findsOneWidget);
      expect(find.textContaining('设置文件损坏'), findsOneWidget);
      gateway.libraryRootError = null;
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();
      expect(find.byKey(_key('import-settings-error')), findsNothing);
      expect(find.byKey(_key('import-library-root-missing')), findsNothing);
      expect(find.text('分库名称（总库下新建文件夹）'), findsOneWidget);
    });
  });

  group('preflight only on pick and drop', () {
    testWidgets('picking files preflights and never calls confirmImport', (
      WidgetTester tester,
    ) async {
      final FakeImportGateway gateway = FakeImportGateway()
        ..pickedFiles = <String>['/pick/a.jpg', '/pick/b.mp4'];
      await pumpImportPage(tester, gateway: gateway);
      await tester.tap(find.byKey(_key('import-pick-files')));
      await tester.pumpAndSettle();
      expect(gateway.pickFilesArgs.single.title, '选择要导入的素材');
      expect(gateway.pickFilesArgs.single.extensions, isNotEmpty);
      expect(gateway.inspectCalls, <String>['/pick/a.jpg', '/pick/b.mp4']);
      expect(gateway.prepareCalls.single.paths, <String>[
        '/pick/a.jpg',
        '/pick/b.mp4',
      ]);
      expect(gateway.confirmCalls, isEmpty);
      expect(gateway.linkCalls, isEmpty);
      expect(find.byKey(_key('import-pending-list')), findsOneWidget);
      expect(find.text('图片 1 张'), findsOneWidget);
      expect(find.text('视频 1 个'), findsOneWidget);
      expect(find.text('共 2 项 · 4 KB'), findsOneWidget);
      expect(find.text('待入库 · 2 项'), findsOneWidget);
      expect(find.text('开始入库（2）'), findsOneWidget);
      expect(find.byKey(_key('import-handoff-plan')), findsOneWidget);
      expect(find.textContaining('待确认计划 · 2 项'), findsOneWidget);
      expect(gateway.savedDraft('conversation-1', 'import'), isNotNull);
    });

    testWidgets(
      'drag/drop deduplicates paths, accepts folders, and only preflights',
      (WidgetTester tester) async {
        final FakeImportGateway gateway = FakeImportGateway();
        await pumpImportPage(tester, gateway: gateway);
        await dropItems(tester, <DropItem>[
          DropFileItem.fromPath(r'C:\drop\a.jpg'),
          DropFileItem.fromPath(r'C:\drop\a.jpg'),
          DropFileItem.fromPath(r'C:\drop\b.mp4'),
          DropDirectoryItem(
            directory: FileSystemXDirectory(r'C:\drop\folder'),
            name: 'folder',
            localPath: r'C:\drop\folder',
          ),
        ]);
        expect(gateway.inspectCalls, <String>[
          r'C:\drop\a.jpg',
          r'C:\drop\b.mp4',
          r'C:\drop\folder',
        ]);
        expect(gateway.prepareCalls.length, 1);
        expect(gateway.prepareCalls.single.paths, <String>[
          r'C:\drop\a.jpg',
          r'C:\drop\b.mp4',
          r'C:\drop\folder',
        ]);
        expect(gateway.confirmCalls, isEmpty);
        expect(gateway.linkCalls, isEmpty);
        expect(gateway.getImportResultCalls, isEmpty);
        expect(find.text('共 3 项 · 6 KB'), findsOneWidget);
        expect(find.byKey(_key('import-drop-zone')), findsNothing);
        expect(find.byKey(_key('import-item-path-item-1')), findsOneWidget);
        expect(find.text(r'C:\drop\a.jpg'), findsOneWidget);
      },
    );

    testWidgets(
      'drop with only virtual content shows an honest local-path error',
      (WidgetTester tester) async {
        final FakeImportGateway gateway = FakeImportGateway();
        await pumpImportPage(tester, gateway: gateway);
        await dropItems(tester, <DropItem>[
          DropFileItem(
            file: XFile.fileSystem(path: '/virtual.jpg'),
            name: 'virtual.jpg',
          ),
        ]);
        expect(gateway.inspectCalls, isEmpty);
        expect(gateway.prepareCalls, isEmpty);
        expect(find.byKey(_key('import-error-banner')), findsOneWidget);
        expect(find.textContaining('没有可访问的本地文件路径'), findsOneWidget);
      },
    );
  });

  group('two-stage confirmation and rename builder', () {
    testWidgets(
      'start opens confirm dialog, back and Esc cancel, confirm submits',
      (WidgetTester tester) async {
        final FakeImportGateway gateway = FakeImportGateway();
        await pumpImportPage(tester, gateway: gateway);
        await dropPaths(tester, <String>['/photos/a.jpg', '/photos/b.jpg']);
        expect(gateway.confirmCalls, isEmpty);

        await _openConfirmDialog(tester);
        expect(gateway.confirmCalls, isEmpty);
        expect(find.text('确认入库'), findsOneWidget);
        expect(find.textContaining('2 项（图片 2 张 · 视频 0 个）'), findsOneWidget);
        expect(find.text('4 KB'), findsOneWidget);
        expect(find.text(r'C:\TeaCell\Library'), findsOneWidget);
        expect(find.text('不改名（保留原文件名）'), findsOneWidget);
        expect(find.text('确认入库（2）'), findsOneWidget);

        await tester.tap(find.byKey(_key('import-confirm-cancel')));
        await tester.pumpAndSettle();
        expect(find.byKey(_key('import-confirm-dialog')), findsNothing);
        expect(gateway.confirmCalls, isEmpty);
        expect(find.byKey(_key('import-pending-list')), findsOneWidget);

        await _openConfirmDialog(tester);
        expect(gateway.confirmCalls, isEmpty);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byKey(_key('import-confirm-dialog')), findsNothing);
        expect(gateway.confirmCalls, isEmpty);
        expect(find.byKey(_key('import-pending-list')), findsOneWidget);

        await _openConfirmDialog(tester);
        await tester.tap(find.byKey(_key('import-confirm-submit')));
        await tester.pumpAndSettle();
        expect(find.byKey(_key('import-confirm-dialog')), findsNothing);
        expect(gateway.confirmCalls.length, 1);
        expect(gateway.confirmCalls.single.planRef, 'plan-1');
        expect(find.byKey(_key('import-outcome')), findsOneWidget);
        expect(find.text('入库完成'), findsOneWidget);
        expect(find.text('新入库 2 · 重复 0 · 失败 0'), findsOneWidget);
        expect(find.byKey(_key('import-outcome-open-library')), findsNothing);
        expect(find.byKey(_key('import-drop-zone')), findsOneWidget);
        expect(gateway.linkCalls.single.reference, 'operation-1');
        expect(
          gateway.savedDraft('conversation-1', 'import')!['pendingPlanRefs'],
          isEmpty,
        );
      },
    );

    testWidgets(
      'collection and rename template persist and re-prepare before confirm',
      (WidgetTester tester) async {
        final FakeImportGateway gateway = FakeImportGateway();
        await pumpImportPage(tester, gateway: gateway);
        await dropPaths(tester, <String>['/photos/旅行 1.jpg']);
        await tester.enterText(
          find.byKey(_key('import-collection-input')),
          '旅行',
        );
        await tester.pumpAndSettle();
        expect(gateway.draftCalls.last.payload['collection'], '旅行');

        await tester.tap(find.byKey(_key('rename-token-{分库}')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(_key('rename-token-{原名}')));
        await tester.pumpAndSettle();
        expect(gateway.draftCalls.last.payload['renamePattern'], '{分库}_{原名}');
        expect(find.byKey(_key('rename-pattern-template')), findsOneWidget);
        expect(find.text('{分库}_{原名}'), findsOneWidget);
        expect(gateway.previewRenameCalls, isNotEmpty);
        expect(gateway.previewRenameCalls.last['collection'], '旅行');
        expect(gateway.previewRenameCalls.last['origStem'], '旅行 1');
        expect(find.textContaining('预览：旅行_旅行 1_001.jpg'), findsOneWidget);

        await _openConfirmDialog(tester);
        expect(find.text(r'C:\TeaCell\Library / 旅行'), findsOneWidget);
        expect(find.text('{分库}_{原名}'), findsWidgets);
        await tester.tap(find.byKey(_key('import-confirm-submit')));
        await tester.pumpAndSettle();

        expect(gateway.prepareCalls.length, 2);
        expect(gateway.prepareCalls.last.basePlanRef, 'plan-1');
        expect(gateway.prepareCalls.last.collection, '旅行');
        expect(gateway.prepareCalls.last.renamePattern, '{分库}_{原名}');
        expect(gateway.confirmCalls.single.planRef, 'plan-2');
        expect(gateway.plans['plan-2']!.targetCollection, '旅行');
        expect(find.text('入库完成'), findsOneWidget);
      },
    );
  });

  group('unsupported files and warnings', () {
    testWidgets(
      'unsupported dialog can dismiss or re-prepare without those files',
      (WidgetTester tester) async {
        final FakeImportGateway gateway = FakeImportGateway()
          ..unsupportedPaths.add('/drop/bad.txt')
          ..limitedPaths.add('/drop/raw.arw');
        await pumpImportPage(tester, gateway: gateway);
        await dropPaths(tester, <String>[
          '/drop/a.jpg',
          '/drop/bad.txt',
          '/drop/raw.arw',
        ]);
        expect(find.byKey(_key('import-unsupported-banner')), findsOneWidget);
        expect(find.text('无法入库'), findsOneWidget);
        expect(find.textContaining('可能受限'), findsNothing);
        expect(find.text('共 3 项 · 6 KB'), findsOneWidget);
        // Start is disabled while unsupported items remain.
        await tester.tap(find.byKey(_key('import-start-button')));
        await tester.pumpAndSettle();
        expect(find.byKey(_key('import-confirm-dialog')), findsNothing);
        expect(gateway.confirmCalls, isEmpty);

        final Finder action = find.descendant(
          of: find.byKey(_key('import-unsupported-banner')),
          matching: find.text('处理'),
        );
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(find.byKey(_key('import-unsupported-dialog')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(_key('import-unsupported-dialog')),
            matching: find.text('bad.txt'),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('当前版本禁止导入'), findsOneWidget);
        await tester.tap(find.byKey(_key('import-unsupported-dismiss')));
        await tester.pumpAndSettle();
        expect(find.byKey(_key('import-unsupported-dialog')), findsNothing);
        expect(gateway.prepareCalls.length, 1);

        await tester.tap(action);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(_key('import-unsupported-remove')));
        await tester.pumpAndSettle();
        expect(find.byKey(_key('import-unsupported-dialog')), findsNothing);
        expect(gateway.prepareCalls.length, 2);
        expect(gateway.prepareCalls.last.basePlanRef, 'plan-1');
        expect(gateway.prepareCalls.last.excludedItemRefs, <String>['item-2']);
        expect(gateway.confirmCalls, isEmpty);
        expect(find.byKey(_key('import-unsupported-banner')), findsNothing);
        expect(find.text('无法入库'), findsNothing);
        expect(find.text('bad.txt'), findsNothing);
        expect(find.text('raw.arw'), findsOneWidget);
        expect(find.text('共 2 项 · 4 KB'), findsOneWidget);
        expect(find.text('开始入库（2）'), findsOneWidget);
      },
    );

    testWidgets('warnings are sanitized and expandable without raw paths', (
      WidgetTester tester,
    ) async {
      final FakeImportGateway gateway = FakeImportGateway()
        ..scanBuilder = (List<String> paths, String taskId) => ImportScanResult(
          items: <ImportScanItem>[
            for (final String path in paths)
              ImportScanItem(path: path, kind: 'image', size: 2048),
          ],
          warnings: <String>[r'C:\secret\private.jpg 无法读取：底层错误堆栈'],
        );
      await pumpImportPage(tester, gateway: gateway);
      await dropPaths(tester, <String>['/photos/a.jpg']);
      expect(find.byKey(_key('import-warnings-summary')), findsOneWidget);
      expect(find.text('扫描时跳过或遇到 1 项，请确认后再入库。'), findsOneWidget);
      expect(find.textContaining('secret'), findsNothing);
      await tester.tap(find.byKey(_key('import-warnings-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('扫描提示 1：有文件无法读取或已跳过'), findsOneWidget);
      expect(find.textContaining('private.jpg'), findsNothing);
      expect(find.textContaining('底层错误堆栈'), findsNothing);
    });

    testWidgets(
      'prepare failure shows readable code-based copy, not raw error',
      (WidgetTester tester) async {
        final FakeImportGateway gateway = FakeImportGateway()
          ..inspectError = const BridgeFailure(
            code: 'GRANT_REVOKED',
            message: 'raw grant backend detail',
          );
        await pumpImportPage(tester, gateway: gateway);
        await dropPaths(tester, <String>['/photos/a.jpg']);
        expect(find.byKey(_key('import-error-banner')), findsOneWidget);
        expect(find.text('目录读取授权已失效，请重新选择或授权该目录。'), findsOneWidget);
        expect(find.textContaining('raw grant backend detail'), findsNothing);
        expect(gateway.confirmCalls, isEmpty);
      },
    );
  });

  group('cancel, resume, outcome and retry', () {
    testWidgets('cancel preparation from the bar forwards the exact task id', (
      WidgetTester tester,
    ) async {
      final FakeImportGateway gateway = FakeImportGateway();
      await pumpImportPage(tester, gateway: gateway);
      final Completer<void> blocker = Completer<void>();
      gateway.prepareBlocker = blocker;
      final DropTarget target = tester.widget<DropTarget>(
        find.byType(DropTarget),
      );
      await target.onDrop(
        DropDetails(
          items: <DropItem>[DropFileItem.fromPath('/slow/a.jpg')],
          localPosition: const Offset(10, 10),
          globalPosition: const Offset(10, 10),
          operation: DropOperation.copy,
        ),
      );
      for (int turn = 0; turn < 100 && gateway.prepareCalls.isEmpty; turn++) {
        await tester.pump();
      }
      expect(gateway.prepareCalls.length, 1);
      final String taskId = gateway.prepareCalls.single.taskId;
      expect(find.byKey(_key('import-cancel-preparing')), findsOneWidget);
      expect(find.text('正在准备…'), findsOneWidget);
      await tester.tap(find.byKey(_key('import-cancel-preparing')));
      await tester.pump();
      expect(gateway.cancelPrepareCalls, <String>[taskId]);
      blocker.complete();
      gateway.prepareBlocker = null;
      await tester.pumpAndSettle();
      expect(find.byKey(_key('import-pending-list')), findsNothing);
      expect(find.byKey(_key('import-drop-zone')), findsOneWidget);
      expect(gateway.confirmCalls, isEmpty);
    });

    testWidgets('running operation cancels and later resumes the exact ref', (
      WidgetTester tester,
    ) async {
      final FakeImportGateway gateway = FakeImportGateway()
        ..confirmOperationState = 'running';
      await pumpImportPage(tester, gateway: gateway);
      await dropPaths(tester, <String>['/photos/a.jpg', '/photos/b.jpg']);
      await _confirmImport(tester);
      expect(gateway.confirmCalls.single.planRef, 'plan-1');
      expect(find.textContaining('正在入库 · 已处理 0 / 2'), findsOneWidget);
      expect(find.byKey(_key('import-cancel-operation')), findsOneWidget);
      expect(gateway.getImportResultCalls, isEmpty);

      await tester.tap(find.byKey(_key('import-cancel-operation')));
      await tester.pumpAndSettle();
      expect(gateway.cancelOperationCalls, <String>['operation-1']);
      expect(find.text('已取消'), findsOneWidget);
      expect(gateway.getImportResultCalls, <String>['operation-1']);
      expect(find.byKey(_key('import-outcome-resume')), findsOneWidget);

      await tester.tap(find.byKey(_key('import-outcome-resume')));
      await tester.pumpAndSettle();
      expect(gateway.resumeOperationCalls, <String>['operation-1']);
      expect(find.textContaining('正在入库 · 已处理 0 / 2'), findsOneWidget);
      expect(find.byKey(_key('import-cancel-operation')), findsOneWidget);
    });

    testWidgets(
      'terminal outcome shows duplicates and readable per-file failures',
      (WidgetTester tester) async {
        final FakeImportGateway gateway = FakeImportGateway()
          ..resultBuilder = (String operationId, ImportPlan plan) =>
              const ImportResultView(
                sourceStepRef: 'step-1',
                imported: 1,
                duplicates: 1,
                duplicateItems: <ImportDuplicateView>[
                  ImportDuplicateView(
                    itemRef: 'dup-1',
                    displayName: '重复的花.jpg',
                  ),
                ],
                failed: 2,
                failures: <ImportFailureView>[
                  ImportFailureView(
                    itemRef: 'bad-1',
                    displayName: 'locked.jpg',
                    state: 'failed',
                    errorCode: 'FILE_LOCKED',
                  ),
                  ImportFailureView(
                    itemRef: 'bad-2',
                    displayName: 'unknown.jpg',
                    state: 'outcome_unknown',
                    errorCode: 'OUTCOME_UNKNOWN',
                  ),
                ],
              );
        await pumpImportPage(tester, gateway: gateway, onOpenLibrary: () {});
        await dropPaths(tester, <String>['/photos/a.jpg']);
        await _confirmImport(tester);
        expect(find.text('新入库 1 · 重复 1 · 失败 2'), findsOneWidget);
        expect(find.byKey(_key('import-duplicates')), findsOneWidget);
        expect(find.text('重复的花.jpg'), findsOneWidget);
        expect(find.byKey(_key('import-failures')), findsOneWidget);
        expect(find.byKey(_key('import-failure-bad-1')), findsOneWidget);
        expect(
          find.text('locked.jpg · 失败 · 文件正被其他程序占用，请关闭后重试'),
          findsOneWidget,
        );
        expect(find.textContaining('unknown.jpg · 结果未知'), findsOneWidget);
        expect(find.textContaining('FILE_LOCKED'), findsNothing);
        expect(find.textContaining('OUTCOME_UNKNOWN'), findsNothing);
        expect(find.byKey(_key('import-outcome-open-library')), findsOneWidget);
      },
    );

    testWidgets(
      'result detail read failure offers retry and then shows counts',
      (WidgetTester tester) async {
        final FakeImportGateway gateway = FakeImportGateway();
        await pumpImportPage(tester, gateway: gateway);
        await dropPaths(tester, <String>['/photos/a.jpg', '/photos/b.jpg']);
        gateway.getImportResultError = const BridgeFailure(
          code: 'INTERNAL',
          message: '明细暂时不可用',
        );
        await _confirmImport(tester);
        expect(find.byKey(_key('import-outcome-result-note')), findsOneWidget);
        expect(find.textContaining('结果明细读取失败'), findsOneWidget);
        expect(find.byKey(_key('import-outcome-retry-result')), findsOneWidget);
        expect(gateway.confirmCalls.length, 1);
        gateway.getImportResultError = null;
        await tester.tap(find.byKey(_key('import-outcome-retry-result')));
        await tester.pumpAndSettle();
        expect(gateway.getImportResultCalls.length, 2);
        expect(find.text('新入库 2 · 重复 0 · 失败 0'), findsOneWidget);
        expect(find.byKey(_key('import-outcome-retry-result')), findsNothing);
      },
    );

    testWidgets('outcome_unknown never offers resume and explains why', (
      WidgetTester tester,
    ) async {
      final FakeImportGateway gateway = FakeImportGateway()
        ..confirmOperationState = 'outcome_unknown';
      await pumpImportPage(tester, gateway: gateway);
      await dropPaths(tester, <String>['/photos/a.jpg']);
      await _confirmImport(tester);
      expect(find.text('结果待核对'), findsOneWidget);
      expect(find.byKey(_key('import-outcome-unknown-note')), findsOneWidget);
      expect(find.text('结果待核对：不能直接继续，请先核对受理结果。'), findsOneWidget);
      expect(find.byKey(_key('import-outcome-resume')), findsNothing);
      expect(find.text('继续入库'), findsNothing);
      expect(gateway.resumeOperationCalls, isEmpty);
    });

    testWidgets('uncertain submission keeps key and bar retry reuses it', (
      WidgetTester tester,
    ) async {
      final FakeImportGateway gateway = FakeImportGateway()
        ..confirmError = const BridgeFailure(
          code: 'TIMEOUT',
          message: 'response lost',
        );
      await pumpImportPage(tester, gateway: gateway);
      await dropPaths(tester, <String>['/photos/a.jpg']);
      await _confirmImport(tester);
      expect(gateway.confirmCalls.length, 1);
      final String key = gateway.confirmCalls.single.idempotencyKey;
      expect(find.byKey(_key('import-uncertain-banner')), findsOneWidget);
      expect(find.byKey(_key('import-error-banner')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(_key('import-uncertain-banner')),
          matching: find.textContaining('不会重复入库'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(_key('import-retry-uncertain')), findsOneWidget);
      expect(find.byKey(_key('import-outcome')), findsNothing);

      gateway.confirmError = null;
      await tester.tap(find.byKey(_key('import-retry-uncertain')));
      await tester.pumpAndSettle();
      expect(gateway.confirmCalls.length, 2);
      expect(gateway.confirmCalls.last.idempotencyKey, key);
      expect(gateway.confirmCalls.last.planRef, 'plan-1');
      expect(find.byKey(_key('import-uncertain-banner')), findsNothing);
      expect(find.byKey(_key('import-error-banner')), findsNothing);
      expect(find.byKey(_key('import-outcome')), findsOneWidget);
      expect(find.text('入库完成'), findsOneWidget);
    });

    testWidgets('clear pending list asks nothing of the backend', (
      WidgetTester tester,
    ) async {
      final FakeImportGateway gateway = FakeImportGateway();
      await pumpImportPage(tester, gateway: gateway);
      await dropPaths(tester, <String>['/photos/a.jpg']);
      await tester.tap(find.byKey(_key('import-clear-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(_key('import-drop-zone')), findsOneWidget);
      expect(gateway.confirmCalls, isEmpty);
      expect(
        gateway.savedDraft('conversation-1', 'import')!['pendingPlanRefs'],
        isEmpty,
      );
    });
  });

  group('handoff to assistant and remembered directories', () {
    testWidgets(
      'handoffPlan links only and reports the conversation via callback',
      (WidgetTester tester) async {
        final FakeImportGateway gateway = FakeImportGateway();
        final List<String> opened = <String>[];
        await pumpImportPage(
          tester,
          gateway: gateway,
          onOpenAssistant: opened.add,
        );
        await dropPaths(tester, <String>['/photos/a.jpg']);
        expect(gateway.confirmCalls, isEmpty);
        expect(find.byKey(_key('import-handoff-plan')), findsOneWidget);
        await tester.tap(find.byKey(_key('import-handoff-plan')));
        await tester.pumpAndSettle();
        expect(gateway.linkCalls.length, 1);
        expect(gateway.linkCalls.single.kind, 'plan');
        expect(gateway.linkCalls.single.reference, 'plan-1');
        expect(gateway.linkCalls.single.conversationRef, 'conversation-1');
        expect(gateway.confirmCalls, isEmpty);
        expect(gateway.prepareCalls.length, 1);
        expect(opened, <String>['conversation-1']);
        expect(find.byKey(_key('import-handoff-banner')), findsOneWidget);
        expect(find.textContaining('待确认计划 plan-1 已关联到工作台会话'), findsOneWidget);
        expect(find.byKey(_key('import-pending-list')), findsOneWidget);
      },
    );

    testWidgets(
      'multiple pending plans open a handoff picker and link the chosen one',
      (WidgetTester tester) async {
        final FakeImportGateway gateway = FakeImportGateway();
        final List<String> opened = <String>[];
        await pumpImportPage(
          tester,
          gateway: gateway,
          onOpenAssistant: opened.add,
        );
        await dropPaths(tester, <String>['/photos/a.jpg']);
        await dropPaths(tester, <String>['/photos/b.jpg']);
        expect(gateway.plans.length, 2);
        expect(find.text('交给助手（2 份待确认计划）'), findsOneWidget);
        await tester.tap(find.byKey(_key('import-handoff-plan')));
        await tester.pumpAndSettle();
        expect(find.byKey(_key('import-handoff-dialog')), findsOneWidget);
        expect(find.byKey(_key('import-handoff-plan-1')), findsOneWidget);
        expect(find.byKey(_key('import-handoff-plan-2')), findsOneWidget);
        await tester.tap(find.byKey(_key('import-handoff-plan-2')));
        await tester.pumpAndSettle();
        expect(find.byKey(_key('import-handoff-dialog')), findsNothing);
        expect(gateway.linkCalls.single.reference, 'plan-2');
        expect(opened, <String>['conversation-1']);
        expect(gateway.confirmCalls, isEmpty);
        expect(find.byKey(_key('import-outcome')), findsNothing);
      },
    );

    testWidgets(
      'handoffOperation links the accepted operation without resubmitting',
      (WidgetTester tester) async {
        final FakeImportGateway gateway = FakeImportGateway();
        final List<String> opened = <String>[];
        await pumpImportPage(
          tester,
          gateway: gateway,
          onOpenAssistant: opened.add,
        );
        await dropPaths(tester, <String>['/photos/a.jpg']);
        await _confirmImport(tester);
        expect(gateway.confirmCalls.length, 1);
        expect(gateway.linkCalls.length, 1);
        expect(gateway.linkCalls.single.kind, 'operation');
        opened.clear();
        await tester.tap(find.byKey(_key('import-outcome-handoff')));
        await tester.pumpAndSettle();
        expect(gateway.linkCalls.length, 2);
        expect(gateway.linkCalls.last.kind, 'operation');
        expect(gateway.linkCalls.last.reference, 'operation-1');
        expect(gateway.confirmCalls.length, 1);
        expect(opened, <String>['conversation-1']);
        expect(find.byKey(_key('import-handoff-banner')), findsOneWidget);
        expect(
          find.textContaining('入库操作 operation-1 已关联到工作台会话'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'remembered directory reuses its grant and remember toggle persists',
      (WidgetTester tester) async {
        final FakeImportGateway gateway = FakeImportGateway()
          ..directoryGrants = <DirectoryGrant>[
            const DirectoryGrant(
              grantRef: 'grant-1',
              directoryRef: 'dir-1',
              displayName: '旅行照片',
              displayPath: r'D:\旅行',
              purpose: 'import_source',
              available: true,
            ),
            const DirectoryGrant(
              grantRef: 'grant-old',
              displayName: '旧目录',
              displayPath: r'E:\旧目录',
              purpose: 'import_source',
              available: false,
            ),
          ]
          ..sourceRefPaths['dir-1'] = <String>['/dir-1/a.jpg', '/dir-1/b.jpg']
          ..pickDirectoryResult = const DirectoryGrant(
            grantRef: 'grant-new',
            directoryRef: 'dir-new',
            displayName: '新目录',
            displayPath: r'D:\新目录',
            purpose: 'import_source',
            available: true,
          )
          ..sourceRefPaths['dir-new'] = <String>['/dir-new/c.jpg'];
        await pumpImportPage(tester, gateway: gateway);
        expect(find.byKey(_key('import-remembered-grant-1')), findsOneWidget);
        expect(find.text('旧目录（已不可用）'), findsOneWidget);
        await tester.tap(find.byKey(_key('import-remembered-grant-1')));
        await tester.pumpAndSettle();
        expect(gateway.reissueDirectoryGrantCalls, <String>['grant-1']);
        expect(gateway.prepareCalls.single.sourceRef, 'dir-1');
        expect(gateway.prepareCalls.single.paths, isEmpty);
        expect(gateway.confirmCalls, isEmpty);
        expect(find.text('共 2 项 · 4 KB'), findsOneWidget);

        await tester.tap(find.byKey(_key('import-remember-switch')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(_key('import-add-folder')));
        await tester.pumpAndSettle();
        expect(gateway.pickDirectoryCalls.last.purpose, 'import_source');
        expect(gateway.pickDirectoryCalls.last.remembered, isTrue);
        expect(gateway.prepareCalls.last.sourceRef, 'dir-new');
        expect(find.byKey(_key('import-remembered-grant-new')), findsOneWidget);

        await tester.tap(find.byKey(_key('import-remember-switch')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(_key('import-add-folder')));
        await tester.pumpAndSettle();
        expect(gateway.pickDirectoryCalls.last.remembered, isFalse);
      },
    );
  });

  group('responsive layout and theme', () {
    for (final ({String name, Size size}) viewport
        in <({String name, Size size})>[
          (name: 'compact 960x640', size: TeaTestViewport.compact),
          (name: 'laptop 1366x768', size: TeaTestViewport.laptop),
          (name: 'fullHD 1920x1080', size: TeaTestViewport.fullHd),
        ]) {
      for (final ThemeMode mode in <ThemeMode>[
        ThemeMode.light,
        ThemeMode.dark,
      ]) {
        testWidgets('no overflow at ${viewport.name} in ${mode.name} theme', (
          WidgetTester tester,
        ) async {
          final FakeImportGateway gateway = FakeImportGateway()
            ..limitedPaths.add('/photos/raw.arw')
            ..sizes['/photos/raw.arw'] = 3 << 20;
          await pumpImportPage(
            tester,
            gateway: gateway,
            size: viewport.size,
            themeMode: mode,
          );
          expect(
            Theme.of(tester.element(find.byType(ImportPage))).brightness,
            mode == ThemeMode.dark ? Brightness.dark : Brightness.light,
          );
          await dropPaths(tester, <String>[
            '/photos/旅行 特别版 #1 😀.jpg',
            '/photos/raw.arw',
            '/photos/a_very_long_file_name_${'长' * 80}.jpg',
            '/photos/clip.mp4',
          ]);
          expect(tester.takeException(), isNull);
          expect(find.text('共 4 项 · 3.0 MB'), findsOneWidget);
          expect(find.byKey(_key('import-pending-list')), findsOneWidget);
          expect(find.byKey(_key('import-action-bar')), findsOneWidget);
          expect(find.byKey(_key('import-drop-zone')), findsNothing);
          // Selected rename tokens with wrap must also fit the compact height.
          await tester.tap(find.byKey(_key('rename-token-{分库}')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(_key('rename-token-{日期}')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(_key('rename-token-SEQ')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(find.byKey(_key('rename-seq-digits')), findsOneWidget);
        });
      }
    }
  });
}
