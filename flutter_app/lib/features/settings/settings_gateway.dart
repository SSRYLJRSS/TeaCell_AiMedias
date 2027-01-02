import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_adapter.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_api.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

import 'settings_models.dart';

/// Feature-level seam over the F2 bridge domain adapters (`settings`,
/// `library_maintenance`, `tags`, `agent` and the generic file dialogs).
///
/// Production resolves `BridgeClientAdapter` from Riverpod; tests override
/// [settingsGatewayProvider] with a zero-FFI fake so no dynamic library is
/// loaded and every command call can be asserted.
abstract interface class SettingsGateway {
  // ---- Library maintenance / migration ------------------------------------
  Future<LibraryMaintenanceStatus> libraryMaintenanceStatus();

  Future<MigrationTaskImpact> libraryTaskImpact();

  Future<String?> pickFolderForMigration({String? title});

  Future<MigrationPreflight> preflightLibraryMigration({
    required String targetRoot,
    required String kind,
  });

  Future<MigrationReport> startLibraryMigration({
    required String targetRoot,
    required String kind,
  });

  Future<bool> cancelLibraryMigration({required String targetRoot});

  Future<List<String>> resumeLibraryMigration();

  Future<MigrationReport> libraryMigrationReport({required String runId});

  // ---- AI connections / usage bindings / agent proxy ---------------------
  Future<List<AiConnection>> listAiConnections();

  Future<AiConnection> saveAiConnection(AiConnectionDraft draft);

  Future<void> deleteAiConnection(String id);

  Future<AiUsageBindings> getAiUsageBindings();

  Future<void> setAiUsageBinding({required String usage, String? connectionId});

  Future<SuperSearchServiceResolution> getSuperSearchServiceResolution();

  Future<AiConnectionTestResult> testAiConnection(String connectionId);

  Future<AgentModelProxy> getAgentModelProxy();

  Future<AgentModelProxy> setAgentModelProxy(String proxy);

  // ---- Managed Ollama (Windows x64 only) ---------------------------------
  Future<OllamaInstallStatus> ollamaInstallStatus();

  Future<OllamaRuntimeStatus> ollamaRuntimeStatus();

  Future<List<OllamaDownloadSource>> ollamaListSources();

  Future<List<OllamaLocalModel>> ollamaListLocalModels(String baseUrl);

  Future<void> ollamaDownloadInstall({String preferredSourceId = 'auto'});

  Future<bool> ollamaCancelInstall();

  Future<void> ollamaStartService();

  Future<void> ollamaStopService();

  Future<void> ollamaPull({required String baseUrl, required String model});

  Future<void> ollamaDeleteModel({
    required String baseUrl,
    required String model,
  });

  // ---- Tag governance -----------------------------------------------------
  Future<List<TagFacet>> listAllTagFacets();

  Future<List<TagGovernanceRow>> listTagGovernance();

  Future<List<DuplicateGroup>> scanDuplicateTags();

  Future<void> updateTagFacetDescription(TagFacet facet, String description);

  Future<void> mergeTagsPreserveAlias({required int srcId, required int dstId});

  Future<TagFacet> saveTagFacet(FacetSaveRequest request);

  Future<FacetDeleteReport> deleteTagFacet(String key);

  Future<void> deactivateTagFacet(String key);

  Future<void> restoreTagFacet(String key);

  Future<void> reorderTagFacets(List<String> orderedKeys);

  Future<FacetImpact> getTagFacetImpact(String key);

  Future<FacetConversionReport> convertFacetKind(
    String key, {
    required bool dryRun,
  });

  // ---- MCP pairing --------------------------------------------------------
  Future<McpBridgeStatus> mcpBridgeStatus();

  Future<McpBridgeStatus> setMcpBridgeEnabled(bool enabled);

  Future<McpPairing> createMcpPairing({
    required String label,
    required List<String> capabilities,
  });

  Future<McpPairing> updateMcpPairing({
    required String connectionId,
    required String label,
    required List<String> capabilities,
  });

  Future<McpPairing> revokeMcpPairing(String connectionId);

  // ---- Backup / reset -----------------------------------------------------
  Future<ResetReport> resetAppData(ResetSelection selection);

