import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/app/pages/settings_page.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_events.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_gateway.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_models.dart';

import '../../helpers/fake_bridge_client.dart';
import '../../helpers/pump_tea_app.dart';

PlatformCapabilities windowsCapabilities({
  bool managedOllama = true,
  bool agentHost = true,
  PrimaryModifier primaryModifier = PrimaryModifier.ctrl,
}) {
  return PlatformCapabilities.placeholder(
    platform: TargetPlatform.windows,
    managedOllama: managedOllama,
    agentHost: agentHost,
    primaryModifier: primaryModifier,
  );
}

PlatformCapabilities macosCapabilities({
  bool managedOllama = false,
  bool agentHost = false,
}) {
  return PlatformCapabilities.placeholder(
    platform: TargetPlatform.macOS,
    managedOllama: managedOllama,
    agentHost: agentHost,
  );
}

PlatformCapabilities linuxCapabilities({
  bool managedOllama = false,
  bool agentHost = false,
}) {
  return PlatformCapabilities.placeholder(
    platform: TargetPlatform.linux,
    managedOllama: managedOllama,
    agentHost: agentHost,
  );
}

MigrationReport completedReport({
  String runId = 'run_1',
  String phase = 'completed',
  String kind = 'migrate',
  String sourceRoot = r'D:\old-library',
  String targetRoot = r'E:\new-library',
  int totalItems = 3,
  int verifiedItems = 3,
  int failedItems = 0,
  String? errorCode,
  String? errorMessage,
  List<MigrationItem> failed = const <MigrationItem>[],
  List<MigrationItem> items = const <MigrationItem>[],
}) {
  return MigrationReport(
    runId: runId,
    kind: kind,
    phase: phase,
    sourceRoot: sourceRoot,
    targetRoot: targetRoot,
    totalItems: totalItems,
    verifiedItems: verifiedItems,
    failedItems: failedItems,
    errorCode: errorCode,
    errorMessage: errorMessage,
    failed: failed,
    items: items,
  );
}

MigrationTaskImpact emptyImpact() {
  return const MigrationTaskImpact(
    runningOperations: 0,
    runningByCapability: <MigrationCapabilityCount>[],
    pendingAiBatches: 0,
    importRunning: false,
    refillRunning: false,
    runningExports: 0,
    blocking: false,
    messages: <String>[],
  );
}

McpBridgeStatus mcpStatus({
  bool enabled = false,
  bool running = false,
  bool platformSupported = true,
  List<McpPairing> connections = const <McpPairing>[],
  List<McpCapability> publishable = const <McpCapability>[],
  String? lastError,
}) {
  return McpBridgeStatus(
    enabled: enabled,
    running: running,
    platformSupported: platformSupported,
    instance: 'inst-1',
    pipeName: r'\\.\pipe\tea-mcp',
    endpointPath: r'C:\data\mcp\endpoint.json',
    sessionCount: 0,
    maxSessions: 8,
    connections: connections,
    publishable: publishable,
    lastError: lastError,
  );
}

const List<McpCapability> testMcpPublishable = <McpCapability>[
  McpCapability(
    capability: 'assets.search',
    toolName: 'tea_assets_search',
    access: 'query',
    description: '按条件检索素材',
    publishable: true,
  ),
  McpCapability(
    capability: 'operations.get',
    toolName: 'tea_operations_get',
    access: 'query',
    description: '查询任务状态与收据',
    publishable: true,
  ),
  McpCapability(
    capability: 'assets.trash.submit',
    toolName: 'tea_assets_trash_submit',
    access: 'submit',
    description: '提交已在本界面批准的计划',
    publishable: true,
  ),
];

/// Zero-FFI test double for [SettingsGateway]: mutable data, per-method error
/// injection and recorded calls.
class FakeSettingsGateway implements SettingsGateway {
  // ---- Maintenance / migration ------------------------------------------
  LibraryMaintenanceStatus maintenanceStatus = const LibraryMaintenanceStatus(
    active: false,
    reason: null,
    migration: null,
  );
  MigrationTaskImpact taskImpact = emptyImpact();
  Object? maintenanceStatusError;
  Object? taskImpactError;
  int maintenanceStatusCalls = 0;
  int taskImpactCalls = 0;
  String? pickedFolder = r'E:\new-library';
  Object? pickFolderError;
  MigrationPreflight? preflightResult;
  Object? preflightError;
  MigrationReport? startResult;
  Object? startError;
  bool cancelResult = true;
  Object? cancelError;
  List<String> resumeResult = const <String>['run_1'];
  Object? resumeError;
  MigrationReport? reportResult;
  Object? reportError;

  int pickFolderCalls = 0;
  final List<({String targetRoot, String kind})> preflightCalls =
      <({String targetRoot, String kind})>[];
  final List<({String targetRoot, String kind})> startCalls =
      <({String targetRoot, String kind})>[];
  final List<String> cancelCalls = <String>[];
  int resumeCalls = 0;
  final List<String> reportCalls = <String>[];

