import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_adapter.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_api.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

import 'ai_tagging_models.dart';

/// Feature-level seam over the existing core bridge domain adapters
/// (`ai_tagging`, `plans_ops`, `tags`, `settings`).
///
/// Production resolves `BridgeClientAdapter` from Riverpod and never imports
/// generated FRB code; tests override [aiTaggingGatewayProvider] with a
/// zero-FFI fake gateway so failure branches are exercised deterministically.
abstract interface class AiTaggingGateway {
  Future<List<AiConnection>> listConnections();

  Future<AiUsageBindings> getUsageBindings();

  Future<void> setUsageBinding(String usage, String? connectionId);

  Future<List<TagFacet>> listAllTagFacets();

  Future<void> setFacetActive(String key, bool active);

  Future<AiTaggingBatch> createBatch(
    List<int> assetIds, {
    String mode = 'auto',
  });

  Future<TaggingPreparation> prepareBatch({
    required int batchId,
    int? limit,
  });

  Future<String> approvePlan({
    required String planRef,
    required String reviewRef,
  });

  Future<TaggingOperation> submitTaggingPlan({
    required String planRef,
    required String idempotencyKey,
  });

  Future<AiTaggingBatch> startTagging({
    required String operationId,
    required String stepId,
  });

  Future<void> cancelBatch(int batchId);

  Future<List<AiTaggingBatch>> listBatches();

  Future<List<AiSuggestion>> listSuggestions(int batchId);

  Future<List<AiSuggestionItem>> listSuggestionItems(int suggestionId);

  Future<void> decideSuggestionItem({
    required int itemId,
    required String decision,
    int? replacementTagId,
    String? replacementName,
    String? reason,
  });

  Future<void> confirmSuggestion({
    required int id,
    required CategorizedTags tags,
    String? description,
  });

  Future<void> restoreSuggestion(int id);

  Future<void> rejectSuggestion(int id);

  Future<void> applyTags({
    required List<int> assetIds,
    required CategorizedTags tags,
  });

  Future<void> confirmAll(int batchId);
}

/// Resolves the production gateway from the Riverpod bridge seam. Only
/// [BridgeClientAdapter] exposes the concrete domain adapters; tests override
/// this provider directly.
final Provider<AiTaggingGateway> aiTaggingGatewayProvider =
    Provider<AiTaggingGateway>((Ref ref) {
      final BridgeClientApi api = ref.watch(bridgeClientProvider);
      if (api is BridgeClientAdapter) {
        return BridgeAiTaggingGateway(api.client);
      }
      return const UnavailableAiTaggingGateway();
    });

class BridgeAiTaggingGateway implements AiTaggingGateway {
  BridgeAiTaggingGateway(this.client);

  final BridgeClient client;