  Future<String?> saveFile({
    String? title,
    String? defaultPath,
    List<String>? extensions,
  });

  Future<List<String>> pickFiles({String? title, List<String>? extensions});

  Future<void> backupDb(String target);

  Future<void> restoreDb(String source);

  Future<void> openDataDir();
}

/// Production gateway: only touches the public domain adapters on the concrete
/// [BridgeClient]. It never imports `frb_generated.dart` or `src/rust/**`.
final Provider<SettingsGateway> settingsGatewayProvider =
    Provider<SettingsGateway>((Ref ref) {
      // `exists` observes whether the bridge provider is mounted without
      // initializing it. App-shell tests mount TeaApp with no bridge override;
      // reading the bridge directly there would throw and schedule Riverpod
      // retry timers. When the bridge is mounted (production / injected tests)
      // the concrete adapter resolves normally and stays reactive.
      try {
        if (!ref.watch(bridgeClientProvider.exists)) {
          return const UnavailableSettingsGateway();
        }
        final BridgeClientApi api = ref.watch(bridgeClientProvider);
        if (api is BridgeClientAdapter) {
          return BridgeSettingsGateway(api.client);
        }
      } catch (_) {
        return const UnavailableSettingsGateway();
      }
      return const UnavailableSettingsGateway();
    });

class BridgeSettingsGateway implements SettingsGateway {
  BridgeSettingsGateway(this.client);

  final BridgeClient client;