  // ---- AI connections / bindings / agent proxy ---------------------------
  List<AiConnection> connections = <AiConnection>[];
  AiUsageBindings bindings = const AiUsageBindings();
  String agentProxy = '';
  SuperSearchServiceResolution? resolutionOverride;
  Object? listAiConnectionsError;
  Object? saveAiConnectionError;
  Object? deleteAiConnectionError;
  Object? getAiUsageBindingsError;
  Object? setAiUsageBindingError;
  Object? resolutionError;
  Object? testAiConnectionError;
  Object? getAgentModelProxyError;
  Object? setAgentModelProxyError;
  AiConnectionTestResult? testAiConnectionResult;

  final List<AiConnectionDraft> savedDrafts = <AiConnectionDraft>[];
  final List<String> deleteAiConnectionCalls = <String>[];
  final List<({String usage, String? connectionId})> bindingCalls =
      <({String usage, String? connectionId})>[];
  final List<String> testCalls = <String>[];
  final List<String> setProxyCalls = <String>[];
  int listConnectionsCalls = 0;
  int getResolutionCalls = 0;

  // ---- Ollama managed runtime --------------------------------------------
  OllamaInstallStatus ollamaInstall = const OllamaInstallStatus(
    installed: false,
    exePath: null,
    version: null,
    running: false,
    models: <String>[],
    installerPath: null,
    installerSize: 0,
  );
  OllamaRuntimeStatus ollamaRuntime = const OllamaRuntimeStatus(
    ownership: 'none',
    pid: null,
  );
  List<OllamaDownloadSource> ollamaSources = <OllamaDownloadSource>[];
  List<OllamaLocalModel> ollamaModels = <OllamaLocalModel>[];
  Object? ollamaInstallStatusError;
  Object? ollamaRuntimeStatusError;
  Object? ollamaSourcesError;
  Object? ollamaListModelsError;
  Object? ollamaDownloadInstallError;
  Object? ollamaCancelInstallError;
  Object? ollamaStartError;
  Object? ollamaStopError;
  Object? ollamaPullError;
  Object? ollamaDeleteError;
  bool markInstalledOnDownload = false;
  bool cancelInstallResult = true;
  Completer<void>? ollamaDownloadCompleter;

  final List<String> ollamaInstallSourceIds = <String>[];
  int ollamaCancelInstallCalls = 0;
  int ollamaStartCalls = 0;
  int ollamaStopCalls = 0;
  final List<({String baseUrl, String model})> ollamaPullCalls =
      <({String baseUrl, String model})>[];
  final List<({String baseUrl, String model})> ollamaDeleteCalls =
      <({String baseUrl, String model})>[];
  final List<String> ollamaListModelsCalls = <String>[];
  int ollamaInstallStatusCalls = 0;

  // ---- Tags ---------------------------------------------------------------
  List<TagFacet> facets = <TagFacet>[];
  List<TagGovernanceRow> governance = <TagGovernanceRow>[];
  List<DuplicateGroup> duplicates = <DuplicateGroup>[];
  Object? listFacetsError;
  Object? listGovernanceError;
  Object? scanDuplicatesError;
  Object? updateFacetError;
  Object? mergeTagsError;
  Object? saveFacetError;
  Object? deleteFacetError;
  Object? deactivateFacetError;
  Object? restoreFacetError;
  Object? reorderFacetsError;
  Object? facetImpactError;
  Object? convertFacetError;
  final List<({TagFacet facet, String description})> updateFacetCalls =
      <({TagFacet facet, String description})>[];
  final List<({int srcId, int dstId})> mergeCalls =
      <({int srcId, int dstId})>[];
  final List<FacetSaveRequest> saveFacetCalls = <FacetSaveRequest>[];
  final List<String> deleteFacetCalls = <String>[];
  final List<String> deactivateFacetCalls = <String>[];
  final List<String> restoreFacetCalls = <String>[];
  final List<List<String>> reorderFacetCalls = <List<String>>[];
  final List<String> facetImpactCalls = <String>[];
  final List<({String key, bool dryRun})> convertFacetCalls =
      <({String key, bool dryRun})>[];
  FacetImpact facetImpact = const FacetImpact(
    tagCount: 2,
    assetCount: 3,
    aiSuggestionItemCount: 1,
    tagOpCount: 0,
    aliasCount: 1,
    numberCount: 0,
  );
  FacetDeleteReport facetDeleteReport = const FacetDeleteReport(
    tagsDeleted: 2,
    unlinked: 3,
    opsDeleted: 1,
    itemsDeleted: 1,
    numbersDeleted: 0,
  );
  FacetConversionReport conversionReport = const FacetConversionReport(
    facetKey: 'style',
    parsed: <FacetConvertedValue>[],
    ambiguous: <FacetAmbiguousEntry>[],
    unparseable: <FacetUnparseableEntry>[],
    conflicts: <FacetConflictEntry>[],
    hierarchyLoss: 0,
    aliasLoss: 0,
    pendingRejected: 0,
  );
  int scanDuplicatesCalls = 0;

