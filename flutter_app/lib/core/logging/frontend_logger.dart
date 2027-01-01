import 'dart:convert';

import 'package:flutter/foundation.dart' show immutable;
import 'package:teacell_ai_media_manager/core/state/bridge_client_api.dart';
import 'package:teacell_ai_media_manager/core/state/request_id.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

enum FrontendLogLevel { debug, info, warn, error }

@immutable
class FrontendLogEntry {
  const FrontendLogEntry({
    required this.level,
    required this.message,
    required this.requestId,
    required this.durationMs,
    required this.timestamp,
    this.fields,
    this.error,
    this.stackTrace,
  });

  final FrontendLogLevel level;
  final String message;
  final String requestId;
  final int durationMs;
  final DateTime timestamp;
  final Map<String, Object?>? fields;
  final Object? error;
  final StackTrace? stackTrace;
}

/// Frontend logger that keeps a bounded in-memory ring buffer and forwards
/// entries to Rust `log_frontend` through the injected [BridgeClientApi].
///
/// Forwarding failures never throw back into callers; they are counted in
/// [forwardFailures] and the local buffer still keeps the entry. Every
/// forwarded entry carries `requestId` and `durationMs` in its JSON context.
class FrontendLogger {
  FrontendLogger({required this.bridge, this.maxBuffer = 200})
    : assert(maxBuffer > 0);

  final BridgeClientApi bridge;
  final int maxBuffer;

  /// When false only the in-memory buffer is written (useful before the bridge
  /// is ready or in tests).
  bool forwardEnabled = true;

  final List<FrontendLogEntry> _buffer = <FrontendLogEntry>[];
  final List<Object> forwardFailures = <Object>[];
  int forwardedCount = 0;

  List<FrontendLogEntry> get buffer =>
      List<FrontendLogEntry>.unmodifiable(_buffer);

  Future<void> log({
    required FrontendLogLevel level,
    required String message,
    String? requestId,
    int durationMs = 0,
    Map<String, Object?>? fields,
    Object? error,
    StackTrace? stackTrace,
  }) async {
    final String id = requestId ?? RequestId.next('log');
    final FrontendLogEntry entry = FrontendLogEntry(
      level: level,
      message: message,
      requestId: id,
      durationMs: durationMs,
      timestamp: DateTime.now(),
      fields: fields == null
          ? null
          : Map<String, Object?>.unmodifiable(fields),
      error: error,
      stackTrace: stackTrace,
    );
    _buffer.add(entry);
    if (_buffer.length > maxBuffer) {
      _buffer.removeRange(0, _buffer.length - maxBuffer);
    }
    if (!forwardEnabled) return;
    final Map<String, Object?> context = <String, Object?>{
      'requestId': id,
      'durationMs': durationMs,
      if (fields != null) ...fields,
      if (error != null) 'error': error.toString(),
      if (stackTrace != null) 'stackTrace': stackTrace.toString(),
    };
    try {
      await bridge.logFrontend(<String, Object?>{
        'level': level.name,
        'message': message,
        'context': jsonEncode(context),
      });
      forwardedCount += 1;
    } catch (forwardError) {
      forwardFailures.add(forwardError);
    }
  }

  Future<void> debug(
    String message, {
    String? requestId,
    int durationMs = 0,
    Map<String, Object?>? fields,
  }) => log(
    level: FrontendLogLevel.debug,
    message: message,
    requestId: requestId,
    durationMs: durationMs,
    fields: fields,
  );

  Future<void> info(
    String message, {
    String? requestId,
    int durationMs = 0,
    Map<String, Object?>? fields,
  }) => log(
    level: FrontendLogLevel.info,
    message: message,
    requestId: requestId,
    durationMs: durationMs,
    fields: fields,
  );

  Future<void> warn(
    String message, {
    String? requestId,
    int durationMs = 0,
    Map<String, Object?>? fields,
    Object? error,
    StackTrace? stackTrace,
  }) => log(
    level: FrontendLogLevel.warn,
    message: message,
    requestId: requestId,
    durationMs: durationMs,
    fields: fields,
    error: error,
    stackTrace: stackTrace,
  );

  Future<void> error(
    String message, {
    String? requestId,
    int durationMs = 0,
    Map<String, Object?>? fields,
    Object? error,
    StackTrace? stackTrace,
  }) => log(
    level: FrontendLogLevel.error,
    message: message,
    requestId: requestId,
    durationMs: durationMs,
    fields: fields,
    error: error,
    stackTrace: stackTrace,
  );

  Future<void> logTeaAppError(TeaAppError teaError, {String? source}) {
    return log(
      level: FrontendLogLevel.error,
      message: teaError.message,
      requestId: teaError.requestId,
      durationMs: teaError.durationMs,
      error: teaError.cause ?? teaError.message,
      stackTrace: teaError.stackTrace,
      fields: <String, Object?>{
        'code': teaError.code,
        if (teaError.cause != null) 'cause': teaError.cause,
        if (source != null) 'source': source,
      },
    );
  }
}