  Map<String, Object?> _requireMap(Object? raw, String method) {
    final Map<String, Object?>? map = settingsJsonMap(raw);
    if (map == null) {
      throw BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: '$method 返回了非对象结果',
      );
    }
    return map;
  }

  List<Object?> _requireList(Object? raw, String method) {
    if (raw is List) return raw.cast<Object?>();
    throw BridgeFailure(
      code: TeaErrorCodes.invalidResponse,
      message: '$method 返回了非数组结果',
    );
  }

  @override
  Future<LibraryMaintenanceStatus> libraryMaintenanceStatus() async {
    final Map<String, Object?> json = _requireMap(
      await client.libraryMaintenanceBridge.libraryMaintenanceStatus(),
      'library_maintenance.libraryMaintenanceStatus',
    );
    return LibraryMaintenanceStatus.fromJson(json);
  }

  @override
  Future<MigrationTaskImpact> libraryTaskImpact() async {
    final Map<String, Object?> json = _requireMap(
      await client.libraryMaintenanceBridge.libraryTaskImpact(),
      'library_maintenance.libraryTaskImpact',
    );
    return MigrationTaskImpact.fromJson(json);
  }

  @override
  Future<String?> pickFolderForMigration({String? title}) async {
    final Object? raw = await client.settingsBridge.pickFolderForMigration(
      <String, Object?>{if (title != null) 'title': title},
    );
    return settingsJsonNullableString(raw);
  }

  @override
  Future<MigrationPreflight> preflightLibraryMigration({
    required String targetRoot,
    required String kind,
  }) async {
    final Map<String, Object?> json = _requireMap(
      await client.libraryMaintenanceBridge.preflightLibraryMigration(
        <String, Object?>{'targetRoot': targetRoot, 'kind': kind},
      ),
      'library_maintenance.preflightLibraryMigration',
    );
    return MigrationPreflight.fromJson(json);
  }

  @override
  Future<MigrationReport> startLibraryMigration({
    required String targetRoot,
    required String kind,
  }) async {
    final Map<String, Object?> json = _requireMap(
      await client.libraryMaintenanceBridge.startLibraryMigration(
        <String, Object?>{'targetRoot': targetRoot, 'kind': kind},
      ),
      'library_maintenance.startLibraryMigration',
    );
    return MigrationReport.fromJson(json);
  }

  @override
  Future<bool> cancelLibraryMigration({required String targetRoot}) async {
    final Object? raw = await client.libraryMaintenanceBridge
        .cancelLibraryMigration(<String, Object?>{'targetRoot': targetRoot});
    return raw == true;
  }

  @override
  Future<List<String>> resumeLibraryMigration() async {
    final Object? raw = await client.libraryMaintenanceBridge
        .resumeLibraryMigration();
    return settingsJsonStringList(
      _requireList(raw, 'library_maintenance.resumeLibraryMigration'),
    );
  }

  @override
  Future<MigrationReport> libraryMigrationReport({
    required String runId,
  }) async {
    final Map<String, Object?> json = _requireMap(
      await client.libraryMaintenanceBridge.libraryMigrationReport(
        <String, Object?>{'runId': runId},
      ),
      'library_maintenance.libraryMigrationReport',
    );
    return MigrationReport.fromJson(json);
  }

  @override
  Future<List<AiConnection>> listAiConnections() async {
    final List<Object?> raw = _requireList(
      await client.settingsBridge.listAiConnections(),
      'settings.listAiConnections',
    );
    final List<AiConnection> out = <AiConnection>[];
    for (final Object? entry in raw) {
      final Map<String, Object?>? map = settingsJsonMap(entry);
      if (map != null) out.add(AiConnection.fromJson(map));
    }
    return List<AiConnection>.unmodifiable(out);
  }

  @override
  Future<AiConnection> saveAiConnection(AiConnectionDraft draft) async {
    final Map<String, Object?> args = <String, Object?>{
      'id': draft.id,
      'name': draft.name,
      'deployment': draft.deployment,
      'protocol': draft.protocol,
      'baseUrl': draft.baseUrl,
      'model': draft.model,
      'apiKey': draft.apiKey,
      if (draft.maxConcurrency != null) 'maxConcurrency': draft.maxConcurrency,
      if (draft.requestsPerMinute != null)
        'requestsPerMinute': draft.requestsPerMinute,
      if (draft.requestsPerHour != null)
        'requestsPerHour': draft.requestsPerHour,
    };
    final Map<String, Object?> json = _requireMap(
      await client.settingsBridge.saveAiConnection(args),
      'settings.saveAiConnection',
    );
    return AiConnection.fromJson(json);
  }

  @override
  Future<void> deleteAiConnection(String id) async {
    await client.settingsBridge.deleteAiConnection(<String, Object?>{'id': id});
  }

  @override
  Future<AiUsageBindings> getAiUsageBindings() async {
    final Map<String, Object?> json = _requireMap(
      await client.settingsBridge.getAiUsageBindings(),
      'settings.getAiUsageBindings',
    );
    return AiUsageBindings.fromJson(json);
  }

  @override
  Future<void> setAiUsageBinding({
    required String usage,
    String? connectionId,
  }) async {
    await client.settingsBridge.setAiUsageBinding(<String, Object?>{
      'usage': usage,
      'connectionId': connectionId,
    });
  }

  @override
  Future<SuperSearchServiceResolution> getSuperSearchServiceResolution() async {
    final Map<String, Object?> json = _requireMap(
      await client.settingsBridge.getSuperSearchServiceResolution(),
      'settings.getSuperSearchServiceResolution',
    );
    return SuperSearchServiceResolution.fromJson(json);
  }

  @override
  Future<AiConnectionTestResult> testAiConnection(String connectionId) async {
    final Map<String, Object?> json = _requireMap(
      await client.settingsBridge.testAiConnection(<String, Object?>{
        'connectionId': connectionId,
      }),
      'settings.testAiConnection',
    );
    return AiConnectionTestResult.fromJson(json);
  }

  @override
  Future<AgentModelProxy> getAgentModelProxy() async {
    final Map<String, Object?> json = _requireMap(
      await client.agentBridge.getAgentModelProxy(),
      'agent.getAgentModelProxy',
    );
    return AgentModelProxy.fromJson(json);
  }

  @override
  Future<AgentModelProxy> setAgentModelProxy(String proxy) async {
    final Map<String, Object?> json = _requireMap(
      await client.agentBridge.setAgentModelProxy(<String, Object?>{
        'proxy': proxy,
      }),
      'agent.setAgentModelProxy',
    );
    return AgentModelProxy.fromJson(json);
  }

  @override
  Future<OllamaInstallStatus> ollamaInstallStatus() async {
    final Map<String, Object?> json = _requireMap(
      await client.settingsBridge.ollamaInstallStatus(),
      'settings.ollamaInstallStatus',
    );
    return OllamaInstallStatus.fromJson(json);
  }

  @override
  Future<OllamaRuntimeStatus> ollamaRuntimeStatus() async {
    final Map<String, Object?> json = _requireMap(
      await client.settingsBridge.ollamaRuntimeStatus(),
      'settings.ollamaRuntimeStatus',
    );
    return OllamaRuntimeStatus.fromJson(json);
  }

  @override
  Future<List<OllamaDownloadSource>> ollamaListSources() async {
    final List<Object?> raw = _requireList(
      await client.settingsBridge.ollamaListSources(),
      'settings.ollamaListSources',
    );
    final List<OllamaDownloadSource> out = <OllamaDownloadSource>[];
    for (final Object? entry in raw) {
      final Map<String, Object?>? map = settingsJsonMap(entry);
      if (map != null) out.add(OllamaDownloadSource.fromJson(map));
    }
    return List<OllamaDownloadSource>.unmodifiable(out);
  }

  @override
  Future<List<OllamaLocalModel>> ollamaListLocalModels(String baseUrl) async {
    final List<Object?> raw = _requireList(
      await client.settingsBridge.ollamaListLocalModels(<String, Object?>{
        'baseUrl': baseUrl,
      }),
      'settings.ollamaListLocalModels',
    );
    final List<OllamaLocalModel> out = <OllamaLocalModel>[];
    for (final Object? entry in raw) {
      final Map<String, Object?>? map = settingsJsonMap(entry);
      if (map != null) out.add(OllamaLocalModel.fromJson(map));
    }
    return List<OllamaLocalModel>.unmodifiable(out);
  }

  @override
  Future<void> ollamaDownloadInstall({
    String preferredSourceId = 'auto',
  }) async {
    await client.settingsBridge.ollamaDownloadInstall(<String, Object?>{
      'preferredSourceId': preferredSourceId,
    });
  }

  @override
  Future<bool> ollamaCancelInstall() async {
    final Object? raw = await client.settingsBridge.ollamaCancelInstall();
    return raw == true;
  }

  @override
  Future<void> ollamaStartService() async {
    await client.settingsBridge.ollamaStartService();
  }

  @override
  Future<void> ollamaStopService() async {
    await client.settingsBridge.ollamaStopService();
  }

  @override
  Future<void> ollamaPull({
    required String baseUrl,
    required String model,
  }) async {
    await client.settingsBridge.ollamaPull(<String, Object?>{
      'baseUrl': baseUrl,
      'model': model,
    });
  }

  @override
  Future<void> ollamaDeleteModel({
    required String baseUrl,
    required String model,
  }) async {
    await client.settingsBridge.ollamaDeleteModel(<String, Object?>{
      'baseUrl': baseUrl,
      'model': model,
    });
  }

  @override
  Future<List<TagFacet>> listAllTagFacets() async {
    final List<Object?> raw = _requireList(
      await client.tagsBridge.listAllTagFacets(),
      'tags.listAllTagFacets',
    );
    final List<TagFacet> out = <TagFacet>[];
    for (final Object? entry in raw) {
      final Map<String, Object?>? map = settingsJsonMap(entry);
      if (map != null) out.add(TagFacet.fromJson(map));
    }
    return List<TagFacet>.unmodifiable(out);
  }

  @override
  Future<List<TagGovernanceRow>> listTagGovernance() async {
    final List<Object?> raw = _requireList(
      await client.tagsBridge.listTagGovernance(),
      'tags.listTagGovernance',
    );
    final List<TagGovernanceRow> out = <TagGovernanceRow>[];
    for (final Object? entry in raw) {
      final Map<String, Object?>? map = settingsJsonMap(entry);
      if (map != null) out.add(TagGovernanceRow.fromJson(map));
    }
    return List<TagGovernanceRow>.unmodifiable(out);
  }

  @override
  Future<List<DuplicateGroup>> scanDuplicateTags() async {
    final List<Object?> raw = _requireList(
      await client.tagsBridge.scanDuplicateTags(),
      'tags.scanDuplicateTags',
    );
    final List<DuplicateGroup> out = <DuplicateGroup>[];
    for (final Object? entry in raw) {
      final Map<String, Object?>? map = settingsJsonMap(entry);
      if (map != null) out.add(DuplicateGroup.fromJson(map));
    }
    return List<DuplicateGroup>.unmodifiable(out);
  }

  @override
  Future<void> updateTagFacetDescription(
    TagFacet facet,
    String description,
  ) async {
    await client.tagsBridge.updateTagFacet(<String, Object?>{
      'key': facet.key,
      'displayName': facet.displayName,
      'description': description,
      'inputMode': facet.inputMode,
      'selectionMode': facet.selectionMode,
      'maxItems': facet.maxItems,
      'appliesTo': facet.appliesTo,
    });
  }

  @override
  Future<void> mergeTagsPreserveAlias({
    required int srcId,
    required int dstId,
  }) async {
    await client.tagsBridge.mergeTagsPreserveAlias(<String, Object?>{
      'srcId': srcId,
      'dstId': dstId,
    });
  }

  @override
  Future<TagFacet> saveTagFacet(FacetSaveRequest request) async {
    final Map<String, Object?> json = _requireMap(
      await client.tagsBridge.saveTagFacet(<String, Object?>{
        'input': request.toJson(),
      }),
      'tags.saveTagFacet',
    );
    return TagFacet.fromJson(json);
  }

  @override
  Future<FacetDeleteReport> deleteTagFacet(String key) async {
    final Map<String, Object?> json = _requireMap(
      await client.tagsBridge.deleteTagFacet(<String, Object?>{'key': key}),
      'tags.deleteTagFacet',
    );
    return FacetDeleteReport.fromJson(json);
  }

  @override
  Future<void> deactivateTagFacet(String key) async {
    await client.tagsBridge.deactivateTagFacet(<String, Object?>{'key': key});
  }

  @override
  Future<void> restoreTagFacet(String key) async {
    await client.tagsBridge.restoreTagFacet(<String, Object?>{'key': key});
  }

  @override
  Future<void> reorderTagFacets(List<String> orderedKeys) async {
    await client.tagsBridge.reorderTagFacets(<String, Object?>{
      'orderedKeys': orderedKeys,
    });
  }

  @override
  Future<FacetImpact> getTagFacetImpact(String key) async {
    final Map<String, Object?> json = _requireMap(
      await client.tagsBridge.getTagFacetImpact(<String, Object?>{'key': key}),
      'tags.getTagFacetImpact',
    );
    return FacetImpact.fromJson(json);
  }

  @override
  Future<FacetConversionReport> convertFacetKind(
    String key, {
    required bool dryRun,
  }) async {
    final Map<String, Object?> json = _requireMap(
      await client.tagsBridge.convertFacetKind(<String, Object?>{
        'key': key,
        'dryRun': dryRun,
      }),
      'tags.convertFacetKind',
    );
    return FacetConversionReport.fromJson(json);
  }

  @override
  Future<McpBridgeStatus> mcpBridgeStatus() async {
    final Map<String, Object?> json = _requireMap(
      await client.settingsBridge.mcpBridgeStatus(),
      'settings.mcpBridgeStatus',
    );
    return McpBridgeStatus.fromJson(json);
  }

  @override
  Future<McpBridgeStatus> setMcpBridgeEnabled(bool enabled) async {
    final Map<String, Object?> json = _requireMap(
      await client.settingsBridge.setMcpBridgeEnabled(<String, Object?>{
        'enabled': enabled,
      }),
      'settings.setMcpBridgeEnabled',
    );
    return McpBridgeStatus.fromJson(json);
  }

  @override
  Future<McpPairing> createMcpPairing({
    required String label,
    required List<String> capabilities,
  }) async {
    final Map<String, Object?> json = _requireMap(
      await client.settingsBridge.createMcpPairing(<String, Object?>{
        'label': label,
        'capabilities': capabilities,
      }),
      'settings.createMcpPairing',
    );
    return McpPairing.fromJson(json);
  }

  @override
  Future<McpPairing> updateMcpPairing({
    required String connectionId,
    required String label,
    required List<String> capabilities,
  }) async {
    final Map<String, Object?> json = _requireMap(
      await client.settingsBridge.updateMcpPairing(<String, Object?>{
        'connectionId': connectionId,
        'label': label,
        'capabilities': capabilities,
      }),
      'settings.updateMcpPairing',
    );
    return McpPairing.fromJson(json);
  }

  @override
  Future<McpPairing> revokeMcpPairing(String connectionId) async {
    final Map<String, Object?> json = _requireMap(
      await client.settingsBridge.revokeMcpPairing(<String, Object?>{
        'connectionId': connectionId,
      }),
      'settings.revokeMcpPairing',
    );
    return McpPairing.fromJson(json);
  }

  @override
  Future<ResetReport> resetAppData(ResetSelection selection) async {
    final Map<String, Object?> json = _requireMap(
      await client.settingsBridge.resetAppData(<String, Object?>{
        'selection': selection.toJson(),
      }),
      'settings.resetAppData',
    );
    return ResetReport.fromJson(json);
  }

  @override
  Future<String?> saveFile({
    String? title,
    String? defaultPath,
    List<String>? extensions,
  }) async {
    final Object? raw = await client.settingsBridge.saveFile(<String, Object?>{
      if (title != null) 'title': title,
      if (defaultPath != null) 'defaultPath': defaultPath,
      if (extensions != null) 'extensions': extensions,
    });
    return settingsJsonNullableString(raw);
  }

  @override
  Future<List<String>> pickFiles({
    String? title,
    List<String>? extensions,
  }) async {
    final Object? raw = await client.importBridge.pickFiles(<String, Object?>{
      if (title != null) 'title': title,
      if (extensions != null) 'extensions': extensions,
    });
    if (raw == null) return const <String>[];
    return settingsJsonStringList(_requireList(raw, 'import.pickFiles'));
  }

  @override
  Future<void> backupDb(String target) async {
    await client.settingsBridge.backupDb(<String, Object?>{'target': target});
  }

  @override
  Future<void> restoreDb(String source) async {
    await client.settingsBridge.restoreDb(<String, Object?>{'source': source});
  }

  @override
  Future<void> openDataDir() async {
    await client.settingsBridge.openDataDir();
  }
}

