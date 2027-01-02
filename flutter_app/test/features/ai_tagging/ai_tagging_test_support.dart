import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart';
import 'package:teacell_ai_media_manager/features/ai_tagging/ai_tagging_gateway.dart';
import 'package:teacell_ai_media_manager/features/ai_tagging/ai_tagging_models.dart';
import 'package:teacell_ai_media_manager/features/ai_tagging/ai_tagging_notifier.dart';

import '../../helpers/fake_bridge_client.dart';

class GatewayCall {
  const GatewayCall(this.method, [this.args = const <String, Object?>{}]);

  final String method;
  final Map<String, Object?> args;

  @override
  String toString() => '$method($args)';
}

/// Recording, error-injectable in-memory [AiTaggingGateway].
///
/// Mutating methods update the in-memory model the same way the core backend
/// would (status flips, preserved AI payloads), while every failure branch is
/// driven by injecting an error for a method name via [failOn].
class FakeAiTaggingGateway implements AiTaggingGateway {
  final List<GatewayCall> calls = <GatewayCall>[];
  final Map<String, Object> errors = <String, Object>{};

  List<AiConnection> connections = <AiConnection>[];
  AiUsageBindings bindings = const AiUsageBindings();
  List<TagFacet> facets = <TagFacet>[];
  List<AiTaggingBatch> batches = <AiTaggingBatch>[];
  final Map<int, List<AiSuggestion>> suggestionsByBatch =
      <int, List<AiSuggestion>>{};
  final Map<int, List<AiSuggestionItem>> itemsBySuggestion =
      <int, List<AiSuggestionItem>>{};

  /// When set, `prepareBatch` returns this instead of the default approval
  /// preview.
  TaggingPreparation? prepareResult;

  /// `approvePlan` returns this review status (default `approved`).
  String approveStatus = 'approved';

  /// When set, `submitTaggingPlan` returns this operation.
  TaggingOperation? submitOperation;

  /// When set, `startTagging` waits on this completer (progress/cancel tests).
  Completer<AiTaggingBatch>? startCompleter;

  /// Overrides the default final batch returned by `startTagging`.
  AiTaggingBatch? startResult;

  int? lastPrepareBatchId;
  int? lastPrepareLimit;

  /// Number of eligible pending suggestions committed before `confirmAll`
  /// fails when [failOn] is configured for `confirmAll` (simulates a backend
  /// cross-page partial commit).
  int confirmAllPartialCommitCount = 0;

  void failOn(String method, Object error) {
    errors[method] = error;
  }

  void clearFailure(String method) {
    errors.remove(method);
  }

  void _record(String method, [Map<String, Object?> args = const {}]) {
    calls.add(GatewayCall(method, Map<String, Object?>.unmodifiable(args)));
  }

  void _maybeThrow(String method) {
    final Object? error = errors[method];
    if (error != null) throw error;
  }

  int count(String method) =>
      calls.where((GatewayCall call) => call.method == method).length;

  List<GatewayCall> callsOf(String method) => calls
      .where((GatewayCall call) => call.method == method)
      .toList(growable: false);

  List<String> get methodSequence =>
      calls.map((GatewayCall call) => call.method).toList(growable: false);

  @override
  Future<List<AiConnection>> listConnections() async {
    _record('listConnections');
    _maybeThrow('listConnections');
    return List<AiConnection>.of(connections);
  }

  @override
  Future<AiUsageBindings> getUsageBindings() async {
    _record('getUsageBindings');
    _maybeThrow('getUsageBindings');
    return bindings;
  }

  @override
  Future<void> setUsageBinding(String usage, String? connectionId) async {
    _record('setUsageBinding', <String, Object?>{
      'usage': usage,
      'connectionId': connectionId,
    });
    _maybeThrow('setUsageBinding');
    if (usage == 'tagging') {
      bindings = bindings.copyWith(tagging: connectionId);
    }
  }

  @override
  Future<List<TagFacet>> listAllTagFacets() async {
    _record('listAllTagFacets');
    _maybeThrow('listAllTagFacets');
    return List<TagFacet>.of(facets);
  }

