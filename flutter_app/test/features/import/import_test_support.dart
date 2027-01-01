import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:desktop_drop/src/native_transport.dart';
import 'package:cross_file_io/cross_file_io.dart' show CrossFileIO;
import 'package:flutter/services.dart' show MethodCall;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/contracts/import_workbench_contract.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs_provider.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/features/import/import_gateway.dart';
import 'package:teacell_ai_media_manager/features/import/import_models.dart';
import 'package:teacell_ai_media_manager/features/import/import_page.dart';
import 'package:teacell_ai_media_manager/features/import/import_workbench_notifier.dart';

import '../../helpers/fake_bridge_client.dart';
import '../../helpers/pump_tea_app.dart';

const List<String> _videoExtensions = <String>[
  'mp4',
  'mov',
  'avi',
  'mkv',
  'webm',
  'm4v',
  'mts',
  'm2ts',
];

class PrepareCall {
  const PrepareCall({
    required this.taskId,
    required this.sourceRef,
    required this.paths,
    required this.collection,
    required this.renamePattern,
    required this.basePlanRef,
    required this.excludedItemRefs,
  });

  final String taskId;
  final String? sourceRef;
  final List<String> paths;
  final String collection;
  final String renamePattern;
  final String? basePlanRef;
  final List<String> excludedItemRefs;
}

class ConfirmCall {
  const ConfirmCall(this.planRef, this.idempotencyKey);

  final String planRef;
  final String idempotencyKey;
}

class DraftCall {
  const DraftCall(this.conversationRef, this.kind, this.payload);

  final String conversationRef;
  final String kind;
  final Map<String, Object?> payload;
}

class LinkCall {
  const LinkCall(this.conversationRef, this.kind, this.reference);

  final String conversationRef;
  final String kind;
  final String reference;
}

/// Deterministic zero-FFI [ImportGateway] that mirrors the Rust bridge shapes
/// while recording every call and returning controllable snapshots.
class FakeImportGateway implements ImportGateway {
  FakeImportGateway({
    this.libraryRoot = r'C:\TeaCell\Library',
    this.confirmOperationState = 'succeeded',
  });

  String libraryRoot;
  String confirmOperationState;
  Object? libraryRootError;
  Object? inspectError;
  Object? prepareError;
  Object? confirmError;
  Object? getOperationError;
  Object? cancelOperationError;
  Object? resumeOperationError;
  Object? getImportResultError;
  Object? getImportPlanError;
  Object? pickDirectoryError;
  Object? listDirectoryGrantsError;
  Object? reissueDirectoryGrantError;
  Object? pickFilesError;
  Object? listConversationsError;
  Object? createConversationError;
  Object? getConversationError;
  Object? saveDraftError;
  Object? linkError;
  Object? previewRenameError;

  Completer<void>? prepareBlocker;
  Completer<void>? confirmBlocker;
  Completer<void>? inspectBlocker;

  ImportScanResult Function(List<String> paths, String taskId)? scanBuilder;
  ImportPlan Function(PrepareCall call)? planBuilder;
  ImportResultView Function(String operationId, ImportPlan plan)? resultBuilder;
  String Function(String template, String collection, String origStem, int seq)?
  previewRenameHandler;
  Object? Function(String planRef, String idempotencyKey)?
  confirmHandlerBeforeSuccess;

  final Set<String> unsupportedPaths = <String>{};
  final Set<String> limitedPaths = <String>{};
  final Map<String, String> previewMessages = <String, String>{};
  final Map<String, int> sizes = <String, int>{};
  final Map<String, List<String>> sourceRefPaths = <String, List<String>>{};
  final Set<String> missingPlanRefs = <String>{};

