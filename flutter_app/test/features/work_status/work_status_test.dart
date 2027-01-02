import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/state/global_tasks.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/features/work_status/work_status_area.dart';
import 'package:teacell_ai_media_manager/features/work_status/work_status_projection.dart';

WorkStatusEntry _entry(
  String id,
  String label, {
  String? detail,
  String? error,
  WorkStatusTone tone = WorkStatusTone.running,
}) {
  return WorkStatusEntry(
    id: id,
    label: label,
    state: switch (tone) {
      WorkStatusTone.running => '进行中',
      WorkStatusTone.failed => '未完成',
      WorkStatusTone.done => '已完成',
    },
    tone: tone,
    detail: detail,
    error: error,
  );
}

GlobalTask _task(
  String id,
  GlobalTaskKind kind, {
  GlobalTaskStatus status = GlobalTaskStatus.running,
  String? title,
  String? message,
  Map<String, Object?> meta = const <String, Object?>{},
}) {
  return GlobalTask(
    id: id,
    kind: kind,
    status: status,
    title: title,
    message: message,
    updatedAt: 1,
    meta: Map<String, Object?>.unmodifiable(meta),
  );
}

Future<void> _pumpStatus(
  WidgetTester tester,
  List<WorkStatusEntry> entries, {
  bool reduceMotion = false,
  double width = 420,
  Widget Function(Widget child)? wrap,
}) async {
  final Widget view = SizedBox(
    width: width,
    child: WorkStatusView(entries: entries),
  );
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: TeaTheme.light(),
      home: Builder(
        builder: (BuildContext context) {
          return MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: reduceMotion),
            child: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: wrap == null ? view : wrap(view),
              ),
            ),
          );
        },
      ),
    ),
  );
  await tester.pump();
}

Color _dotColor(WidgetTester tester) {
  final Container dot = tester.widget<Container>(
    find.byKey(const ValueKey<String>('work-status-dot')),
  );
  return (dot.decoration! as BoxDecoration).color!;
}

