import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/floating_assistant/floating_assistant.dart';

TeaAppError _tea(String code, {String message = 'raw backend message'}) {
  return TeaAppError(
    code: code,
    message: message,
    requestId: 'req-test',
    durationMs: 3,
  );
}

void main() {
  group('floatingAssistantErrorText 按错误码映射', () {
    test('每个悬浮助手专属错误码都映射为固定可读文案', () {
      for (final MapEntry<String, String> entry
          in floatingAssistantErrorMessages.entries) {
        expect(
          floatingAssistantErrorText(_tea(entry.key)),
          entry.value,
          reason: 'code ${entry.key}',
        );
      }
      // PREFS_IO 明确说明位置只在当前窗口生效。
      expect(
        floatingAssistantErrorText(_tea('PREFS_IO')),
        contains('位置记忆写入失败'),
      );
    });

    test('Host/绑定与 Agent 协议错误复用助手域名表，不暴露原始消息', () {
      final String unbound = floatingAssistantErrorText(
        _tea('AGENT_SERVICE_UNBOUND', message: 'backend raw text'),
      );
      expect(unbound, contains('设置 → AI 服务'));
      expect(unbound, isNot('backend raw text'));

      final String unavailable = floatingAssistantErrorText(
        _tea('AGENT_HOST_UNAVAILABLE', message: 'backend raw text'),
      );
      expect(unavailable, contains('Agent 服务'));
      expect(unavailable, isNot('backend raw text'));

      final String sessionGone = floatingAssistantErrorText(
        _tea('AGENT_SESSION_NOT_FOUND', message: 'backend raw text'),
      );
      expect(sessionGone, contains('已不存在这个会话'));
      expect(sessionGone, isNot('backend raw text'));

      final String invalidInput = floatingAssistantErrorText(
        _tea('INVALID_INPUT', message: 'backend raw text'),
      );
      expect(invalidInput, contains('请求格式'));
      expect(invalidInput, isNot('backend raw text'));
    });

    test('未知 code 回退 message，空消息回退固定文案', () {
      expect(
        floatingAssistantErrorText(
          _tea('SOME_NEW_CODE', message: '可读的未知错误'),
        ),
        '可读的未知错误',
      );
      expect(
        floatingAssistantErrorText(_tea('SOME_NEW_CODE', message: '   ')),
        floatingAssistantErrorMessages['UNEXPECTED'],
      );
    });

    test('非 TeaAppError 与 null 的兜底', () {
      expect(floatingAssistantErrorText('plain failure'), 'plain failure');
      expect(
        floatingAssistantErrorText(null),
        floatingAssistantErrorMessages['UNEXPECTED'],
      );
      expect(
        floatingAssistantErrorText(StateError('')),
        contains('Bad state'),
      );
    });
  });

  group('FloatingAssistant 设置网关读写辅助', () {
    test('readFloatingAssistantEnabledFromSettings 默认开启且宽容解析', () {
      expect(readFloatingAssistantEnabledFromSettings(null), isTrue);
      expect(readFloatingAssistantEnabledFromSettings('oops'), isTrue);
      expect(readFloatingAssistantEnabledFromSettings(<String, Object?>{}), isTrue);
      expect(
        readFloatingAssistantEnabledFromSettings(<String, Object?>{
          'floatingAssistant': 'false',
        }),
        isTrue,
      );
      expect(
        readFloatingAssistantEnabledFromSettings(<String, Object?>{
          'floatingAssistant': false,
        }),
        isFalse,
      );
      expect(
        readFloatingAssistantEnabledFromSettings(<String, Object?>{
          'floatingAssistant': true,
        }),
        isTrue,
      );
    });

    test('buildFloatingAssistantSettingsPayload 保留其它字段并包裹 s', () {
      final Map<String, Object?> payload = buildFloatingAssistantSettingsPayload(
        <Object?, Object?>{
          'theme': 'dark',
          'filters': <String, Object?>{'a': 1},
        },
        false,
      );
      expect(payload.keys, <String>['s']);
      final Map<String, Object?> next =
          payload['s']! as Map<String, Object?>;
      expect(next['theme'], 'dark');
      expect(next['filters'], <String, Object?>{'a': 1});
      expect(next['floatingAssistant'], isFalse);
    });

    test('buildFloatingAssistantSettingsPayload 对非对象结果抛 INVALID_RESPONSE', () {
      expect(
        () => buildFloatingAssistantSettingsPayload('not a map', true),
        throwsA(
          isA<TeaAppError>().having(
            (TeaAppError e) => e.code,
            'code',
            TeaErrorCodes.invalidResponse,
          ),
        ),
      );
    });

    test('MemoryFloatingAssistantSettingsGateway 默认开启并可保存', () async {
      final MemoryFloatingAssistantSettingsGateway gateway =
          MemoryFloatingAssistantSettingsGateway();
      expect(await gateway.loadEnabled(), isTrue);
      await gateway.saveEnabled(false);
      expect(await gateway.loadEnabled(), isFalse);
      final MemoryFloatingAssistantSettingsGateway seeded =
          MemoryFloatingAssistantSettingsGateway(enabled: false);
      expect(await seeded.loadEnabled(), isFalse);
    });
  });
}
