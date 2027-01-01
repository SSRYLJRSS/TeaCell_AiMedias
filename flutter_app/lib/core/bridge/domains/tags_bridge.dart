import 'package:teacell_ai_media_manager/core/bridge/bridge_invoker.dart';
import 'package:teacell_ai_media_manager/src/rust/api/tags.dart' as rust;

/// `tags` domain adapter: 38 bridged commands.
class TagsBridge {
  Future<Object?> listTags([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listTags, args);

  Future<Object?> listTagFacets([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listTagFacets, args);

  Future<Object?> listAllTagFacets([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listAllTagFacets, args);

  Future<Object?> createTagFacet([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.createTagFacet, args);

  Future<Object?> updateTagFacet([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.updateTagFacet, args);

  Future<Object?> saveTagFacet([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.saveTagFacet, args);

  Future<Object?> deleteTagFacet([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.deleteTagFacet, args);

  Future<Object?> reorderTagFacets([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.reorderTagFacets, args);

  Future<Object?> deactivateTagFacet([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.deactivateTagFacet, args);

  Future<Object?> restoreTagFacet([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.restoreTagFacet, args);

  Future<Object?> getTagFacetImpact([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getTagFacetImpact, args);

  Future<Object?> listTagsByFacet([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listTagsByFacet, args);

  Future<Object?> listTagGovernance([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listTagGovernance, args);

  Future<Object?> scanDuplicateTags([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.scanDuplicateTags, args);

  Future<Object?> searchTagCandidates([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.searchTagCandidates, args);

  Future<Object?> createCanonicalTag([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.createCanonicalTag, args);

  Future<Object?> addTagAlias([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.addTagAlias, args);

  Future<Object?> createTag([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.createTag, args);

  Future<Object?> updateTag([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.updateTag, args);

  Future<Object?> deleteTag([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.deleteTag, args);

  Future<Object?> deactivateTag([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.deactivateTag, args);

  Future<Object?> tagMerge([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.tagMerge, args);

  Future<Object?> mergeTagsPreserveAlias([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.mergeTagsPreserveAlias, args);

  Future<Object?> assignTags([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.assignTags, args);

  Future<Object?> removeTags([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.removeTags, args);

  Future<Object?> getAssetTags([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getAssetTags, args);

  Future<Object?> tagRecentOps([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.tagRecentOps, args);

  Future<Object?> tagUndoBatch([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.tagUndoBatch, args);

  Future<Object?> detectTagConstraintsConflicts([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.detectTagConstraintsConflicts, args);

  Future<Object?> listTagConstraintFeatures([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listTagConstraintFeatures, args);

  Future<Object?> applyTagConstraints([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.applyTagConstraints, args);

  Future<Object?> checkTermsFacetConsistency([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.checkTermsFacetConsistency, args);

  Future<Object?> setFacetNumber([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.setFacetNumber, args);

  Future<Object?> clearFacetNumber([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.clearFacetNumber, args);

  Future<Object?> getFacetNumber([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getFacetNumber, args);

  Future<Object?> getFacetNumbers([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getFacetNumbers, args);

  Future<Object?> convertFacetKind([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.convertFacetKind, args);

  Future<Object?> setFacetKind([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.setFacetKind, args);
}