void main() {
  group('projectWorkStatus', () {
    test('只保留入库/导出并每类最新一条，进行中排在未完成前', () {
      final List<WorkStatusEntry> entries = projectWorkStatus(<GlobalTask>[
        _task(
          'import:a',
          GlobalTaskKind.import,
          status: GlobalTaskStatus.succeeded,
          meta: const <String, Object?>{
            'phase': 'done',
            'imported': 5,
            'duplicates': 0,
            'failed': 0,
          },
        ),
        _task(
          'ai:batch',
          GlobalTaskKind.aiTagging,
          meta: const <String, Object?>{'processed': 1, 'total': 2},
        ),
        _task(
          'export:e',
          GlobalTaskKind.export,
          status: GlobalTaskStatus.failed,
          message: '磁盘已满',
          meta: const <String, Object?>{'done': 2, 'total': 10},
        ),
        _task(
          'dedup',
          GlobalTaskKind.dedup,
          meta: const <String, Object?>{'total': 4},
        ),
        _task(
          'import:b',
          GlobalTaskKind.import,
          meta: const <String, Object?>{
            'phase': 'scanning',
            'message': '正在扫描素材目录',
            'phaseCurrent': 1,
            'phaseTotal': 5,
          },
        ),
      ]);

      expect(entries.map((WorkStatusEntry e) => e.id), <String>[
        'import:b',
        'export:e',
      ]);
      expect(entries[0].state, '进行中');
      expect(entries[0].label, '入库');
      expect(entries[0].detail, '正在扫描素材目录');
      expect(entries[1].state, '未完成');
      expect(entries[1].label, '导出中');
      expect(entries[1].detail, '2/10');
      expect(entries[1].error, '磁盘已满');
    });

    test('排序为 进行中 → 未完成 → 已完成（跨 kind 分段稳定）', () {
      final List<WorkStatusEntry> failedThenDone = projectWorkStatus(
        <GlobalTask>[
          _task(
            'export:d',
            GlobalTaskKind.export,
            status: GlobalTaskStatus.succeeded,
            meta: const <String, Object?>{'done': 2, 'total': 2},
          ),
          _task(
            'import:f',
            GlobalTaskKind.import,
            status: GlobalTaskStatus.failed,
            meta: const <String, Object?>{'phase': 'failed', 'message': '磁盘已满'},
          ),
        ],
      );
      expect(failedThenDone.map((WorkStatusEntry e) => e.id), <String>[
        'import:f',
        'export:d',
      ]);
      expect(failedThenDone[0].state, '未完成');
      expect(failedThenDone[1].state, '已完成');
      expect(failedThenDone[1].detail, '2/2');
      expect(failedThenDone[1].error, isNull);

      final List<WorkStatusEntry> runningThenDone = projectWorkStatus(
        <GlobalTask>[
          _task(
            'import:done',
            GlobalTaskKind.import,
            status: GlobalTaskStatus.succeeded,
            meta: const <String, Object?>{
              'phase': 'done',
              'imported': 5,
              'duplicates': 0,
              'failed': 0,
            },
          ),
          _task(
            'export:running',
            GlobalTaskKind.export,
            meta: const <String, Object?>{'done': 1, 'total': 4},
          ),
        ],
      );
      expect(runningThenDone.map((WorkStatusEntry e) => e.id), <String>[
        'export:running',
        'import:done',
      ]);
      expect(runningThenDone[0].state, '进行中');
      expect(runningThenDone[1].state, '已完成');
      expect(runningThenDone[1].detail, '已完成');
    });

    test('入库 done 但有 failed>0 记为未完成并给出汇总；失败/取消保留消息', () {
      final List<WorkStatusEntry> entries = projectWorkStatus(<GlobalTask>[
        _task(
          'import:partial',
          GlobalTaskKind.import,
          status: GlobalTaskStatus.failed,
          meta: const <String, Object?>{
            'phase': 'done',
            'imported': 3,
            'duplicates': 2,
            'failed': 1,
            'file': 'D:/素材/坏文件.jpg',
          },
        ),
        _task(
          'import:cancelled',
          GlobalTaskKind.import,
          status: GlobalTaskStatus.cancelled,
          meta: const <String, Object?>{'phase': 'cancelled'},
        ),
      ]);
      // 同类只保留最新一条：两条 import 取最后一条（cancelled）。
      expect(entries, hasLength(1));
      expect(entries.single.state, '未完成');
      expect(entries.single.detail, '操作已取消');
      expect(entries.single.error, '操作已取消');

      final List<WorkStatusEntry> partial = projectWorkStatus(<GlobalTask>[
        _task(
          'import:partial',
          GlobalTaskKind.import,
          status: GlobalTaskStatus.failed,
          meta: const <String, Object?>{
            'phase': 'done',
            'imported': 3,
            'duplicates': 2,
            'failed': 1,
            'file': 'D:/素材/坏文件.jpg',
          },
        ),
      ]);
      expect(partial.single.state, '未完成');
      expect(partial.single.error, '成功 3 · 重复 2 · 失败 1');
      expect(partial.single.detail, '已完成 · D:/素材/坏文件.jpg');
    });

    test('未知总量不编造百分比或进度：只给阶段/计数文本', () {
      final List<WorkStatusEntry> entries = projectWorkStatus(<GlobalTask>[
        _task(
          'import:u',
          GlobalTaskKind.import,
          meta: const <String, Object?>{'phase': 'hashing'},
        ),
        _task(
          'export:u',
          GlobalTaskKind.export,
          meta: const <String, Object?>{'done': 3},
        ),
      ]);
      expect(entries[0].detail, '正在计算指纹');
      expect(entries[1].detail, '3');
      expect(entries[0].detail, isNot(contains('%')));
      expect(entries[1].detail, isNot(contains('%')));
      expect(entries[1].detail, isNot(contains('/')));
    });

    test('operationSnapshot 走旧 operationStateLabel 文案', () {
      final List<WorkStatusEntry> entries = projectWorkStatus(<GlobalTask>[
        _task(
          'import:op',
          GlobalTaskKind.import,
          status: GlobalTaskStatus.failed,
          meta: const <String, Object?>{
            'operationSnapshot': <String, Object?>{
              'state': 'failed',
              'phase': 'checking',
              'completed': 2,
              'failed': 1,
              'errorCode': 'DISK_FULL',
            },
          },
        ),
      ]);
      expect(entries.single.state, '未完成');
      expect(entries.single.detail, '入库失败 · DISK_FULL');
      expect(entries.single.error, '入库失败 · DISK_FULL');
    });

    test('同 kind 仅保留最新一条：上界 1 入库 + 1 导出（M-13）', () {
      final List<WorkStatusEntry> entries = projectWorkStatus(<GlobalTask>[
        _task(
          'import:one',
          GlobalTaskKind.import,
          meta: const <String, Object?>{'phase': 'scanning'},
        ),
        _task(
          'import:two',
          GlobalTaskKind.import,
          meta: const <String, Object?>{'phase': 'processing'},
        ),
        _task(
          'export:one',
          GlobalTaskKind.export,
          meta: const <String, Object?>{'done': 1, 'total': 2},
        ),
        _task(
          'export:two',
          GlobalTaskKind.export,
          meta: const <String, Object?>{'done': 2, 'total': 2},
        ),
      ]);
      expect(entries, hasLength(2));
      expect(entries.map((WorkStatusEntry e) => e.id), <String>[
        'import:two',
        'export:two',
      ]);
      expect(entries[0].detail, '正在入库');
      expect(entries[1].state, '已完成');
      expect(entries[1].detail, '2/2');
    });

    test('clampWorkStatusIndex 夹回非法/越界下标', () {
      expect(clampWorkStatusIndex(5, 0), 0);
      expect(clampWorkStatusIndex(-2, 3), 0);
      expect(clampWorkStatusIndex(3, 3), 2);
      expect(clampWorkStatusIndex(5, 2), 1);
      expect(clampWorkStatusIndex(1, 3), 1);
    });

    test('AI 打标/其它非入库导出任务不进入顶栏工作状态区', () {
      final List<WorkStatusEntry> otherKinds = projectWorkStatus(<GlobalTask>[
        _task(
          'ai:batch',
          GlobalTaskKind.aiTagging,
          meta: const <String, Object?>{'processed': 1, 'total': 2},
        ),
        _task(
          'dedup',
          GlobalTaskKind.dedup,
          meta: const <String, Object?>{'total': 4},
        ),
        _task(
          'media_refill',
          GlobalTaskKind.mediaRefill,
          meta: const <String, Object?>{'done': 1, 'total': 2},
        ),
        _task(
          'super-search:1',
          GlobalTaskKind.superSearch,
          status: GlobalTaskStatus.succeeded,
          meta: const <String, Object?>{'phase': 'done'},
        ),
        _task('ollama-pull', GlobalTaskKind.ollamaPull),
        _task('ollama-install', GlobalTaskKind.ollamaInstall),
        _task('other', GlobalTaskKind.other),
      ]);
      expect(otherKinds, isEmpty);

      final List<WorkStatusEntry> mixed = projectWorkStatus(<GlobalTask>[
        _task(
          'ai:batch',
          GlobalTaskKind.aiTagging,
          meta: const <String, Object?>{'processed': 1, 'total': 2},
        ),
        _task(
          'import:real',
          GlobalTaskKind.import,
          meta: const <String, Object?>{'phase': 'processing'},
        ),
        _task(
          'export:real',
          GlobalTaskKind.export,
          meta: const <String, Object?>{'done': 1, 'total': 4},
        ),
      ]);
      expect(mixed.map((WorkStatusEntry e) => e.id), <String>[
        'import:real',
        'export:real',
      ]);
    });
  });

  group('WorkStatusView', () {
    testWidgets('工作状态区来自真实任务投影：无任务时说明，有任务时显示状态与进度序号', (
      WidgetTester tester,
    ) async {
      await _pumpStatus(tester, const <WorkStatusEntry>[]);
      expect(find.text('暂无进行中的任务'), findsOneWidget);
      expect(find.textContaining('/'), findsNothing);
      final Semantics semantics = tester.widget<Semantics>(
        find.byKey(const ValueKey<String>('work-status')),
      );
      expect(semantics.properties.label, '工作状态');
      expect(semantics.properties.liveRegion, false);

      await _pumpStatus(tester, <WorkStatusEntry>[
        _entry('import:a', '入库', detail: '正在扫描目录 · 素材.jpg'),
      ]);
      expect(find.text('进行中'), findsOneWidget);
      expect(find.text('入库'), findsOneWidget);
      // 单条不渲染序号。
      expect(find.text('1/1'), findsNothing);
      expect(find.byTooltip('入库 · 正在扫描目录 · 素材.jpg'), findsOneWidget);
      final Semantics filled = tester.widget<Semantics>(
        find.byKey(const ValueKey<String>('work-status')),
      );
      expect(filled.properties.value, contains('进行中 · 入库'));
    });

    testWidgets('同时有三个任务时按 6 秒缓慢自动轮播，序号循环回到第一条（M-13 轮播）', (
      WidgetTester tester,
    ) async {
      await _pumpStatus(tester, <WorkStatusEntry>[
        _entry('a', '入库'),
        _entry('b', '导出中', tone: WorkStatusTone.failed, error: '导出失败'),
        _entry('c', '入库', tone: WorkStatusTone.done),
      ]);
      expect(find.text('1/3'), findsOneWidget);
      expect(find.text('入库'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 5999));
      expect(find.text('1/3'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.text('2/3'), findsOneWidget);
      expect(find.text('导出中'), findsOneWidget);
      expect(find.text('未完成'), findsOneWidget);

      await tester.pump(const Duration(seconds: 6));
      expect(find.text('3/3'), findsOneWidget);
      expect(find.text('已完成'), findsOneWidget);

      await tester.pump(const Duration(seconds: 6));
      expect(find.text('1/3'), findsOneWidget);
    });

    testWidgets('鼠标悬停时暂停自动轮播，移开后恢复（M-13 悬停暂停）', (WidgetTester tester) async {
      await _pumpStatus(tester, <WorkStatusEntry>[
        _entry('a', '入库'),
        _entry('b', '导出中'),
        _entry('c', '入库', tone: WorkStatusTone.done),
      ]);
      final Offset center = tester.getCenter(
        find.byKey(const ValueKey<String>('work-status-dot')),
      );
      final TestGesture mouse = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
      );
      await mouse.addPointer(location: const Offset(700, 500));
      await tester.pump();
      await mouse.moveTo(center);
      await tester.pump();

      await tester.pump(const Duration(seconds: 12));
      expect(find.text('1/3'), findsOneWidget);

      await tester.pump(const Duration(seconds: 6));
      expect(find.text('1/3'), findsOneWidget);

      await mouse.moveTo(const Offset(700, 500));
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('2/3'), findsOneWidget);
      await mouse.removePointer();
    });

    testWidgets('方向键可手动切换并在 8 秒保持期内不被自动轮播抢走（M-13 手动滚动）', (
      WidgetTester tester,
    ) async {
      final List<LogicalKeyboardKey> bubbled = <LogicalKeyboardKey>[];
      await _pumpStatus(
        tester,
        <WorkStatusEntry>[
          _entry('a', '入库'),
          _entry('b', '导出中'),
          _entry('c', '入库', tone: WorkStatusTone.done),
        ],
        wrap: (Widget child) => Focus(
          onKeyEvent: (FocusNode node, KeyEvent event) {
            if (event is KeyDownEvent) bubbled.add(event.logicalKey);
            return KeyEventResult.ignored;
          },
          child: child,
        ),
      );
      await tester.tap(find.byKey(const ValueKey<String>('work-status-dot')));
      await tester.pump();
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'work-status');

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(find.text('2/3'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(find.text('3/3'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pump();
      expect(find.text('1/3'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(find.text('3/3'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(find.text('2/3'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
      await tester.pump();
      expect(find.text('1/3'), findsOneWidget);
      // 方向键已由状态区消费，不冒泡到外层滚动/焦点处理。
      expect(bubbled, isEmpty);

      // 聚焦期间暂停；离开焦点后，手动切换的 8 秒保持期内 6 秒轮播不抢走。
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(find.text('2/3'), findsOneWidget);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      expect(find.text('2/3'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      expect(find.text('2/3'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('3/3'), findsOneWidget);
    });

    testWidgets('滚轮切换：向下下一条、向上上一条且单条不步进', (WidgetTester tester) async {
      await _pumpStatus(tester, <WorkStatusEntry>[
        _entry('a', '入库'),
        _entry('b', '导出中'),
        _entry('c', '入库', tone: WorkStatusTone.done),
      ]);
      final Offset center = tester.getCenter(
        find.byKey(const ValueKey<String>('work-status-dot')),
      );
      final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
      pointer.hover(center);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 40)));
      await tester.pump();
      expect(find.text('2/3'), findsOneWidget);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -40)));
      await tester.pump();
      expect(find.text('1/3'), findsOneWidget);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -40)));
      await tester.pump();
      expect(find.text('3/3'), findsOneWidget);

      await _pumpStatus(tester, <WorkStatusEntry>[_entry('only', '入库')]);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 40)));
      await tester.pump();
      expect(find.text('1/1'), findsNothing);
      expect(find.text('入库'), findsOneWidget);
    });

    testWidgets('系统减少动画时不自动轮播但仍可手动切换', (WidgetTester tester) async {
      await _pumpStatus(tester, <WorkStatusEntry>[
        _entry('a', '入库'),
        _entry('b', '导出中'),
      ], reduceMotion: true);
      await tester.pump(const Duration(seconds: 12));
      expect(find.text('1/2'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('work-status-dot')));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(find.text('2/2'), findsOneWidget);
      await tester.pump(const Duration(seconds: 12));
      expect(find.text('2/2'), findsOneWidget);
    });

    testWidgets('超长中文条目截断不撑破且提供全量提示；未知总量不编造百分比', (WidgetTester tester) async {
      final String longLabel = '超长中文任务名称' * 12;
      final String longDetail = '正在入库 · D:/素材/很长的中文文件名' * 6;
      await _pumpStatus(tester, <WorkStatusEntry>[
        _entry('long', longLabel, detail: longDetail),
        _entry('unknown', '导出中', detail: '7'),
      ], width: 260);
      expect(tester.takeException(), isNull);
      expect(find.text(longLabel), findsOneWidget);
      final Text label = tester.widget<Text>(find.text(longLabel));
      expect(label.maxLines, 1);
      expect(label.overflow, TextOverflow.ellipsis);
      expect(find.byTooltip('$longLabel · $longDetail'), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
      expect(find.text('1/2'), findsOneWidget);

      await tester.pump(const Duration(seconds: 6));
      expect(find.text('导出中'), findsOneWidget);
      final Tooltip unknownTooltip = tester.widget<Tooltip>(
        find.ancestor(of: find.text('导出中'), matching: find.byType(Tooltip)),
      );
      expect(unknownTooltip.message, '导出中 · 7');
      expect(unknownTooltip.message, isNot(contains('%')));
      expect(unknownTooltip.message, isNot(contains('/')));
      expect(find.textContaining('%'), findsNothing);
    });

    testWidgets('列表缩短时序号夹回，不出现 3/2（M-13 缩短夹取）', (WidgetTester tester) async {
      await _pumpStatus(tester, <WorkStatusEntry>[
        _entry('a', '入库'),
        _entry('b', '导出中'),
        _entry('c', '入库', tone: WorkStatusTone.done),
      ]);
      await tester.pump(const Duration(seconds: 12));
      expect(find.text('3/3'), findsOneWidget);
      await _pumpStatus(tester, <WorkStatusEntry>[
        _entry('a', '入库'),
        _entry('b', '导出中'),
      ]);
      expect(find.text('2/2'), findsOneWidget);
      expect(find.text('3/2'), findsNothing);
      expect(find.text('导出中'), findsOneWidget);
    });

    testWidgets('状态点与标签颜色来自语义 token：失败/进行中/已完成', (WidgetTester tester) async {
      final TeaThemeExtension tea = TeaTheme.light()
          .extension<TeaThemeExtension>()!;

      await _pumpStatus(tester, <WorkStatusEntry>[
        _entry('failed', '入库', tone: WorkStatusTone.failed, error: '磁盘已满'),
      ]);
      expect(_dotColor(tester), tea.danger);
      final Text failedLabel = tester.widget<Text>(find.text('入库'));
      expect(failedLabel.style?.color, tea.danger);

      await _pumpStatus(tester, <WorkStatusEntry>[_entry('running', '入库')]);
      expect(_dotColor(tester), tea.status);
      final Text runningLabel = tester.widget<Text>(find.text('入库'));
      expect(runningLabel.style?.color, tea.textSecondary);

      await _pumpStatus(tester, <WorkStatusEntry>[
        _entry('done', '入库', tone: WorkStatusTone.done),
      ]);
      expect(_dotColor(tester), tea.borderStrong);
      final Text doneLabel = tester.widget<Text>(find.text('入库'));
      expect(doneLabel.style?.color, tea.textTertiary);
    });
  });
}
