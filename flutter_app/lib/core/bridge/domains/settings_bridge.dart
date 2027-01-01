import 'package:teacell_ai_media_manager/core/bridge/bridge_invoker.dart';
import 'package:teacell_ai_media_manager/src/rust/api/settings.dart' as rust;

/// `settings` domain adapter: 55 bridged commands.
class SettingsBridge {
  Future<Object?> listAiConnections([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listAiConnections, args);

  Future<Object?> saveAiConnection([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.saveAiConnection, args);

  Future<Object?> deleteAiConnection([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.deleteAiConnection, args);

  Future<Object?> setAiUsageBinding([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.setAiUsageBinding, args);

  Future<Object?> getSuperSearchServiceResolution([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getSuperSearchServiceResolution, args);

  Future<Object?> getAiUsageBindings([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getAiUsageBindings, args);

  Future<Object?> getLegacyActiveProfile([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getLegacyActiveProfile, args);

  Future<Object?> testAiConnection([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.testAiConnection, args);

  Future<Object?> discoverAiModels([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.discoverAiModels, args);

  Future<Object?> mcpBridgeStatus([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.mcpBridgeStatus, args);

  Future<Object?> setMcpBridgeEnabled([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.setMcpBridgeEnabled, args);

  Future<Object?> createMcpPairing([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.createMcpPairing, args);

  Future<Object?> updateMcpPairing([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.updateMcpPairing, args);

  Future<Object?> revokeMcpPairing([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.revokeMcpPairing, args);

  Future<Object?> ollamaPing([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaPing, args);

  Future<Object?> ollamaProbeHardware([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaProbeHardware, args);

  Future<Object?> ollamaPull([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaPull, args);

  Future<Object?> ollamaOpenDownloadPage([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaOpenDownloadPage, args);

  Future<Object?> ollamaInstallStatus([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaInstallStatus, args);

  Future<Object?> ollamaInstallerCacheInfo([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaInstallerCacheInfo, args);

  Future<Object?> ollamaListSources([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaListSources, args);

  Future<Object?> ollamaProbeSources([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaProbeSources, args);

  Future<Object?> ollamaDownloadInstall([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaDownloadInstall, args);

  Future<Object?> ollamaCancelInstall([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaCancelInstall, args);

  Future<Object?> ollamaAddCustomSource([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaAddCustomSource, args);

  Future<Object?> ollamaRemoveCustomSource([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaRemoveCustomSource, args);

  Future<Object?> ollamaRemoveInstaller([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaRemoveInstaller, args);

  Future<Object?> ollamaListLocalModels([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaListLocalModels, args);

  Future<Object?> ollamaDeleteModel([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaDeleteModel, args);

  Future<Object?> ollamaModelDir([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaModelDir, args);

  Future<Object?> ollamaOpenModelDir([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaOpenModelDir, args);

  Future<Object?> ollamaStartService([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaStartService, args);

  Future<Object?> ollamaRuntimeStatus([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaRuntimeStatus, args);

  Future<Object?> ollamaStopService([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ollamaStopService, args);

  Future<Object?> getSettings([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getSettings, args);

  Future<Object?> saveSettings([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.saveSettings, args);

  Future<Object?> getDataDir([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getDataDir, args);

  Future<Object?> openDataDir([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.openDataDir, args);

  Future<Object?> openLogsDir([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.openLogsDir, args);

  Future<Object?> openHelpPage([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.openHelpPage, args);

  Future<Object?> getHelpPageUrl([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getHelpPageUrl, args);

  Future<Object?> openProjectPage([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.openProjectPage, args);

  Future<Object?> getProjectPageUrl([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getProjectPageUrl, args);

  Future<Object?> openLicensePage([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.openLicensePage, args);

  Future<Object?> getLicensePageUrl([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getLicensePageUrl, args);

  Future<Object?> openAuthorPage([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.openAuthorPage, args);

  Future<Object?> getAuthorPageUrl([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getAuthorPageUrl, args);

  Future<Object?> openFeedbackPage([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.openFeedbackPage, args);

  Future<Object?> getFeedbackPageUrl([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getFeedbackPageUrl, args);

  Future<Object?> openAgnesApiKeyDocs([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.openAgnesApiKeyDocs, args);

  Future<Object?> resetAppData([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.resetAppData, args);

  Future<Object?> backupDb([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.backupDb, args);

  /// Restore the library database from a backup file (`source`).
  ///
  /// Mirrors the legacy Tauri command semantics: on success the Rust bridge
  /// shuts the runtime down and restarts the application process with the same
  /// executable, arguments, environment and working directory, so the
  /// returned Future is not guaranteed to complete with a visible value (the
  /// old promise never resolved either). The restarted process boots against
  /// the restored database and the UI starts from a fresh state.
  ///
  /// Failures (missing or invalid backup, running tasks, IO errors, ...) never
  /// restart the process and reject with [BridgeFailure], preserving the core
  /// error `code`/`message`/`cause`; the current process keeps running.
  Future<Object?> restoreDb([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.restoreDb, args);

  Future<Object?> saveFile([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.saveFile, args);

  Future<Object?> pickFolderForMigration([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.pickFolderForMigration, args);
}
