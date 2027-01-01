import 'dart:convert';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart'
    show FlutterError, FlutterErrorDetails;
import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/logging/logging.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

import '../../helpers/fake_bridge_client.dart';

Map<String, Object?> _contextOf(Map<String, Object?> args) {
  final Object? raw = args['context'];
  expect(raw, isA<String>());
  return Map<String, Object?>.from(
    jsonDecode(raw! as String) as Map<Object?, Object?>,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('FrontendLogger', () {
    test('forwards level/message/context with requestId and durationMs',
        () async {
      final FakeBridgeClient fake = FakeBridgeClient();
      final FrontendLogger logger = FrontendLogger(bridge: fake);

      await logger.warn(
        '缓存命中率低',
        requestId: 'req-xyz',
        durationMs: 37,
        fields: <String, Object?>{'panel': 'left'},
      );

      expect(fake.logFrontendCalls, hasLength(1));
      final Map<String, Object?> args = fake.logFrontendCalls.single;
      expect(args['level'], 'warn');
      expect(args['message'], '缓存命中率低');
      final Map<String, Object?> context = _contextOf(args);
      expect(context['requestId'], 'req-xyz');
      expect(context['durationMs'], 37);
      expect(context['panel'], 'left');
      expect(logger.forwardedCount, 1);
      expect(logger.buffer, hasLength(1));
    });

    test('generates unique requestIds when caller omits one', () async {
      final FakeBridgeClient fake = FakeBridgeClient();
      final FrontendLogger logger = FrontendLogger(bridge: fake);

      await logger.debug('first');
      await logger.info('second');

      expect(fake.logFrontendCalls, hasLength(2));
      final String id1 =
          _contextOf(fake.logFrontendCalls[0])['requestId']! as String;
      final String id2 =
          _contextOf(fake.logFrontendCalls[1])['requestId']! as String;
      expect(id1, isNotEmpty);
      expect(id2, isNotEmpty);
      expect(id1, isNot(id2));
      expect(fake.logFrontendCalls[0]['level'], 'debug');
      expect(fake.logFrontendCalls[1]['level'], 'info');
    });

    test('forward failure never throws and keeps local buffer entry',
        () async {
      final FakeBridgeClient fake = FakeBridgeClient()
        ..logFrontendError = const BridgeFailure(
          code: 'INTERNAL',
          message: 'log frontend rejected',
        );
      final FrontendLogger logger = FrontendLogger(bridge: fake);

      await logger.error(
        '桥接日志失败不应抛错',
        requestId: 'req-fail',
        durationMs: 5,
      );

      expect(logger.forwardFailures, hasLength(1));
      expect(logger.forwardedCount, 0);
      expect(logger.buffer, hasLength(1));
      expect(logger.buffer.single.message, '桥接日志失败不应抛错');
    });

    test('in-memory ring buffer is bounded by maxBuffer', () async {
      final FakeBridgeClient fake = FakeBridgeClient();
      final FrontendLogger logger = FrontendLogger(bridge: fake, maxBuffer: 3);

      for (var i = 1; i <= 5; i++) {
        await logger.info('msg-$i', requestId: 'req-$i');
      }

      expect(logger.buffer, hasLength(3));
      expect(
        logger.buffer.map((FrontendLogEntry e) => e.message).toList(),
        <String>['msg-3', 'msg-4', 'msg-5'],
      );
      expect(fake.logFrontendCalls, hasLength(5));
    });

    test('forwardEnabled=false skips bridge call but still buffers', () async {
      final FakeBridgeClient fake = FakeBridgeClient();
      final FrontendLogger logger = FrontendLogger(bridge: fake)
        ..forwardEnabled = false;

      await logger.info('local only', requestId: 'req-local');

      expect(fake.logFrontendCalls, isEmpty);
      expect(logger.buffer, hasLength(1));
    });

    test('logTeaAppError forwards code, cause, requestId and durationMs',
        () async {
      final FakeBridgeClient fake = FakeBridgeClient();
      final FrontendLogger logger = FrontendLogger(bridge: fake);
      const TeaAppError error = TeaAppError(
        code: 'CONFLICT',
        message: '版本冲突',
        cause: 'version 3 != 2',
        requestId: 'req-conflict',
        durationMs: 55,
      );

      await logger.logTeaAppError(error, source: 'settings');

      final Map<String, Object?> args = fake.logFrontendCalls.single;
      final Map<String, Object?> context = _contextOf(args);
      expect(args['level'], 'error');
      expect(context['code'], 'CONFLICT');
      expect(context['cause'], 'version 3 != 2');
      expect(context['requestId'], 'req-conflict');
      expect(context['durationMs'], 55);
      expect(context['source'], 'settings');
    });
  });

  group('UncaughtErrorForwarder', () {
    late FakeBridgeClient fake;
    late FrontendLogger logger;
    late UncaughtErrorForwarder forwarder;
    late void Function(FlutterErrorDetails)? originalFlutterOnError;
    late bool Function(Object, StackTrace)? originalPlatformOnError;

    setUp(() {
      fake = FakeBridgeClient();
      logger = FrontendLogger(bridge: fake);
      forwarder = UncaughtErrorForwarder(logger: logger);
      originalFlutterOnError = FlutterError.onError;
      originalPlatformOnError = PlatformDispatcher.instance.onError;
    });

    tearDown(() {
      forwarder.dispose();
      FlutterError.onError = originalFlutterOnError;
      PlatformDispatcher.instance.onError = originalPlatformOnError;
    });

    test('FlutterError forwarding chains to previous handler (not swallowed)',
        () async {
      var previousCalls = 0;
      FlutterErrorDetails? captured;
      FlutterError.onError = (FlutterErrorDetails details) {
        previousCalls += 1;
        captured = details;
      };

      forwarder.install();
      expect(forwarder.isInstalled, isTrue);
      expect(forwarder.forwardedFlutterErrors, 0);

      final FlutterErrorDetails details = FlutterErrorDetails(
        exception: StateError('widget blew up'),
        stack: StackTrace.current,
        library: 'test',
      );
      FlutterError.onError!(details);
      await Future<void>.delayed(Duration.zero);

      expect(previousCalls, 1, reason: 'previous handler must still run');
      expect(captured, same(details));
      expect(forwarder.forwardedFlutterErrors, 1);
      expect(fake.logFrontendCalls, hasLength(1));

      final Map<String, Object?> args = fake.logFrontendCalls.single;
      expect(args['level'], 'error');
      expect(args['message'], contains('widget blew up'));
      final Map<String, Object?> context = _contextOf(args);
      expect(context['requestId'], startsWith('uncaught-'));
      expect(context['durationMs'], isA<int>());
      expect(context['source'], 'FlutterError.onError');
      expect(context['error'], contains('widget blew up'));
    });

    test('PlatformDispatcher.onError forwards and returns false (not swallowed)',
        () async {
      final List<Object> previousErrors = <Object>[];
      PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
        previousErrors.add(error);
        return true;
      };

      forwarder.install();
      final bool result = forwarder.handlePlatformError(
        StateError('zone failure'),
        StackTrace.current,
      );
      await Future<void>.delayed(Duration.zero);

      expect(result, isFalse, reason: 'uncaught errors must stay unhandled');
      expect(previousErrors, hasLength(1));
      expect(forwarder.forwardedPlatformErrors, 1);
      expect(fake.logFrontendCalls, hasLength(1));
      final Map<String, Object?> args = fake.logFrontendCalls.single;
      expect(args['level'], 'error');
      expect(args['message'], contains('zone failure'));
      final Map<String, Object?> context = _contextOf(args);
      expect(context['requestId'], startsWith('uncaught-'));
      expect(context['durationMs'], isA<int>());
      expect(context['source'], 'PlatformDispatcher.onError');
    });

    test('platform error returns false even when log forwarding fails',
        () async {
      fake.logFrontendError = const BridgeFailure(
        code: 'INTERNAL',
        message: 'bridge down',
      );
      forwarder.install();

      final bool result = forwarder.handlePlatformError(
        StateError('still unhandled'),
        StackTrace.current,
      );
      await Future<void>.delayed(Duration.zero);

      expect(result, isFalse);
      expect(logger.forwardFailures, hasLength(1));
      expect(fake.logFrontendCalls, hasLength(1));
    });

    test('install/dispose are idempotent and restore previous hooks', () {
      FlutterError.onError = originalFlutterOnError;
      forwarder.install();
      final void Function(FlutterErrorDetails)? installed = FlutterError.onError;
      forwarder.install();
      expect(FlutterError.onError, same(installed));

      forwarder.dispose();
      expect(forwarder.isInstalled, isFalse);
      expect(FlutterError.onError, same(originalFlutterOnError));
      expect(PlatformDispatcher.instance.onError, same(originalPlatformOnError));
      forwarder.dispose();
    });

    test('uncaught error context preserves requestId, durationMs and code',
        () async {
      FlutterError.onError = (FlutterErrorDetails details) {};
      forwarder.install();
      forwarder.handleFlutterError(
        FlutterErrorDetails(exception: StateError('second')),
      );
      await Future<void>.delayed(Duration.zero);
      final Map<String, Object?> context =
          _contextOf(fake.logFrontendCalls.single);
      expect(context['requestId'], isA<String>());
      expect(context['requestId'], isNotEmpty);
      expect(context.containsKey('durationMs'), isTrue);
      expect(context['code'], TeaErrorCodes.unexpected);
    });
  });
}
