import 'package:material_ui/material_ui.dart';

/// 全选 / 反选触顶截断时的元数据（§4.6）。
@immutable
class SelectionMeta {
  const SelectionMeta({required this.truncated, required this.total});

  final bool truncated;
  final int total;
}

/// 素材网格多选快照（不可变）。
@immutable
class SelectionSnapshot {
  SelectionSnapshot({
    Set<int> selected = const <int>{},
    this.anchorIndex,
    this.truncated = false,
    int? selectionTotal,
  })  : selected = Set<int>.unmodifiable(selected),
        selectionTotal = selectionTotal ?? selected.length;

  /// 已选素材 ID。
  final Set<int> selected;

  /// Shift 范围选锚点（网格扁平索引）。
  final int? anchorIndex;

  /// 最近一次全选 / 反选是否触顶 100000；截断后手动增删仍保持粘性。
  final bool truncated;

  /// 匹配总数，供「已选 N / total」展示。
  final int selectionTotal;

  int get count => selected.length;

  bool isSelected(int assetId) => selected.contains(assetId);

  static final SelectionSnapshot empty = SelectionSnapshot();

  @override
  bool operator ==(Object other) {
    if (other is! SelectionSnapshot) return false;
    if (other.anchorIndex != anchorIndex ||
        other.truncated != truncated ||
        other.selectionTotal != selectionTotal ||
        other.selected.length != selected.length) {
      return false;
    }
    return other.selected.containsAll(selected);
  }

  @override
  int get hashCode => Object.hash(
        Object.hashAllUnordered(selected),
        anchorIndex,
        truncated,
        selectionTotal,
      );
}

/// 网格多选契约：单击 / 加选切换 / Shift 范围选 / 全选 / 反选 / 清空。
///
/// 素材网格（W2-A1）写入，交接与回收站（W2-A2）、查看器（W2-B）读取同一实例。
abstract interface class SelectionContract {
  SelectionSnapshot get snapshot;

  /// 每次状态变化推送一份新快照（广播流）。
  Stream<SelectionSnapshot> get changes;

  /// 单击 / 加选（Windows/Linux Ctrl，macOS ⌘）切换单张。
  void toggle(int assetId, int index, {required bool additive});

  /// Shift：按网格索引闭区间范围选；范围内全已选则取消整个范围。
  void rangeTo(int index, List<int> orderedIds);

  /// 全选给定 ID 集（当前筛选结果）。
  void setAll(List<int> ids, {SelectionMeta? meta});

  /// 反选；meta 携带截断信息。
  void invert(List<int> allIds, {SelectionMeta? meta});

  /// 清空选择并复位锚点、截断标记与总数。
  void clear();
}