  @override
  Future<void> setFacetActive(String key, bool active) async {
    _record('setFacetActive', <String, Object?>{'key': key, 'active': active});
    _maybeThrow('setFacetActive');
    facets = <TagFacet>[
      for (final TagFacet facet in facets)
        if (facet.key == key)
          facet.copyWith(status: active ? 'active' : 'inactive')
        else
          facet,
    ];
  }

  @override
  Future<AiTaggingBatch> createBatch(
    List<int> assetIds, {
    String mode = 'auto',
  }) async {
    _record('createBatch', <String, Object?>{
      'assetIds': List<int>.of(assetIds),
      'mode': mode,
    });
    _maybeThrow('createBatch');
    int nextId = 1;
    for (final AiTaggingBatch batch in batches) {
      if (batch.id >= nextId) nextId = batch.id + 1;
    }
    final AiTaggingBatch created = AiTaggingBatch(
      id: nextId,
      status: 'pending',
      mode: mode,
      total: assetIds.length,
      processed: 0,
      confirmed: 0,
    );
    batches = <AiTaggingBatch>[created, ...batches];
    suggestionsByBatch[nextId] = <AiSuggestion>[];
    return created;
  }

  @override
  Future<TaggingPreparation> prepareBatch({
    required int batchId,
    int? limit,
  }) async {
    _record('prepareBatch', <String, Object?>{
      'batchId': batchId,
      if (limit != null) 'limit': limit,
    });
    _maybeThrow('prepareBatch');
    lastPrepareBatchId = batchId;
    lastPrepareLimit = limit;
    final TaggingPreparation? override = prepareResult;
    if (override != null) return override;
    final int itemCount = limit ?? 5;
    return TaggingPreparation(
      requiresApproval: true,
      summary: '将调用打标模型处理前 $itemCount 张素材（只生成建议，不自动写入）。',
      preview: PlanPreview(
        planId: 'plan-$batchId',
        reviewRef: 'review-$batchId',
        itemCount: itemCount,
        summary: '计划摘要：前 $itemCount 张',
        reviewStatus: 'pending',
      ),
    );
  }

  @override
  Future<String> approvePlan({
    required String planRef,
    required String reviewRef,
  }) async {
    _record('approvePlan', <String, Object?>{
      'planRef': planRef,
      'reviewRef': reviewRef,
    });
    _maybeThrow('approvePlan');
    return approveStatus;
  }

  @override
  Future<TaggingOperation> submitTaggingPlan({
    required String planRef,
    required String idempotencyKey,
  }) async {
    _record('submitTaggingPlan', <String, Object?>{
      'planRef': planRef,
      'idempotencyKey': idempotencyKey,
    });
    _maybeThrow('submitTaggingPlan');
    final TaggingOperation? override = submitOperation;
    if (override != null) return override;
    return TaggingOperation(
      operationId: 'op-1',
      stepId: 'step-1',
      batchId: lastPrepareBatchId ?? 1,
    );
  }

  @override
  Future<AiTaggingBatch> startTagging({
    required String operationId,
    required String stepId,
  }) async {
    _record('startTagging', <String, Object?>{
      'operationId': operationId,
      'stepId': stepId,
    });
    _maybeThrow('startTagging');
    final Completer<AiTaggingBatch>? completer = startCompleter;
    if (completer != null) {
      final AiTaggingBatch result = await completer.future;
      _replaceBatch(result);
      return result;
    }
    final AiTaggingBatch? override = startResult;
    if (override != null) {
      _replaceBatch(override);
      return override;
    }
    final int batchId = submitOperation?.batchId ?? lastPrepareBatchId ?? 1;
    final AiTaggingBatch current = _batchById(batchId) ??
        AiTaggingBatch(
          id: batchId,
          status: 'pending',
          mode: 'auto',
          total: 10,
          processed: 0,
          confirmed: 0,
        );
    final AiTaggingBatch finished = current.copyWith(
      status: 'done',
      processed: current.total,
    );
    _replaceBatch(finished);
    return finished;
  }

  AiTaggingBatch? _batchById(int id) {
    for (final AiTaggingBatch batch in batches) {
      if (batch.id == id) return batch;
    }
    return null;
  }

  void _replaceBatch(AiTaggingBatch value) {
    bool found = false;
    final List<AiTaggingBatch> out = <AiTaggingBatch>[];
    for (final AiTaggingBatch batch in batches) {
      if (batch.id == value.id) {
        out.add(value);
        found = true;
      } else {
        out.add(batch);
      }
    }
    if (!found) out.insert(0, value);
    batches = out;
  }

