/// 查看器启动契约：素材网格 / 超级搜索（消费方）与查看器（W2-B 实现方）解耦。
abstract interface class ViewerLauncher {
  bool get isOpen;

  /// 查看器开关变化（广播流）。
  Stream<bool> get openChanges;

  /// 打开查看器并定位到 [assetId]。
  ///
  /// [orderedAssetIds] 提供胶片条与上一张 / 下一张的上下文顺序，
  /// [startIndex] 为 [assetId] 在该顺序中的起点（缺省时由实现查找）。
  Future<void> open({
    required int assetId,
    List<int> orderedAssetIds = const <int>[],
    int? startIndex,
  });

  /// 关闭查看器。
  Future<void> close();
}
