import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_adapter.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_api.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

import 'import_models.dart';

/// Feature-level seam over the existing core bridge domain adapters.
///
/// Production resolves `BridgeClientAdapter` from Riverpod and calls only the
/// `import`, `conversations`, `plans_ops` and `settings` adapters. Tests
/// override [importGatewayProvider] with a zero-FFI fake gateway.
abstract interface class ImportGateway {
  Future<String> getLibraryRoot();

  Future<ImportScanResult> inspectImport(List<String> paths, String taskId);

  Future<ImportPlan> prepareImport({
    required String taskId,
    String? sourceRef,
    List<String> paths = const <String>[],
    String collection = '',
    String renamePattern = '',
    String? basePlanRef,
    List<String> excludedItemRefs = const <String>[],
  });

  Future<void> cancelPrepareImport(String taskId);

  Future<String> previewRename({
    required String template,
    required String collection,
    required String origStem,
    int seq = 1,
  });

  Future<ImportPlan> getImportPlan(String planRef);

  Future<Map<String, String>> getImportPlanPreviewPaths(String planRef);

  Future<ImportSubmissionResult> confirmImport(
    String planRef,
    String idempotencyKey,
  );

  Future<ImportResultView> getImportResult(String operationRef);

  Future<OperationSnapshot> getOperation(String operationRef);

  Future<OperationSnapshot> cancelOperation(String operationRef);

  Future<OperationSnapshot> resumeOperation(String operationRef);

  Future<DirectoryGrant?> pickDirectoryGrant({
    required String purpose,
    required bool remembered,
  });

  Future<List<DirectoryGrant>> listDirectoryGrants();

  Future<DirectoryGrant> reissueDirectoryGrant(String grantRef);

  Future<List<String>> pickFiles({String? title, List<String>? extensions});

  Future<List<ConversationSummary>> listConversations();

  Future<ConversationSummary> createConversation(String title);

  Future<ConversationView> getConversation(String conversationRef);

  Future<void> saveConversationDraft(
    String conversationRef,
    String kind,
    Map<String, Object?> payload,
  );

  Future<void> linkConversation(
    String conversationRef,
    String kind,
    String reference,
  );
}

/// Resolves the production gateway from the Riverpod bridge seam. Only
/// [BridgeClientAdapter] exposes the concrete domain adapters; tests override
/// this provider directly.
final Provider<ImportGateway> importGatewayProvider = Provider<ImportGateway>((
  Ref ref,
) {
  final BridgeClientApi api = ref.watch(bridgeClientProvider);
  if (api is BridgeClientAdapter) {
    return BridgeImportGateway(api.client);
  }
  return const UnavailableImportGateway();
});

class BridgeImportGateway implements ImportGateway {
  BridgeImportGateway(this.client);

  final BridgeClient client;

  Map<String, Object?> _requireMap(Object? raw, String method) {
    final Map<String, Object?>? map = importJsonMap(raw);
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

  @override
  Future<String> getLibraryRoot() async {
    final Map<String, Object?> settings = _requireMap(
      await client.settingsBridge.getSettings(),
      'settings.getSettings',
    );
    return importJsonString(settings['libraryRoot']);
  }

  @override
  Future<ImportScanResult> inspectImport(
    List<String> paths,
    String taskId,
  ) async {
    final Map<String, Object?> result = _requireMap(
      await client.importBridge.inspectImport(<String, Object?>{
        'paths': paths,
        'taskId': taskId,
      }),
      'import.inspectImport',
    );
    return ImportScanResult.fromJson(result);
  }

  @override
  Future<ImportPlan> prepareImport({
    required String taskId,
    String? sourceRef,
    List<String> paths = const <String>[],
    String collection = '',
    String renamePattern = '',
    String? basePlanRef,
    List<String> excludedItemRefs = const <String>[],
  }) async {
    final Map<String, Object?> request = <String, Object?>{
      'collection': collection,
      'renamePattern': renamePattern,
      if (sourceRef != null && sourceRef.isNotEmpty)
        'sourceRef': sourceRef
      else
        'paths': paths,
      if (basePlanRef != null && basePlanRef.isNotEmpty)
        'basePlanRef': basePlanRef,
      if (excludedItemRefs.isNotEmpty) 'excludedItemRefs': excludedItemRefs,
    };
    final Map<String, Object?> result = _requireMap(
      await client.importBridge.prepareImport(<String, Object?>{
        'taskId': taskId,
        'request': request,
      }),
      'import.prepareImport',
    );
    return ImportPlan.fromJson(result);
  }

  @override
  Future<void> cancelPrepareImport(String taskId) async {
    await client.importBridge.cancelPrepareImport(<String, Object?>{
      'taskId': taskId,
    });
  }

  @override
  Future<String> previewRename({
    required String template,
    required String collection,
    required String origStem,
    int seq = 1,
  }) async {
    final Object? raw = await client.importBridge.previewRename(
      <String, Object?>{
        'template': template,
        'collection': collection,
        'origStem': origStem,
        'seq': seq,
      },
    );
    if (raw is! String) {
      throw const BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: 'import.previewRename 返回了非字符串结果',
      );
    }
    return raw;
  }

