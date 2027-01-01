import 'package:teacell_ai_media_manager/src/rust/error.dart' as rust;

/// Dart-side mirror of Rust `BridgeError { code, message, cause? }`.
///
/// UI and Riverpod layers catch [BridgeFailure] and switch on [code]; core
/// machine codes such as `MAINTENANCE_ACTIVE`, `PLAN_CHANGED` and
/// `GRANT_REVOKED` pass through unchanged.
class BridgeFailure implements Exception {
  const BridgeFailure({required this.code, required this.message, this.cause});

  factory BridgeFailure.fromRust(rust.BridgeError error) {
    return BridgeFailure(
      code: error.code,
      message: error.message,
      cause: error.cause,
    );
  }

  final String code;
  final String message;
  final String? cause;

  @override
  String toString() {
    final String suffix = cause == null ? '' : ' (cause: $cause)';
    return '[$code] $message$suffix';
  }
}