  Map<String, Object?> _requireMap(Object? raw, String method) {
    final Map<String, Object?>? map = aiJsonMap(raw);
    if (map == null) {
      throw BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: '$method 返回了非对象结果',
      );
    }
    return map;
  }

  List<Map<String, Object?>> _requireMapList(Object? raw, String method) {
    if (raw is! List) {
      throw BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: '$method 返回了非数组结果',
      );
    }
    final List<Map<String, Object?>> out = <Map<String, Object?>>[];
    for (final Object? entry in raw) {
      out.add(_requireMap(entry, method));
    }
    return out;
  }

  void _requireVoidResponse(Object? raw, String method) {
    // Rust `AppResult<()>` encodes as JSON `null`.
    if (raw != null) {
      throw BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: '$method 返回了非空结果',
      );
    }
  }

  @override
  Future<List<AiConnection>> listConnections() async {
    final Object? raw = await client.settingsBridge.listAiConnections();
    return _requireMapList(
      raw,
      'settings.listAiConnections',
    ).map(AiConnection.fromJson).toList(growable: false);
  }

  @override
  Future<AiUsageBindings> getUsageBindings() async {
    final Map<String, Object?> raw = _requireMap(
      await client.settingsBridge.getAiUsageBindings(),
      'settings.getAiUsageBindings',
    );
    return AiUsageBindings.fromJson(raw);
  }

  @override
  Future<void> setUsageBinding(String usage, String? connectionId) async {
    final Object? raw = await client.settingsBridge.setAiUsageBinding(
      <String, Object?>{'usage': usage, 'connectionId': connectionId},
    );
    _requireVoidResponse(raw, 'settings.setAiUsageBinding');
  }

  @override
  Future<List<TagFacet>> listAllTagFacets() async {
    final Object? raw = await client.tagsBridge.listAllTagFacets();
    return _requireMapList(
      raw,
      'tags.listAllTagFacets',
    ).map(TagFacet.fromJson).toList(growable: false);
  }

  @override
  Future<void> setFacetActive(String key, bool active) async {
    final Map<String, Object?> args = <String, Object?>{'key': key};
    final Object? raw = active
        ? await client.tagsBridge.restoreTagFacet(args)
        : await client.tagsBridge.deactivateTagFacet(args);
    _requireVoidResponse(
      raw,
      active ? 'tags.restoreTagFacet' : 'tags.deactivateTagFacet',
    );
  }

  @override
  Future<AiTaggingBatch> createBatch(
    List<int> assetIds, {
    String mode = 'auto',
  }) async {
    final Map<String, Object?> raw = _requireMap(
      await client.aiTaggingBridge.aiCreateBatch(<String, Object?>{
        'assetIds': assetIds,
        'mode': mode,
      }),
      'aiTagging.aiCreateBatch',
    );
    return AiTaggingBatch.fromJson(raw);
  }

  @override
  Future<TaggingPreparation> prepareBatch({
    required int batchId,
    int? limit,
  }) async {
    final Map<String, Object?> raw = _requireMap(
      await client.aiTaggingBridge.aiPrepareBatch(<String, Object?>{
        'batchId': batchId,
        if (limit != null) 'limit': limit,
      }),
      'aiTagging.aiPrepareBatch',
    );
    return TaggingPreparation.fromJson(raw);
  }

  @override
  Future<String> approvePlan({
    required String planRef,
    required String reviewRef,
  }) async {
    final Map<String, Object?> raw = _requireMap(
      await client.plansOpsBridge.approvePlan(<String, Object?>{
        'planRef': planRef,
        'reviewRef': reviewRef,
      }),
      'plansOps.approvePlan',
    );
    final Object? status = raw['reviewStatus'];
    if (status is! String || status.isEmpty) {
      throw const BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: 'plansOps.approvePlan 缺少 reviewStatus',
      );
    }
    return status;
  }

  @override
  Future<TaggingOperation> submitTaggingPlan({
    required String planRef,
    required String idempotencyKey,
  }) async {
    final Map<String, Object?> raw = _requireMap(
      await client.aiTaggingBridge.aiSubmitTaggingPlan(<String, Object?>{
        'planRef': planRef,
        'idempotencyKey': idempotencyKey,
      }),
      'aiTagging.aiSubmitTaggingPlan',
    );
    return TaggingOperation.fromJson(raw);
  }

  @override
  Future<AiTaggingBatch> startTagging({
    required String operationId,
    required String stepId,
  }) async {
    final Map<String, Object?> raw = _requireMap(
      await client.aiTaggingBridge.aiStartTagging(<String, Object?>{
        'operationId': operationId,
        'stepId': stepId,
      }),
      'aiTagging.aiStartTagging',
    );
    return AiTaggingBatch.fromJson(raw);
  }

  @override
  Future<void> cancelBatch(int batchId) async {
    final Object? raw = await client.aiTaggingBridge.aiCancelBatch(
      <String, Object?>{'batchId': batchId},
    );
    _requireVoidResponse(raw, 'aiTagging.aiCancelBatch');
  }

  @override
  Future<List<AiTaggingBatch>> listBatches() async {
    final Object? raw = await client.aiTaggingBridge.aiListBatches();
    return _requireMapList(
      raw,
      'aiTagging.aiListBatches',
    ).map(AiTaggingBatch.fromJson).toList(growable: false);
  }

  @override
  Future<List<AiSuggestion>> listSuggestions(int batchId) async {
    final Object? raw = await client.aiTaggingBridge.aiListSuggestions(
      <String, Object?>{'batchId': batchId},
    );
    return _requireMapList(
      raw,
      'aiTagging.aiListSuggestions',
    ).map(AiSuggestion.fromJson).toList(growable: false);
  }

  @override
  Future<List<AiSuggestionItem>> listSuggestionItems(int suggestionId) async {
    final Object? raw = await client.aiTaggingBridge.aiListSuggestionItems(
      <String, Object?>{'suggestionId': suggestionId},
    );
    return _requireMapList(
      raw,
      'aiTagging.aiListSuggestionItems',
    ).map(AiSuggestionItem.fromJson).toList(growable: false);
  }

  @override
  Future<void> decideSuggestionItem({
    required int itemId,
    required String decision,
    int? replacementTagId,
    String? replacementName,
    String? reason,
  }) async {
    final Object? raw = await client.aiTaggingBridge.aiDecideSuggestionItem(
      <String, Object?>{
        'itemId': itemId,
        'decision': decision,
        if (replacementTagId != null) 'replacementTagId': replacementTagId,
        if (replacementName != null) 'replacementName': replacementName,
        if (reason != null) 'reason': reason,
      },
    );
    _requireVoidResponse(raw, 'aiTagging.aiDecideSuggestionItem');
  }

  @override
  Future<void> confirmSuggestion({
    required int id,
    required CategorizedTags tags,
    String? description,
  }) async {
    final Object? raw = await client.aiTaggingBridge.aiConfirmSuggestion(
      <String, Object?>{
        'id': id,
        'tags': aiTagsToJson(tags),
        'description': description,
      },
    );
    _requireVoidResponse(raw, 'aiTagging.aiConfirmSuggestion');
  }

  @override
  Future<void> restoreSuggestion(int id) async {
    final Object? raw = await client.aiTaggingBridge.aiRestoreSuggestion(
      <String, Object?>{'id': id},
    );
    _requireVoidResponse(raw, 'aiTagging.aiRestoreSuggestion');
  }

  @override
  Future<void> rejectSuggestion(int id) async {
    final Object? raw = await client.aiTaggingBridge.aiRejectSuggestion(
      <String, Object?>{'id': id},
    );
    _requireVoidResponse(raw, 'aiTagging.aiRejectSuggestion');
  }

  @override
  Future<void> applyTags({
    required List<int> assetIds,
    required CategorizedTags tags,
  }) async {
    final Object? raw = await client.aiTaggingBridge.aiApplyTags(
      <String, Object?>{'assetIds': assetIds, 'tags': aiTagsToJson(tags)},
    );
    _requireVoidResponse(raw, 'aiTagging.aiApplyTags');
  }

  @override
  Future<void> confirmAll(int batchId) async {
    final Object? raw = await client.aiTaggingBridge.aiConfirmAll(
      <String, Object?>{'batchId': batchId},
    );
    _requireVoidResponse(raw, 'aiTagging.aiConfirmAll');
  }
}

