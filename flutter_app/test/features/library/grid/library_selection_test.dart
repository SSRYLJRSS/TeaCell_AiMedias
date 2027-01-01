import 'dart:async';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_selection.dart';

const PlatformCapabilities ctrlCapabilities = PlatformCapabilities(
  schemaVersion: 1,
  os: PlatformOs.windows,
  arch: PlatformArch.x86_64,
  managedOllama: true,
  preferredVideoProxy: VideoProxyVariant.h264Mp4,
  nativeWindowControls: false,
  primaryModifier: PrimaryModifier.ctrl,
  libraryTransferVersion: null,
  agentHost: false,
);

const PlatformCapabilities metaCapabilities = PlatformCapabilities(
  schemaVersion: 1,
  os: PlatformOs.macos,
  arch: PlatformArch.aarch64,
  managedOllama: false,
  preferredVideoProxy: VideoProxyVariant.h264Mp4,
  nativeWindowControls: true,
  primaryModifier: PrimaryModifier.meta,
  libraryTransferVersion: null,
  agentHost: false,
);

void main() {
  group('InMemorySelectionContract 多选语义', () {
    test('单击（非加选）替换为单选，再次点击其他项替换', () {
      final InMemorySelectionContract contract = InMemorySelectionContract();
      addTearDown(contract.dispose);
      contract.toggle(1, 0, additive: false);
      expect(contract.snapshot.selected, <int>{1});
      expect(contract.snapshot.anchorIndex, 0);
      contract.toggle(2, 1, additive: false);
      expect(contract.snapshot.selected, <int>{2});
      expect(contract.snapshot.anchorIndex, 1);
      contract.toggle(2, 1, additive: false);
      expect(contract.snapshot.selected, <int>{2});
    });

    test('主修饰键加选：添加新项与再次点击减选，保留其余选择', () {
      final InMemorySelectionContract contract = InMemorySelectionContract();
      addTearDown(contract.dispose);
      contract.toggle(1, 0, additive: true);
      contract.toggle(2, 1, additive: true);
      expect(contract.snapshot.selected, <int>{1, 2});
      contract.toggle(1, 0, additive: true);
      expect(contract.snapshot.selected, <int>{2});
      expect(contract.snapshot.anchorIndex, 0);
    });

    test('截断标记与总数在手动增删时保持粘性', () {
      final InMemorySelectionContract contract = InMemorySelectionContract(
        selected: <int>{1},
        truncated: true,
        selectionTotal: 120000,
      );
      addTearDown(contract.dispose);
      contract.toggle(2, 1, additive: true);
      expect(contract.snapshot.truncated, isTrue);
      expect(contract.snapshot.selectionTotal, 120000);
      expect(contract.snapshot.selected, <int>{1, 2});
    });

    test('Shift 范围选正反向闭区间并更新锚点；全选区间内反向点选取消整段', () {
      final InMemorySelectionContract contract = InMemorySelectionContract();
      addTearDown(contract.dispose);
      const List<int> ids = <int>[10, 20, 30, 40, 50];
      contract.toggle(10, 0, additive: false);
      contract.rangeTo(2, ids);
      expect(contract.snapshot.selected, <int>{10, 20, 30});
      expect(contract.snapshot.anchorIndex, 2);
      contract.rangeTo(4, ids);
      expect(contract.snapshot.selected, <int>{10, 20, 30, 40, 50});
      contract.rangeTo(1, ids);
      expect(contract.snapshot.selected, <int>{10});
      expect(contract.snapshot.anchorIndex, 1);
    });

    test('Shift 范围已全选时取消整个范围', () {
      final InMemorySelectionContract contract = InMemorySelectionContract(
        selected: <int>{1, 2, 3, 4},
        anchorIndex: 0,
      );
      addTearDown(contract.dispose);
      contract.rangeTo(2, const <int>[1, 2, 3, 4]);
      expect(contract.snapshot.selected, <int>{4});
      expect(contract.snapshot.anchorIndex, 2);
    });

    test('Shift 范围越界索引跳过而不写入无效 id', () {
      final InMemorySelectionContract contract = InMemorySelectionContract(
        anchorIndex: 0,
      );
      addTearDown(contract.dispose);
      contract.rangeTo(5, const <int>[7, 8]);
      expect(contract.snapshot.selected, <int>{7, 8});
    });

    test('setAll 写入全集与锚点，并携带截断元数据', () {
      final InMemorySelectionContract contract = InMemorySelectionContract();
      addTearDown(contract.dispose);
      contract.setAll(const <int>[
        3,
        1,
        2,
      ], meta: const SelectionMeta(truncated: true, total: 150000));
      expect(contract.snapshot.selected, <int>{1, 2, 3});
      expect(contract.snapshot.anchorIndex, 2);
      expect(contract.snapshot.truncated, isTrue);
      expect(contract.snapshot.selectionTotal, 150000);
      contract.setAll(const <int>[9]);
      expect(contract.snapshot.selected, <int>{9});
      expect(contract.snapshot.truncated, isTrue);
      expect(contract.snapshot.isSelected(3), isFalse);
    });

    test('invert 取补集并保留锚点与传入元数据', () {
      final InMemorySelectionContract contract = InMemorySelectionContract(
        selected: <int>{1, 3},
        anchorIndex: 0,
      );
      addTearDown(contract.dispose);
      contract.invert(const <int>[
        1,
        2,
        3,
        4,
      ], meta: const SelectionMeta(truncated: false, total: 4));
      expect(contract.snapshot.selected, <int>{2, 4});
      expect(contract.snapshot.anchorIndex, 0);
      expect(contract.snapshot.truncated, isFalse);
      expect(contract.snapshot.selectionTotal, 4);
    });

    test('clear 复位选择、锚点、截断标记与总数', () {
      final InMemorySelectionContract contract = InMemorySelectionContract(
        selected: <int>{1, 2},
        anchorIndex: 1,
        truncated: true,
        selectionTotal: 100000,
      );
      addTearDown(contract.dispose);
      contract.clear();
      expect(contract.snapshot.selected, isEmpty);
      expect(contract.snapshot.anchorIndex, isNull);
      expect(contract.snapshot.truncated, isFalse);
      expect(contract.snapshot.selectionTotal, 0);
    });

    test('changes 广播每次变化，dispose 后关闭', () async {
      final InMemorySelectionContract contract = InMemorySelectionContract();
      final List<int> counts = <int>[];
      final StreamSubscription<SelectionSnapshot> subscription = contract
          .changes
          .listen((SelectionSnapshot snapshot) => counts.add(snapshot.count));
      contract.toggle(1, 0, additive: false);
      contract.toggle(2, 1, additive: true);
      contract.clear();
      await Future<void>.delayed(Duration.zero);
      expect(counts, <int>[1, 2, 0]);
      await subscription.cancel();
      await contract.dispose();
    });
  });

  group('LibrarySelectionNotifier 投影', () {
    test('读写 contract 并同步 provider 状态', () {
      final InMemorySelectionContract contract = InMemorySelectionContract();
      addTearDown(contract.dispose);
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          librarySelectionContractProvider.overrideWithValue(contract),
        ],
      );
      addTearDown(container.dispose);
      final LibrarySelectionNotifier notifier = container.read(
        librarySelectionProvider.notifier,
      );
      expect(container.read(librarySelectionProvider).count, 0);
      notifier.toggle(1, 0, additive: false);
      expect(container.read(librarySelectionProvider).selected, <int>{1});
      notifier.toggle(2, 1, additive: true);
      expect(container.read(librarySelectionProvider).selected, <int>{1, 2});
      notifier.rangeTo(3, const <int>[1, 2, 3, 4]);
      expect(container.read(librarySelectionProvider).selected, <int>{
        1,
        2,
        3,
        4,
      });
      notifier.setAll(const <int>[
        5,
        6,
      ], meta: const SelectionMeta(truncated: true, total: 100000));
      expect(container.read(librarySelectionProvider).selected, <int>{5, 6});
      expect(container.read(librarySelectionProvider).truncated, isTrue);
      notifier.invert(const <int>[
        5,
        6,
        7,
      ], meta: const SelectionMeta(truncated: false, total: 3));
      expect(container.read(librarySelectionProvider).selected, <int>{7});
      notifier.clear();
      expect(container.read(librarySelectionProvider).count, 0);
    });

    test('监听 contract 外部变化', () async {
      final InMemorySelectionContract contract = InMemorySelectionContract();
      addTearDown(contract.dispose);
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          librarySelectionContractProvider.overrideWithValue(contract),
        ],
      );
      addTearDown(container.dispose);
      container.listen<SelectionSnapshot>(
        librarySelectionProvider,
        (SelectionSnapshot? previous, SelectionSnapshot next) {},
        fireImmediately: true,
      );
      contract.toggle(42, 0, additive: false);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(librarySelectionProvider).selected, <int>{42});
    });
  });

  group('平台主修饰键能力判定', () {
    testWidgets('Win/Linux 只认 Ctrl，macOS 只认 ⌘，不探测 OS', (tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      try {
        expect(isPrimaryModifierPressed(ctrlCapabilities), isTrue);
        expect(isAdditiveSelectionPressed(ctrlCapabilities), isTrue);
        expect(isPrimaryModifierPressed(metaCapabilities), isFalse);
        expect(isAdditiveSelectionPressed(metaCapabilities), isFalse);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
        expect(isPrimaryModifierPressed(metaCapabilities), isTrue);
        expect(isAdditiveSelectionPressed(metaCapabilities), isTrue);
        expect(isPrimaryModifierPressed(ctrlCapabilities), isTrue);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        expect(isPrimaryModifierPressed(ctrlCapabilities), isFalse);
        expect(isPrimaryModifierPressed(metaCapabilities), isTrue);
      } finally {
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      }
      expect(isPrimaryModifierPressed(ctrlCapabilities), isFalse);
      expect(isPrimaryModifierPressed(metaCapabilities), isFalse);
    });

    test('缺省能力使用 Ctrl 标签且回退值中性', () {
      expect(fallbackLibraryCapabilities.primaryModifier, PrimaryModifier.ctrl);
      expect(fallbackLibraryCapabilities.os, PlatformOs.unknown);
      expect(ctrlCapabilities.primaryModifierLabel, 'Ctrl');
      expect(metaCapabilities.primaryModifierLabel, '⌘');
    });
  });

  group('InMemorySelectionContract 快照', () {
    test('selected 不可变且相等按集合比较', () {
      final SelectionSnapshot a = SelectionSnapshot(
        selected: <int>{1, 2},
        anchorIndex: 1,
        truncated: true,
        selectionTotal: 100000,
      );
      final SelectionSnapshot b = SelectionSnapshot(
        selected: <int>{2, 1},
        anchorIndex: 1,
        truncated: true,
        selectionTotal: 100000,
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(() => a.selected.add(3), throwsUnsupportedError);
      expect(SelectionSnapshot.empty.count, 0);
    });
  });
}
