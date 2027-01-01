import 'dart:io' show FileSystemException;

import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

void main() {
  group('TeaAppError', () {
    test('fromBridgeFailure preserves code/message/cause and attaches metadata',
        () {
      const BridgeFailure failure = BridgeFailure(
        code: 'MAINTENANCE_ACTIVE',
        message: '维护进行中，请稍后再试',
        cause: 'sqlite busy',
      );

      final TeaAppError error = TeaAppError.fromBridgeFailure(
        failure,
        requestId: 'req-1',
        durationMs: 42,
      );

      expect(error.code, 'MAINTENANCE_ACTIVE');
      expect(error.message, '维护进行中，请稍后再试');
      expect(error.cause, 'sqlite busy');
      expect(error.requestId, 'req-1');
      expect(error.durationMs, 42);
      expect(error.isMaintenanceActive, isTrue);
      expect(error.isPlanChanged, isFalse);
    });

    test('from() maps arbitrary exception to UNEXPECTED keeping cause', () {
      final Object thrown = StateError('native library missing');

      final TeaAppError error = TeaAppError.from(
        thrown,
        requestId: 'req-2',
        durationMs: 7,
      );

      expect(error.code, TeaErrorCodes.unexpected);
      expect(error.message, contains('native library missing'));
      expect(error.cause, thrown.toString());
      expect(error.requestId, 'req-2');
      expect(error.durationMs, 7);
      expect(error.isUnexpected, isTrue);
    });

    test('from() maps BridgeFailure without losing code or cause', () {
      const BridgeFailure failure = BridgeFailure(
        code: 'PLAN_CHANGED',
        message: '本地化文案一',
        cause: 'version 3 != 2',
      );

      final TeaAppError error = TeaAppError.from(
        failure,
        requestId: 'req-3',
        durationMs: 11,
      );

      expect(error.code, 'PLAN_CHANGED');
      expect(error.message, '本地化文案一');
      expect(error.cause, 'version 3 != 2');
      expect(error.requestId, 'req-3');
      expect(error.durationMs, 11);
    });

    test('from() keeps an existing TeaAppError metadata', () {
      final TeaAppError original = TeaAppError.from(
        const BridgeFailure(code: 'GRANT_REVOKED', message: '授权已撤销'),
        requestId: 'req-original',
        durationMs: 99,
      );

      final TeaAppError wrapped = TeaAppError.from(
        original,
        requestId: 'req-new',
        durationMs: 1,
      );

      expect(wrapped.code, 'GRANT_REVOKED');
      expect(wrapped.requestId, 'req-original');
      expect(wrapped.durationMs, 99);
      expect(wrapped.isGrantRevoked, isTrue);
    });

    test('from() maps FileSystemException to PREFS_IO with cause', () {
      const FileSystemException thrown = FileSystemException(
        'cannot write',
        'ui_prefs.json',
      );

      final TeaAppError error = TeaAppError.from(
        thrown,
        requestId: 'req-fs',
        durationMs: 3,
      );

      expect(error.code, TeaErrorCodes.prefsIo);
      expect(error.cause, thrown.toString());
      expect(error.requestId, 'req-fs');
    });

    test('branches by code, never by localized message text', () {
      final TeaAppError first = TeaAppError.from(
        const BridgeFailure(code: 'MAINTENANCE_ACTIVE', message: '任意中文 A'),
        requestId: 'r1',
        durationMs: 1,
      );
      final TeaAppError second = TeaAppError.from(
        const BridgeFailure(code: 'MAINTENANCE_ACTIVE', message: 'totally different'),
        requestId: 'r2',
        durationMs: 1,
      );
      final TeaAppError conflict = TeaAppError.from(
        const BridgeFailure(code: 'CONFLICT', message: '维护进行中，请稍后再试'),
        requestId: 'r3',
        durationMs: 1,
      );

      expect(first.isMaintenanceActive, isTrue);
      expect(second.isMaintenanceActive, isTrue);
      expect(conflict.isMaintenanceActive, isFalse,
          reason: '文案相同但 code 不同，不能按中文文案判别');
      expect(conflict.isConflict, isTrue);
      expect(first.hasCode(TeaErrorCodes.maintenanceActive), isTrue);
    });

    test('toString includes code, requestId, durationMs and cause', () {
      const TeaAppError error = TeaAppError(
        code: 'NOT_FOUND',
        message: 'missing',
        cause: 'gone',
        requestId: 'req-9',
        durationMs: 15,
      );

      final String text = error.toString();
      expect(text, contains('NOT_FOUND'));
      expect(text, contains('req-9'));
      expect(text, contains('15ms'));
      expect(text, contains('gone'));
    });

    test('teaGuard maps thrown errors and measures request metadata', () async {
      await expectLater(
        teaGuard<void>(
          () async => throw const BridgeFailure(
            code: 'FILE_LOCKED',
            message: '文件被占用',
            cause: 'sharing violation',
          ),
          operation: 'test-op',
        ),
        throwsA(
          isA<TeaAppError>()
              .having((TeaAppError e) => e.code, 'code', 'FILE_LOCKED')
              .having((TeaAppError e) => e.cause, 'cause', 'sharing violation')
              .having(
                (TeaAppError e) => e.requestId,
                'requestId',
                startsWith('test-op-'),
              )
              .having((TeaAppError e) => e.durationMs, 'durationMs', isNonNegative),
        ),
      );
    });
  });
}