/// Graceful fallback when the app is mounted with a non-concrete bridge fake.
/// The page renders actionable errors instead of crashing during build.
class UnavailableSettingsGateway implements SettingsGateway {
  const UnavailableSettingsGateway();

  Future<T> _fail<T>() async {
    throw const BridgeFailure(
      code: TeaErrorCodes.unsupported,
      message: '设置域桥接不可用：请通过 BridgeClientAdapter 或注入 SettingsGateway。',
    );
  }

  @override
  Future<LibraryMaintenanceStatus> libraryMaintenanceStatus() =>
      _fail<LibraryMaintenanceStatus>();

  @override
  Future<MigrationTaskImpact> libraryTaskImpact() =>
      _fail<MigrationTaskImpact>();

  @override
  Future<String?> pickFolderForMigration({String? title}) => _fail<String?>();

  @override
  Future<MigrationPreflight> preflightLibraryMigration({
    required String targetRoot,
    required String kind,
  }) => _fail<MigrationPreflight>();

  @override
  Future<MigrationReport> startLibraryMigration({
    required String targetRoot,
    required String kind,
  }) => _fail<MigrationReport>();

  @override
  Future<bool> cancelLibraryMigration({required String targetRoot}) =>
      _fail<bool>();

  @override
  Future<List<String>> resumeLibraryMigration() => _fail<List<String>>();

