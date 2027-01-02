import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/onboarding/onboarding_gateway.dart';

void main() {
  group('首次引导设置往返', () {
    test('只改 tutorialPromptHandled 并保留原始 Map 中其它与未知字段', () {
      final Map<String, Object?> raw = <String, Object?>{
        'tutorialPromptHandled': false,
        'libraryRoot': 'D:/Library',
        'theme': 'dark',
        'futureField': <String, Object?>{'nested': 1},
      };
      final Map<String, Object?> payload = buildOnboardingSettingsPayload(
        raw,
        const <String, Object?>{'tutorialPromptHandled': true},
      );
      final Map<String, Object?> saved = (payload['s'] as Map<String, Object?>);
      expect(saved['tutorialPromptHandled'], isTrue);
      expect(saved['libraryRoot'], 'D:/Library');
      expect(saved['theme'], 'dark');
      expect(saved['futureField'], <String, Object?>{'nested': 1});
      // 原始设置对象不被就地改写。
      expect(raw['tutorialPromptHandled'], isFalse);
    });

    test('总库位置写回同样保留主题/首次引导与未知字段', () {
      final Map<String, Object?> payload = buildOnboardingSettingsPayload(
        const <String, Object?>{
          'tutorialPromptHandled': true,
          'libraryRoot': '',
          'theme': 'light',
          'unknownFlag': true,
        },
        const <String, Object?>{'libraryRoot': 'E:/Materials'},
      );
      final Map<String, Object?> saved = (payload['s'] as Map<String, Object?>);
      expect(saved['libraryRoot'], 'E:/Materials');
      expect(saved['tutorialPromptHandled'], isTrue);
      expect(saved['theme'], 'light');
      expect(saved['unknownFlag'], isTrue);
    });

    test('settings.getSettings 返回非对象时抛 INVALID_RESPONSE 而不是伪造成功', () {
      expect(
        () => buildOnboardingSettingsPayload(
          'not-a-map',
          const <String, Object?>{'tutorialPromptHandled': true},
        ),
        throwsA(
          isA<BridgeFailure>().having(
            (BridgeFailure e) => e.code,
            'code',
            TeaErrorCodes.invalidResponse,
          ),
        ),
      );
    });
  });

  group('首次引导错误文案', () {
    test('保留 BridgeFailure / TeaAppError 消息并去掉 Exception 前缀', () {
      expect(
        onboardingErrorText(
          const BridgeFailure(code: 'PREFS_IO', message: '设置文件不可写'),
        ),
        '设置文件不可写',
      );
      expect(
        onboardingErrorText(
          const TeaAppError(
            code: 'OPEN_URL',
            message: '无法启动浏览器',
            requestId: 'req-1',
            durationMs: 2,
          ),
        ),
        '无法启动浏览器',
      );
      expect(onboardingErrorText(Exception('打开帮助失败')), '打开帮助失败');
      expect(onboardingErrorText(null), '操作未完成，请稍后重试。');
    });
  });
}
