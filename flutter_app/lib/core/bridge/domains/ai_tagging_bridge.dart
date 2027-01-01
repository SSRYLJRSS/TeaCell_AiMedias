import 'package:teacell_ai_media_manager/core/bridge/bridge_invoker.dart';
import 'package:teacell_ai_media_manager/src/rust/api/ai_tagging.dart' as rust;

/// `ai_tagging` domain adapter: 16 bridged commands.
class AiTaggingBridge {
  Future<Object?> aiCreateBatch([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.aiCreateBatch, args);

  Future<Object?> aiPrepareBatch([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.aiPrepareBatch, args);

  Future<Object?> aiPrepareImportBatch([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.aiPrepareImportBatch, args);

  Future<Object?> aiSubmitTaggingPlan([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.aiSubmitTaggingPlan, args);

  Future<Object?> aiStartTagging([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.aiStartTagging, args);

  Future<Object?> aiCancelBatch([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.aiCancelBatch, args);

  Future<Object?> aiListBatches([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.aiListBatches, args);

  Future<Object?> aiListSuggestions([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.aiListSuggestions, args);

  Future<Object?> aiListSuggestionItems([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.aiListSuggestionItems, args);

  Future<Object?> aiListNewWordCandidates([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.aiListNewWordCandidates, args);

  Future<Object?> aiDecideSuggestionItem([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.aiDecideSuggestionItem, args);

  Future<Object?> aiConfirmSuggestion([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.aiConfirmSuggestion, args);

  Future<Object?> aiRestoreSuggestion([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.aiRestoreSuggestion, args);

  Future<Object?> aiRejectSuggestion([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.aiRejectSuggestion, args);

  Future<Object?> aiApplyTags([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.aiApplyTags, args);

  Future<Object?> aiConfirmAll([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.aiConfirmAll, args);
}