  final List<PrepareCall> prepareCalls = <PrepareCall>[];
  final List<String> inspectCalls = <String>[];
  final List<String> inspectTaskIds = <String>[];
  final List<ConfirmCall> confirmCalls = <ConfirmCall>[];
  final List<String> cancelPrepareCalls = <String>[];
  final List<String> cancelOperationCalls = <String>[];
  final List<String> resumeOperationCalls = <String>[];
  final List<String> getImportPlanCalls = <String>[];
  final List<String> getOperationCalls = <String>[];
  final List<String> getImportResultCalls = <String>[];
  final List<({String purpose, bool remembered})> pickDirectoryCalls =
      <({String purpose, bool remembered})>[];
  final List<String> reissueDirectoryGrantCalls = <String>[];
  final List<String> pickFilesCalls = <String>[];
  final List<({String title, List<String>? extensions})> pickFilesArgs =
      <({String title, List<String>? extensions})>[];
  final List<DraftCall> draftCalls = <DraftCall>[];
  final List<LinkCall> linkCalls = <LinkCall>[];
  final List<Map<String, Object?>> previewRenameCalls =
      <Map<String, Object?>>[];

  final List<ConversationSummary> conversations = <ConversationSummary>[];
  final Map<String, Map<String, Map<String, Object?>>> savedDrafts =
      <String, Map<String, Map<String, Object?>>>{};
  final Map<String, ImportPlan> plans = <String, ImportPlan>{};
  final Map<String, Map<String, String>> planPreviewPaths =
      <String, Map<String, String>>{};
  final Map<String, OperationSnapshot> operations =
      <String, OperationSnapshot>{};
  final Map<String, ImportResultView> operationResults =
      <String, ImportResultView>{};
  final Map<String, String> _itemPaths = <String, String>{};
  final Map<String, OperationSnapshot> _submittedByKey =
      <String, OperationSnapshot>{};

  List<DirectoryGrant> directoryGrants = <DirectoryGrant>[];
  DirectoryGrant? pickDirectoryResult;
  List<String> pickedFiles = <String>[];

  int _planCounter = 0;
  int _itemCounter = 0;
  int _operationCounter = 0;
  int _conversationCounter = 0;

  void seedConversation(
    String conversationRef, {
    String title = '手动入库工作台',
    Map<String, Map<String, Object?>>? drafts,
  }) {
    if (!conversations.any(
      (ConversationSummary item) => item.conversationRef == conversationRef,
    )) {
      conversations.add(
        ConversationSummary(conversationRef: conversationRef, title: title),
      );
    }
    if (drafts != null) {
      savedDrafts[conversationRef] = <String, Map<String, Object?>>{
        for (final MapEntry<String, Map<String, Object?>> entry
            in drafts.entries)
          entry.key: _decode(entry.value),
      };
    }
  }

  void seedOperation(OperationSnapshot operation, {ImportResultView? result}) {
    operations[operation.operationId] = operation;
    if (result != null) operationResults[operation.operationId] = result;
  }

  void seedPlan(ImportPlan plan, {Map<String, String>? paths}) {
    plans[plan.planRef] = plan;
    planPreviewPaths[plan.planRef] = paths ?? <String, String>{};
  }

  Map<String, Object?>? savedDraft(String conversationRef, String kind) =>
      savedDrafts[conversationRef]?[kind];

  Map<String, Object?> _decode(Map<String, Object?> payload) {
    final Object? decoded = jsonDecode(jsonEncode(payload));
    return importJsonMap(decoded)!;
  }

  List<String> _pathsForPrepare(PrepareCall call) {
    final String? sourceRef = call.sourceRef;
    if (sourceRef != null && sourceRef.isNotEmpty) {
      return sourceRefPaths[sourceRef] ??
          <String>['/source/$sourceRef-1.jpg', '/source/$sourceRef-2.png'];
    }
    return call.paths;
  }

