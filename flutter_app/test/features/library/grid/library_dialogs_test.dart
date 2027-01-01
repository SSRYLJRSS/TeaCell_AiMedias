import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/library/dialogs/library_dialogs.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_backend.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_models.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_selection.dart';

import '../../../helpers/pump_tea_app.dart';
import 'support.dart';

Future<void> pumpDialog(
  WidgetTester tester,
  Widget dialog,
  FakeLibraryBackend backend, {
  SelectionContract? selection,
}) async {
  await pumpTeaPage(
    tester,
    page: Scaffold(body: dialog),
    overrides: <Override>[
      libraryBackendProvider.overrideWithValue(backend),
      if (selection != null)
        librarySelectionContractProvider.overrideWithValue(selection),
    ],
  );
}

TeaButton buttonByKey(WidgetTester tester, String key) {
  return tester.widget<TeaButton>(find.byKey(ValueKey<String>(key)));
}

void main() {
  group('TagAssignDialog 打标弹窗', () {
    testWidgets('按后端分面排序分组、排除系统标签并显示计数', (tester) async {
      final LibraryTag greenTea = buildTag(
        1,
        '绿茶',
        facetKey: 'scene',
        totalCount: 3,
        path: '场景/绿茶',
      );
      final LibraryTag quiet = buildTag(
        2,
        '安静',
        facetKey: 'mood',
        totalCount: 1,
      );
      final LibraryTag system = buildTag(9, '系统标签', isSystem: true);
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
        tagTree: <LibraryTagNode>[
          buildNode(system),
          buildNode(quiet),
          buildNode(greenTea),
        ],
        tagFacets: <LibraryTagFacet>[
          buildFacet('scene', '场景', sortOrder: 0),
          buildFacet('mood', '情绪', sortOrder: 1),
        ],
      );
      await pumpDialog(
        tester,
        const TagAssignDialog(assetIds: <int>[1]),
        backend,
      );
      expect(
        find.byKey(const ValueKey<String>('tag-option-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('tag-option-2')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey<String>('tag-option-9')), findsNothing);
      expect(find.text('场景/绿茶'), findsOneWidget);
      expect(find.text('安静'), findsOneWidget);
      final Finder sceneGroup = find.byKey(
        const ValueKey<String>('tag-group-scene'),
      );
      final Finder moodGroup = find.byKey(
        const ValueKey<String>('tag-group-mood'),
      );
      expect(sceneGroup, findsOneWidget);
      expect(moodGroup, findsOneWidget);
      expect(find.text('场景'), findsWidgets);
      expect(find.text('情绪'), findsWidgets);
      final double sceneY = tester.getTopLeft(sceneGroup).dy;
      final double moodY = tester.getTopLeft(moodGroup).dy;
      expect(sceneY, lessThan(moodY));
    });

    testWidgets('搜索按名称、路径、别名过滤并显示无匹配提示', (tester) async {
      final LibraryTag greenTea = buildTag(
        1,
        '绿茶',
        facetKey: 'scene',
        path: '场景/绿茶',
      );
      final LibraryTag quiet = buildTag(
        2,
        '安静',
        facetKey: 'mood',
        aliases: const <String>['quiet-alias'],
      );
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
        tagTree: <LibraryTagNode>[buildNode(greenTea), buildNode(quiet)],
        tagFacets: <LibraryTagFacet>[
          buildFacet('scene', '场景'),
          buildFacet('mood', '情绪'),
        ],
      );
      await pumpDialog(
        tester,
        const TagAssignDialog(assetIds: <int>[1]),
        backend,
      );
      final Finder search = find.byKey(
        const ValueKey<String>('tag-assign-search'),
      );
      await tester.enterText(search, '场景');
      await tester.pump();
      expect(
        find.byKey(const ValueKey<String>('tag-option-1')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey<String>('tag-option-2')), findsNothing);
      await tester.enterText(search, 'quiet-alias');
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('tag-option-1')), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('tag-option-2')),
        findsOneWidget,
      );
      await tester.enterText(search, '不存在');
      await tester.pump();
      expect(find.text('还没有可匹配的标签，先在下方新建一个'), findsOneWidget);
    });

    testWidgets('勾选标签批量挂上：调用控制器、清空选择并关闭', (tester) async {
      final LibraryTag tea = buildTag(1, '茶');
      final LibraryTag red = buildTag(2, '红');
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1), buildAsset(2)],
        tagTree: <LibraryTagNode>[buildNode(tea), buildNode(red)],
        tagFacets: <LibraryTagFacet>[buildFacet('custom', '自定义')],
      );
      final FakeSelectionContract selection = FakeSelectionContract(
        selected: <int>{1, 2},
      );
      addTearDown(selection.dispose);
      bool closed = false;
      await pumpDialog(
        tester,
        TagAssignDialog(onClose: () => closed = true),
        backend,
        selection: selection,
      );
      expect(find.text('为 2 项素材挂标签'), findsOneWidget);
      expect(buttonByKey(tester, 'tag-assign-apply').onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey<String>('tag-option-1')));
      await tester.tap(find.byKey(const ValueKey<String>('tag-option-2')));
      await tester.pump();
      expect(find.text('挂上 2 个标签'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('tag-assign-apply')));
      await tester.pumpAndSettle();
      expect(closed, isTrue);
      expect(backend.assignCalls.single.tagIds, <int>[1, 2]);
      expect(backend.assignCalls.single.assetIds.toSet(), <int>{1, 2});
      expect(selection.snapshot.selected, isEmpty);
      expect(backend.assets[0].tags.length, 2);
      expect(backend.assets[1].tags.length, 2);
    });

    testWidgets('显式目标列表优先于当前选择', (tester) async {
      final LibraryTag tea = buildTag(1, '茶');
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1), buildAsset(2)],
        tagTree: <LibraryTagNode>[buildNode(tea)],
      );
      final FakeSelectionContract selection = FakeSelectionContract(
        selected: <int>{1, 2},
      );
      addTearDown(selection.dispose);
      bool closed = false;
      await pumpDialog(
        tester,
        TagAssignDialog(assetIds: const <int>[2], onClose: () => closed = true),
        backend,
        selection: selection,
      );
      expect(find.text('为 1 项素材挂标签'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('tag-option-1')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('tag-assign-apply')));
      await tester.pumpAndSettle();
      expect(closed, isTrue);
      expect(backend.assignCalls.single.assetIds, <int>[2]);
      expect(backend.assignCalls.single.tagIds, <int>[1]);
    });

    testWidgets('新建标签默认 custom，可选择分面并勾选', (tester) async {
      final LibraryTag tea = buildTag(1, '茶', facetKey: 'custom');
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
        tagTree: <LibraryTagNode>[buildNode(tea)],
        tagFacets: <LibraryTagFacet>[
          buildFacet('custom', '自定义', sortOrder: 0),
          buildFacet('scene', '场景', sortOrder: 1),
        ],
      );
      bool closed = false;
      await pumpDialog(
        tester,
        TagAssignDialog(assetIds: const <int>[1], onClose: () => closed = true),
        backend,
      );
      final Finder newInput = find.byKey(
        const ValueKey<String>('tag-assign-new-input'),
      );
      await tester.enterText(newInput, '新茶');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('tag-assign-new')));
      await tester.pumpAndSettle();
      expect(backend.createTagCalls.single.name, '新茶');
      expect(backend.createTagCalls.single.facetKey, 'custom');
      expect(
        find.byKey(const ValueKey<String>('tag-option-9000')),
        findsOneWidget,
      );
      expect(find.text('挂上 1 个标签'), findsOneWidget);

      await tester.enterText(newInput, '场景新标签');
      await tester.pump();
      await tester.tap(
        find.byKey(const ValueKey<String>('tag-assign-facet-scene')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('tag-assign-new')));
      await tester.pumpAndSettle();
      expect(backend.createTagCalls.last.name, '场景新标签');
      expect(backend.createTagCalls.last.facetKey, 'scene');
      expect(find.text('挂上 2 个标签'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('tag-assign-apply')));
      await tester.pumpAndSettle();
      expect(closed, isTrue);
      expect(backend.assignCalls.single.tagIds, <int>[9000, 9001]);
    });

    testWidgets('创建失败与打标失败按 TeaAppError.code 提示并保持打开', (tester) async {
      final LibraryTag tea = buildTag(1, '茶');
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
        tagTree: <LibraryTagNode>[buildNode(tea)],
      );
      backend.onCreateCanonicalTag =
          (String name, String facetKey, int? id) async {
            throw const BridgeFailure(
              code: TeaErrorCodes.conflict,
              message: '同名标签已存在',
            );
          };
      backend.onAssignTags = (List<int> assetIds, List<int> tagIds) async {
        throw const BridgeFailure(
          code: TeaErrorCodes.maintenanceActive,
          message: '维护中',
        );
      };
      bool closed = false;
      await pumpDialog(
        tester,
        TagAssignDialog(assetIds: const <int>[1], onClose: () => closed = true),
        backend,
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('tag-assign-new-input')),
        '新茶',
      );
      await tester.tap(find.byKey(const ValueKey<String>('tag-assign-new')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('tag-assign-error')),
        findsOneWidget,
      );
      expect(find.text('同名标签已存在'), findsOneWidget);
      expect(closed, isFalse);

      await tester.tap(find.byKey(const ValueKey<String>('tag-option-1')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('tag-assign-apply')));
      await tester.pumpAndSettle();
      expect(find.text('总仓正在维护，暂时无法打标。'), findsOneWidget);
      expect(closed, isFalse);
      expect(
        find.byKey(const ValueKey<String>('tag-assign-dialog')),
        findsOneWidget,
      );
    });

    testWidgets('空选集挂标签已勾选时提示没有可打标素材；取消触发关闭', (tester) async {
      final LibraryTag tea = buildTag(1, '茶');
      final FakeLibraryBackend backend = FakeLibraryBackend(
        tagTree: <LibraryTagNode>[buildNode(tea)],
      );
      bool closed = false;
      await pumpDialog(
        tester,
        TagAssignDialog(onClose: () => closed = true),
        backend,
      );
      expect(find.text('为 0 项素材挂标签'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('tag-option-1')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('tag-assign-apply')));
      await tester.pumpAndSettle();
      expect(find.text('没有可打标的素材。'), findsOneWidget);
      expect(backend.assignCalls, isEmpty);
      await tester.tap(find.byKey(const ValueKey<String>('tag-assign-cancel')));
      await tester.pumpAndSettle();
      expect(closed, isTrue);
    });
  });

  group('ExportDialog 复制导出弹窗', () {
    testWidgets('G-09 / G-06：空选集禁用导出，弹窗无任何移动选项', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend();
      await pumpDialog(tester, const ExportDialog(assetIds: <int>[]), backend);
      expect(find.text('复制导出 0 项素材'), findsOneWidget);
      expect(buttonByKey(tester, 'export-run').onPressed, isNull);
      expect(find.textContaining('移动'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('export-mode-move')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey<String>('export-run')));
      await tester.pumpAndSettle();
      expect(backend.exportLocalFilesCalls, isEmpty);
      expect(backend.pickDirectoryCalls, 0);
    });

    testWidgets('未授权目录不能导出；取消选择不报错；无效授权提示错误', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend();
      await pumpDialog(
        tester,
        const ExportDialog(assetIds: <int>[1, 2]),
        backend,
      );
      expect(buttonByKey(tester, 'export-run').onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey<String>('export-choose-dir')));
      await tester.pumpAndSettle();
      expect(backend.pickDirectoryCalls, 1);
      expect(find.byKey(const ValueKey<String>('export-error')), findsNothing);
      expect(buttonByKey(tester, 'export-run').onPressed, isNull);

      backend.onPickExportDirectory = () async => const LibraryDirectoryGrant(
        grantRef: 'g1',
        displayName: '失效目录',
        displayPath: '',
        available: false,
      );
      await tester.tap(find.byKey(const ValueKey<String>('export-choose-dir')));
      await tester.pumpAndSettle();
      expect(find.text('所选目录授权无效，请重新选择。'), findsOneWidget);
      expect(buttonByKey(tester, 'export-run').onPressed, isNull);
    });

    testWidgets('G-01 / G-05：flat 复制导出调用后端、显示摘要，不改选择', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend();
      backend.onPickExportDirectory = () async => const LibraryDirectoryGrant(
        grantRef: 'g1',
        directoryRef: 'dir1',
        displayName: '导出目录',
        displayPath: 'D:/导出',
      );
      final FakeSelectionContract selection = FakeSelectionContract(
        selected: <int>{1, 2},
      );
      addTearDown(selection.dispose);
      await pumpDialog(
        tester,
        const ExportDialog(),
        backend,
        selection: selection,
      );
      expect(find.text('复制导出 2 项素材'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('export-choose-dir')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: find.byKey(const ValueKey<String>('export-dest')),
                matching: find.byType(EditableText),
              ),
            )
            .controller
            .text,
        'D:/导出',
      );
      expect(buttonByKey(tester, 'export-run').onPressed, isNotNull);
      await tester.tap(find.byKey(const ValueKey<String>('export-run')));
      await tester.pumpAndSettle();
      expect(backend.exportLocalFilesCalls.length, 1);
      expect(backend.exportLocalFilesCalls.single.assetIds.toSet(), <int>{
        1,
        2,
      });
      expect(backend.exportLocalFilesCalls.single.directoryRef, 'dir1');
      expect(backend.exportLocalFilesCalls.single.layout, 'flat');
      expect(backend.exportReportCalls.length, 1);
      expect(
        find.byKey(const ValueKey<String>('export-summary')),
        findsOneWidget,
      );
      expect(find.text('已复制 2 个文件到 /out'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('export-error')), findsNothing);
      expect(selection.snapshot.selected, <int>{1, 2});
      expect(backend.moveAssetsCalls, isEmpty);
      expect(backend.exportCsvManifestCalls, isEmpty);
    });

    testWidgets('G-02 / G-03：by_tag 与 by_date 布局传给后端', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend();
      backend.onPickExportDirectory = () async => const LibraryDirectoryGrant(
        grantRef: 'g1',
        directoryRef: 'dir1',
        displayName: '导出目录',
        displayPath: 'D:/导出',
      );
      await pumpDialog(tester, const ExportDialog(assetIds: <int>[1]), backend);
      await tester.tap(find.byKey(const ValueKey<String>('export-choose-dir')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('export-layout-by_tag')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('export-run')));
      await tester.pumpAndSettle();
      expect(backend.exportLocalFilesCalls.last.layout, 'by_tag');
      await tester.tap(
        find.byKey(const ValueKey<String>('export-layout-by_date')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('export-run')));
      await tester.pumpAndSettle();
      expect(backend.exportLocalFilesCalls.last.layout, 'by_date');
    });

    testWidgets('G-04：CSV 清单只在至少复制成功一个文件时生成并显示路径', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend();
      backend.onPickExportDirectory = () async => const LibraryDirectoryGrant(
        grantRef: 'g1',
        directoryRef: 'dir1',
        displayName: '导出目录',
        displayPath: 'D:/导出',
      );
      backend.onExportReport = (int taskId) async {
        return const LibraryExportReport(
          task: LibraryExportTask(
            id: 1,
            status: 'done',
            total: 1,
            done: 1,
            destDir: '/out',
          ),
          counts: LibraryExportCounts(copied: 0, failed: 1, skipped: 0),
          items: <LibraryExportItem>[
            LibraryExportItem(
              id: 1,
              fileName: 'a.jpg',
              state: 'failed',
              errorCode: 'DISK_FULL',
            ),
          ],
        );
      };
      await pumpDialog(tester, const ExportDialog(assetIds: <int>[1]), backend);
      await tester.tap(find.byKey(const ValueKey<String>('export-choose-dir')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('export-csv-switch')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('export-run')));
      await tester.pumpAndSettle();
      expect(backend.exportCsvManifestCalls, isEmpty);
      expect(find.textContaining('没有文件被复制'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('export-csv-path')),
        findsNothing,
      );

      backend.onExportReport = null;
      await tester.tap(
        find.byKey(const ValueKey<String>('export-layout-by_tag')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('export-run')));
      await tester.pumpAndSettle();
      expect(backend.exportCsvManifestCalls.length, 1);
      expect(backend.exportCsvManifestCalls.single.directoryRef, 'dir1');
      expect(backend.exportCsvManifestCalls.single.assetIds, <int>[1]);
      expect(find.text('清单：/out/manifest.csv'), findsOneWidget);
    });

    testWidgets('G-07 / G-08：摘要含复制/跳过/失败计数、逐条失败原因与折叠', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend();
      backend.onPickExportDirectory = () async => const LibraryDirectoryGrant(
        grantRef: 'g1',
        directoryRef: 'dir1',
        displayName: '导出目录',
        displayPath: 'D:/导出',
      );
      backend.onExportReport = (int taskId) async {
        return const LibraryExportReport(
          task: LibraryExportTask(
            id: 1,
            status: 'done',
            total: 10,
            done: 10,
            destDir: 'D:/导出',
            warning: '部分文件被跳过',
          ),
          counts: LibraryExportCounts(copied: 1, failed: 7, skipped: 2),
          items: <LibraryExportItem>[
            LibraryExportItem(id: 1, fileName: 'ok.jpg', state: 'copied'),
            LibraryExportItem(
              id: 2,
              fileName: 'custom.jpg',
              state: 'failed',
              errorCode: 'CUSTOM_CODE',
            ),
            LibraryExportItem(
              id: 3,
              fileName: 'exists.jpg',
              state: 'failed',
              errorCode: 'TARGET_EXISTS',
              errorMessage: '已存在',
            ),
            LibraryExportItem(
              id: 4,
              fileName: 'perm.jpg',
              state: 'failed',
              errorCode: 'PERMISSION_DENIED',
            ),
            LibraryExportItem(
              id: 5,
              fileName: 'disk.jpg',
              state: 'failed',
              errorCode: 'DISK_FULL',
            ),
            LibraryExportItem(
              id: 6,
              fileName: 'missing.jpg',
              state: 'failed',
              errorCode: 'SOURCE_MISSING',
            ),
            LibraryExportItem(
              id: 7,
              fileName: 'unsafe.jpg',
              state: 'failed',
              errorCode: 'PATH_REJECTED',
            ),
            LibraryExportItem(
              id: 8,
              fileName: 'io.jpg',
              state: 'failed',
              errorCode: 'IO_ERROR',
            ),
            LibraryExportItem(id: 9, fileName: 'skip1.jpg', state: 'skipped'),
            LibraryExportItem(id: 10, fileName: 'skip2.jpg', state: 'skipped'),
          ],
        );
      };
      await pumpDialog(
        tester,
        const ExportDialog(assetIds: <int>[1, 2]),
        backend,
      );
      await tester.tap(find.byKey(const ValueKey<String>('export-choose-dir')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('export-run')));
      await tester.pumpAndSettle();
      expect(find.text('已复制 1 个文件到 D:/导出，2 个未开始（已取消），7 个失败'), findsOneWidget);
      expect(find.text('部分文件被跳过'), findsOneWidget);
      expect(find.text('失败：custom.jpg —— CUSTOM_CODE'), findsOneWidget);
      expect(find.text('失败：exists.jpg —— 目标目录同名文件过多（已存在）'), findsOneWidget);
      expect(find.text('失败：perm.jpg —— 目标目录拒绝写入'), findsOneWidget);
      expect(find.text('失败：disk.jpg —— 目标磁盘空间不足'), findsOneWidget);
      expect(find.text('失败：missing.jpg —— 源文件已不在原位置'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('export-failure-7')),
        findsNothing,
      );
      expect(find.text('另有 2 个文件失败'), findsOneWidget);
    });

    testWidgets('导出失败按 TeaAppError.code 提示；CSV 失败保留报告', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend();
      backend.onPickExportDirectory = () async => const LibraryDirectoryGrant(
        grantRef: 'g1',
        directoryRef: 'dir1',
        displayName: '导出目录',
        displayPath: 'D:/导出',
      );
      backend.onExportLocalFiles =
          (List<int> assetIds, String directoryRef, String layout) async {
            throw const BridgeFailure(
              code: TeaErrorCodes.grantRevoked,
              message: '授权失效',
            );
          };
      bool closed = false;
      await pumpDialog(
        tester,
        ExportDialog(assetIds: const <int>[1], onClose: () => closed = true),
        backend,
      );
      await tester.tap(find.byKey(const ValueKey<String>('export-choose-dir')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('export-run')));
      await tester.pumpAndSettle();
      expect(find.text('目录授权已失效，请重新选择目录后再导出。'), findsOneWidget);
      expect(closed, isFalse);
      expect(backend.exportReportCalls, isEmpty);

      backend.onExportLocalFiles = null;
      backend.onExportCsvManifest = (List<int> assetIds, String dir) async {
        throw const BridgeFailure(
          code: TeaErrorCodes.invalidResponse,
          message: 'bad csv',
        );
      };
      await tester.tap(find.byKey(const ValueKey<String>('export-csv-switch')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('export-run')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('export-summary')),
        findsOneWidget,
      );
      expect(find.text('清单生成失败：后端返回了无法识别的数据。'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('export-csv-path')),
        findsNothing,
      );
    });
  });

  group('MoveDialog 移动弹窗', () {
    const List<LibraryMoveTarget> targets = <LibraryMoveTarget>[
      LibraryMoveTarget(
        collectionRef: 'col1',
        relativePath: '分库/春茶',
        label: '春茶',
      ),
      LibraryMoveTarget(
        collectionRef: 'col2',
        relativePath: '分库/夏茶',
        label: '夏茶',
      ),
    ];

    testWidgets('打开即读取分库；未选目标不能开始；选中显示目标', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend()
        ..moveTargets = targets;
      await pumpDialog(tester, const MoveDialog(assetIds: <int>[1]), backend);
      expect(backend.listMoveTargetsCalls, 1);
      expect(
        find.byKey(const ValueKey<String>('move-target-col1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('move-target-col2')),
        findsOneWidget,
      );
      expect(find.text('春茶'), findsOneWidget);
      expect(find.text('分库/春茶'), findsOneWidget);
      expect(buttonByKey(tester, 'move-run').onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey<String>('move-target-col1')));
      await tester.pump();
      expect(find.text('将移动到：春茶'), findsOneWidget);
      expect(buttonByKey(tester, 'move-run').onPressed, isNotNull);
    });

    testWidgets('读取分库失败显示错误与重试恢复；空分库提示', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend();
      backend.onListMoveTargets = () async {
        throw const BridgeFailure(
          code: TeaErrorCodes.unsupported,
          message: '当前平台不支持读取分库',
        );
      };
      await pumpDialog(tester, const MoveDialog(assetIds: <int>[1]), backend);
      expect(
        find.byKey(const ValueKey<String>('move-targets-error')),
        findsOneWidget,
      );
      expect(find.text('当前平台不支持读取分库'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('move-targets-retry')),
        findsOneWidget,
      );
      backend.onListMoveTargets = null;
      backend.moveTargets = targets;
      await tester.tap(
        find.byKey(const ValueKey<String>('move-targets-retry')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('move-target-col1')),
        findsOneWidget,
      );
    });

    testWidgets('空分库显示空态提示且不能开始移动', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend();
      await pumpDialog(tester, const MoveDialog(assetIds: <int>[1]), backend);
      expect(
        find.byKey(const ValueKey<String>('move-targets-empty')),
        findsOneWidget,
      );
      expect(find.text('当前总仓没有可移动的目标分库'), findsOneWidget);
      expect(buttonByKey(tester, 'move-run').onPressed, isNull);
    });

    testWidgets('全部成功：调用移动、刷新网格并清空选择', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1), buildAsset(2)],
      )..moveTargets = targets;
      final FakeSelectionContract selection = FakeSelectionContract(
        selected: <int>{1, 2},
      );
      addTearDown(selection.dispose);
      await pumpDialog(
        tester,
        const MoveDialog(),
        backend,
        selection: selection,
      );
      expect(find.text('移动 2 项素材到分库'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('move-target-col1')));
      await tester.pump();
      final int listCallsBefore = backend.listAssetsCalls.length;
      await tester.tap(find.byKey(const ValueKey<String>('move-run')));
      await tester.pumpAndSettle();
      expect(backend.moveAssetsCalls.single.assetIds.toSet(), <int>{1, 2});
      expect(backend.moveAssetsCalls.single.collectionRef, 'col1');
      expect(backend.listAssetsCalls.length, greaterThan(listCallsBefore));
      expect(selection.snapshot.selected, isEmpty);
      expect(find.text('已移动 2 个文件到 分库/春茶'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('move-unknown-note')),
        findsNothing,
      );
    });

    testWidgets('部分失败与结果不明：保留未提交项选中并逐条说明', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1), buildAsset(2), buildAsset(3)],
      )..moveTargets = targets;
      backend.onMoveAssets = (List<int> assetIds, String collectionRef) async {
        return const LibraryMoveReport(
          operationRef: 'op1',
          collectionPath: '分库/春茶',
          moved: 1,
          failed: 1,
          unknown: 1,
          skipped: 0,
          cancelled: false,
          items: <LibraryMoveItem>[
            LibraryMoveItem(
              itemId: 'i1',
              assetId: 1,
              fileName: 'asset1.jpg',
              state: 'committed',
            ),
            LibraryMoveItem(
              itemId: 'i2',
              assetId: 2,
              fileName: 'asset2.jpg',
              state: 'failed',
              errorCode: 'TARGET_EXISTS',
            ),
            LibraryMoveItem(
              itemId: 'i3',
              assetId: 3,
              fileName: 'asset3.jpg',
              state: 'moved',
            ),
          ],
        );
      };
      final FakeSelectionContract selection = FakeSelectionContract(
        selected: <int>{1, 2, 3},
      );
      addTearDown(selection.dispose);
      await pumpDialog(
        tester,
        const MoveDialog(),
        backend,
        selection: selection,
      );
      await tester.tap(find.byKey(const ValueKey<String>('move-target-col1')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('move-run')));
      await tester.pumpAndSettle();
      expect(selection.snapshot.selected, <int>{2, 3});
      expect(
        find.text(
          '已移动 1 个文件到 分库/春茶，1 个失败（仍留在原位置），1 项结果不明（文件可能已移动但记录未更新，需人工核对）',
        ),
        findsOneWidget,
      );
      expect(find.text('未移动：asset2.jpg —— 目标位置已存在同名文件'), findsOneWidget);
      expect(find.text('需核对：asset3.jpg'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('move-unknown-note')),
        findsOneWidget,
      );
    });

    testWidgets('失败超过 5 条折叠；skipped 计入未开始；未知错误码原样回显', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[for (int id = 1; id <= 7; id++) buildAsset(id)],
      )..moveTargets = targets;
      backend.onMoveAssets = (List<int> assetIds, String collectionRef) async {
        return LibraryMoveReport(
          operationRef: 'op1',
          collectionPath: '',
          moved: 0,
          failed: 6,
          unknown: 0,
          skipped: 1,
          cancelled: true,
          items: <LibraryMoveItem>[
            const LibraryMoveItem(
              itemId: 'i1',
              assetId: 1,
              fileName: 'asset1.jpg',
              state: 'failed',
              errorCode: 'WEIRD_CODE',
            ),
            for (int id = 2; id <= 6; id++)
              LibraryMoveItem(
                itemId: 'i$id',
                assetId: id,
                fileName: 'asset$id.jpg',
                state: 'failed',
                errorCode: id == 2
                    ? 'TARGET_OCCUPIED'
                    : id == 3
                    ? 'SOURCE_CHANGED'
                    : id == 4
                    ? 'LIBRARY_CHANGED'
                    : id == 5
                    ? 'PERMISSION_DENIED'
                    : 'IO_ERROR',
              ),
            const LibraryMoveItem(
              itemId: 'i7',
              assetId: 7,
              fileName: 'asset7.jpg',
              state: 'skipped',
            ),
          ],
        );
      };
      final FakeSelectionContract selection = FakeSelectionContract(
        selected: <int>{1, 2, 3, 4, 5, 6, 7},
      );
      addTearDown(selection.dispose);
      await pumpDialog(
        tester,
        const MoveDialog(),
        backend,
        selection: selection,
      );
      await tester.tap(find.byKey(const ValueKey<String>('move-target-col2')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('move-run')));
      await tester.pumpAndSettle();
      expect(find.text('没有文件被移动，1 个未开始（已取消），6 个失败（仍留在原位置）'), findsOneWidget);
      expect(find.text('未移动：asset1.jpg —— WEIRD_CODE'), findsOneWidget);
      expect(find.text('未移动：asset2.jpg —— 目标文件被其他程序占用'), findsOneWidget);
      expect(find.text('另有 1 个文件未移动'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('move-failure-i6')),
        findsNothing,
      );
      expect(selection.snapshot.selected, <int>{1, 2, 3, 4, 5, 6, 7});
    });

    testWidgets('移动调用失败按 code 提示并保持选择与目标', (tester) async {
      final FakeLibraryBackend backend = FakeLibraryBackend(
        assets: <LibraryAsset>[buildAsset(1)],
      )..moveTargets = targets;
      backend.onMoveAssets = (List<int> assetIds, String collectionRef) async {
        throw const BridgeFailure(
          code: TeaErrorCodes.conflict,
          message: '目标分库已变更',
        );
      };
      final FakeSelectionContract selection = FakeSelectionContract(
        selected: <int>{1},
      );
      addTearDown(selection.dispose);
      await pumpDialog(
        tester,
        const MoveDialog(),
        backend,
        selection: selection,
      );
      await tester.tap(find.byKey(const ValueKey<String>('move-target-col1')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('move-run')));
      await tester.pumpAndSettle();
      expect(find.text('目标分库已变更'), findsOneWidget);
      expect(selection.snapshot.selected, <int>{1});
      expect(find.text('将移动到：春茶'), findsOneWidget);
      expect(buttonByKey(tester, 'move-run').onPressed, isNotNull);
      expect(find.byKey(const ValueKey<String>('move-summary')), findsNothing);
    });

    test('导出的辅助文案函数按错误码与未知码回显', () {
      expect(
        exportErrorLabel(
          const LibraryExportItem(
            id: 1,
            fileName: 'a.jpg',
            state: 'failed',
            errorCode: 'PATH_REJECTED',
          ),
        ),
        '目标子目录不安全，该文件未写入',
      );
      expect(
        exportErrorLabel(
          const LibraryExportItem(
            id: 1,
            fileName: 'a.jpg',
            state: 'failed',
            errorCode: 'UNKNOWN_X',
            errorMessage: 'detail',
          ),
        ),
        'UNKNOWN_X（detail）',
      );
      expect(
        moveErrorLabel(
          const LibraryMoveItem(
            itemId: 'i',
            assetId: 1,
            fileName: 'a.jpg',
            state: 'failed',
            errorCode: 'SOURCE_CHANGED',
          ),
        ),
        '源路径已不是普通文件',
      );
      expect(
        moveErrorLabel(
          const LibraryMoveItem(
            itemId: 'i',
            assetId: 1,
            fileName: 'a.jpg',
            state: 'failed',
            errorCode: 'UNKNOWN_MOVE',
          ),
        ),
        'UNKNOWN_MOVE',
      );
    });
  });
}
