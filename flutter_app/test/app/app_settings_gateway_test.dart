import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/app/app_settings_gateway.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

void main() {
  group('A0 设置主题映射与原始 Map 往返', () {
    test('settings.theme 恢复映射 light/dark/system；未知值退回 system', () {
      expect(themeModeFromSetting('light'), ThemeMode.light);
      expect(themeModeFromSetting('dark'), ThemeMode.dark);
      expect(themeModeFromSetting('system'), ThemeMode.system);
      expect(themeModeFromSetting(null), ThemeMode.system);
      expect(themeModeFromSetting('solarized'), ThemeMode.system);
    });

    test('ThemeMode 写回值与 settings.theme 取值一致', () {
      expect(themeSettingFromMode(ThemeMode.light), 'light');
      expect(themeSettingFromMode(ThemeMode.dark), 'dark');
      expect(themeSettingFromMode(ThemeMode.system), 'system');
    });

    test('saveSettings 载荷使用 s 包装并保留原始 Map 中未知字段', () {
      final Map<String, Object?> raw = <String, Object?>{
        'theme': 'dark',
        'tutorialPromptHandled': false,
        'floatingAssistant': true,
        'futureField': <String, Object?>{'nested': 'keep'},
      };
      final Map<String, Object?> payload = buildAppSettingsPayload(
        raw,
        const <String, Object?>{'theme': 'light'},
      );
      final Map<String, Object?> saved = (payload['s'] as Map<String, Object?>);
      expect(saved['theme'], 'light');
      expect(saved['tutorialPromptHandled'], isFalse);
      expect(saved['floatingAssistant'], isTrue);
      expect(saved['futureField'], <String, Object?>{'nested': 'keep'});
      // 原始 Map 不被就地改写。
      expect(raw['theme'], 'dark');
    });

    test('原始设置不是对象时抛 INVALID_RESPONSE，不编造空设置写回', () {
      expect(
        () => buildAppSettingsPayload(
          <Object?>['not', 'a', 'map'],
          const <String, Object?>{'theme': 'light'},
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
}
