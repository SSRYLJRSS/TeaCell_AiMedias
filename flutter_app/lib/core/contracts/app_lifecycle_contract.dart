/// 应用生命周期契约：窗口关闭与关停链路的唯一依赖。
///
/// [`TeaWindowCloseHandler`] 只依赖本接口；真实实现由 F2 桥接层（`bootstrap` /
/// `shutdown`）提供，F3a 骨架阶段使用 `FakeAppLifecycleContract` 接线。
abstract interface class AppLifecycleContract {
  /// 释放后台任务、事件订阅、Agent Host 与原生资源。
  ///
  /// 实现必须可被窗口关闭链路等待；重复调用由实现自身保证安全。
  Future<void> shutdown();
}