  // ---- MCP ----------------------------------------------------------------
  McpBridgeStatus mcp = mcpStatus(publishable: testMcpPublishable);
  Object? mcpStatusError;
  Object? setMcpEnabledError;
  Object? createMcpError;
  Object? updateMcpError;
  Object? revokeMcpError;
  bool? lastMcpEnabledArg;
  int setMcpEnabledCalls = 0;
  final List<({String label, List<String> capabilities})> createMcpCalls =
      <({String label, List<String> capabilities})>[];
  final List<({String connectionId, String label, List<String> capabilities})>
  updateMcpCalls =
      <({String connectionId, String label, List<String> capabilities})>[];
  final List<String> revokeMcpCalls = <String>[];
  int mcpStatusCalls = 0;

  // ---- Backup / reset / file dialogs -------------------------------------
  String? saveFilePath;
  Object? saveFileError;
  final List<({String? title, String? defaultPath, List<String>? extensions})>
  saveFileCalls =
      <({String? title, String? defaultPath, List<String>? extensions})>[];
  Object? backupError;
  final List<String> backupCalls = <String>[];
  List<String> pickedFiles = <String>[];
  Object? pickFilesError;
  final List<({String? title, List<String>? extensions})> pickFilesCalls =
      <({String? title, List<String>? extensions})>[];
  Object? restoreError;
  final List<String> restoreCalls = <String>[];
  Object? openDataDirError;
  int openDataDirCalls = 0;
  ResetReport resetReport = const ResetReport(
    assetsDeleted: 2,
    assetFilesDeleted: 0,
    assetFilesFailed: 0,
    exportTasksDeleted: 0,
    tagsDeleted: 0,
    aiTasksDeleted: 0,
    connectionsDeleted: 0,
    preferencesReset: true,
    searchStateReset: false,
    cacheFilesDeleted: 0,
    logFilesDeleted: 0,
  );
  Object? resetError;
  final List<ResetSelection> resetCalls = <ResetSelection>[];

  // ---- Maintenance methods ------------------------------------------------
  @override
  Future<LibraryMaintenanceStatus> libraryMaintenanceStatus() async {
    maintenanceStatusCalls += 1;
    if (maintenanceStatusError != null) throw maintenanceStatusError!;
    return maintenanceStatus;
  }

  @override
  Future<MigrationTaskImpact> libraryTaskImpact() async {
    taskImpactCalls += 1;
    if (taskImpactError != null) throw taskImpactError!;
    return taskImpact;
  }

  @override
  Future<String?> pickFolderForMigration({String? title}) async {
    pickFolderCalls += 1;
    if (pickFolderError != null) throw pickFolderError!;
    return pickedFolder;
  }

  @override
  Future<MigrationPreflight> preflightLibraryMigration({
    required String targetRoot,
    required String kind,
  }) async {
    preflightCalls.add((targetRoot: targetRoot, kind: kind));
    if (preflightError != null) throw preflightError!;
    final MigrationPreflight? configured = preflightResult;
    if (configured != null) return configured;
    return MigrationPreflight(
      runId: 'preflight_1',
      kind: kind,
      libraryId: 'lib_1',
      sourceRoot: r'D:\old-library',
      targetRoot: targetRoot,
      totalItems: 12,
      totalBytes: 1024 * 1024 * 100,
      targetFreeBytes: 1024 * 1024 * 1024,
      notes: const <String>[],
      warnings: const <MigrationWarning>[],
      impact: taskImpact,
    );
  }

  @override
  Future<MigrationReport> startLibraryMigration({
    required String targetRoot,
    required String kind,
  }) async {
    startCalls.add((targetRoot: targetRoot, kind: kind));
    if (startError != null) throw startError!;
    final MigrationReport? configured = startResult;
    if (configured != null) return configured;
    return completedReport(
      runId: 'run_1',
      kind: kind,
      sourceRoot: r'D:\old-library',
      targetRoot: targetRoot,
      totalItems: 12,
      verifiedItems: 12,
    );
  }

  @override
  Future<bool> cancelLibraryMigration({required String targetRoot}) async {
    cancelCalls.add(targetRoot);
    if (cancelError != null) throw cancelError!;
    return cancelResult;
  }

  @override
  Future<List<String>> resumeLibraryMigration() async {
    resumeCalls += 1;
    if (resumeError != null) throw resumeError!;
    return resumeResult;
  }

  @override
  Future<MigrationReport> libraryMigrationReport({
    required String runId,
  }) async {
    reportCalls.add(runId);
    if (reportError != null) throw reportError!;
    return reportResult ??
        completedReport(
          runId: runId,
          sourceRoot: r'D:\old-library',
          targetRoot: r'E:\new-library',
        );
  }

  // ---- AI methods ----------------------------------------------------------
  @override
  Future<List<AiConnection>> listAiConnections() async {
    listConnectionsCalls += 1;
    if (listAiConnectionsError != null) throw listAiConnectionsError!;
    return List<AiConnection>.of(connections);
  }

