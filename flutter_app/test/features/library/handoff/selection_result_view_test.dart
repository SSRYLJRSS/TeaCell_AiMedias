import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/library/handoff/handoff.dart';

import '../../../helpers/pump_tea_app.dart';
import 'support.dart';

class _ResultHost extends StatelessWidget {
  const _ResultHost({
    required this.visible,
    required this.onExit,
    this.title = '交接的 2 项',
    this.query = '素材库中的选择',
    this.onPreview,
    this.fromOtherConversation = false,
    this.pageSize = 200,
  });

  final ValueListenable<bool> visible;
  final VoidCallback onExit;
  final String title;
  final String query;
  final ValueChanged<SelectionAsset>? onPreview;
  final bool fromOtherConversation;
  final int pageSize;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: const ValueKey<String>('result-host-scaffold'),
      body: ValueListenableBuilder<bool>(
        valueListenable: visible,
        builder: (BuildContext context, bool show, Widget? child) {
          if (!show) {
            return const SizedBox.shrink(
              key: ValueKey<String>('result-host-hidden'),
            );
          }
          return SelectionResultView(
            selectionRef: 'sel_1',
            title: title,
            query: query,
            onExit: onExit,
            onPreview: onPreview,
            fromOtherConversation: fromOtherConversation,
            pageSize: pageSize,
          );
        },
      ),
    );
  }
}

List<SelectionAsset> _assets(int from, int to) {
  return <SelectionAsset>[
    for (int id = from; id <= to; id += 1) resultAsset(id),
  ];
}