  @override
  Future<void> cancelBatch(int batchId) async {
    _record('cancelBatch', <String, Object?>{'batchId': batchId});
    _maybeThrow('cancelBatch');
    final AiTaggingBatch? batch = _batchById(batchId);
    if (batch != null) {
      _replaceBatch(batch.copyWith(status: 'cancelled'));
    }
  }

  @override
  Future<List<AiTaggingBatch>> listBatches() async {
    _record('listBatches');
    _maybeThrow('listBatches');
    return List<AiTaggingBatch>.of(batches);
  }

  @override
  Future<List<AiSuggestion>> listSuggestions(int batchId) async {
    _record('listSuggestions', <String, Object?>{'batchId': batchId});
    _maybeThrow('listSuggestions');
    return List<AiSuggestion>.of(
      suggestionsByBatch[batchId] ?? const <AiSuggestion>[],
    );
  }

  @override
  Future<List<AiSuggestionItem>> listSuggestionItems(int suggestionId) async {
    _record('listSuggestionItems', <String, Object?>{
      'suggestionId': suggestionId,
    });
    _maybeThrow('listSuggestionItems');
    return List<AiSuggestionItem>.of(
      itemsBySuggestion[suggestionId] ?? const <AiSuggestionItem>[],
    );
  }

  @override
  Future<void> decideSuggestionItem({
    required int itemId,
    required String decision,
    int? replacementTagId,
    String? replacementName,
    String? reason,
  }) async {
    _record('decideSuggestionItem', <String, Object?>{
      'itemId': itemId,
      'decision': decision,
      if (replacementTagId != null) 'replacementTagId': replacementTagId,
      if (replacementName != null) 'replacementName': replacementName,
      if (reason != null) 'reason': reason,
    });
    _maybeThrow('decideSuggestionItem');
    final Map<int, List<AiSuggestionItem>> next =
        <int, List<AiSuggestionItem>>{};
    itemsBySuggestion.forEach((int suggestionId, List<AiSuggestionItem> items) {
      next[suggestionId] = <AiSuggestionItem>[
        for (final AiSuggestionItem item in items)
          if (item.id == itemId)
            item.copyWith(
              decision: decision,
              decisionReason:
                  reason ?? (decision == 'rejected' ? '用户拒绝' : null),
            )
          else
            item,
      ];
    });
    itemsBySuggestion
      ..clear()
      ..addAll(next);
  }

  AiSuggestion? _locateSuggestion(int id) {
    for (final MapEntry<int, List<AiSuggestion>> entry
        in suggestionsByBatch.entries) {
      for (final AiSuggestion suggestion in entry.value) {
        if (suggestion.id == id) return suggestion;
      }
    }
    return null;
  }

  void _replaceSuggestion(AiSuggestion next) {
    for (final MapEntry<int, List<AiSuggestion>> entry
        in suggestionsByBatch.entries) {
      suggestionsByBatch[entry.key] = <AiSuggestion>[
        for (final AiSuggestion suggestion in entry.value)
          if (suggestion.id == next.id) next else suggestion,
      ];
    }
  }

  @override
  Future<void> confirmSuggestion({
    required int id,
    required CategorizedTags tags,
    String? description,
  }) async {
    _record('confirmSuggestion', <String, Object?>{
      'id': id,
      'tags': aiTagsToJson(tags),
      'description': description,
    });
    _maybeThrow('confirmSuggestion');
    final AiSuggestion? current = _locateSuggestion(id);
    if (current == null) return;
    final String status = aiTagsEqual(current.suggestedTags, tags)
        ? 'confirmed'
        : 'modified';
    _replaceSuggestion(
      current.copyWith(
        status: status,
        confirmedTags: tags,
        confirmedDescription: description,
        clearLastError: true,
      ),
    );
    _bumpConfirmed(current.batchId);
  }

  void _bumpConfirmed(int batchId) {
    final AiTaggingBatch? batch = _batchById(batchId);
    if (batch == null) return;
    final int next = batch.confirmed + 1;
    _replaceBatch(
      batch.copyWith(
        confirmed: batch.total > 0 && next > batch.total ? batch.total : next,
      ),
    );
  }

