import 'dart:async';

import 'package:flutter/services.dart' show HardwareKeyboard;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';

/// 网格默认内存多选实现：与 `SelectionContract` / 旧 `selectionStore.ts` 语义一致。
class InMemorySelectionContract implements SelectionContract {
  InMemorySelectionContract({
    Set<int> selected = const <int>{},
    int? anchorIndex,
    bool truncated = false,
    int? selectionTotal,
  }) : _snapshot = SelectionSnapshot(
         selected: selected,
         anchorIndex: anchorIndex,
         truncated: truncated,
         selectionTotal: selectionTotal,
       );

  final StreamController<SelectionSnapshot> _controller =
      StreamController<SelectionSnapshot>.broadcast(sync: true);
  SelectionSnapshot _snapshot;
  bool _disposed = false;

  @override
  SelectionSnapshot get snapshot => _snapshot;

  @override
  Stream<SelectionSnapshot> get changes => _controller.stream;

  void _emit(SelectionSnapshot next) {
    _snapshot = next;
    if (!_disposed && !_controller.isClosed) {
      _controller.add(next);
    }
  }

  @override
  void toggle(int assetId, int index, {required bool additive}) {
    final Set<int> next = <int>{if (additive) ..._snapshot.selected};
    if (additive && next.contains(assetId)) {
      next.remove(assetId);
    } else {
      next.add(assetId);
    }
    _emit(
      SelectionSnapshot(
        selected: next,
        anchorIndex: index,
        truncated: _snapshot.truncated,
        selectionTotal: _snapshot.selectionTotal,
      ),
    );
  }

  @override
  void rangeTo(int index, List<int> orderedIds) {
    final int from = _snapshot.anchorIndex ?? index;
    final int lo = from < index ? from : index;
    final int hi = from < index ? index : from;
    final List<int> idsInRange = <int>[];
    for (int i = lo; i <= hi; i++) {
      if (i >= 0 && i < orderedIds.length) {
        idsInRange.add(orderedIds[i]);
      }
    }
    final bool allSelected = idsInRange.every(
      (int id) => _snapshot.selected.contains(id),
    );
    final Set<int> next = <int>{..._snapshot.selected};
    if (allSelected) {
      next.removeAll(idsInRange);
    } else {
      next.addAll(idsInRange);
    }
    _emit(
      SelectionSnapshot(
        selected: next,
        anchorIndex: index,
        truncated: _snapshot.truncated,
        selectionTotal: _snapshot.selectionTotal,
      ),
    );
  }

  @override
  void setAll(List<int> ids, {SelectionMeta? meta}) {
    _emit(
      SelectionSnapshot(
        selected: ids.toSet(),
        anchorIndex: ids.isEmpty ? null : ids.length - 1,
        truncated: meta?.truncated ?? _snapshot.truncated,
        selectionTotal: meta?.total ?? ids.length,
      ),
    );
  }

  @override
  void invert(List<int> allIds, {SelectionMeta? meta}) {
    _emit(
      SelectionSnapshot(
        selected: <int>{
          for (final int id in allIds)
            if (!_snapshot.selected.contains(id)) id,
        },
        anchorIndex: _snapshot.anchorIndex,
        truncated: meta?.truncated ?? _snapshot.truncated,
        selectionTotal: meta?.total ?? allIds.length,
      ),
    );
  }

  @override
  void clear() {
    _emit(
      SelectionSnapshot(anchorIndex: null, truncated: false, selectionTotal: 0),
    );
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _controller.close();
  }
}

/// 查看器缺省替身：W2-B 实现 `ViewerLauncher` 后由宿主覆盖该 provider。
class NoopViewerLauncher implements ViewerLauncher {
  const NoopViewerLauncher();

  @override
  bool get isOpen => false;

  @override
  Stream<bool> get openChanges => const Stream<bool>.empty();

  @override
  Future<void> open({
    required int assetId,
    List<int> orderedAssetIds = const <int>[],
    int? startIndex,
  }) async {}

  @override
  Future<void> close() async {}
}

