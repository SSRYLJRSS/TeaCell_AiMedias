/// Convenience entrypoint for UI/Riverpod consumers of the F2 bridge layer.
///
/// UI code imports this barrel (or `lib/core/bridge/bridge.dart`) and never
/// imports `lib/src/rust/frb_generated.dart` directly.
export '../core/bridge/bridge.dart';