  List<ImportPlanItem> _buildItems(
    List<String> paths, {
    required String collection,
    required String pattern,
  }) {
    final List<ImportPlanItem> items = <ImportPlanItem>[];
    final Map<String, int> renderedCount = <String, int>{};
    int index = 0;
    for (final String rawPath in paths) {
      final String normalized = rawPath.endsWith('/') || rawPath.endsWith(r'\')
          ? rawPath.substring(0, rawPath.length - 1)
          : rawPath;
      final String displayName = importBasename(normalized);
      final String extension = importExtension(displayName).toLowerCase();
      final String kind = _videoExtensions.contains(extension)
          ? 'video'
          : 'image';
      final String itemRef = 'item-${++_itemCounter}';
      _itemPaths[itemRef] = rawPath;
      String previewStatus = 'ready';
      String? previewMessage;
      if (unsupportedPaths.contains(rawPath)) {
        previewStatus = 'unsupported';
        previewMessage = previewMessages[rawPath] ?? '无法生成缩略图';
      } else if (limitedPaths.contains(rawPath)) {
        previewStatus = 'limited';
      }
      String renamePreview = '';
      if (pattern.trim().isNotEmpty) {
        final String stem = importStem(displayName);
        String rendered = pattern
            .replaceAll('{分库}', collection)
            .replaceAll('{原名}', stem)
            .replaceAll('{日期}', '20260101');
        rendered = rendered.replaceAllMapped(RegExp(r'\{序号(?::(\d+))?\}'), (
          Match match,
        ) {
          final int width = int.tryParse(match.group(1) ?? '') ?? 3;
          return '${index + 1}'.padLeft(width, '0');
        });
        final int count = (renderedCount[rendered] ?? 0) + 1;
        renderedCount[rendered] = count;
        renamePreview = count == 1 ? rendered : '$rendered(${count - 1})';
      }
      index += 1;
      items.add(
        ImportPlanItem(
          itemRef: itemRef,
          displayName: displayName,
          kind: kind,
          size: sizes[rawPath] ?? 2048,
          modifiedAt: 0,
          previewStatus: previewStatus,
          previewMessage: previewMessage,
          renamePreview: renamePreview,
          excluded: false,
        ),
      );
    }
    return items;
  }

  @override
  Future<String> getLibraryRoot() async {
    final Object? error = libraryRootError;
    if (error != null) throw error;
    return libraryRoot;
  }

  @override
  Future<ImportScanResult> inspectImport(
    List<String> paths,
    String taskId,
  ) async {
    inspectCalls.addAll(paths);
    inspectTaskIds.add(taskId);
    final Completer<void>? blocker = inspectBlocker;
    if (blocker != null) await blocker.future;
    final Object? error = inspectError;
    if (error != null) throw error;
    final ImportScanResult Function(List<String>, String)? builder =
        scanBuilder;
    if (builder != null) return builder(paths, taskId);
    return ImportScanResult(
      items: <ImportScanItem>[
        for (final String path in paths)
          ImportScanItem(
            path: path,
            kind:
                _videoExtensions.contains(
                  importExtension(importBasename(path)).toLowerCase(),
                )
                ? 'video'
                : 'image',
            size: 2048,
            previewStatus: unsupportedPaths.contains(path)
                ? 'unsupported'
                : (limitedPaths.contains(path) ? 'limited' : 'ready'),
          ),
      ],
    );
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
    final PrepareCall call = PrepareCall(
      taskId: taskId,
      sourceRef: sourceRef,
      paths: List<String>.unmodifiable(paths),
      collection: collection,
      renamePattern: renamePattern,
      basePlanRef: basePlanRef,
      excludedItemRefs: List<String>.unmodifiable(excludedItemRefs),
    );
    prepareCalls.add(call);
    final Completer<void>? blocker = prepareBlocker;
    if (blocker != null) await blocker.future;
    final Object? error = prepareError;
    if (error != null) throw error;
    final ImportPlan Function(PrepareCall)? builder = planBuilder;
    if (builder != null) {
      final ImportPlan custom = builder(call);
      plans[custom.planRef] = custom;
      planPreviewPaths[custom.planRef] = <String, String>{
        for (final ImportPlanItem item in custom.items)
          item.itemRef: _itemPaths[item.itemRef] ?? '/mock/${item.displayName}',
      };
      return custom;
    }
    final String planRef = 'plan-${++_planCounter}';
    final List<ImportPlanItem> items;
    if (basePlanRef != null && plans[basePlanRef] != null) {
      final Set<String> excluded = excludedItemRefs.toSet();
      items = <ImportPlanItem>[
        for (final ImportPlanItem item in plans[basePlanRef]!.items)
          ImportPlanItem(
            itemRef: item.itemRef,
            displayName: item.displayName,
            kind: item.kind,
            size: item.size,
            modifiedAt: item.modifiedAt,
            previewStatus: item.previewStatus,
            previewMessage: item.previewMessage,
            renamePreview: item.renamePreview,
            excluded: item.excluded || excluded.contains(item.itemRef),
          ),
      ];
      planPreviewPaths[planRef] = <String, String>{
        for (final ImportPlanItem item in items)
          item.itemRef: planPreviewPaths[basePlanRef]?[item.itemRef] ?? '',
      };
    } else {
      items = _buildItems(
        _pathsForPrepare(call),
        collection: collection.trim(),
        pattern: renamePattern.trim(),
      );
      planPreviewPaths[planRef] = <String, String>{
        for (final ImportPlanItem item in items)
          item.itemRef: _itemPaths[item.itemRef] ?? '',
      };
    }
    final List<ImportPlanItem> active = items
        .where((ImportPlanItem item) => !item.excluded)
        .toList(growable: false);
    final ImportPlan plan = ImportPlan(
      planRef: planRef,
      sourceRef: sourceRef,
      targetCollection: collection.trim().isEmpty ? null : collection.trim(),
      renamePattern: renamePattern.trim().isEmpty ? null : renamePattern.trim(),
      itemCount: active.length,
      readyCount: active.where((ImportPlanItem item) => item.isReady).length,
      limitedCount: active
          .where((ImportPlanItem item) => item.previewStatus == 'limited')
          .length,
      unsupportedCount: active
          .where((ImportPlanItem item) => item.isUnsupported)
          .length,
      totalSize: active.fold<int>(
        0,
        (int sum, ImportPlanItem item) => sum + item.size,
      ),
      expiresAtUnixSeconds: 0,
      items: List<ImportPlanItem>.unmodifiable(items),
    );
    plans[planRef] = plan;
    return plan;
  }

  @override
  Future<void> cancelPrepareImport(String taskId) async {
    cancelPrepareCalls.add(taskId);
  }

  @override
  Future<String> previewRename({
    required String template,
    required String collection,
    required String origStem,
    int seq = 1,
  }) async {
    previewRenameCalls.add(<String, Object?>{
      'template': template,
      'collection': collection,
      'origStem': origStem,
      'seq': seq,
    });
    final Object? error = previewRenameError;
    if (error != null) throw error;
    final String Function(String, String, String, int)? handler =
        previewRenameHandler;
    if (handler != null) return handler(template, collection, origStem, seq);
    final String prefix = collection.trim().isEmpty ? '素材' : collection.trim();
    return '${prefix}_${origStem}_${seq.toString().padLeft(3, '0')}';
  }

  @override
  Future<ImportPlan> getImportPlan(String planRef) async {
    getImportPlanCalls.add(planRef);
    final Object? error = getImportPlanError;
    if (error != null) throw error;
    final ImportPlan? plan = plans[planRef];
    if (plan == null || missingPlanRefs.contains(planRef)) {
      throw const BridgeFailure(code: 'NOT_FOUND', message: '计划不存在');
    }
    return plan;
  }

  @override
  Future<Map<String, String>> getImportPlanPreviewPaths(String planRef) async {
    return planPreviewPaths[planRef] ?? const <String, String>{};
  }

  @override
  Future<ImportSubmissionResult> confirmImport(
    String planRef,
    String idempotencyKey,
  ) async {
    confirmCalls.add(ConfirmCall(planRef, idempotencyKey));
    final Completer<void>? blocker = confirmBlocker;
    if (blocker != null) await blocker.future;
    final Object? Function(String, String)? before =
        confirmHandlerBeforeSuccess;
    if (before != null) {
      final Object? outcome = before(planRef, idempotencyKey);
      if (outcome != null) throw outcome;
    }
    final Object? error = confirmError;
    if (error != null) throw error;
    final OperationSnapshot? existing = _submittedByKey[idempotencyKey];
    if (existing != null) {
      return ImportSubmissionResult(operation: existing, replayed: true);
    }
    final ImportPlan? plan = plans[planRef];
    if (plan == null || missingPlanRefs.contains(planRef)) {
      throw const BridgeFailure(code: 'NOT_FOUND', message: '计划不存在');
    }
    final String operationId = 'operation-${++_operationCounter}';
    final bool terminal =
        confirmOperationState != 'queued' && confirmOperationState != 'running';
    final OperationSnapshot operation = OperationSnapshot(
      operationId: operationId,
      revision: 1,
      state: confirmOperationState,
      phase: confirmOperationState == 'queued' ? 'ready' : 'importing',
      completed: confirmOperationState == 'succeeded'
          ? plan.activeItems.length
          : 0,
      failed: 0,
      total: plan.activeItems.length,
      canCancel: !terminal,
      canResume: confirmOperationState == 'outcome_unknown',
    );
    operations[operationId] = operation;
    _submittedByKey[idempotencyKey] = operation;
    operationResults[operationId] =
        resultBuilder?.call(operationId, plan) ??
        ImportResultView(
          sourceStepRef: 'step-$operationId',
          imported: terminal && confirmOperationState == 'succeeded'
              ? plan.activeItems.length
              : 0,
          duplicateItems: const <ImportDuplicateView>[],
          duplicates: 0,
          failed: 0,
          failures: const <ImportFailureView>[],
        );
    return ImportSubmissionResult(operation: operation, replayed: false);
  }

  @override
  Future<ImportResultView> getImportResult(String operationRef) async {
    getImportResultCalls.add(operationRef);
    final Object? error = getImportResultError;
    if (error != null) throw error;
    final ImportResultView? result = operationResults[operationRef];
    if (result == null) {
      throw const BridgeFailure(code: 'NOT_FOUND', message: '结果不存在');
    }
    return result;
  }

  @override
  Future<OperationSnapshot> getOperation(String operationRef) async {
    getOperationCalls.add(operationRef);
    final Object? error = getOperationError;
    if (error != null) throw error;
    final OperationSnapshot? operation = operations[operationRef];
    if (operation == null) {
      throw const BridgeFailure(code: 'NOT_FOUND', message: '操作不存在');
    }
    return operation;
  }

  @override
  Future<OperationSnapshot> cancelOperation(String operationRef) async {
    cancelOperationCalls.add(operationRef);
    final Object? error = cancelOperationError;
    if (error != null) throw error;
    final OperationSnapshot? current = operations[operationRef];
    if (current == null) {
      throw const BridgeFailure(code: 'NOT_FOUND', message: '操作不存在');
    }
    final OperationSnapshot next = OperationSnapshot(
      operationId: current.operationId,
      revision: current.revision + 1,
      state: 'cancelled',
      phase: current.phase,
      completed: current.completed,
      failed: current.failed,
      total: current.total,
      resultSelectionRef: current.resultSelectionRef,
      errorCode: null,
      canCancel: false,
      canResume: true,
    );
    operations[operationRef] = next;
    return next;
  }

  @override
  Future<OperationSnapshot> resumeOperation(String operationRef) async {
    resumeOperationCalls.add(operationRef);
    final Object? error = resumeOperationError;
    if (error != null) throw error;
    final OperationSnapshot? current = operations[operationRef];
    if (current == null) {
      throw const BridgeFailure(code: 'NOT_FOUND', message: '操作不存在');
    }
    final OperationSnapshot next = OperationSnapshot(
      operationId: current.operationId,
      revision: current.revision + 1,
      state: 'running',
      phase: current.phase,
      completed: current.completed,
      failed: current.failed,
      total: current.total,
      resultSelectionRef: current.resultSelectionRef,
      errorCode: null,
      canCancel: true,
      canResume: false,
    );
    operations[operationRef] = next;
    return next;
  }

  @override
  Future<DirectoryGrant?> pickDirectoryGrant({
    required String purpose,
    required bool remembered,
  }) async {
    pickDirectoryCalls.add((purpose: purpose, remembered: remembered));
    final Object? error = pickDirectoryError;
    if (error != null) throw error;
    final DirectoryGrant? result = pickDirectoryResult;
    if (result != null && remembered) {
      directoryGrants = <DirectoryGrant>[
        ...directoryGrants.where(
          (DirectoryGrant item) => item.grantRef != result.grantRef,
        ),
        result,
      ];
    }
    return result;
  }

  @override
  Future<List<DirectoryGrant>> listDirectoryGrants() async {
    final Object? error = listDirectoryGrantsError;
    if (error != null) throw error;
    return List<DirectoryGrant>.of(directoryGrants);
  }

  @override
  Future<DirectoryGrant> reissueDirectoryGrant(String grantRef) async {
    reissueDirectoryGrantCalls.add(grantRef);
    final Object? error = reissueDirectoryGrantError;
    if (error != null) throw error;
    for (final DirectoryGrant grant in directoryGrants) {
      if (grant.grantRef == grantRef) return grant;
    }
    return DirectoryGrant(
      grantRef: grantRef,
      directoryRef: 'dir-from-$grantRef',
      displayName: '照片',
      displayPath: r'D:\照片',
      purpose: 'import_source',
      available: true,
    );
  }

  @override
  Future<List<String>> pickFiles({
    String? title,
    List<String>? extensions,
  }) async {
    pickFilesCalls.add(title ?? '');
    pickFilesArgs.add((title: title ?? '', extensions: extensions));
    final Object? error = pickFilesError;
    if (error != null) throw error;
    return List<String>.of(pickedFiles);
  }

  @override
  Future<List<ConversationSummary>> listConversations() async {
    final Object? error = listConversationsError;
    if (error != null) throw error;
    return List<ConversationSummary>.of(conversations);
  }

  @override
  Future<ConversationSummary> createConversation(String title) async {
    final Object? error = createConversationError;
    if (error != null) throw error;
    final ConversationSummary created = ConversationSummary(
      conversationRef: 'conversation-${++_conversationCounter}',
      title: title,
    );
    conversations.add(created);
    return created;
  }

  @override
  Future<ConversationView> getConversation(String conversationRef) async {
    final Object? error = getConversationError;
    if (error != null) throw error;
    final Map<String, Map<String, Object?>> drafts =
        savedDrafts[conversationRef] ?? <String, Map<String, Object?>>{};
    return ConversationView(
      conversationRef: conversationRef,
      drafts: <ConversationDraftView>[
        for (final MapEntry<String, Map<String, Object?>> entry
            in drafts.entries)
          ConversationDraftView(kind: entry.key, payload: entry.value),
      ],
    );
  }

  @override
  Future<void> saveConversationDraft(
    String conversationRef,
    String kind,
    Map<String, Object?> payload,
  ) async {
    final Map<String, Object?> decoded = _decode(payload);
    draftCalls.add(DraftCall(conversationRef, kind, decoded));
    final Object? error = saveDraftError;
    if (error != null) throw error;
    final Map<String, Map<String, Object?>> perConversation = savedDrafts
        .putIfAbsent(conversationRef, () => <String, Map<String, Object?>>{});
    perConversation[kind] = decoded;
  }

  @override
  Future<void> linkConversation(
    String conversationRef,
    String kind,
    String reference,
  ) async {
    linkCalls.add(LinkCall(conversationRef, kind, reference));
    final Object? error = linkError;
    if (error != null) throw error;
  }
}

class ImportTestRig {
  ImportTestRig({
    required this.container,
    required this.gateway,
    required this.bridge,
    required this.tempDir,
  });