/// 网格 / 工具栏 / 交接共享的同一多选实例；宿主可覆盖为跨页面共享实现。
final Provider<SelectionContract> librarySelectionContractProvider =
    Provider<SelectionContract>((Ref ref) {
      final InMemorySelectionContract contract = InMemorySelectionContract();
      ref.onDispose(() {
        unawaited(contract.dispose());
      });
      return contract;
    });

/// 双击 / Enter 打开查看器走 [ViewerLauncher] 契约，不直接依赖 W2-B。
final Provider<ViewerLauncher> libraryViewerLauncherProvider =
    Provider<ViewerLauncher>((Ref ref) => const NoopViewerLauncher());

/// 多选快照的 Riverpod 投影：订阅 [SelectionContract.changes]。
class LibrarySelectionNotifier extends Notifier<SelectionSnapshot> {
  StreamSubscription<SelectionSnapshot>? _subscription;

  @override
  SelectionSnapshot build() {
    final SelectionContract contract = ref.watch(
      librarySelectionContractProvider,
    );
    unawaited(_subscription?.cancel());
    _subscription = contract.changes.listen((SelectionSnapshot snapshot) {
      state = snapshot;
    });
    ref.onDispose(() {
      unawaited(_subscription?.cancel());
      _subscription = null;
    });
    return contract.snapshot;
  }

  SelectionContract get _contract => ref.read(librarySelectionContractProvider);

  void toggle(int assetId, int index, {required bool additive}) {
    _contract.toggle(assetId, index, additive: additive);
    state = _contract.snapshot;
  }

  void rangeTo(int index, List<int> orderedIds) {
    _contract.rangeTo(index, orderedIds);
    state = _contract.snapshot;
  }

  void setAll(List<int> ids, {SelectionMeta? meta}) {
    _contract.setAll(ids, meta: meta);
    state = _contract.snapshot;
  }

  void invert(List<int> allIds, {SelectionMeta? meta}) {
    _contract.invert(allIds, meta: meta);
    state = _contract.snapshot;
  }

  void clear() {
    _contract.clear();
    state = _contract.snapshot;
  }
}

final NotifierProvider<LibrarySelectionNotifier, SelectionSnapshot>
librarySelectionProvider =
    NotifierProvider<LibrarySelectionNotifier, SelectionSnapshot>(
      LibrarySelectionNotifier.new,
    );

/// 平台能力未加载完成时的中性缺省（不做任何 OS 探测，主修饰键按 Ctrl）。
const PlatformCapabilities fallbackLibraryCapabilities = PlatformCapabilities(
  schemaVersion: 1,
  os: PlatformOs.unknown,
  arch: PlatformArch.unknown,
  managedOllama: false,
  preferredVideoProxy: VideoProxyVariant.h264Mp4,
  nativeWindowControls: false,
  primaryModifier: PrimaryModifier.ctrl,
  libraryTransferVersion: null,
  agentHost: false,
);

/// 读取后端声明的平台能力；未就绪时用中性缺省，避免业务代码探测 OS。
PlatformCapabilities watchLibraryCapabilities(WidgetRef ref) {
  return ref.watch(platformCapabilitiesProvider).value ??
      fallbackLibraryCapabilities;
}

/// 事件回调里读取当前平台能力（不建立订阅）。
PlatformCapabilities readLibraryCapabilities(WidgetRef ref) {
  return ref.read(platformCapabilitiesProvider).value ??
      fallbackLibraryCapabilities;
}

/// 加选修饰键由后端 [PlatformCapabilities.primaryModifier] 决定：
/// macOS 为 `⌘`（meta），Windows/Linux 为 `Ctrl`；这里不探测操作系统。
bool isAdditiveSelectionPressed(PlatformCapabilities capabilities) {
  return isPrimaryModifierPressed(capabilities);
}

/// 主修饰键当前是否按下：只按后端声明的主修饰键判断，不混用 Ctrl 与 ⌘。
bool isPrimaryModifierPressed(PlatformCapabilities capabilities) {
  if (capabilities.primaryModifier == PrimaryModifier.meta) {
    return HardwareKeyboard.instance.isMetaPressed;
  }
  return HardwareKeyboard.instance.isControlPressed;
}