  @override
  Future<ImportPlan> getImportPlan(String planRef) async {
    final Map<String, Object?> result = _requireMap(
      await client.importBridge.getImportPlan(<String, Object?>{
        'planRef': planRef,
      }),
      'import.getImportPlan',
    );
    return ImportPlan.fromJson(result);
  }

  @override
  Future<Map<String, String>> getImportPlanPreviewPaths(String planRef) async {
    final Map<String, Object?> result = _requireMap(
      await client.importBridge.getImportPlanPreviewPaths(<String, Object?>{
        'planRef': planRef,
      }),
      'import.getImportPlanPreviewPaths',
    );
    final Map<String, String> out = <String, String>{};
    result.forEach((String key, Object? value) {
      if (value is String) out[key] = value;
    });
    return out;
  }

  @override
  Future<ImportSubmissionResult> confirmImport(
    String planRef,
    String idempotencyKey,
  ) async {
    final Map<String, Object?> result = _requireMap(
      await client.importBridge.confirmImport(<String, Object?>{
        'planRef': planRef,
        'idempotencyKey': idempotencyKey,
      }),
      'import.confirmImport',
    );
    return ImportSubmissionResult.fromJson(result);
  }

  @override
  Future<ImportResultView> getImportResult(String operationRef) async {
    final Map<String, Object?> result = _requireMap(
      await client.importBridge.getImportResult(<String, Object?>{
        'operationRef': operationRef,
      }),
      'import.getImportResult',
    );
    return ImportResultView.fromJson(result);
  }

  @override
  Future<OperationSnapshot> getOperation(String operationRef) async {
    final Map<String, Object?> result = _requireMap(
      await client.plansOpsBridge.getOperation(<String, Object?>{
        'operationRef': operationRef,
      }),
      'plansOps.getOperation',
    );
    return OperationSnapshot.fromJson(result);
  }

  @override
  Future<OperationSnapshot> cancelOperation(String operationRef) async {
    final Map<String, Object?> result = _requireMap(
      await client.plansOpsBridge.cancelOperation(<String, Object?>{
        'operationRef': operationRef,
      }),
      'plansOps.cancelOperation',
    );
    return OperationSnapshot.fromJson(result);
  }

  @override
  Future<OperationSnapshot> resumeOperation(String operationRef) async {
    final Map<String, Object?> result = _requireMap(
      await client.plansOpsBridge.resumeOperation(<String, Object?>{
        'operationRef': operationRef,
      }),
      'plansOps.resumeOperation',
    );
    return OperationSnapshot.fromJson(result);
  }

  @override
  Future<DirectoryGrant?> pickDirectoryGrant({
    required String purpose,
    required bool remembered,
  }) async {
    final Object? raw = await client.importBridge.pickDirectoryGrant(
      <String, Object?>{'purpose': purpose, 'remembered': remembered},
    );
    if (raw == null) return null;
    return DirectoryGrant.fromJson(
      _requireMap(raw, 'import.pickDirectoryGrant'),
    );
  }

  @override
  Future<List<DirectoryGrant>> listDirectoryGrants() async {
    final Object? raw = await client.importBridge.listDirectoryGrants();
    return _requireMapList(
      raw,
      'import.listDirectoryGrants',
    ).map(DirectoryGrant.fromJson).toList(growable: false);
  }