void main() {
  group('SelectionResultView', () {
    testWidgets('展示来源、共/可用/缺失计数、截断与跨会话提示；退出回调',
        (tester) async {
      final FakeHandoffGateway fake = FakeHandoffGateway()
        ..onPage = (String ref, int offset, int limit) async => resultPage(
          selectionRef: ref,
          query: '搜索「猫」的结果',
          snapshot: 5,
          available: 3,
          missing: 2,
          truncated: true,
          items: <SelectionAsset>[resultAsset(1), resultAsset(2)],
          nextOffset: null,
        );
      int exitCalls = 0;
      final ValueNotifier<bool> visible = ValueNotifier<bool>(true);
      addTearDown(visible.dispose);

      await pumpTeaPage(
        tester,
        page: _ResultHost(
          visible: visible,
          title: '交接的 5 项',
          query: '旧的来源描述',
          fromOtherConversation: true,
          onExit: () => exitCalls += 1,
        ),
        overrides: <Override>[handoffGatewayProvider.overrideWithValue(fake)],
      );

      expect(fake.pageRequests, hasLength(1));
      expect(fake.pageRequests.single.selectionRef, 'sel_1');
      expect(fake.pageRequests.single.offset, 0);
      expect(fake.pageRequests.single.limit, 200);

      // 来源描述优先用后端分页返回的 query，覆盖打开时传入的旧文案。
      expect(find.text('交接的 5 项 · 来自搜索「猫」的结果的固定快照'), findsOneWidget);
      expect(find.text('旧的来源描述'), findsNothing);
      expect(find.text('共 5 项'), findsOneWidget);
      expect(find.text('可用 3 项'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('selection-result-missing')),
        findsOneWidget,
      );
      expect(find.text('2 项已不可用（被删除或已移出总库），不会显示'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('selection-result-truncated')),
        findsOneWidget,
      );
      expect(find.text('交接时即已截断：只包含当时加载到的项'), findsOneWidget);
      expect(find.text('这里只读；批量操作请回素材库正常选择'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('selection-result-cross-session')),
        findsOneWidget,
      );
      expect(
        find.text('这份结果来自另一个助手会话的交接，不是当前会话的素材集合。'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('selection-result-item-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('selection-result-item-2')),
        findsOneWidget,
      );
      expect(find.text('素材1.jpg'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('selection-result-all-shown')),
        findsOneWidget,
      );
      expect(find.text('已显示全部 2 项'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('selection-result-load-more')),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('selection-result-exit')),
      );
      await tester.pump();
      expect(exitCalls, 1);
    });

    testWidgets('只读条目：单击不预览，双击与键盘 Enter/Space 触发预览',
        (tester) async {
      final FakeHandoffGateway fake = FakeHandoffGateway()
        ..onPage = (String ref, int offset, int limit) async => resultPage(
          selectionRef: ref,
          snapshot: 2,
          available: 2,
          items: <SelectionAsset>[
            resultAsset(1, fileName: '猫.jpg'),
            resultAsset(2, fileName: '狗.mp4', video: true),
          ],
          nextOffset: null,
        );
      final List<int> previews = <int>[];
      final ValueNotifier<bool> visible = ValueNotifier<bool>(true);
      addTearDown(visible.dispose);

      await pumpTeaPage(
        tester,
        page: _ResultHost(
          visible: visible,
          onExit: () {},
          onPreview: (SelectionAsset asset) => previews.add(asset.id),
        ),
        overrides: <Override>[handoffGatewayProvider.overrideWithValue(fake)],
      );

      final Finder firstItem = find.byKey(
        const ValueKey<String>('selection-result-item-1'),
      );
      expect(firstItem, findsOneWidget);
      expect(find.text('狗.mp4'), findsOneWidget);

      // 单击不改变任何东西，也不触发预览。
      await tester.tap(firstItem);
      await tester.pump(const Duration(milliseconds: 400));
      expect(previews, isEmpty);

      // 双击触发只读预览。
      await tester.tap(firstItem);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(firstItem);
      await tester.pumpAndSettle();
      expect(previews, <int>[1]);

      final Finder secondItem = find.byKey(
        const ValueKey<String>('selection-result-item-2'),
      );
      final Element secondElement = tester.element(secondItem);
      Focus.of(secondElement).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      expect(previews, <int>[1, 2]);

      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(previews, <int>[1, 2, 2]);
    });

    testWidgets('分页加载更多后显示已显示全部 N 项', (tester) async {
      final FakeHandoffGateway fake = FakeHandoffGateway()
        ..onPage = (String ref, int offset, int limit) async {
          if (offset == 0) {
            return resultPage(
              selectionRef: ref,
              snapshot: 3,
              available: 3,
              items: <SelectionAsset>[resultAsset(1), resultAsset(2)],
              nextOffset: 2,
            );
          }
          if (offset == 2) {
            return resultPage(
              selectionRef: ref,
              snapshot: 3,
              available: 3,
              items: <SelectionAsset>[resultAsset(3)],
              nextOffset: null,
            );
          }
          throw StateError('意外的 offset: $offset');
        };
      final ValueNotifier<bool> visible = ValueNotifier<bool>(true);
      addTearDown(visible.dispose);

      await pumpTeaPage(
        tester,
        page: _ResultHost(visible: visible, onExit: () {}, pageSize: 2),
        overrides: <Override>[handoffGatewayProvider.overrideWithValue(fake)],
      );

      expect(fake.pageRequests.single.offset, 0);
      expect(fake.pageRequests.single.limit, 2);

      final Finder loadMore = find.byKey(
        const ValueKey<String>('selection-result-load-more'),
      );
      expect(loadMore, findsOneWidget);
      await tester.tap(loadMore);
      await tester.pumpAndSettle();

      expect(fake.pageRequests, hasLength(2));
      expect(fake.pageRequests.last.offset, 2);
      expect(fake.pageRequests.last.limit, 2);
      expect(
        find.byKey(const ValueKey<String>('selection-result-item-3')),
        findsOneWidget,
      );
      expect(find.text('已显示全部 3 项'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('selection-result-load-more')),
        findsNothing,
      );
    });

    testWidgets('首次读取失败显示错误与重试入口，不冒充空态；重试成功',
        (tester) async {
      bool failing = true;
      final FakeHandoffGateway fake = FakeHandoffGateway()
        ..onPage = (String ref, int offset, int limit) async {
          if (failing) {
            throw const TeaAppError(
              code: TeaErrorCodes.notFound,
              message: '已过期',
              requestId: 'req-page',
              durationMs: 0,
            );
          }
          return resultPage(
            selectionRef: ref,
            snapshot: 1,
            available: 1,
            items: <SelectionAsset>[resultAsset(1)],
            nextOffset: null,
          );
        };
      final ValueNotifier<bool> visible = ValueNotifier<bool>(true);
      addTearDown(visible.dispose);

      await pumpTeaPage(
        tester,
        page: _ResultHost(visible: visible, onExit: () {}),
        overrides: <Override>[handoffGatewayProvider.overrideWithValue(fake)],
      );

      expect(
        find.byKey(const ValueKey<String>('selection-result-error')),
        findsOneWidget,
      );
      expect(
        find.text('结果读取失败：这份快照已不存在或已失效：已过期'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('selection-result-unavailable')),
        findsOneWidget,
      );
      expect(find.text('这份快照暂时读不出来，请重试。'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('selection-result-empty')),
        findsNothing,
      );
      expect(find.text('这份快照里的素材都已不可用。'), findsNothing);

      failing = false;
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();

      expect(fake.pageRequests, hasLength(2));
      expect(
        find.byKey(const ValueKey<String>('selection-result-error')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('selection-result-unavailable')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('selection-result-item-1')),
        findsOneWidget,
      );
    });

    testWidgets('快照内素材全部不可用时显示空态（区别于读取失败）',
        (tester) async {
      final FakeHandoffGateway fake = FakeHandoffGateway()
        ..onPage = (String ref, int offset, int limit) async => resultPage(
          selectionRef: ref,
          snapshot: 2,
          available: 0,
          missing: 2,
          items: const <SelectionAsset>[],
          nextOffset: null,
        );
      final ValueNotifier<bool> visible = ValueNotifier<bool>(true);
      addTearDown(visible.dispose);

      await pumpTeaPage(
        tester,
        page: _ResultHost(visible: visible, onExit: () {}),
        overrides: <Override>[handoffGatewayProvider.overrideWithValue(fake)],
      );

      expect(
        find.byKey(const ValueKey<String>('selection-result-empty')),
        findsOneWidget,
      );
      expect(find.text('这份快照里的素材都已不可用。'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('selection-result-error')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('selection-result-unavailable')),
        findsNothing,
      );
      expect(find.text('2 项已不可用（被删除或已移出总库），不会显示'), findsOneWidget);
    });

    testWidgets('卸载保存浏览进度，重挂恢复已加载页数与滚动位置',
        (tester) async {
      final FakeHandoffGateway fake = FakeHandoffGateway()
        ..onPage = (String ref, int offset, int limit) async {
          if (offset == 0) {
            return resultPage(
              selectionRef: ref,
              snapshot: 60,
              available: 60,
              items: _assets(1, 20),
              nextOffset: 20,
            );
          }
          if (offset == 20) {
            return resultPage(
              selectionRef: ref,
              snapshot: 60,
              available: 60,
              items: _assets(21, 40),
              nextOffset: 40,
            );
          }
          return resultPage(
            selectionRef: ref,
            snapshot: 60,
            available: 60,
            items: _assets(41, 60),
            nextOffset: null,
          );
        };
      final ValueNotifier<bool> visible = ValueNotifier<bool>(true);
      addTearDown(visible.dispose);

      await pumpTeaPage(
        tester,
        page: _ResultHost(visible: visible, onExit: () {}, pageSize: 20),
        overrides: <Override>[handoffGatewayProvider.overrideWithValue(fake)],
      );

      expect(fake.pageRequests, hasLength(1));
      expect(find.text('已显示全部 20 项'), findsNothing);
      final Finder loadMore = find.byKey(
        const ValueKey<String>('selection-result-load-more'),
      );
      await tester.tap(loadMore);
      await tester.pumpAndSettle();
      expect(fake.pageRequests, hasLength(2));
      expect(fake.pageRequests.last.offset, 20);

      final Finder scrollView = find.byType(CustomScrollView);
      final ScrollableState scrollable = tester.state<ScrollableState>(
        find
            .descendant(of: scrollView, matching: find.byType(Scrollable))
            .first,
      );
      expect(scrollable.position.maxScrollExtent, greaterThan(100));
      await tester.drag(scrollView, const Offset(0, -100));
      await tester.pumpAndSettle();
      final double savedOffset = scrollable.position.pixels;
      expect(savedOffset, greaterThan(0));

      final ProviderContainer container = ProviderScope.containerOf(
        tester.element(
          find.byKey(const ValueKey<String>('result-host-scaffold')),
        ),
        listen: false,
      );

      // 卸载：保存 loadedPages 与 scrollTop。
      visible.value = false;
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('selection-result-view')),
        findsNothing,
      );
      SelectionProgress? progress =
          container.read(selectionResultProvider).progressBySelection['sel_1'];
      expect(progress, isNotNull);
      expect(progress!.loadedPages, 2);
      expect(progress.scrollTop, closeTo(savedOffset, 1.0));

      // close 只清目标，不清已保存的浏览位置。
      container.read(selectionResultProvider.notifier).close();
      expect(container.read(selectionResultProvider).target, isNull);
      progress =
          container.read(selectionResultProvider).progressBySelection['sel_1'];
      expect(progress, isNotNull);
      expect(progress!.loadedPages, 2);
      expect(progress.scrollTop, closeTo(savedOffset, 1.0));

      // 重挂：按保存的页数（2 页）重新取，再恢复滚动位置。
      fake.pageRequests.clear();
      visible.value = true;
      await tester.pumpAndSettle();

      expect(fake.pageRequests, hasLength(2));
      expect(fake.pageRequests[0].offset, 0);
      expect(fake.pageRequests[0].limit, 20);
      expect(fake.pageRequests[1].offset, 20);
      expect(fake.pageRequests[1].limit, 20);

      final ScrollableState restored = tester.state<ScrollableState>(
        find
            .descendant(
              of: find.byType(CustomScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(restored.position.pixels, closeTo(savedOffset, 1.0));
      expect(
        find.byKey(const ValueKey<String>('selection-result-item-21')),
        findsOneWidget,
      );
    });
  });
}
