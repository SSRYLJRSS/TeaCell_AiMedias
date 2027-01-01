import 'dart:convert';

import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/src/rust/error.dart' as rust;

/// Signature shared by every generated FRB command wrapper.
typedef BridgeInvoke = Future<String> Function({required String argsJson});

/// Encode camelCase arguments as JSON, invoke the thin Rust wrapper and decode
/// its canonical serde JSON result. Core [rust.BridgeError]s become
/// [BridgeFailure]s with `code`/`message`/`cause` intact.
Future<Object?> invokeBridgeJson(
  BridgeInvoke invoke, [
  Map<String, Object?> args = const <String, Object?>{},
]) async {
  final String argsJson = jsonEncode(args);
  try {
    final String raw = await invoke(argsJson: argsJson);
    return jsonDecode(raw) as Object?;
  } on rust.BridgeError catch (error) {
    throw BridgeFailure.fromRust(error);
  }
}

/// Run a generated non-JSON FRB function (events stream helpers, lifecycle)
/// while mapping [rust.BridgeError] to [BridgeFailure].
Future<T> guardBridge<T>(Future<T> Function() action) async {
  try {
    return await action();
  } on rust.BridgeError catch (error) {
    throw BridgeFailure.fromRust(error);
  }
}