  @override
  Future<DirectoryGrant> reissueDirectoryGrant(String grantRef) async {
    final Map<String, Object?> result = _requireMap(
      await client.importBridge.reissueDirectoryGrant(<String, Object?>{
        'grantRef': grantRef,
      }),
      'import.reissueDirectoryGrant',
    );
    return DirectoryGrant.fromJson(result);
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
    if (raw is! List) {
      throw const BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: 'import.pickFiles 返回了非数组结果',
      );
    }
    final List<String> paths = <String>[];
    for (final Object? entry in raw) {
      if (entry is String) paths.add(entry);
    }
    return paths;
  }

  @override
  Future<List<ConversationSummary>> listConversations() async {
    final Object? raw = await client.conversationsBridge.listConversations(
      <String, Object?>{'includeArchived': false},
    );
    return _requireMapList(
      raw,
      'conversations.listConversations',
    ).map(ConversationSummary.fromJson).toList(growable: false);
  }

  @override
  Future<ConversationSummary> createConversation(String title) async {
    final Map<String, Object?> result = _requireMap(
      await client.conversationsBridge.createConversation(<String, Object?>{
        'title': title,
      }),
      'conversations.createConversation',
    );
    return ConversationSummary.fromJson(result);
  }

  @override
  Future<ConversationView> getConversation(String conversationRef) async {
    final Map<String, Object?> result = _requireMap(
      await client.conversationsBridge.getConversation(<String, Object?>{
        'conversationRef': conversationRef,
      }),
      'conversations.getConversation',
    );
    return ConversationView.fromJson(result);
  }

  @override
  Future<void> saveConversationDraft(
    String conversationRef,
    String kind,
    Map<String, Object?> payload,
  ) async {
    await client.conversationsBridge.saveConversationDraft(<String, Object?>{
      'conversationRef': conversationRef,
      'kind': kind,
      'payload': payload,
    });
  }

  @override
  Future<void> linkConversation(
    String conversationRef,
    String kind,
    String reference,
  ) async {
    await client.conversationsBridge.linkConversation(<String, Object?>{
      'conversationRef': conversationRef,
      'kind': kind,
      'reference': reference,
    });
  }
}

/// Graceful fallback when the app is mounted with a non-concrete bridge fake
/// that cannot expose domain adapters. The page renders an actionable error
/// instead of crashing during build.
class UnavailableImportGateway implements ImportGateway {
  const UnavailableImportGateway();

  Future<T> _fail<T>() async {
    throw const BridgeFailure(
      code: TeaErrorCodes.invalidResponse,
      message: '入库域桥接不可用：请通过 BridgeClientAdapter 或注入 ImportGateway。',
    );
  }

  @override
  Future<String> getLibraryRoot() => _fail<String>();

  @override
  Future<ImportScanResult> inspectImport(List<String> paths, String taskId) =>
      _fail<ImportScanResult>();

  @override
  Future<ImportPlan> prepareImport({
    required String taskId,
    String? sourceRef,
    List<String> paths = const <String>[],
    String collection = '',
    String renamePattern = '',
    String? basePlanRef,
    List<String> excludedItemRefs = const <String>[],
  }) => _fail<ImportPlan>();

  @override
  Future<void> cancelPrepareImport(String taskId) => _fail<void>();

  @override
  Future<String> previewRename({
    required String template,
    required String collection,
    required String origStem,
    int seq = 1,
  }) => _fail<String>();

  @override
  Future<ImportPlan> getImportPlan(String planRef) => _fail<ImportPlan>();

  @override
  Future<Map<String, String>> getImportPlanPreviewPaths(String planRef) =>
      _fail<Map<String, String>>();

  @override
  Future<ImportSubmissionResult> confirmImport(
    String planRef,
    String idempotencyKey,
  ) => _fail<ImportSubmissionResult>();

  @override
  Future<ImportResultView> getImportResult(String operationRef) =>
      _fail<ImportResultView>();

  @override
  Future<OperationSnapshot> getOperation(String operationRef) =>
      _fail<OperationSnapshot>();

  @override
  Future<OperationSnapshot> cancelOperation(String operationRef) =>
      _fail<OperationSnapshot>();

  @override
  Future<OperationSnapshot> resumeOperation(String operationRef) =>
      _fail<OperationSnapshot>();

  @override
  Future<DirectoryGrant?> pickDirectoryGrant({
    required String purpose,
    required bool remembered,
  }) => _fail<DirectoryGrant?>();

  @override
  Future<List<DirectoryGrant>> listDirectoryGrants() =>
      _fail<List<DirectoryGrant>>();

  @override
  Future<DirectoryGrant> reissueDirectoryGrant(String grantRef) =>
      _fail<DirectoryGrant>();

  @override
  Future<List<String>> pickFiles({String? title, List<String>? extensions}) =>
      _fail<List<String>>();

  @override
  Future<List<ConversationSummary>> listConversations() =>
      _fail<List<ConversationSummary>>();

  @override
  Future<ConversationSummary> createConversation(String title) =>
      _fail<ConversationSummary>();

  @override
  Future<ConversationView> getConversation(String conversationRef) =>
      _fail<ConversationView>();

  @override
  Future<void> saveConversationDraft(
    String conversationRef,
    String kind,
    Map<String, Object?> payload,
  ) => _fail<void>();

  @override
  Future<void> linkConversation(
    String conversationRef,
    String kind,
    String reference,
  ) => _fail<void>();
}
