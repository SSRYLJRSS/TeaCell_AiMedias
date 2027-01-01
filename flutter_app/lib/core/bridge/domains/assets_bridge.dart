import 'package:teacell_ai_media_manager/core/bridge/bridge_invoker.dart';
import 'package:teacell_ai_media_manager/src/rust/api/assets.dart' as rust;

/// `assets` domain adapter: 33 bridged commands.
class AssetsBridge {
  Future<Object?> listAssets([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listAssets, args);

  Future<Object?> dedupScan([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.dedupScan, args);

  Future<Object?> dedupScanSimilar([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.dedupScanSimilar, args);

  Future<Object?> dedupCancelScan([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.dedupCancelScan, args);

  Future<Object?> listAssetIds([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listAssetIds, args);

  Future<Object?> listMetadataFacets([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listMetadataFacets, args);

  Future<Object?> getNumericDomains([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getNumericDomains, args);

  Future<Object?> getAsset([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getAsset, args);

  Future<Object?> deleteAssets([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.deleteAssets, args);

  Future<Object?> setFavorite([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.setFavorite, args);

  Future<Object?> setRating([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.setRating, args);

  Future<Object?> setUserRotation([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.setUserRotation, args);

  Future<Object?> getAssetUrls([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getAssetUrls, args);

  Future<Object?> revealInFolder([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.revealInFolder, args);

  Future<Object?> listContentDescriptions([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listContentDescriptions, args);

  Future<Object?> rescanAssetMetadata([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.rescanAssetMetadata, args);

  Future<Object?> rescanAssetPalette([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.rescanAssetPalette, args);

  Future<Object?> rescanPaletteColors([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.rescanPaletteColors, args);

  Future<Object?> rescanAssetGeoTaken([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.rescanAssetGeoTaken, args);

  Future<Object?> rescanImageDimensions([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.rescanImageDimensions, args);

  Future<Object?> getPaletteStatus([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getPaletteStatus, args);

  Future<Object?> rescanAssetPhash([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.rescanAssetPhash, args);

  Future<Object?> getAssetPalettePatches([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getAssetPalettePatches, args);

  Future<Object?> cancelMediaRefill([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.cancelMediaRefill, args);

  Future<Object?> getThumbnail([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getThumbnail, args);

  Future<Object?> getPreview([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getPreview, args);

  Future<Object?> clearThumbnailCache([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.clearThumbnailCache, args);

  Future<Object?> ensureVideoProxy([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.ensureVideoProxy, args);

  Future<Object?> getVideoProxyStatus([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getVideoProxyStatus, args);

  Future<Object?> cancelVideoProxy([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.cancelVideoProxy, args);

  Future<Object?> clearVideoProxy([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.clearVideoProxy, args);

  Future<Object?> videoProxyCacheStats([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.videoProxyCacheStats, args);

  Future<Object?> clearAllVideoProxies([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.clearAllVideoProxies, args);
}