  @override
  Future<AiConnection> saveAiConnection(AiConnectionDraft draft) async {
    if (saveAiConnectionError != null) throw saveAiConnectionError!;
    savedDrafts.add(draft);
    final AiConnection? existing = _findConnection(draft.id);
    final bool hasNewKey = draft.apiKey != null;
    final AiConnection saved = AiConnection(
      id: draft.id,
      name: draft.name,
      deployment: draft.deployment,
      protocol: draft.protocol,
      baseUrl: draft.baseUrl,
      model: draft.model,
      maxConcurrency: draft.maxConcurrency ?? existing?.maxConcurrency ?? 0,
      requestsPerMinute:
          draft.requestsPerMinute ?? existing?.requestsPerMinute ?? 0,
      requestsPerHour: draft.requestsPerHour ?? existing?.requestsPerHour ?? 0,
      hasKey: hasNewKey || (existing?.hasKey ?? false),
      credentialStatus: hasNewKey
          ? 'configured'
          : existing?.credentialStatus ?? 'missing',
      credentialMessage: existing?.credentialMessage,
      enabled: existing?.enabled ?? true,
    );
    connections = <AiConnection>[
      for (final AiConnection item in connections)
        if (item.id != saved.id) item,
      saved,
    ];
    return saved;
  }

  AiConnection? _findConnection(String id) {
    for (final AiConnection item in connections) {
      if (item.id == id) return item;
    }
    return null;
  }

  @override
  Future<void> deleteAiConnection(String id) async {
    deleteAiConnectionCalls.add(id);
    if (deleteAiConnectionError != null) throw deleteAiConnectionError!;
    connections = <AiConnection>[
      for (final AiConnection item in connections)
        if (item.id != id) item,
    ];
    bindings = AiUsageBindings(
      superSearch: bindings.superSearch == id ? null : bindings.superSearch,
      tagging: bindings.tagging == id ? null : bindings.tagging,
      agent: bindings.agent == id ? null : bindings.agent,
    );
  }

  @override
  Future<AiUsageBindings> getAiUsageBindings() async {
    if (getAiUsageBindingsError != null) throw getAiUsageBindingsError!;
    return bindings;
  }

  @override
  Future<void> setAiUsageBinding({
    required String usage,
    String? connectionId,
  }) async {
    bindingCalls.add((usage: usage, connectionId: connectionId));
    if (setAiUsageBindingError != null) throw setAiUsageBindingError!;
    bindings = bindings.withUsage(usage, connectionId);
  }

  @override
  Future<SuperSearchServiceResolution> getSuperSearchServiceResolution() async {
    getResolutionCalls += 1;
    if (resolutionError != null) throw resolutionError!;
    final SuperSearchServiceResolution? override = resolutionOverride;
    if (override != null) return override;
    return _computeResolution();
  }

  SuperSearchServiceResolution _computeResolution() {
    final String? bound = bindings.superSearch;
    if (bound != null) {
      final AiConnection? conn = _findConnection(bound);
      if (conn == null) {
        return const SuperSearchServiceResolution(
          ready: false,
          source: 'explicitBinding',
          connectionId: null,
          name: null,
          model: null,
          deployment: null,
          message: '显式绑定的服务不存在',
        );
      }
      final bool usable =
          conn.enabled &&
          (!conn.isCloud || conn.credentialStatus == 'configured');
      if (!usable) {
        return SuperSearchServiceResolution(
          ready: false,
          source: 'explicitBinding',
          connectionId: conn.id,
          name: conn.name,
          model: conn.model,
          deployment: conn.deployment,
          message: '显式绑定的服务「${conn.name}」不可用（${conn.credentialLabel}）',
        );
      }
      return SuperSearchServiceResolution(
        ready: true,
        source: 'explicitBinding',
        connectionId: conn.id,
        name: conn.name,
        model: conn.model,
        deployment: conn.deployment,
        message: null,
      );
    }
    // 未绑定：只自动选择已启用且配置可用的在线连接；不回退旧默认或本机。
    for (final AiConnection conn in connections) {
      if (conn.isCloud && conn.isUsableForBinding) {
        return SuperSearchServiceResolution(
          ready: true,
          source: 'automaticOnline',
          connectionId: conn.id,
          name: conn.name,
          model: conn.model,
          deployment: conn.deployment,
          message: null,
        );
      }
    }
    return const SuperSearchServiceResolution(
      ready: false,
      source: 'automaticOnline',
      connectionId: null,
      name: null,
      model: null,
      deployment: null,
      message: '没有可用的在线连接',
    );
  }

  @override
  Future<AiConnectionTestResult> testAiConnection(String connectionId) async {
    testCalls.add(connectionId);
    if (testAiConnectionError != null) throw testAiConnectionError!;
    return testAiConnectionResult ??
        const AiConnectionTestResult(
          ok: true,
          statusCode: 200,
          latencyMs: 42,
          protocol: 'openai_chat',
          model: 'test-model',
          message: '可用',
        );
  }

