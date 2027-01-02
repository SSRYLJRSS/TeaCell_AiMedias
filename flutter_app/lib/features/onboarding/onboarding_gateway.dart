import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_adapter.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_api.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

import '../settings/settings_models.dart'
    show
        AiConnection,
        AiUsageBindings,
        settingsJsonMap,
        settingsJsonNullableString;

/// 向导第 2 步展示的 AI 服务摘要。
@immutable
class OnboardingAiSummary {
  const OnboardingAiSummary({
    this.connections = const <AiConnection>[],
    this.agentBinding,
  });

  final List<AiConnection> connections;
  final String? agentBinding;

  String? get agentServiceName {
    final String? bound = agentBinding;
    if (bound == null || bound.isEmpty) return null;
    for (final AiConnection connection in connections) {
      if (connection.id == bound) return connection.name;
    }
    return null;
  }

  bool get agentBindingMissing =>
      agentBinding != null &&
      agentBinding!.isNotEmpty &&
      agentServiceName == null;

  /// 绑定服务的可用性问题：停用 / 云端缺密钥 / 服务不存在。未绑定不算问题。
  List<String> get serviceIssues {
    final String? bound = agentBinding;
    if (bound == null || bound.isEmpty) return const <String>[];
    AiConnection? service;
    for (final AiConnection connection in connections) {
      if (connection.id == bound) {
        service = connection;
        break;
      }
    }
    if (service == null) {
      return const <String>['助手绑定的服务已不存在，请到设置里重新选择。'];
    }
    final List<String> issues = <String>[];
    if (!service.enabled) {
      issues.add('「${service.name}」已停用，入库、素材库和手动标签不受影响，但助手与自动打标会失败。');
    }
    if (service.isCloud && service.credentialStatus != 'configured') {
      issues.add('「${service.name}」尚未配置有效密钥。请在设置里填写密钥，或改用本机模型；手动流程不受影响。');
    }
    return issues;
  }
}

/// 首次引导 / 使用帮助的桥接接缝。生产由 [BridgeOnboardingGateway] 实现，
/// 测试注入 fake 即可断言写入读回与失败路径。
abstract interface class OnboardingGateway {
  Future<Map<String, Object?>> loadSettings();

  /// 把 `tutorialPromptHandled` 写回 `true`，保留原始 Map 中其它（含未知）字段。
  Future<void> markTutorialHandled();

  /// 保存总库位置，同样保留原始 Map 中其它字段。
  Future<void> saveLibraryRoot(String root);

  Future<OnboardingAiSummary> loadAiSummary();

  Future<String?> pickLibraryRoot();

  Future<void> openHelpPage();

  Future<String> getHelpPageUrl();
}

Map<String, Object?>? onboardingSettingsMap(Object? raw) {
  if (raw is Map<String, Object?>) {
    return <String, Object?>{...raw};
  }
  if (raw is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in raw.entries)
        if (entry.key is String) entry.key as String: entry.value,
    };
  }
  return null;
}

Map<String, Object?> buildOnboardingSettingsPayload(
  Object? raw,
  Map<String, Object?> patch,
) {
  final Map<String, Object?>? current = onboardingSettingsMap(raw);
  if (current == null) {
    throw const BridgeFailure(
      code: TeaErrorCodes.invalidResponse,
      message: 'settings.getSettings 返回了非对象结果，无法保存引导设置。',
    );
  }
  return <String, Object?>{
    's': <String, Object?>{...current, ...patch},
  };
}

/// 把任意错误映射成向导/帮助可读文案（不丢后端消息）。
String onboardingErrorText(Object? error) {
  if (error is BridgeFailure) {
    final String message = error.message.trim();
    return message.isEmpty ? error.code : message;
  }
  if (error is TeaAppError) {
    final String message = error.message.trim();
    return message.isEmpty ? error.code : message;
  }
  final String text = error?.toString().trim() ?? '';
  if (text.startsWith('Exception: ')) {
    return text.substring('Exception: '.length).trim();
  }
  return text.isEmpty ? '操作未完成，请稍后重试。' : text;
}

/// 生产实现：通过 [BridgeClientAdapter] 访问 settings 域命令。
class BridgeOnboardingGateway implements OnboardingGateway {
  BridgeOnboardingGateway(this.adapter);

  final BridgeClientAdapter adapter;