  @override
  Future<void> restoreSuggestion(int id) async {
    _record('restoreSuggestion', <String, Object?>{'id': id});
    _maybeThrow('restoreSuggestion');
    final AiSuggestion? current = _locateSuggestion(id);
    if (current == null) return;
    _replaceSuggestion(
      current.copyWith(status: 'pending', clearLastError: true),
    );
  }

  @override
  Future<void> rejectSuggestion(int id) async {
    _record('rejectSuggestion', <String, Object?>{'id': id});
    _maybeThrow('rejectSuggestion');
    final AiSuggestion? current = _locateSuggestion(id);
    if (current == null) return;
    _replaceSuggestion(current.copyWith(status: 'rejected'));
  }

  @override
  Future<void> applyTags({
    required List<int> assetIds,
    required CategorizedTags tags,
  }) async {
    _record('applyTags', <String, Object?>{
      'assetIds': List<int>.of(assetIds),
      'tags': aiTagsToJson(tags),
    });
    _maybeThrow('applyTags');
  }

  @override
  Future<void> confirmAll(int batchId) async {
    _record('confirmAll', <String, Object?>{'batchId': batchId});
    final Object? failure = errors['confirmAll'];
    final int budget = failure == null
        ? 1 << 30
        : (confirmAllPartialCommitCount <= 0
              ? 0
              : confirmAllPartialCommitCount);
    final List<AiSuggestion> current =
        suggestionsByBatch[batchId] ?? const <AiSuggestion>[];
    final List<AiSuggestion> next = <AiSuggestion>[];
    int bumped = 0;
    int committed = 0;
    for (final AiSuggestion item in current) {
      if (item.isPending && item.hasSuggestion && committed < budget) {
        committed += 1;
        bumped += 1;
        next.add(
          item.copyWith(
            status: 'confirmed',
            confirmedTags: item.suggestedTags,
            confirmedDescription: item.suggestedDescription.trim().isEmpty
                ? null
                : item.suggestedDescription.trim(),
          ),
        );
      } else {
        next.add(item);
      }
    }
    suggestionsByBatch[batchId] = next;
    for (int i = 0; i < bumped; i++) {
      _bumpConfirmed(batchId);
    }
    if (failure != null) throw failure;
  }
}

// ---- Builders -------------------------------------------------------------

AiConnection sampleConnection({
  String id = 'conn-1',
  String name = '打标服务 A',
  String deployment = 'cloud',
  String credentialStatus = 'configured',
  String? credentialMessage,
  bool enabled = true,
  String model = 'gpt-4o-mini',
}) {
  return AiConnection(
    id: id,
    name: name,
    deployment: deployment,
    protocol: 'openai_chat',
    baseUrl: 'https://api.example.com',
    model: model,
    hasKey: deployment == 'cloud' && credentialStatus == 'configured',
    credentialStatus: credentialStatus,
    credentialMessage: credentialMessage,
    enabled: enabled,
  );
}

TagFacet sampleFacet({
  required String key,
  required String displayName,
  String status = 'active',
  bool aiAssignable = true,
  String facetKind = 'tag',
  int sortOrder = 0,
  String description = '',
  String selectionMode = 'multi',
  String appliesTo = 'both',
}) {
  return TagFacet(
    key: key,
    displayName: displayName,
    description: description,
    selectionMode: selectionMode,
    sortOrder: sortOrder,
    status: status,
    appliesTo: appliesTo,
    cfgAiAssignable: aiAssignable,
    facetKind: facetKind,
  );
}

AiTaggingBatch sampleBatch({
  int id = 1,
  String status = 'pending',
  String mode = 'auto',
  int total = 10,
  int processed = 0,
  int confirmed = 0,
}) {
  return AiTaggingBatch(
    id: id,
    status: status,
    mode: mode,
    total: total,
    processed: processed,
    confirmed: confirmed,
  );
}