  @override
  Future<AgentModelProxy> getAgentModelProxy() async {
    if (getAgentModelProxyError != null) throw getAgentModelProxyError!;
    return AgentModelProxy(proxy: agentProxy);
  }

  @override
  Future<AgentModelProxy> setAgentModelProxy(String proxy) async {
    setProxyCalls.add(proxy);
    if (setAgentModelProxyError != null) throw setAgentModelProxyError!;
    agentProxy = proxy;
    return AgentModelProxy(proxy: proxy);
  }

  // ---- Ollama methods ------------------------------------------------------
  @override
  Future<OllamaInstallStatus> ollamaInstallStatus() async {
    ollamaInstallStatusCalls += 1;
    if (ollamaInstallStatusError != null) throw ollamaInstallStatusError!;
    return ollamaInstall;
  }

  @override
  Future<OllamaRuntimeStatus> ollamaRuntimeStatus() async {
    if (ollamaRuntimeStatusError != null) throw ollamaRuntimeStatusError!;
    return ollamaRuntime;
  }

  @override
  Future<List<OllamaDownloadSource>> ollamaListSources() async {
    if (ollamaSourcesError != null) throw ollamaSourcesError!;
    return List<OllamaDownloadSource>.of(ollamaSources);
  }

  @override
  Future<List<OllamaLocalModel>> ollamaListLocalModels(String baseUrl) async {
    ollamaListModelsCalls.add(baseUrl);
    if (ollamaListModelsError != null) throw ollamaListModelsError!;
    return List<OllamaLocalModel>.of(ollamaModels);
  }

  @override
  Future<void> ollamaDownloadInstall({
    String preferredSourceId = 'auto',
  }) async {
    ollamaInstallSourceIds.add(preferredSourceId);
    if (ollamaDownloadInstallError != null) throw ollamaDownloadInstallError!;
    final Completer<void>? pending = ollamaDownloadCompleter;
    if (pending != null) await pending.future;
    if (markInstalledOnDownload) {
      ollamaInstall = const OllamaInstallStatus(
        installed: true,
        exePath: r'C:\Users\me\AppData\Local\Programs\Ollama\ollama.exe',
        version: '0.6.0',
        running: true,
        models: <String>[],
        installerPath: null,
        installerSize: 0,
      );
      ollamaRuntime = const OllamaRuntimeStatus(
        ownership: 'appOwned',
        pid: 4321,
      );
    }
  }

  @override
  Future<bool> ollamaCancelInstall() async {
    ollamaCancelInstallCalls += 1;
    if (ollamaCancelInstallError != null) throw ollamaCancelInstallError!;
    return cancelInstallResult;
  }

  @override
  Future<void> ollamaStartService() async {
    ollamaStartCalls += 1;
    if (ollamaStartError != null) throw ollamaStartError!;
    ollamaRuntime = const OllamaRuntimeStatus(ownership: 'appOwned', pid: 4321);
  }

  @override
  Future<void> ollamaStopService() async {
    ollamaStopCalls += 1;
    if (ollamaStopError != null) throw ollamaStopError!;
    ollamaRuntime = const OllamaRuntimeStatus(ownership: 'none', pid: null);
  }

  @override
  Future<void> ollamaPull({
    required String baseUrl,
    required String model,
  }) async {
    ollamaPullCalls.add((baseUrl: baseUrl, model: model));
    if (ollamaPullError != null) throw ollamaPullError!;
  }

  @override
  Future<void> ollamaDeleteModel({
    required String baseUrl,
    required String model,
  }) async {
    ollamaDeleteCalls.add((baseUrl: baseUrl, model: model));
    if (ollamaDeleteError != null) throw ollamaDeleteError!;
    ollamaModels = <OllamaLocalModel>[
      for (final OllamaLocalModel item in ollamaModels)
        if (item.name != model) item,
    ];
  }

  // ---- Tag methods ---------------------------------------------------------
  @override
  Future<List<TagFacet>> listAllTagFacets() async {
    if (listFacetsError != null) throw listFacetsError!;
    return List<TagFacet>.of(facets);
  }

  @override
  Future<List<TagGovernanceRow>> listTagGovernance() async {
    if (listGovernanceError != null) throw listGovernanceError!;
    return List<TagGovernanceRow>.of(governance);
  }

  @override
  Future<List<DuplicateGroup>> scanDuplicateTags() async {
    scanDuplicatesCalls += 1;
    if (scanDuplicatesError != null) throw scanDuplicatesError!;
    return List<DuplicateGroup>.of(duplicates);
  }

  @override
  Future<void> updateTagFacetDescription(
    TagFacet facet,
    String description,
  ) async {
    updateFacetCalls.add((facet: facet, description: description));
    if (updateFacetError != null) throw updateFacetError!;
    facets = <TagFacet>[
      for (final TagFacet item in facets)
        if (item.key == facet.key)
          TagFacet(
            key: item.key,
            displayName: item.displayName,
            description: description,
            selectionMode: item.selectionMode,
            maxItems: item.maxItems,
            sortOrder: item.sortOrder,
            isSystem: item.isSystem,
            status: item.status,
            appliesTo: item.appliesTo,
            inputMode: item.inputMode,
          )
        else
          item,
    ];
  }