  @override
  Future<MigrationReport> libraryMigrationReport({required String runId}) =>
      _fail<MigrationReport>();

  @override
  Future<List<AiConnection>> listAiConnections() => _fail<List<AiConnection>>();

  @override
  Future<AiConnection> saveAiConnection(AiConnectionDraft draft) =>
      _fail<AiConnection>();

  @override
  Future<void> deleteAiConnection(String id) => _fail<void>();

  @override
  Future<AiUsageBindings> getAiUsageBindings() => _fail<AiUsageBindings>();

  @override
  Future<void> setAiUsageBinding({
    required String usage,
    String? connectionId,
  }) => _fail<void>();

  @override
  Future<SuperSearchServiceResolution> getSuperSearchServiceResolution() =>
      _fail<SuperSearchServiceResolution>();

  @override
  Future<AiConnectionTestResult> testAiConnection(String connectionId) =>
      _fail<AiConnectionTestResult>();

  @override
  Future<AgentModelProxy> getAgentModelProxy() => _fail<AgentModelProxy>();

  @override
  Future<AgentModelProxy> setAgentModelProxy(String proxy) =>
      _fail<AgentModelProxy>();

  @override
  Future<OllamaInstallStatus> ollamaInstallStatus() =>
      _fail<OllamaInstallStatus>();

