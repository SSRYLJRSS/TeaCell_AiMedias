import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:teacell_ai_media_manager/features/onboarding/onboarding_gateway.dart';

/// 零桥接的首次引导替身：内存保存原始设置 Map，按需注入错误并记录调用。
class FakeOnboardingGateway implements OnboardingGateway {
  FakeOnboardingGateway({
    Map<String, Object?>? settings,
    OnboardingAiSummary? aiSummary,
    this.pickedRoot = 'D:/Library/NewRoot',
    this.helpUrl = 'https://my.feishu.cn/wiki/RGLmw1ExbiNcVvkk240cXJxjnmf',
  }) : settings = <String, Object?>{
         'tutorialPromptHandled': false,
         'libraryRoot': '',
         'theme': 'light',
         'futureField': 'keep-me',
         ...?settings,
       },
       aiSummary = aiSummary ?? const OnboardingAiSummary();

  final Map<String, Object?> settings;
  OnboardingAiSummary aiSummary;
  String? pickedRoot;
  String? helpUrl;

  Object? loadSettingsError;
  Object? markError;
  Object? saveRootError;
  Object? aiError;
  Object? pickError;
  Object? openHelpError;
  Object? helpUrlError;

  int loadSettingsCalls = 0;
  int markCalls = 0;
  int saveRootCalls = 0;
  int aiCalls = 0;
  int pickCalls = 0;
  int openHelpCalls = 0;
  int helpUrlCalls = 0;

  @override
  Future<Map<String, Object?>> loadSettings() async {
    loadSettingsCalls += 1;
    final Object? error = loadSettingsError;
    if (error != null) throw error;
    return Map<String, Object?>.of(settings);
  }

  @override
  Future<void> markTutorialHandled() async {
    markCalls += 1;
    final Object? error = markError;
    if (error != null) throw error;
    settings['tutorialPromptHandled'] = true;
  }

  @override
  Future<void> saveLibraryRoot(String root) async {
    saveRootCalls += 1;
    final Object? error = saveRootError;
    if (error != null) throw error;
    settings['libraryRoot'] = root;
  }

  @override
  Future<OnboardingAiSummary> loadAiSummary() async {
    aiCalls += 1;
    final Object? error = aiError;
    if (error != null) throw error;
    return aiSummary;
  }

  @override
  Future<String?> pickLibraryRoot() async {
    pickCalls += 1;
    final Object? error = pickError;
    if (error != null) throw error;
    return pickedRoot;
  }

  @override
  Future<void> openHelpPage() async {
    openHelpCalls += 1;
    final Object? error = openHelpError;
    if (error != null) throw error;
  }

  @override
  Future<String> getHelpPageUrl() async {
    helpUrlCalls += 1;
    final Object? error = helpUrlError;
    if (error != null) throw error;
    return helpUrl ?? '';
  }
}

List<Override> onboardingOverrides(FakeOnboardingGateway gateway) {
  return <Override>[onboardingGatewayProvider.overrideWithValue(gateway)];
}
