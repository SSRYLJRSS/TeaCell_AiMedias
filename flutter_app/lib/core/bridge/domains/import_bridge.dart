import 'package:teacell_ai_media_manager/core/bridge/bridge_invoker.dart';
import 'package:teacell_ai_media_manager/src/rust/api/import.dart' as rust;

/// `import` domain adapter: 28 bridged commands.
class ImportBridge {
  Future<Object?> pickDirectoryGrant([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.pickDirectoryGrant, args);

  Future<Object?> listDirectoryGrants([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listDirectoryGrants, args);

  Future<Object?> reissueDirectoryGrant([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.reissueDirectoryGrant, args);

  Future<Object?> revokeDirectoryGrant([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.revokeDirectoryGrant, args);

  Future<Object?> revokeAllDirectoryGrants([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.revokeAllDirectoryGrants, args);

  Future<Object?> pageAuthorizedDirectory([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.pageAuthorizedDirectory, args);

  Future<Object?> inspectImport([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.inspectImport, args);

  Future<Object?> previewRename([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.previewRename, args);

  Future<Object?> openFileExternal([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.openFileExternal, args);

  Future<Object?> prepareImport([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.prepareImport, args);

  Future<Object?> cancelPrepareImport([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.cancelPrepareImport, args);

  Future<Object?> getImportPlan([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getImportPlan, args);

  Future<Object?> getImportPlanPreviewPaths([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getImportPlanPreviewPaths, args);

  Future<Object?> getImportResult([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getImportResult, args);

  Future<Object?> getImportResultAssets([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getImportResultAssets, args);

  Future<Object?> verifyImportPlan([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.verifyImportPlan, args);

  Future<Object?> confirmImport([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.confirmImport, args);

  Future<Object?> pickFiles([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.pickFiles, args);

  Future<Object?> listLegacyAssets([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listLegacyAssets, args);

  Future<Object?> listUnlinkedLegacyAssets([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listUnlinkedLegacyAssets, args);

  Future<Object?> prepareLegacyUnlink([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.prepareLegacyUnlink, args);

  Future<Object?> prepareLegacyCopyBack([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.prepareLegacyCopyBack, args);

  Future<Object?> cancelLegacyAssetResolution([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.cancelLegacyAssetResolution, args);

  Future<Object?> confirmLegacyAssetResolution([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.confirmLegacyAssetResolution, args);

  Future<Object?> reopenUnlinkedLegacyAsset([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.reopenUnlinkedLegacyAsset, args);

  Future<Object?> prepareLegacyUnlinkBatch([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.prepareLegacyUnlinkBatch, args);

  Future<Object?> prepareLegacyCopyBackBatch([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.prepareLegacyCopyBackBatch, args);

  Future<Object?> confirmLegacyResolutionsBatch([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.confirmLegacyResolutionsBatch, args);
}