  @override
  Future<OllamaRuntimeStatus> ollamaRuntimeStatus() =>
      _fail<OllamaRuntimeStatus>();

  @override
  Future<List<OllamaDownloadSource>> ollamaListSources() =>
      _fail<List<OllamaDownloadSource>>();

  @override
  Future<List<OllamaLocalModel>> ollamaListLocalModels(String baseUrl) =>
      _fail<List<OllamaLocalModel>>();

  @override
  Future<void> ollamaDownloadInstall({String preferredSourceId = 'auto'}) =>
      _fail<void>();

  @override
  Future<bool> ollamaCancelInstall() => _fail<bool>();

  @override
  Future<void> ollamaStartService() => _fail<void>();

  @override
  Future<void> ollamaStopService() => _fail<void>();

  @override
  Future<void> ollamaPull({required String baseUrl, required String model}) =>
      _fail<void>();

  @override
  Future<void> ollamaDeleteModel({
    required String baseUrl,
    required String model,
  }) => _fail<void>();

  @override
  Future<List<TagFacet>> listAllTagFacets() => _fail<List<TagFacet>>();

  @override
  Future<List<TagGovernanceRow>> listTagGovernance() =>
      _fail<List<TagGovernanceRow>>();

  @override
  Future<List<DuplicateGroup>> scanDuplicateTags() =>
      _fail<List<DuplicateGroup>>();

