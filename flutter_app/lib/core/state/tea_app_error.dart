import 'dart:io' show FileSystemException;

import 'package:flutter/foundation.dart' show immutable;
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/request_id.dart';

/// Canonical error codes emitted by the Rust core or synthesized on the Dart
/// side. UI branches compare [TeaAppError.code] (or the `isX` helpers below)
/// instead of matching localized Chinese messages.
abstract final class TeaErrorCodes {
  static const String invalidArg = 'INVALID_ARG';
  static const String notFound = 'NOT_FOUND';
  static const String conflict = 'CONFLICT';
  static const String cancelled = 'CANCELLED';
  static const String timeout = 'TIMEOUT';
  static const String fileLocked = 'FILE_LOCKED';
  static const String unauthorized = 'UNAUTHORIZED';
  static const String unsupported = 'UNSUPPORTED';
  static const String internal = 'INTERNAL';

  /// Core machine codes that must never be rewritten by the frontend.
  static const String maintenanceActive = 'MAINTENANCE_ACTIVE';
  static const String planChanged = 'PLAN_CHANGED';
  static const String grantRevoked = 'GRANT_REVOKED';

  /// Synthesized when a non-[BridgeFailure] exception reaches the state layer.
  static const String unexpected = 'UNEXPECTED';

  /// Synthetic code for a malformed bridge response.
  static const String invalidResponse = 'INVALID_RESPONSE';

  /// Local preferences file IO failure.
  static const String prefsIo = 'PREFS_IO';
}

/// Unified frontend error carried by providers and UI state.
///
/// - [code] is the machine code (`MAINTENANCE_ACTIVE`, `PLAN_CHANGED`,
///   `GRANT_REVOKED`, ...); never branch on [message].
/// - [cause] preserves the Rust `BridgeError.cause` or the string form of the
///   original thrown object.
/// - [requestId] and [durationMs] correlate and profile the failed request.
@immutable
class TeaAppError implements Exception {
  const TeaAppError({
    required this.code,
    required this.message,
    this.cause,
    required this.requestId,
    required this.durationMs,
    this.stackTrace,
  });

  /// Wrap a [BridgeFailure] losslessly: `code`/`message`/`cause` are copied
  /// verbatim while request metadata is attached.
  factory TeaAppError.fromBridgeFailure(
    BridgeFailure failure, {
    required String requestId,
    required int durationMs,
    StackTrace? stackTrace,
  }) {
    return TeaAppError(
      code: failure.code,
      message: failure.message,
      cause: failure.cause,
      requestId: requestId,
      durationMs: durationMs,
      stackTrace: stackTrace,
    );
  }

  /// Map any thrown object into a [TeaAppError].
  ///
  /// - [TeaAppError] keeps its existing code/cause/requestId/durationMs.
  /// - [BridgeFailure] keeps code/message/cause intact.
  /// - [FileSystemException] becomes [TeaErrorCodes.prefsIo].
  /// - Anything else becomes [TeaErrorCodes.unexpected] with the original
  ///   `toString()` preserved in both `message` and `cause`.
  factory TeaAppError.from(
    Object error, {
    required String requestId,
    required int durationMs,
    StackTrace? stackTrace,
  }) {
    if (error is TeaAppError) {
      return TeaAppError(
        code: error.code,
        message: error.message,
        cause: error.cause,
        requestId: error.requestId.isEmpty ? requestId : error.requestId,
        durationMs: error.durationMs == 0 ? durationMs : error.durationMs,
        stackTrace: error.stackTrace ?? stackTrace,
      );
    }
    if (error is BridgeFailure) {
      return TeaAppError.fromBridgeFailure(
        error,
        requestId: requestId,
        durationMs: durationMs,
        stackTrace: stackTrace,
      );
    }
    if (error is FileSystemException) {
      return TeaAppError(
        code: TeaErrorCodes.prefsIo,
        message: error.message.isEmpty ? error.toString() : error.message,
        cause: error.toString(),
        requestId: requestId,
        durationMs: durationMs,
        stackTrace: stackTrace,
      );
    }
    return TeaAppError(
      code: TeaErrorCodes.unexpected,
      message: error.toString(),
      cause: error.toString(),
      requestId: requestId,
      durationMs: durationMs,
      stackTrace: stackTrace,
    );
  }

  final String code;
  final String message;
  final String? cause;
  final String requestId;
  final int durationMs;
  final StackTrace? stackTrace;

  bool hasCode(String expected) => code == expected;
  bool get isCancelled => hasCode(TeaErrorCodes.cancelled);
  bool get isNotFound => hasCode(TeaErrorCodes.notFound);
  bool get isConflict => hasCode(TeaErrorCodes.conflict);
  bool get isMaintenanceActive => hasCode(TeaErrorCodes.maintenanceActive);
  bool get isPlanChanged => hasCode(TeaErrorCodes.planChanged);
  bool get isGrantRevoked => hasCode(TeaErrorCodes.grantRevoked);
  bool get isUnexpected => hasCode(TeaErrorCodes.unexpected);

  TeaAppError copyWith({
    String? code,
    String? message,
    String? cause,
    String? requestId,
    int? durationMs,
    StackTrace? stackTrace,
  }) {
    return TeaAppError(
      code: code ?? this.code,
      message: message ?? this.message,
      cause: cause ?? this.cause,
      requestId: requestId ?? this.requestId,
      durationMs: durationMs ?? this.durationMs,
      stackTrace: stackTrace ?? this.stackTrace,
    );
  }

  @override
  String toString() {
    final String causeSuffix = cause == null ? '' : ', cause: $cause';
    return 'TeaAppError[$code] $message '
        '(requestId: $requestId, durationMs: ${durationMs}ms$causeSuffix)';
  }

  @override
  bool operator ==(Object other) {
    return other is TeaAppError &&
        other.code == code &&
        other.message == message &&
        other.cause == cause &&
        other.requestId == requestId &&
        other.durationMs == durationMs;
  }

  @override
  int get hashCode => Object.hash(code, message, cause, requestId, durationMs);
}

/// Run an async operation, measuring elapsed time and mapping any thrown error
/// into a [TeaAppError] carrying a fresh requestId and the measured duration.
Future<T> teaGuard<T>(
  Future<T> Function() action, {
  String operation = 'request',
  String? requestId,
}) async {
  final String id = requestId ?? RequestId.next(operation);
  final Stopwatch stopwatch = Stopwatch()..start();
  try {
    return await action();
  } catch (error, stackTrace) {
    stopwatch.stop();
    throw TeaAppError.from(
      error,
      requestId: id,
      durationMs: stopwatch.elapsedMilliseconds,
      stackTrace: stackTrace,
    );
  }
}
