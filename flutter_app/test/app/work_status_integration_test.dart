import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/app/tea_title_bar.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus.dart';
import 'package:teacell_ai_media_manager/core/state/global_tasks.dart';
import 'package:teacell_ai_media_manager/features/work_status/work_status_area.dart';

import '../helpers/pump_tea_app.dart';

Finder _inStatus(Finder matching) {
  return find.descendant(of: find.byType(WorkStatusView), matching: matching);
}

void main() {
  testWidgets('顶栏工作状态区来自真实 globalTasks 投影：空态说明、入库/导出事件驱动并忽略 AI 打标', (
    WidgetTester tester,
  ) async {
    final TeaAppHarness harness = await pumpTeaApp(tester);
    expect(
      find.descendant(
        of: find.byType(TeaTitleBar),
        matching: find.byType(WorkStatusView),
      ),
      findsOneWidget,
    );
    expect(_inStatus(find.text('暂无进行中的任务')), findsOneWidget);
    expect(harness.bridge.hasActiveEventStream, isTrue);

    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(TeaTitleBar)),
    );
    // 顶栏 watch globalTasksProvider 即激活任务订阅（不再是死代码）。
    expect(container.read(globalTasksProvider).tasks, isEmpty);

    harness.bridge.emitEvent(
      EventChannels.aiProgress,
      jsonEncode(<String, Object?>{
        'batchId': 'batch-1',
        'processed': 1,
        'total': 3,
      }),
    );
    await tester.pumpAndSettle();
    expect(
      container.read(globalTasksProvider).tasks.single.kind,
      GlobalTaskKind.aiTagging,
    );
    expect(_inStatus(find.text('暂无进行中的任务')), findsOneWidget);

    harness.bridge.emitEvent(
      EventChannels.importProgress,
      jsonEncode(<String, Object?>{
        'taskId': 't1',
        'phase': 'scanning',
        'phaseCurrent': 2,
        'phaseTotal': 10,
        'file': '素材.jpg',
      }),
    );
    await tester.pumpAndSettle();
    expect(_inStatus(find.text('入库')), findsOneWidget);
    expect(_inStatus(find.text('进行中')), findsOneWidget);
    expect(_inStatus(find.text('1/1')), findsNothing);
    final Tooltip tooltip = tester.widget<Tooltip>(
      _inStatus(find.byType(Tooltip)),
    );
    expect(tooltip.message, '入库 · 正在扫描目录 · 素材.jpg');

    harness.bridge.emitEvent(
      EventChannels.exportProgress,
      jsonEncode(<String, Object?>{'taskId': 'e1', 'done': 1, 'total': 4}),
    );
    await tester.pumpAndSettle();
    expect(_inStatus(find.text('1/2')), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    expect(_inStatus(find.text('导出中')), findsOneWidget);
    expect(_inStatus(find.text('2/2')), findsOneWidget);

    // 入库 done 且 failed>0 显示未完成；AI 打标进度始终不进顶栏。
    harness.bridge.emitEvent(
      EventChannels.aiProgress,
      jsonEncode(<String, Object?>{
        'batchId': 'batch-1',
        'processed': 3,
        'total': 3,
      }),
    );
    harness.bridge.emitEvent(
      EventChannels.importProgress,
      jsonEncode(<String, Object?>{
        'taskId': 't2',
        'phase': 'done',
        'imported': 2,
        'duplicates': 1,
        'failed': 1,
      }),
    );
    await tester.pumpAndSettle();
    expect(_inStatus(find.text('未完成')), findsOneWidget);
    expect(_inStatus(find.text('2/2')), findsOneWidget);
  });
}
