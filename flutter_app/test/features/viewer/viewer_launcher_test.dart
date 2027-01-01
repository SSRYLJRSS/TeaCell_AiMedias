import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/features/viewer/viewer.dart';

import '../../helpers/pump_tea_app.dart';

class _HostHarness extends ConsumerWidget {
  const _HostHarness();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool immersive = ref.watch(viewerImmersiveProvider);
    return Column(
      children: <Widget>[
        Expanded(
          child: ViewerHost(
            pageBuilder:
                (
                  BuildContext context,
                  ViewerOpenRequest request,
                  VoidCallback onClose,
                ) {
                  return SizedBox.expand(
                    key: const Key('fake-viewer-page'),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            'viewer:${request.assetId}:'
                            '${request.orderedAssetIds.join(',')}:'
                            '${request.startIndex}',
                          ),
                          Text(
                            'immersive:$immersive',
                            key: const Key('immersive-state'),
                          ),
                          TextButton(
                            onPressed: onClose,
                            child: const Text('fake-close'),
                          ),
                        ],
                      ),
                    ),
                  );
                },
            child: const Column(
              key: Key('host-child'),
              children: <Widget>[
                Text('library'),
                Text('bottom-nav', key: Key('host-bottom-bar')),
              ],
            ),
          ),
        ),
        Row(
          key: const Key('launcher-controls'),
          children: <Widget>[
            TextButton(
              onPressed: () {
                unawaited(
                  ref
                      .read(viewerLauncherProvider)
                      .open(assetId: 2, orderedAssetIds: <int>[1, 2, 3]),
                );
              },
              child: const Text('open-2'),
            ),
            TextButton(
              onPressed: () {
                unawaited(ref.read(viewerLauncherProvider).open(assetId: 5));
              },
              child: const Text('open-5'),
            ),
            TextButton(
              onPressed: () {
                unawaited(ref.read(viewerLauncherProvider).close());
              },
              child: const Text('close'),
            ),
          ],
        ),
      ],
    );
  }
}

ProviderContainer _containerOf(WidgetTester tester) {
  return ProviderScope.containerOf(
    tester.element(find.byKey(const Key('launcher-controls'))),
  );
}

void main() {
  testWidgets('打开查看器替换宿主 child 并卸载底部导航；关闭后恢复', (WidgetTester tester) async {
    await pumpTeaPage(tester, page: const _HostHarness());
    final ProviderContainer container = _containerOf(tester);
    final ViewerLauncher launcher = container.read(viewerLauncherProvider);
    final List<bool> events = <bool>[];
    final StreamSubscription<bool> sub = launcher.openChanges.listen(events.add);
    addTearDown(() async {
      await sub.cancel();
    });

    expect(launcher.isOpen, isFalse);
    expect(find.byKey(const Key('host-child')), findsOneWidget);
    expect(find.byKey(const Key('host-bottom-bar')), findsOneWidget);
    expect(find.byKey(const Key('fake-viewer-page')), findsNothing);

    await tester.tap(find.text('open-2'));
    await tester.pumpAndSettle();

    expect(launcher.isOpen, isTrue);
    expect(events, <bool>[true]);
    expect(find.byKey(const Key('fake-viewer-page')), findsOneWidget);
    // child（含底部导航）随打开一起卸载
    expect(find.byKey(const Key('host-child')), findsNothing);
    expect(find.byKey(const Key('host-bottom-bar')), findsNothing);
    // startIndex 缺省时由实现按 orderedAssetIds 解析
    expect(find.text('viewer:2:1,2,3:1'), findsOneWidget);

    // 已打开时再次 open 只更新请求，不重复广播 true
    await tester.tap(find.text('open-5'));
    await tester.pumpAndSettle();
    expect(events, <bool>[true]);
    expect(find.text('viewer:5::null'), findsOneWidget);

    await tester.tap(find.text('fake-close'));
    await tester.pumpAndSettle();
    expect(launcher.isOpen, isFalse);
    expect(events, <bool>[true, false]);
    expect(find.byKey(const Key('host-child')), findsOneWidget);
    expect(find.byKey(const Key('host-bottom-bar')), findsOneWidget);
    expect(find.byKey(const Key('fake-viewer-page')), findsNothing);
  });

  testWidgets('外壳 launcher.close 关闭并广播', (WidgetTester tester) async {
    await pumpTeaPage(tester, page: const _HostHarness());
    final ProviderContainer container = _containerOf(tester);
    final ViewerLauncher launcher = container.read(viewerLauncherProvider);
    final List<bool> events = <bool>[];
    final StreamSubscription<bool> sub = launcher.openChanges.listen(events.add);
    addTearDown(() async {
      await sub.cancel();
    });

    await launcher.open(
      assetId: 3,
      orderedAssetIds: <int>[10, 20, 30],
      startIndex: 0,
    );
    await tester.pumpAndSettle();
    expect(find.text('viewer:3:10,20,30:0'), findsOneWidget);

    await tester.tap(find.text('close'));
    await tester.pumpAndSettle();
    expect(launcher.isOpen, isFalse);
    expect(events, <bool>[true, false]);
    expect(find.byKey(const Key('host-child')), findsOneWidget);
  });

  testWidgets('关闭查看器时重置沉浸状态', (WidgetTester tester) async {
    await pumpTeaPage(tester, page: const _HostHarness());
    final ProviderContainer container = _containerOf(tester);
    final ViewerLauncher launcher = container.read(viewerLauncherProvider);

    await launcher.open(assetId: 2);
    await tester.pumpAndSettle();
    container.read(viewerImmersiveProvider.notifier).setImmersive(true);
    await tester.pump();
    expect(find.text('immersive:true'), findsOneWidget);

    await tester.tap(find.text('fake-close'));
    await tester.pumpAndSettle();
    expect(container.read(viewerImmersiveProvider), isFalse);
    expect(container.read(viewerOpenRequestProvider), isNull);
  });

  testWidgets('ViewerImmersiveNotifier setImmersive / reset', (WidgetTester tester) async {
    await pumpTeaPage(tester, page: const _HostHarness());
    final ProviderContainer container = _containerOf(tester);
    expect(container.read(viewerImmersiveProvider), isFalse);
    container.read(viewerImmersiveProvider.notifier).setImmersive(true);
    expect(container.read(viewerImmersiveProvider), isTrue);
    container.read(viewerImmersiveProvider.notifier).reset();
    expect(container.read(viewerImmersiveProvider), isFalse);
    expect(find.byKey(const Key('host-child')), findsOneWidget);
  });

  test('ViewerOpenRequest 值相等按 assetId / 顺序列表 / startIndex', () {
    const ViewerOpenRequest a = ViewerOpenRequest(
      assetId: 2,
      orderedAssetIds: <int>[1, 2, 3],
      startIndex: 1,
    );
    const ViewerOpenRequest b = ViewerOpenRequest(
      assetId: 2,
      orderedAssetIds: <int>[1, 2, 3],
      startIndex: 1,
    );
    const ViewerOpenRequest c = ViewerOpenRequest(
      assetId: 2,
      orderedAssetIds: <int>[1, 2],
      startIndex: 1,
    );
    const ViewerOpenRequest d = ViewerOpenRequest(
      assetId: 2,
      orderedAssetIds: <int>[1, 2, 3],
      startIndex: 0,
    );
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a == c, isFalse);
    expect(a == d, isFalse);
  });
}