  @override
  Future<void> updateTagFacetDescription(TagFacet facet, String description) =>
      _fail<void>();

  @override
  Future<void> mergeTagsPreserveAlias({
    required int srcId,
    required int dstId,
  }) => _fail<void>();

  @override
  Future<TagFacet> saveTagFacet(FacetSaveRequest request) => _fail<TagFacet>();

  @override
  Future<FacetDeleteReport> deleteTagFacet(String key) =>
      _fail<FacetDeleteReport>();

  @override
  Future<void> deactivateTagFacet(String key) => _fail<void>();

  @override
  Future<void> restoreTagFacet(String key) => _fail<void>();

  @override
  Future<void> reorderTagFacets(List<String> orderedKeys) => _fail<void>();

  @override
  Future<FacetImpact> getTagFacetImpact(String key) => _fail<FacetImpact>();

  @override
  Future<FacetConversionReport> convertFacetKind(
    String key, {
    required bool dryRun,
  }) => _fail<FacetConversionReport>();

  @override
  Future<McpBridgeStatus> mcpBridgeStatus() => _fail<McpBridgeStatus>();

  @override
  Future<McpBridgeStatus> setMcpBridgeEnabled(bool enabled) =>
      _fail<McpBridgeStatus>();

  @override
  Future<McpPairing> createMcpPairing({
    required String label,
    required List<String> capabilities,
  }) => _fail<McpPairing>();

  @override
  Future<McpPairing> updateMcpPairing({
    required String connectionId,
    required String label,
    required List<String> capabilities,
  }) => _fail<McpPairing>();

  @override
  Future<McpPairing> revokeMcpPairing(String connectionId) =>
      _fail<McpPairing>();

  @override
  Future<ResetReport> resetAppData(ResetSelection selection) =>
      _fail<ResetReport>();

  @override
  Future<String?> saveFile({
    String? title,
    String? defaultPath,
    List<String>? extensions,
  }) => _fail<String?>();

  @override
  Future<List<String>> pickFiles({String? title, List<String>? extensions}) =>
      _fail<List<String>>();

  @override
  Future<void> backupDb(String target) => _fail<void>();

  @override
  Future<void> restoreDb(String source) => _fail<void>();

  @override
  Future<void> openDataDir() => _fail<void>();
}