/// Graceful fallback when the app is mounted with a non-concrete bridge fake
/// that cannot expose domain adapters. Every call fails with a parseable
/// [BridgeFailure] so the page renders an actionable error instead of crashing.
class UnavailableAiTaggingGateway implements AiTaggingGateway {
  const UnavailableAiTaggingGateway();

  Future<T> _fail<T>() async {
    throw const BridgeFailure(
      code: TeaErrorCodes.invalidResponse,
      message: 'AI 打标域桥接不可用：请通过 BridgeClientAdapter 或注入 AiTaggingGateway。',
    );
  }

  @override
  Future<List<AiConnection>> listConnections() => _fail<List<AiConnection>>();

  @override
  Future<AiUsageBindings> getUsageBindings() => _fail<AiUsageBindings>();

  @override
  Future<void> setUsageBinding(String usage, String? connectionId) =>
      _fail<void>();

  @override
  Future<List<TagFacet>> listAllTagFacets() => _fail<List<TagFacet>>();

  @override
  Future<void> setFacetActive(String key, bool active) => _fail<void>();

  @override
  Future<AiTaggingBatch> createBatch(
    List<int> assetIds, {
    String mode = 'auto',
  }) => _fail<AiTaggingBatch>();

  @override
  Future<TaggingPreparation> prepareBatch({
    required int batchId,
    int? limit,
  }) => _fail<TaggingPreparation>();

  @override
  Future<String> approvePlan({
    required String planRef,
    required String reviewRef,
  }) => _fail<String>();

  @override
  Future<TaggingOperation> submitTaggingPlan({
    required String planRef,
    required String idempotencyKey,
  }) => _fail<TaggingOperation>();

  @override
  Future<AiTaggingBatch> startTagging({
    required String operationId,
    required String stepId,
  }) => _fail<AiTaggingBatch>();

  @override
  Future<void> cancelBatch(int batchId) => _fail<void>();

  @override
  Future<List<AiTaggingBatch>> listBatches() => _fail<List<AiTaggingBatch>>();

  @override
  Future<List<AiSuggestion>> listSuggestions(int batchId) =>
      _fail<List<AiSuggestion>>();

  @override
  Future<List<AiSuggestionItem>> listSuggestionItems(int suggestionId) =>
      _fail<List<AiSuggestionItem>>();

  @override
  Future<void> decideSuggestionItem({
    required int itemId,
    required String decision,
    int? replacementTagId,
    String? replacementName,
    String? reason,
  }) => _fail<void>();

  @override
  Future<void> confirmSuggestion({
    required int id,
    required CategorizedTags tags,
    String? description,
  }) => _fail<void>();

  @override
  Future<void> restoreSuggestion(int id) => _fail<void>();

  @override
  Future<void> rejectSuggestion(int id) => _fail<void>();

  @override
  Future<void> applyTags({
    required List<int> assetIds,
    required CategorizedTags tags,
  }) => _fail<void>();

  @override
  Future<void> confirmAll(int batchId) => _fail<void>();
}