  @override
  Future<void> mergeTagsPreserveAlias({
    required int srcId,
    required int dstId,
  }) async {
    mergeCalls.add((srcId: srcId, dstId: dstId));
    if (mergeTagsError != null) throw mergeTagsError!;
  }

  @override
  Future<TagFacet> saveTagFacet(FacetSaveRequest request) async {
    saveFacetCalls.add(request);
    if (saveFacetError != null) throw saveFacetError!;
    final int index = facets.indexWhere(
      (TagFacet item) => item.key == request.key,
    );
    if (index >= 0) {
      final TagFacet existing = facets[index];
      final TagFacet updated = existing.copyWith(
        displayName: request.displayName,
        description: request.description,
        inputMode: request.inputMode,
        selectionMode: request.selectionMode,
        maxItems: request.selectionMode == 'single' ? 1 : request.maxItems,
        appliesTo: request.appliesTo,
        cfgAiAssignable: request.inputMode == 'ai_and_manual',
        facetKind: request.facetKind,
        numMin: request.facetKind == 'number' ? request.numMin : null,
        numMax: request.facetKind == 'number' ? request.numMax : null,
        numUnit: request.facetKind == 'number' ? request.numUnit : '',
        numDecimals: request.facetKind == 'number' ? request.numDecimals : 0,
        numStep: request.facetKind == 'number' ? request.numStep : 1,
      );
      facets = <TagFacet>[
        for (final TagFacet item in facets)
          if (item.key == request.key) updated else item,
      ];
      return updated;
    }
    final int maxSort = facets.fold<int>(
      0,
      (int acc, TagFacet item) => item.sortOrder > acc ? item.sortOrder : acc,
    );
    final TagFacet created = TagFacet(
      key: request.key,
      displayName: request.displayName,
      description: request.description,
      selectionMode: request.selectionMode,
      maxItems: request.selectionMode == 'single' ? 1 : request.maxItems,
      sortOrder: maxSort + 10,
      isSystem: false,
      status: 'active',
      appliesTo: request.appliesTo,
      inputMode: request.inputMode,
      cfgAiAssignable: request.inputMode == 'ai_and_manual',
      facetKind: request.facetKind,
      numMin: request.facetKind == 'number' ? request.numMin : null,
      numMax: request.facetKind == 'number' ? request.numMax : null,
      numUnit: request.facetKind == 'number' ? request.numUnit : '',
      numDecimals: request.facetKind == 'number' ? request.numDecimals : 0,
      numStep: request.facetKind == 'number' ? request.numStep : 1,
    );
    facets = <TagFacet>[...facets, created];
    return created;
  }

  @override
  Future<FacetDeleteReport> deleteTagFacet(String key) async {
    deleteFacetCalls.add(key);
    if (deleteFacetError != null) throw deleteFacetError!;
    facets = <TagFacet>[
      for (final TagFacet item in facets)
        if (item.key != key) item,
    ];
    return facetDeleteReport;
  }

  @override
  Future<void> deactivateTagFacet(String key) async {
    deactivateFacetCalls.add(key);
    if (deactivateFacetError != null) throw deactivateFacetError!;
    facets = <TagFacet>[
      for (final TagFacet item in facets)
        if (item.key == key) item.copyWith(status: 'inactive') else item,
    ];
  }

  @override
  Future<void> restoreTagFacet(String key) async {
    restoreFacetCalls.add(key);
    if (restoreFacetError != null) throw restoreFacetError!;
    facets = <TagFacet>[
      for (final TagFacet item in facets)
        if (item.key == key) item.copyWith(status: 'active') else item,
    ];
  }

  @override
  Future<void> reorderTagFacets(List<String> orderedKeys) async {
    reorderFacetCalls.add(List<String>.of(orderedKeys));
    if (reorderFacetsError != null) throw reorderFacetsError!;
    final Map<String, TagFacet> byKey = <String, TagFacet>{
      for (final TagFacet item in facets) item.key: item,
    };
    final List<TagFacet> ordered = <TagFacet>[];
    for (var index = 0; index < orderedKeys.length; index++) {
      final TagFacet? facet = byKey.remove(orderedKeys[index]);
      if (facet != null) {
        ordered.add(facet.copyWith(sortOrder: (index + 1) * 10));
      }
    }
    facets = <TagFacet>[...ordered, ...byKey.values];
  }

  @override
  Future<FacetImpact> getTagFacetImpact(String key) async {
    facetImpactCalls.add(key);
    if (facetImpactError != null) throw facetImpactError!;
    return facetImpact;
  }

  @override
  Future<FacetConversionReport> convertFacetKind(
    String key, {
    required bool dryRun,
  }) async {
    convertFacetCalls.add((key: key, dryRun: dryRun));
    if (convertFacetError != null) throw convertFacetError!;
    if (!dryRun) {
      facets = <TagFacet>[
        for (final TagFacet item in facets)
          if (item.key == key) item.copyWith(facetKind: 'number') else item,
      ];
    }
    return conversionReport;
  }