AiSuggestion sampleSuggestion({
  required int id,
  int batchId = 1,
  int? assetId,
  String assetPath = 'F:/library/tea_1.jpg',
  String? mimeType = 'image/jpeg',
  CategorizedTags suggestedTags = const <String, List<String>>{
    '氛围': <String>['温暖', '安静'],
  },
  String status = 'pending',
  CategorizedTags confirmedTags = const <String, List<String>>{},
  String? lastError,
  String suggestedDescription = '窗边的茶席，柔光。',
  String? confirmedDescription,
  String currentDescription = '',
}) {
  return AiSuggestion(
    id: id,
    batchId: batchId,
    assetId: assetId ?? (100 + id),
    assetPath: assetPath,
    mimeType: mimeType,
    suggestedTags: suggestedTags,
    status: status,
    confirmedTags: confirmedTags,
    lastError: lastError,
    suggestedDescription: suggestedDescription,
    confirmedDescription: confirmedDescription,
    currentDescription: currentDescription,
  );
}

AiSuggestionItem sampleItem({
  required int id,
  int suggestionId = 1,
  String facetKey = '氛围',
  String rawName = '温暖',
  String? normalizedName,
  String decision = 'pending',
  String itemKind = 'tag',
  double? confidence = 0.92,
}) {
  return AiSuggestionItem(
    id: id,
    suggestionId: suggestionId,
    facetKey: facetKey,
    rawName: rawName,
    normalizedName: normalizedName ?? rawName,
    decision: decision,
    itemKind: itemKind,
    confidence: confidence,
  );
}

/// Pending #1 carries tags + description; pending #2 has no AI output (not
/// eligible for confirm-all); #3 is rejected with its payload intact.
List<AiSuggestion> sampleReviewSuggestions() {
  return <AiSuggestion>[
    sampleSuggestion(
      id: 1,
      assetPath: 'F:/library/tea_1.jpg',
      suggestedTags: const <String, List<String>>{
        '氛围': <String>['温暖', '安静'],
      },
      suggestedDescription: '窗边的茶席，柔光。',
    ),
    sampleSuggestion(
      id: 2,
      assetPath: 'F:/library/tea_2.jpg',
      suggestedTags: const <String, List<String>>{},
      suggestedDescription: '',
    ),
    sampleSuggestion(
      id: 3,
      assetPath: 'F:/library/tea_3.mp4',
      mimeType: 'video/mp4',
      suggestedTags: const <String, List<String>>{
        '主题': <String>['茶会'],
      },
      suggestedDescription: '多人茶会场景。',
      status: 'rejected',
      lastError: '上次 AI 调用失败',
    ),
  ];
}

/// Fully wired fake gateway with one ready cloud connection, two active facets,
/// one pending batch #1 and no suggestions.
FakeAiTaggingGateway sampleGateway() {
  final FakeAiTaggingGateway gateway = FakeAiTaggingGateway();
  gateway.connections = <AiConnection>[sampleConnection()];
  gateway.bindings = const AiUsageBindings(tagging: 'conn-1');
  gateway.facets = <TagFacet>[
    sampleFacet(key: 'mood', displayName: '氛围', sortOrder: 1),
    sampleFacet(key: 'topic', displayName: '主题', sortOrder: 2),
  ];
  gateway.batches = <AiTaggingBatch>[sampleBatch(id: 1)];
  gateway.suggestionsByBatch[1] = <AiSuggestion>[];
  return gateway;
}

/// Builds a [ProviderContainer] with fake bridge/event bus and the given
/// gateway; auto-disposes on test teardown.
ProviderContainer createAiTaggingContainer(
  FakeAiTaggingGateway gateway, {
  FakeBridgeClient? bridge,
  EventBusConfig? busConfig,
  List<Override> extra = const <Override>[],
}) {
  final FakeBridgeClient fake = bridge ?? FakeBridgeClient();
  final ProviderContainer container = ProviderContainer(
    retry: (_, _) => null,
    overrides: <Override>[
      bridgeClientProvider.overrideWithValue(fake),
      aiTaggingGatewayProvider.overrideWithValue(gateway),
      if (busConfig != null)
        eventBusConfigProvider.overrideWithValue(busConfig),
      ...extra,
    ],
  );
  addTearDown(fake.disposeEventStreams);
  addTearDown(container.dispose);
  return container;
}

/// Initializes the shared notifier and returns it for direct assertions.
Future<AiTaggingNotifier> initializedNotifier(
  ProviderContainer container,
) async {
  container.listen(aiTaggingProvider, (_, _) {});
  final AiTaggingNotifier notifier = container.read(
    aiTaggingProvider.notifier,
  );
  await notifier.initialize();
  return notifier;
}
