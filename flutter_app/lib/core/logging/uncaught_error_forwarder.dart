import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart'
    show FlutterError, FlutterErrorDetails, FlutterExceptionHandler;
import 'package:teacell_ai_media_manager/core/logging/frontend_logger.dart';
import 'package:teacell_ai_media_manager/core/state/request_id.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

/// Installs Dart/Flutter uncaught error hooks that forward to `log_frontend`
/// without swallowing the error:
///
/// - `FlutterError.onError` forwards and then chains to the previous handler
///   (or `FlutterError.presentError`), so the framework still reports it.
/// - `PlatformDispatcher.instance.onError` forwards, calls the previous handler
///   if any, and always returns `false` so the error stays unhandled.
class UncaughtErrorForwarder {
  UncaughtErrorForwarder({required this.logger});

  final FrontendLogger logger;

  bool _installed = false;
  FlutterExceptionHandler? _previousFlutterError;
  bool Function(Object, StackTrace)? _previousPlatformError;

  int forwardedFlutterErrors = 0;
  int forwardedPlatformErrors = 0;

  bool get isInstalled => _installed;

  /// Register the hooks. Idempotent.
  void install() {
    if (_installed) return;
    _previousFlutterError = FlutterError.onError;
    _previousPlatformError = PlatformDispatcher.instance.onError;
    FlutterError.onError = handleFlutterError;
    PlatformDispatcher.instance.onError = handlePlatformError;
    _installed = true;
  }

  /// Restore the previous hooks. Idempotent.
  void dispose() {
    if (!_installed) return;
    FlutterError.onError = _previousFlutterError;
    PlatformDispatcher.instance.onError = _previousPlatformError;
    _previousFlutterError = null;
    _previousPlatformError = null;
    _installed = false;
  }

  /// Forward a [FlutterErrorDetails] and delegate to the chained handler so
  /// the error is never swallowed.
  void handleFlutterError(FlutterErrorDetails details) {
    forwardedFlutterErrors += 1;
    unawaited(
      _forward(
        details.exception,
        details.stack ?? StackTrace.empty,
        source: 'FlutterError.onError',
        context: details.context?.toDescription(),
      ),
    );
    final FlutterExceptionHandler? previous = _previousFlutterError;
    if (previous != null && previous != handleFlutterError) {
      previous(details);
    } else {
      FlutterError.presentError(details);
    }
  }

  /// Forward an uncaught platform/zone error and return `false` (unhandled).
  bool handlePlatformError(Object error, StackTrace stackTrace) {
    forwardedPlatformErrors += 1;
    unawaited(
      _forward(error, stackTrace, source: 'PlatformDispatcher.onError'),
    );
    final bool Function(Object, StackTrace)? previous = _previousPlatformError;
    if (previous != null && previous != handlePlatformError) {
      try {
        previous(error, stackTrace);
      } catch (_) {
        // Never let a chained handler turn reporting into another failure.
      }
    }
    return false;
  }

  Future<void> _forward(
    Object error,
    StackTrace stackTrace, {
    required String source,
    String? context,
  }) async {
    final DateTime started = DateTime.now();
    final String requestId = RequestId.next('uncaught');
    final int durationMs = DateTime.now().difference(started).inMilliseconds;
    final TeaAppError teaError = TeaAppError.from(
      error,
      requestId: requestId,
      durationMs: durationMs,
      stackTrace: stackTrace,
    );
    final Map<String, Object?> extra = <String, Object?>{
      'source': source,
      if (context != null && context.isNotEmpty) 'context': context,
    };
    if (teaError.cause != null && teaError.code != TeaErrorCodes.unexpected) {
      extra['cause'] = teaError.cause;
    }
    if (teaError.isUnexpected) {
      // The original exception is the cause; keep code explicit for log search.
      extra['code'] = teaError.code;
    }
    await logger.log(
      level: FrontendLogLevel.error,
      message: teaError.message,
      requestId: requestId,
      durationMs: durationMs,
      fields: extra,
      error: teaError.cause ?? error,
      stackTrace: stackTrace,
    );
  }
}
