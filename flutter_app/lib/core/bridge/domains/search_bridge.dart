import 'package:teacell_ai_media_manager/core/bridge/bridge_invoker.dart';
import 'package:teacell_ai_media_manager/src/rust/api/search.dart' as rust;

/// `search` domain adapter: 5 bridged commands.
class SearchBridge {
  Future<Object?> aiParseSearchQuery([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.aiParseSearchQuery, args);

  Future<Object?> cancelAiSearch([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.cancelAiSearch, args);

  Future<Object?> listAssetsByPlan([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listAssetsByPlan, args);

  Future<Object?> listAssetIdsByPlan([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listAssetIdsByPlan, args);

  Future<Object?> diagnoseSearchPlanCmd([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.diagnoseSearchPlanCmd, args);
}