  Map<String, Object?> _requireSettingsMap(Object? raw) {
    final Map<String, Object?>? map = onboardingSettingsMap(raw);
    if (map == null) {
      throw const BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: 'settings.getSettings 返回了非对象结果。',
      );
    }
    return map;
  }

  Future<void> _patchSettings(Map<String, Object?> patch) async {
    final Object? raw = await adapter.client.settingsBridge.getSettings();
    await adapter.client.settingsBridge.saveSettings(
      buildOnboardingSettingsPayload(raw, patch),
    );
  }

  @override
  Future<Map<String, Object?>> loadSettings() async {
    return _requireSettingsMap(
      await adapter.client.settingsBridge.getSettings(),
    );
  }

  @override
  Future<void> markTutorialHandled() {
    return _patchSettings(const <String, Object?>{
      'tutorialPromptHandled': true,
    });
  }

  @override
  Future<void> saveLibraryRoot(String root) {
    return _patchSettings(<String, Object?>{'libraryRoot': root});
  }

  @override
  Future<OnboardingAiSummary> loadAiSummary() async {
    final Object? rawConnections = await adapter.client.settingsBridge
        .listAiConnections();
    if (rawConnections is! List) {
      throw const BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: 'settings.listAiConnections 返回了非数组结果。',
      );
    }
    final List<AiConnection> connections = <AiConnection>[];
    for (final Object? entry in rawConnections) {
      final Map<String, Object?>? map = settingsJsonMap(entry);
      if (map != null) connections.add(AiConnection.fromJson(map));
    }
    final Map<String, Object?>? bindingsMap = settingsJsonMap(
      await adapter.client.settingsBridge.getAiUsageBindings(),
    );
    if (bindingsMap == null) {
      throw const BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: 'settings.getAiUsageBindings 返回了非对象结果。',
      );
    }
    final AiUsageBindings bindings = AiUsageBindings.fromJson(bindingsMap);
    return OnboardingAiSummary(
      connections: List<AiConnection>.unmodifiable(connections),
      agentBinding: bindings.agent,
    );
  }

  @override
  Future<String?> pickLibraryRoot() async {
    return settingsJsonNullableString(
      await adapter.client.settingsBridge.pickFolderForMigration(),
    );
  }

  @override
  Future<void> openHelpPage() async {
    await adapter.client.settingsBridge.openHelpPage();
  }

  @override
  Future<String> getHelpPageUrl() async {
    final Object? raw = await adapter.client.settingsBridge.getHelpPageUrl();
    if (raw is String && raw.trim().isNotEmpty) {
      return raw.trim();
    }
    throw const BridgeFailure(
      code: TeaErrorCodes.invalidResponse,
      message: 'settings.getHelpPageUrl 返回了空地址。',
    );
  }
}

/// 未注入具体桥接时的安全实现：报 UNSUPPORTED，界面据此展示可行动提示。
class UnavailableOnboardingGateway implements OnboardingGateway {
  const UnavailableOnboardingGateway();

  Future<T> _fail<T>() async {
    throw const BridgeFailure(
      code: TeaErrorCodes.unsupported,
      message: '首次引导桥接不可用：请通过 BridgeClientAdapter 或注入 OnboardingGateway。',
    );
  }

  @override
  Future<Map<String, Object?>> loadSettings() => _fail<Map<String, Object?>>();

  @override
  Future<void> markTutorialHandled() => _fail<void>();

  @override
  Future<void> saveLibraryRoot(String root) => _fail<void>();

  @override
  Future<OnboardingAiSummary> loadAiSummary() => _fail<OnboardingAiSummary>();

  @override
  Future<String?> pickLibraryRoot() => _fail<String?>();

  @override
  Future<void> openHelpPage() => _fail<void>();

  @override
  Future<String> getHelpPageUrl() => _fail<String>();
}

final Provider<OnboardingGateway> onboardingGatewayProvider =
    Provider<OnboardingGateway>((Ref ref) {
      try {
        if (!ref.watch(bridgeClientProvider.exists)) {
          return const UnavailableOnboardingGateway();
        }
        final BridgeClientApi api = ref.watch(bridgeClientProvider);
        if (api is BridgeClientAdapter) {
          return BridgeOnboardingGateway(api);
        }
      } catch (_) {
        // Bridge not mounted / unsupported test double.
      }
      return const UnavailableOnboardingGateway();
    });