  // ---- MCP methods ---------------------------------------------------------
  @override
  Future<McpBridgeStatus> mcpBridgeStatus() async {
    mcpStatusCalls += 1;
    if (mcpStatusError != null) throw mcpStatusError!;
    return mcp;
  }

  @override
  Future<McpBridgeStatus> setMcpBridgeEnabled(bool enabled) async {
    setMcpEnabledCalls += 1;
    lastMcpEnabledArg = enabled;
    if (setMcpEnabledError != null) throw setMcpEnabledError!;
    mcp = mcpStatus(
      enabled: enabled,
      running: enabled,
      platformSupported: mcp.platformSupported,
      connections: mcp.connections,
      publishable: mcp.publishable,
    );
    return mcp;
  }

  @override
  Future<McpPairing> createMcpPairing({
    required String label,
    required List<String> capabilities,
  }) async {
    createMcpCalls.add((label: label, capabilities: capabilities));
    if (createMcpError != null) throw createMcpError!;
    final McpPairing created = McpPairing(
      connectionId: 'conn_${createMcpCalls.length}',
      label: label,
      principalId: 'mcp_client_${createMcpCalls.length}',
      capabilities: capabilities,
      createdAt: 1000,
      updatedAt: 1000,
      revokedAt: null,
      lastUsedAt: null,
      revoked: false,
    );
    mcp = mcpStatus(
      enabled: mcp.enabled,
      running: mcp.running,
      platformSupported: mcp.platformSupported,
      connections: <McpPairing>[...mcp.connections, created],
      publishable: mcp.publishable,
    );
    return created;
  }

  @override
  Future<McpPairing> updateMcpPairing({
    required String connectionId,
    required String label,
    required List<String> capabilities,
  }) async {
    updateMcpCalls.add((
      connectionId: connectionId,
      label: label,
      capabilities: capabilities,
    ));
    if (updateMcpError != null) throw updateMcpError!;
    McpPairing? updated;
    mcp = mcpStatus(
      enabled: mcp.enabled,
      running: mcp.running,
      platformSupported: mcp.platformSupported,
      connections: <McpPairing>[
        for (final McpPairing item in mcp.connections)
          if (item.connectionId == connectionId)
            updated = McpPairing(
              connectionId: item.connectionId,
              label: label,
              principalId: item.principalId,
              capabilities: capabilities,
              createdAt: item.createdAt,
              updatedAt: 2000,
              revokedAt: item.revokedAt,
              lastUsedAt: item.lastUsedAt,
              revoked: item.revoked,
            )
          else
            item,
      ],
      publishable: mcp.publishable,
    );
    return updated!;
  }

  @override
  Future<McpPairing> revokeMcpPairing(String connectionId) async {
    revokeMcpCalls.add(connectionId);
    if (revokeMcpError != null) throw revokeMcpError!;
    McpPairing? revoked;
    mcp = mcpStatus(
      enabled: mcp.enabled,
      running: mcp.running,
      platformSupported: mcp.platformSupported,
      connections: <McpPairing>[
        for (final McpPairing item in mcp.connections)
          if (item.connectionId == connectionId)
            revoked = McpPairing(
              connectionId: item.connectionId,
              label: item.label,
              principalId: item.principalId,
              capabilities: item.capabilities,
              createdAt: item.createdAt,
              updatedAt: 3000,
              revokedAt: 3000,
              lastUsedAt: item.lastUsedAt,
              revoked: true,
            )
          else
            item,
      ],
      publishable: mcp.publishable,
    );
    return revoked!;
  }

  // ---- Backup / reset methods ---------------------------------------------
  @override
  Future<ResetReport> resetAppData(ResetSelection selection) async {
    resetCalls.add(selection);
    if (resetError != null) throw resetError!;
    return resetReport;
  }

  @override
  Future<String?> saveFile({
    String? title,
    String? defaultPath,
    List<String>? extensions,
  }) async {
    saveFileCalls.add((
      title: title,
      defaultPath: defaultPath,
      extensions: extensions,
    ));
    if (saveFileError != null) throw saveFileError!;
    return saveFilePath;
  }

  @override
  Future<List<String>> pickFiles({
    String? title,
    List<String>? extensions,
  }) async {
    pickFilesCalls.add((title: title, extensions: extensions));
    if (pickFilesError != null) throw pickFilesError!;
    return List<String>.of(pickedFiles);
  }

  @override
  Future<void> backupDb(String target) async {
    backupCalls.add(target);
    if (backupError != null) throw backupError!;
  }

  @override
  Future<void> restoreDb(String source) async {
    restoreCalls.add(source);
    if (restoreError != null) throw restoreError!;
  }

  @override
  Future<void> openDataDir() async {
    openDataDirCalls += 1;
    if (openDataDirError != null) throw openDataDirError!;
  }
}

