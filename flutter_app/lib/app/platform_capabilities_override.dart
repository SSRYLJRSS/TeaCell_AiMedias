import '../core/contracts/platform_capabilities.dart';
import '../core/state/platform_capabilities_provider.dart';

/// 以 `TeaApp.capabilities` 为单一事实来源的平台能力覆盖。
///
/// `TeaShell` 把同一份 [PlatformCapabilities] 直接传给页面（助手页、悬浮
/// 助手等）；根 `ProviderScope` 用它覆盖 `platformCapabilitiesProvider`，
/// 让会话/打标等 notifier 与页面读到完全一致的能力，避免页面按壳层能力
/// 禁用而 notifier 仍按桥接二次读取结果探测（W3-A 观察 3）。
///
/// 生产 `main.dart` 已由 `AppBootstrapper` 把桥接读取到的真实能力传给
/// `TeaApp.capabilities`；测试或未注入桥接时才以
/// `PlatformCapabilities.placeholder()` 兜底。两处必须共用同一份能力，
/// 否则 provider 与壳层/桥接值会静默分叉。
class ProvidedPlatformCapabilitiesNotifier
    extends PlatformCapabilitiesNotifier {
  ProvidedPlatformCapabilitiesNotifier(this._capabilities);

  final PlatformCapabilities _capabilities;

  @override
  Future<PlatformCapabilities> build() async => _capabilities;
}