  final ProviderContainer container;
  final FakeImportGateway gateway;
  final FakeBridgeClient bridge;
  final Directory tempDir;

  ImportWorkbenchNotifier get notifier =>
      container.read(importWorkbenchProvider.notifier);

  ImportWorkbenchState get state => container.read(importWorkbenchProvider);

  ImportWorkbenchContract get contract =>
      container.read(importWorkbenchContractProvider);

  ImportWorkbenchSnapshot get snapshot =>
      container.read(importWorkbenchSnapshotProvider);
}

Future<ImportTestRig> createImportRig({
  FakeImportGateway? gateway,
  FakeBridgeClient? bridge,
  Directory? existingTempDir,
}) async {
  final Directory tempDir =
      existingTempDir ??
      await Directory.systemTemp.createTemp('tea_import_rig_');
  final FakeImportGateway gw = gateway ?? FakeImportGateway();
  final FakeBridgeClient client =
      bridge ?? FakeBridgeClient(dataDir: tempDir.path);
  final ProviderContainer container = ProviderContainer(
    retry: (int count, Object error) => null,
    overrides: <Override>[
      bridgeClientProvider.overrideWithValue(client),
      importGatewayProvider.overrideWithValue(gw),
    ],
  );
  container.listen(uiPrefsProvider, (Object? previous, Object? next) {});
  addTearDown(() async {
    container.dispose();
    if (existingTempDir == null && await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });
  return ImportTestRig(
    container: container,
    gateway: gw,
    bridge: client,
    tempDir: tempDir,
  );
}

/// Installs desktop_drop's official widget-test transport so `DropTarget` can
/// mount under `flutter_test` without loading the native plugin library.
void useFakeDesktopDropTransport() {
  final NativeTransport transport = NativeTransport.testing();
  setUpAll(() {
    CrossFileIO.registerWith();
    NativeTransport.debugOverride = transport;
    transport.invokeHandler = (MethodCall call) async => <String, Object?>{
      'view': 0,
      'generation': 7,
    };
  });
  tearDownAll(() {
    transport.invokeHandler = null;
    NativeTransport.debugOverride = null;
  });
}

Future<void> dropItems(WidgetTester tester, List<DropItem> items) async {
  final DropTarget target = tester.widget<DropTarget>(find.byType(DropTarget));
  await target.onDrop(
    DropDetails(
      items: items,
      localPosition: const Offset(20, 20),
      globalPosition: const Offset(20, 20),
      operation: DropOperation.copy,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> dropPaths(WidgetTester tester, List<String> paths) {
  return dropItems(tester, <DropItem>[
    for (final String path in paths) DropFileItem.fromPath(path),
  ]);
}

Future<void> waitUntil(
  bool Function() condition, {
  int maxTurns = 1200,
  String description = 'condition',
}) async {
  for (int turn = 0; turn < maxTurns; turn++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('Timed out waiting for $description');
}

/// In-memory prefs so widget tests never wait on real `ui_prefs.json` IO
/// while FakeAsync controls timers.
class InMemoryUiPrefsNotifier extends UiPrefsNotifier {
  InMemoryUiPrefsNotifier(this.initialPrefs);

  final UiPrefs initialPrefs;

  @override
  Future<UiPrefsState> build() async {
    return UiPrefsState(
      prefs: initialPrefs,
      filePath: '/in-memory/ui_prefs.json',
    );
  }

  @override
  Future<void> setManualWorkbenchRef(String? ref) async {
    final UiPrefsState current = state.requireValue;
    state = AsyncData<UiPrefsState>(
      current.copyWith(prefs: current.prefs.withManualWorkbenchRef(ref)),
    );
  }
}

Future<TeaAppHarness> pumpImportPage(
  WidgetTester tester, {
  required FakeImportGateway gateway,
  FakeBridgeClient? bridge,
  Size size = TeaTestViewport.standard,
  ThemeMode themeMode = ThemeMode.light,
  ValueChanged<String>? onOpenAssistant,
  VoidCallback? onOpenLibrary,
  VoidCallback? onOpenSettings,
  UiPrefs? prefs,
  bool settle = true,
}) async {
  final FakeBridgeClient client = bridge ?? FakeBridgeClient();
  return pumpTeaPage(
    tester,
    page: ImportPage(
      onOpenAssistant: onOpenAssistant,
      onOpenLibrary: onOpenLibrary,
      onOpenSettings: onOpenSettings,
    ),
    bridge: client,
    size: size,
    themeMode: themeMode,
    settle: settle,
    overrides: <Override>[
      importGatewayProvider.overrideWithValue(gateway),
      uiPrefsProvider.overrideWith(
        () => InMemoryUiPrefsNotifier(prefs ?? UiPrefs.defaults()),
      ),
    ],
  );
}