class FakeSettingsEvents implements SettingsEventSource {
  final StreamController<Map<String, Object?>> pullController =
      StreamController<Map<String, Object?>>.broadcast();
  final StreamController<Map<String, Object?>> installProgressController =
      StreamController<Map<String, Object?>>.broadcast();
  final StreamController<Map<String, Object?>> installLogController =
      StreamController<Map<String, Object?>>.broadcast();

  @override
  Stream<Map<String, Object?>> get ollamaPullProgress => pullController.stream;

  @override
  Stream<Map<String, Object?>> get ollamaInstallProgress =>
      installProgressController.stream;

  @override
  Stream<Map<String, Object?>> get ollamaInstallLog =>
      installLogController.stream;

  Future<void> disposeAll() async {
    await pullController.close();
    await installProgressController.close();
    await installLogController.close();
  }
}

class SettingsHarness {
  SettingsHarness({
    required this.gateway,
    required this.events,
    required this.capabilities,
  });

  final FakeSettingsGateway gateway;
  final FakeSettingsEvents events;
  final PlatformCapabilities capabilities;
  final List<ThemeMode> themeModes = <ThemeMode>[];
  int backCalls = 0;
}

/// Mount [SettingsPage] with a fake gateway + fake event source. A temporary
/// FakeBridgeClient is provided for F5 preferences (`ui_prefs.json`).
Future<SettingsHarness> pumpSettingsPage(
  WidgetTester tester, {
  FakeSettingsGateway? gateway,
  FakeSettingsEvents? events,
  PlatformCapabilities? capabilities,
  Size size = const Size(1400, 1000),
  ThemeMode themeMode = ThemeMode.light,
  FakeBridgeClient? bridge,
  List<Override> extraOverrides = const <Override>[],
  bool settle = true,
}) async {
  final FakeSettingsGateway resolvedGateway = gateway ?? FakeSettingsGateway();
  final FakeSettingsEvents resolvedEvents = events ?? FakeSettingsEvents();
  final PlatformCapabilities resolvedCapabilities =
      capabilities ?? windowsCapabilities();
  final SettingsHarness harness = SettingsHarness(
    gateway: resolvedGateway,
    events: resolvedEvents,
    capabilities: resolvedCapabilities,
  );
  addTearDown(resolvedEvents.disposeAll);
  await pumpTeaPage(
    tester,
    bridge: bridge ?? FakeBridgeClient(),
    size: size,
    themeMode: themeMode,
    overrides: <Override>[
      settingsGatewayProvider.overrideWithValue(resolvedGateway),
      settingsEventsProvider.overrideWithValue(resolvedEvents),
      ...extraOverrides,
    ],
    page: Scaffold(
      body: SettingsPage(
        capabilities: resolvedCapabilities,
        isDark: themeMode == ThemeMode.dark,
        onThemeModeChanged: harness.themeModes.add,
        onBack: () => harness.backCalls += 1,
      ),
    ),
    settle: settle,
  );
  return harness;
}

/// Scroll the target into view, settle, then tap it.
Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

AiConnection aiConnection({
  String id = 'c1',
  String name = '在线服务',
  String deployment = 'cloud',
  String protocol = 'openai_chat',
  String baseUrl = 'https://api.example.com/v1',
  String model = 'gpt-4o-mini',
  int maxConcurrency = 0,
  int requestsPerMinute = 0,
  int requestsPerHour = 0,
  bool hasKey = true,
  String credentialStatus = 'configured',
  String? credentialMessage,
  bool enabled = true,
}) {
  return AiConnection(
    id: id,
    name: name,
    deployment: deployment,
    protocol: protocol,
    baseUrl: baseUrl,
    model: model,
    maxConcurrency: maxConcurrency,
    requestsPerMinute: requestsPerMinute,
    requestsPerHour: requestsPerHour,
    hasKey: hasKey,
    credentialStatus: credentialStatus,
    credentialMessage: credentialMessage,
    enabled: enabled,
  );
}

TagFacet tagFacet({
  String key = 'style',
  String displayName = '风格',
  String description = '用来描述画面风格',
  String selectionMode = 'single',
  int? maxItems = 1,
  bool isSystem = false,
  String status = 'active',
  String appliesTo = 'all',
  String inputMode = 'manual_only',
  int sortOrder = 1,
  String facetKind = 'tag',
  double? numMin,
  double? numMax,
  String numUnit = '',
  int numDecimals = 0,
  double numStep = 1,
}) {
  return TagFacet(
    key: key,
    displayName: displayName,
    description: description,
    selectionMode: selectionMode,
    maxItems: maxItems,
    sortOrder: sortOrder,
    isSystem: isSystem,
    status: status,
    appliesTo: appliesTo,
    inputMode: inputMode,
    cfgAiAssignable: inputMode == 'ai_and_manual',
    facetKind: facetKind,
    numMin: numMin,
    numMax: numMax,
    numUnit: numUnit,
    numDecimals: numDecimals,
    numStep: numStep,
  );
}
