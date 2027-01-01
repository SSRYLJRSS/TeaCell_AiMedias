import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/contracts/import_workbench_contract.dart';
import 'package:teacell_ai_media_manager/core/prefs/prefs.dart';
import 'package:teacell_ai_media_manager/features/import/import_models.dart';

import '../../helpers/fake_bridge_client.dart';
import 'import_test_support.dart';

void main() {
  group('ImportWorkbenchContract preflight', () {
    test(
      'drop preflight creates a fixed plan and never confirms or links',
      () async {
        final ImportTestRig rig = await createImportRig();
        final ImportWorkbenchContract contract = rig.contract;
        expect(contract, same(rig.notifier));
        final List<ImportWorkbenchSnapshot> snapshots =
            <ImportWorkbenchSnapshot>[];
        final StreamSubscription<ImportWorkbenchSnapshot> sub = contract.changes
            .listen(snapshots.add);
        addTearDown(sub.cancel);

        await contract.initialize();
        expect(contract.snapshot.phase, ImportWorkbenchPhase.idle);
        final ImportPrepareOutcome outcome = await contract.prepareFiles(
          <String>['/drop/a.jpg', '/drop/b.mp4', '/drop/a.jpg'],
        );
        expect(outcome.succeeded, isTrue);
        expect(outcome.planRef, 'plan-1');
        expect(outcome.warnings, isEmpty);
        expect(rig.gateway.inspectCalls, <String>[
          '/drop/a.jpg',
          '/drop/b.mp4',
        ]);
        expect(rig.gateway.prepareCalls.single.paths, <String>[
          '/drop/a.jpg',
          '/drop/b.mp4',
        ]);
        expect(rig.gateway.prepareCalls.single.sourceRef, isNull);
        expect(rig.gateway.confirmCalls, isEmpty);
        expect(rig.gateway.linkCalls, isEmpty);
        expect(rig.gateway.getImportResultCalls, isEmpty);
        expect(contract.snapshot.pendingPlanRefs, <String>['plan-1']);
        expect(contract.snapshot.conversationRef, 'conversation-1');
        expect(rig.state.items.length, 2);
        expect(rig.state.imageCount, 1);
        expect(rig.state.videoCount, 1);
        expect(rig.state.totalSize, 4096);
        expect(rig.state.phase, ImportWorkbenchPhase.ready);
        expect(snapshots, isNotEmpty);
        expect(snapshots.last.pendingPlanRefs, <String>['plan-1']);
        expect(rig.snapshot.pendingPlanRefs, <String>['plan-1']);

        final Map<String, Object?> draft = rig.gateway.savedDraft(
          'conversation-1',
          'import',
        )!;
        expect(draft['pendingPlanRefs'], <Object?>[
          <String, Object?>{'planRef': 'plan-1'},
        ]);
        expect(jsonEncode(draft).contains('/drop/a.jpg'), isFalse);
      },
    );

    test('prepare failure surfaces a readable code-based error', () async {
      final FakeImportGateway gateway = FakeImportGateway()
        ..inspectError = const BridgeFailure(
          code: 'GRANT_REVOKED',
          message: 'raw backend text',
        );
      final ImportTestRig rig = await createImportRig(gateway: gateway);
      await rig.notifier.initialize();
      final ImportPrepareOutcome outcome = await rig.notifier.prepareFiles(
        <String>['/drop/a.jpg'],
      );
      expect(outcome.succeeded, isFalse);
      expect(outcome.errorMessage, contains('授权'));
      expect(outcome.errorMessage, isNot(contains('raw backend text')));
      expect(rig.state.errorMessage, contains('授权'));
      expect(rig.state.phase, ImportWorkbenchPhase.error);
      expect(rig.state.preparing, isFalse);
      expect(rig.gateway.prepareCalls, isEmpty);
      expect(rig.gateway.confirmCalls, isEmpty);
    });

    test('empty drop returns without touching plans', () async {
      final ImportTestRig rig = await createImportRig();
      await rig.notifier.initialize();
      final ImportPrepareOutcome outcome = await rig.notifier.prepareFiles(
        const <String>[],
      );
      expect(outcome.succeeded, isFalse);
      expect(outcome.errorMessage, isNull);
      expect(rig.gateway.inspectCalls, isEmpty);
      expect(rig.gateway.prepareCalls, isEmpty);
    });
  });

  group('two-stage confirmation and idempotency', () {
    test(
      'explicit submit persists the idempotency key before confirm',
      () async {
        final ImportTestRig rig = await createImportRig();
        await rig.notifier.initialize();
        await rig.notifier.prepareFiles(<String>['/a.jpg', '/b.png']);
        final Map<String, Object?> before = rig.gateway.savedDraft(
          'conversation-1',
          'import',
        )!;
        final Map<String, Object?> pendingBefore =
            (before['pendingPlanRefs']! as List<Object?>).single
                as Map<String, Object?>;
        expect(pendingBefore.containsKey('idempotencyKey'), isFalse);
        expect(rig.gateway.confirmCalls, isEmpty);

        final Completer<void> blocker = Completer<void>();
        rig.gateway.confirmBlocker = blocker;
        final Future<String?> submitting = rig.notifier.submitPlan('plan-1');
        await waitUntil(
          () => rig.gateway.confirmCalls.isNotEmpty,
          description: 'confirmImport call',
        );
        expect(rig.state.submitting, isTrue);
        expect(rig.state.phase, ImportWorkbenchPhase.submitting);
        final String key = rig.gateway.confirmCalls.single.idempotencyKey;
        expect(key, startsWith('import_submit_'));
        expect(key.length, 'import_submit_'.length + 32);
        final Map<String, Object?> pendingDuring =
            (rig.gateway.savedDraft(
                          'conversation-1',
                          'import',
                        )!['pendingPlanRefs']!
                        as List<Object?>)
                    .single
                as Map<String, Object?>;
        expect(pendingDuring['planRef'], 'plan-1');
        expect(pendingDuring['idempotencyKey'], key);
        expect(rig.gateway.confirmCalls.single.planRef, 'plan-1');

        blocker.complete();
        rig.gateway.confirmBlocker = null;
        final String? operationRef = await submitting;
        expect(operationRef, 'operation-1');
        expect(rig.gateway.confirmCalls.length, 1);
        expect(rig.gateway.linkCalls.single.reference, 'operation-1');
        expect(rig.gateway.linkCalls.single.kind, 'operation');
        expect(rig.gateway.getImportResultCalls, <String>['operation-1']);
        expect(rig.state.submitting, isFalse);
        expect(rig.state.phase, ImportWorkbenchPhase.submitted);
        expect(rig.state.draft.pendingPlans, isEmpty);
        expect(rig.state.draft.recentOperationRefs, <String>['operation-1']);
        expect(rig.state.visibleOperationRefs, <String>['operation-1']);
        expect(rig.state.items, isEmpty);
        expect(rig.state.activeOperations, isEmpty);
        expect(rig.state.operations['operation-1']!.state, 'succeeded');
        final ImportResultView? result =
            rig.state.operationResults['operation-1'];
        expect(result, isNotNull);
        expect(result!.imported, 2);
        final Map<String, Object?> completed = rig.gateway.savedDraft(
          'conversation-1',
          'import',
        )!;
        expect(completed['pendingPlanRefs'], isEmpty);
        expect(completed['recentOperationRefs'], <String>['operation-1']);
      },
    );

    test(
      'lost acceptance response keeps the key and retry reuses plan and key',
      () async {
        final ImportTestRig rig = await createImportRig();
        await rig.notifier.initialize();
        await rig.notifier.prepareFiles(<String>['/a.jpg']);
        rig.gateway.confirmError = const BridgeFailure(
          code: 'TIMEOUT',
          message: 'response lost',
        );
        final String? first = await rig.notifier.submitPlan('plan-1');
        expect(first, isNull);
        expect(rig.gateway.confirmCalls.length, 1);
        final String key = rig.gateway.confirmCalls.single.idempotencyKey;
        expect(rig.state.submissionUncertain, isTrue);
        expect(rig.state.phase, ImportWorkbenchPhase.error);
        expect(rig.state.errorMessage, contains('不会重复入库'));
        expect(rig.state.canStartImport, isFalse);
        final Map<String, Object?> uncertain =
            (rig.gateway.savedDraft(
                          'conversation-1',
                          'import',
                        )!['pendingPlanRefs']!
                        as List<Object?>)
                    .single
                as Map<String, Object?>;
        expect(uncertain['idempotencyKey'], key);

        rig.gateway.confirmError = null;
        final String? retried = await rig.notifier.retryUncertainSubmission();
        expect(retried, 'operation-1');
        expect(rig.gateway.confirmCalls.length, 2);
        expect(rig.gateway.confirmCalls.last.planRef, 'plan-1');
        expect(rig.gateway.confirmCalls.last.idempotencyKey, key);
        expect(rig.state.submissionUncertain, isFalse);
        expect(rig.state.draft.pendingPlans, isEmpty);
        expect(rig.state.draft.recentOperationRefs, <String>['operation-1']);
        expect(rig.state.errorMessage, isNull);
      },
    );

    test('definite rejection clears the key without faking success', () async {
      final ImportTestRig rig = await createImportRig();
      await rig.notifier.initialize();
      await rig.notifier.prepareFiles(<String>['/a.jpg']);
      rig.gateway.confirmError = const BridgeFailure(
        code: 'PLAN_CHANGED',
        message: 'plan stale',
      );
      final String? result = await rig.notifier.submitPlan('plan-1');
      expect(result, isNull);
      expect(rig.state.submissionUncertain, isFalse);
      expect(rig.state.phase, ImportWorkbenchPhase.error);
      expect(rig.state.errorMessage, contains('重新预检'));
      expect(rig.state.draft.recentOperationRefs, isEmpty);
      expect(rig.state.operations, isEmpty);
      final Map<String, Object?> pending =
          (rig.gateway.savedDraft(
                        'conversation-1',
                        'import',
                      )!['pendingPlanRefs']!
                      as List<Object?>)
                  .single
              as Map<String, Object?>;
      expect(pending['planRef'], 'plan-1');
      expect(pending.containsKey('idempotencyKey'), isFalse);
      expect(rig.gateway.linkCalls, isEmpty);
    });

    test(
      'changed options trigger re-prepare before the single confirmation',
      () async {
        final ImportTestRig rig = await createImportRig();
        await rig.notifier.initialize();
        await rig.notifier.prepareFiles(<String>['/a.jpg']);
        await rig.notifier.updateOptions(
          collection: '旅行',
          renamePattern: '{分库}_{原名}',
        );
        expect(rig.gateway.confirmCalls, isEmpty);
        final String? operationRef = await rig.notifier.submitPlan('plan-1');
        expect(operationRef, 'operation-1');
        expect(rig.gateway.prepareCalls.length, 2);
        expect(rig.gateway.prepareCalls.last.basePlanRef, 'plan-1');
        expect(rig.gateway.prepareCalls.last.collection, '旅行');
        expect(rig.gateway.prepareCalls.last.renamePattern, '{分库}_{原名}');
        expect(rig.gateway.confirmCalls.length, 1);
        expect(rig.gateway.confirmCalls.single.planRef, 'plan-2');
        expect(rig.gateway.plans['plan-2']!.targetCollection, '旅行');
        expect(rig.state.plans.containsKey('plan-1'), isFalse);
        expect(rig.state.plans.containsKey('plan-2'), isFalse);
      },
    );

    test('submitAllPending submits every plan in draft order', () async {
      final ImportTestRig rig = await createImportRig();
      await rig.notifier.initialize();
      await rig.notifier.prepareFiles(<String>['/a.jpg']);
      await rig.notifier.prepareFiles(<String>['/b.jpg']);
      expect(rig.state.draft.pendingPlans.length, 2);
      final bool ok = await rig.notifier.submitAllPending();
      expect(ok, isTrue);
      expect(
        rig.gateway.confirmCalls.map((ConfirmCall call) => call.planRef),
        <String>['plan-1', 'plan-2'],
      );
      expect(
        rig.gateway.confirmCalls.map((ConfirmCall call) => call.idempotencyKey),
        hasLength(2),
      );
      expect(
        rig.gateway.confirmCalls[0].idempotencyKey,
        isNot(rig.gateway.confirmCalls[1].idempotencyKey),
      );
      expect(rig.state.draft.pendingPlans, isEmpty);
      expect(rig.state.draft.recentOperationRefs, <String>[
        'operation-2',
        'operation-1',
      ]);
      expect(rig.state.visibleOperationRefs, <String>[
        'operation-2',
        'operation-1',
      ]);
    });

    test('switching conversation while submitting is refused', () async {
      final ImportTestRig rig = await createImportRig();
      await rig.notifier.initialize();
      await rig.notifier.prepareFiles(<String>['/a.jpg']);
      rig.gateway.seedConversation('conversation-b');
      final Completer<void> blocker = Completer<void>();
      rig.gateway.confirmBlocker = blocker;
      final Future<String?> submitting = rig.notifier.submitPlan('plan-1');
      await waitUntil(
        () => rig.gateway.confirmCalls.isNotEmpty,
        description: 'confirm started',
      );
      await rig.notifier.switchConversation('conversation-b');
      expect(rig.state.conversationRef, 'conversation-1');
      expect(rig.state.errorMessage, contains('请稍候再切换会话'));
      blocker.complete();
      rig.gateway.confirmBlocker = null;
      expect(await submitting, 'operation-1');
    });
  });

  group('cancel real in-flight preparation and operations', () {
    test(
      'cancelling preparation forwards the exact task id and drops late plan',
      () async {
        final ImportTestRig rig = await createImportRig();
        await rig.notifier.initialize();
        final Completer<void> blocker = Completer<void>();
        rig.gateway.prepareBlocker = blocker;
        final Future<ImportPrepareOutcome> pending = rig.notifier
            .prepareDirectory('dir-ref');
        await waitUntil(
          () => rig.gateway.prepareCalls.isNotEmpty,
          description: 'prepare started',
        );
        final String taskId = rig.gateway.prepareCalls.single.taskId;
        expect(rig.state.preparing, isTrue);
        expect(rig.state.preparingTaskId, taskId);
        await rig.notifier.cancelPreparation();
        expect(rig.gateway.cancelPrepareCalls, <String>[taskId]);
        expect(rig.state.preparing, isFalse);
        blocker.complete();
        rig.gateway.prepareBlocker = null;
        final ImportPrepareOutcome outcome = await pending;
        expect(outcome.succeeded, isFalse);
        expect(outcome.errorMessage, '已取消准备。');
        expect(rig.state.draft.pendingPlans, isEmpty);
        expect(rig.state.items, isEmpty);
        expect(rig.state.plans, isEmpty);
        expect(rig.gateway.confirmCalls, isEmpty);
      },
    );

    test('cancelOperation targets the exact operation reference', () async {
      final ImportTestRig rig = await createImportRig();
      rig.gateway.confirmOperationState = 'running';
      final FakeImportGateway gw = rig.gateway;
      const OperationSnapshot running = OperationSnapshot(
        operationId: 'operation-77',
        revision: 4,
        state: 'running',
        phase: 'importing',
        completed: 1,
        failed: 0,
        total: 3,
        canCancel: true,
        canResume: false,
      );
      const ImportResultView partialResult = ImportResultView(
        sourceStepRef: 'step-77',
        imported: 1,
        duplicateItems: <ImportDuplicateView>[],
        duplicates: 0,
        failed: 0,
        failures: <ImportFailureView>[],
      );
      gw
        ..seedOperation(running, result: partialResult)
        ..seedConversation(
          'conversation-ops',
          drafts: <String, Map<String, Object?>>{
            'import': <String, Object?>{
              'schemaVersion': 1,
              'collection': '',
              'renamePattern': '',
              'warnings': <Object?>[],
              'pendingPlanRefs': <Object?>[],
              'recentOperationRefs': <String>['operation-77'],
            },
          },
        );
      await rig.notifier.initialize();
      await rig.notifier.switchConversation('conversation-ops');
      expect(rig.state.operations['operation-77']!.isRunning, isTrue);
      expect(rig.state.activeOperations.length, 1);
      await rig.notifier.cancelOperation('operation-77');
      expect(gw.cancelOperationCalls, <String>['operation-77']);
      expect(rig.state.operations['operation-77']!.state, 'cancelled');
      expect(rig.state.operations['operation-77']!.isRunning, isFalse);
      expect(rig.state.operationResults['operation-77']!.imported, 1);
      expect(gw.getImportResultCalls, <String>['operation-77']);
    });

    test(
      'resumeOperation targets the exact ref and never replays unknown',
      () async {
        final ImportTestRig rig = await createImportRig();
        final FakeImportGateway gw = rig.gateway;
        const OperationSnapshot interrupted = OperationSnapshot(
          operationId: 'operation-int',
          revision: 5,
          state: 'interrupted',
          phase: 'importing',
          completed: 2,
          failed: 0,
          total: 5,
          canCancel: false,
          canResume: true,
        );
        const OperationSnapshot unknown = OperationSnapshot(
          operationId: 'operation-unknown',
          revision: 6,
          state: 'outcome_unknown',
          phase: 'importing',
          completed: 1,
          failed: 1,
          total: 5,
          canCancel: false,
          canResume: true,
        );
        const OperationSnapshot remoteUnknown = OperationSnapshot(
          operationId: 'operation-remote-unknown',
          revision: 1,
          state: 'outcome_unknown',
          phase: 'importing',
          completed: 0,
          failed: 0,
          total: 1,
          canCancel: false,
          canResume: true,
        );
        gw
          ..seedOperation(interrupted)
          ..seedOperation(unknown)
          ..seedOperation(remoteUnknown)
          ..seedConversation(
            'conversation-ops',
            drafts: <String, Map<String, Object?>>{
              'import': <String, Object?>{
                'schemaVersion': 1,
                'collection': '',
                'renamePattern': '',
                'warnings': <Object?>[],
                'pendingPlanRefs': <Object?>[],
                'recentOperationRefs': <String>[
                  'operation-int',
                  'operation-unknown',
                ],
              },
            },
          );
        await rig.notifier.initialize();
        await rig.notifier.switchConversation('conversation-ops');

        await rig.notifier.resumeOperation('operation-int');
        expect(gw.resumeOperationCalls, <String>['operation-int']);
        expect(rig.state.operations['operation-int']!.state, 'running');

        await rig.notifier.resumeOperation('operation-unknown');
        expect(gw.resumeOperationCalls, <String>['operation-int']);
        expect(rig.state.errorMessage, contains('待核对'));

        // Even when a snapshot was never loaded into state, the guard fetches
        // the canonical operation before considering a resume.
        await rig.notifier.resumeOperation('operation-remote-unknown');
        expect(gw.resumeOperationCalls, <String>['operation-int']);
        expect(gw.getOperationCalls, contains('operation-remote-unknown'));
        expect(rig.state.errorMessage, contains('待核对'));
        expect(
          rig.state.operations['operation-remote-unknown']!.isOutcomeUnknown,
          isTrue,
        );
      },
    );
  });

  group('draft removal, conversation isolation and restore', () {
    test(
      'unsupported removal and item removal re-prepare with exclusions',
      () async {
        final FakeImportGateway gw = FakeImportGateway()
          ..unsupportedPaths.add('/drop/bad.txt');
        final ImportTestRig rig = await createImportRig(gateway: gw);
        await rig.notifier.initialize();
        final ImportPrepareOutcome first = await rig.notifier.prepareFiles(
          <String>['/drop/a.jpg', '/drop/bad.txt', '/drop/b.jpg'],
        );
        expect(first.planRef, 'plan-1');
        expect(rig.state.items.length, 3);
        expect(rig.state.unsupportedCount, 1);
        expect(rig.state.canStartImport, isFalse);

        final bool removed = await rig.notifier.removeAllUnsupported();
        expect(removed, isTrue);
        final PrepareCall reprepare = gw.prepareCalls.last;
        expect(reprepare.basePlanRef, 'plan-1');
        expect(reprepare.excludedItemRefs, <String>['item-2']);
        expect(reprepare.paths, isEmpty);
        expect(rig.state.draft.pendingPlans.single.planRef, 'plan-2');
        expect(
          rig.state.items.map(
            (PendingImportItem entry) => entry.item.displayName,
          ),
          <String>['a.jpg', 'b.jpg'],
        );
        expect(rig.state.unsupportedCount, 0);
        expect(rig.state.canStartImport, isTrue);
        expect(gw.confirmCalls, isEmpty);

        final Map<String, Object?> saved = gw.savedDraft(
          'conversation-1',
          'import',
        )!;
        expect(
          (saved['pendingPlanRefs']! as List<Object?>).single,
          <String, Object?>{'planRef': 'plan-2'},
        );

        final bool removedItem = await rig.notifier.removeItem(
          'plan-2',
          'item-3',
        );
        expect(removedItem, isTrue);
        expect(gw.prepareCalls.last.basePlanRef, 'plan-2');
        expect(gw.prepareCalls.last.excludedItemRefs, <String>['item-3']);
        expect(
          rig.state.items.map(
            (PendingImportItem entry) => entry.item.displayName,
          ),
          <String>['a.jpg'],
        );
        expect(rig.state.draft.pendingPlans.single.planRef, 'plan-3');
        expect(gw.confirmCalls, isEmpty);
      },
    );

    test('two conversations keep independent drafts and projections', () async {
      final ImportTestRig rig = await createImportRig();
      await rig.notifier.initialize();
      await rig.notifier.prepareFiles(<String>['/a.jpg']);
      expect(rig.state.conversationRef, 'conversation-1');
      rig.gateway.seedConversation('conversation-b');

      await rig.notifier.switchConversation('conversation-b');
      expect(rig.state.conversationRef, 'conversation-b');
      expect(rig.state.draft.pendingPlans, isEmpty);
      expect(rig.state.items, isEmpty);
      expect(rig.state.plans, isEmpty);
      expect(rig.state.phase, ImportWorkbenchPhase.idle);

      await rig.notifier.prepareFiles(<String>['/b.jpg']);
      expect(rig.state.draft.pendingPlans.single.planRef, 'plan-2');
      expect(
        (rig.gateway.savedDraft('conversation-b', 'import')!['pendingPlanRefs']!
                as List<Object?>)
            .length,
        1,
      );
      expect(
        (rig.gateway.savedDraft('conversation-1', 'import')!['pendingPlanRefs']!
                as List<Object?>)
            .single,
        <String, Object?>{'planRef': 'plan-1'},
      );

      await rig.notifier.switchConversation('conversation-1');
      expect(rig.state.conversationRef, 'conversation-1');
      expect(rig.state.draft.pendingPlans.single.planRef, 'plan-1');
      expect(rig.state.items.single.item.displayName, 'a.jpg');
      await rig.notifier.switchConversation(null);
      expect(rig.state.conversationRef, isNull);
      expect(rig.state.draft.pendingPlans, isEmpty);
      expect(rig.state.items, isEmpty);
    });

    test(
      'first prepare creates manual workbench, persists ref, and restores it',
      () async {
        final ImportTestRig rig = await createImportRig();
        await rig.notifier.initialize();
        final UiPrefsState before = await rig.container.read(
          uiPrefsProvider.future,
        );
        expect(before.prefs.manualWorkbenchRef, isNull);
        await rig.notifier.prepareFiles(<String>[
          '/restore/a.jpg',
          '/restore/b.png',
        ]);
        final UiPrefsState after = await rig.container.read(
          uiPrefsProvider.future,
        );
        expect(after.prefs.manualWorkbenchRef, 'conversation-1');
        expect(rig.gateway.conversations.single.title, '手动入库工作台');

        final ImportTestRig restored = await createImportRig(
          gateway: rig.gateway,
          bridge: FakeBridgeClient(dataDir: rig.tempDir.path),
          existingTempDir: rig.tempDir,
        );
        await restored.notifier.initialize();
        expect(restored.state.initialized, isTrue);
        expect(restored.state.conversationRef, 'conversation-1');
        expect(restored.state.draft.pendingPlans.single.planRef, 'plan-1');
        expect(restored.state.items.length, 2);
        expect(restored.state.phase, ImportWorkbenchPhase.ready);
        expect(restored.gateway.confirmCalls, isEmpty);
      },
    );

    test('stale remembered workbench pointer is cleared safely', () async {
      final Directory tempDir = await Directory.systemTemp.createTemp(
        'tea_import_stale_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final FakeBridgeClient client = FakeBridgeClient(dataDir: tempDir.path);
      await UiPrefsStore(
        bridge: client,
      ).save(UiPrefs.defaults().withManualWorkbenchRef('conversation-missing'));
      final ImportTestRig rig = await createImportRig(
        bridge: client,
        existingTempDir: tempDir,
      );
      await rig.notifier.initialize();
      expect(rig.state.initialized, isTrue);
      expect(rig.state.conversationRef, isNull);
      expect(rig.state.phase, ImportWorkbenchPhase.idle);
      expect(rig.state.errorMessage, isNull);
      final UiPrefsState prefs = await rig.container.read(
        uiPrefsProvider.future,
      );
      expect(prefs.prefs.manualWorkbenchRef, isNull);
    });

    test(
      'uncertain keyed draft restores and replays the same idempotency key',
      () async {
        final FakeImportGateway gw = FakeImportGateway();
        const ImportPlan plan = ImportPlan(
          planRef: 'plan-1',
          itemCount: 1,
          readyCount: 1,
          limitedCount: 0,
          unsupportedCount: 0,
          totalSize: 2048,
          expiresAtUnixSeconds: 0,
          items: <ImportPlanItem>[
            ImportPlanItem(
              itemRef: 'item-1',
              displayName: 'a.jpg',
              kind: 'image',
              size: 2048,
              modifiedAt: 0,
              previewStatus: 'ready',
              renamePreview: '',
              excluded: false,
            ),
          ],
        );
        gw
          ..seedPlan(plan)
          ..missingPlanRefs.add('plan-1')
          ..seedConversation(
            'conversation-1',
            drafts: <String, Map<String, Object?>>{
              'import': <String, Object?>{
                'schemaVersion': 1,
                'collection': '',
                'renamePattern': '',
                'warnings': <Object?>[],
                'pendingPlanRefs': <Object?>[
                  <String, Object?>{
                    'planRef': 'plan-1',
                    'idempotencyKey': 'import_submit_oldkey',
                  },
                ],
                'recentOperationRefs': <Object?>[],
              },
            },
          );
        final ImportTestRig rig = await createImportRig(gateway: gw);
        await rig.notifier.initialize();
        await rig.notifier.switchConversation('conversation-1');
        expect(rig.state.submissionUncertain, isTrue);
        expect(rig.state.phase, ImportWorkbenchPhase.error);
        expect(rig.state.plans, isEmpty);
        expect(
          rig.state.draft.pendingPlans.single.idempotencyKey,
          'import_submit_oldkey',
        );
        expect(rig.state.planErrors, contains('plan-1'));
        expect(gw.confirmCalls, isEmpty);

        gw.missingPlanRefs.remove('plan-1');
        final String? opRef = await rig.notifier.retryUncertainSubmission();
        expect(opRef, 'operation-1');
        expect(gw.confirmCalls.single.planRef, 'plan-1');
        expect(gw.confirmCalls.single.idempotencyKey, 'import_submit_oldkey');
        expect(rig.state.submissionUncertain, isFalse);
        expect(rig.state.draft.pendingPlans, isEmpty);
        expect(rig.state.draft.recentOperationRefs, <String>['operation-1']);
      },
    );

    test(
      'malformed persisted draft is reported without discarding it silently',
      () async {
        final FakeImportGateway gw = FakeImportGateway()
          ..seedConversation(
            'conversation-1',
            drafts: <String, Map<String, Object?>>{
              'import': <String, Object?>{'schemaVersion': 999},
            },
          );
        final ImportTestRig rig = await createImportRig(gateway: gw);
        await rig.notifier.initialize();
        await rig.notifier.switchConversation('conversation-1');
        expect(rig.state.phase, ImportWorkbenchPhase.error);
        expect(rig.state.errorMessage, contains('无法识别'));
        expect(rig.state.draft.pendingPlans, isEmpty);
        expect(gw.draftCalls, isEmpty);
      },
    );
  });

  group('assistant handoff', () {
    test(
      'handoffPlan only links the pending plan and never submits it',
      () async {
        final ImportTestRig rig = await createImportRig();
        await rig.notifier.initialize();
        await rig.notifier.prepareFiles(<String>['/a.jpg']);
        expect(rig.gateway.confirmCalls, isEmpty);
        final int prepareCount = rig.gateway.prepareCalls.length;
        final ImportHandoff? handoff = await rig.notifier.handoffPlan('plan-1');
        expect(handoff, isNotNull);
        expect(handoff!.conversationRef, 'conversation-1');
        expect(handoff.kind, 'plan');
        expect(handoff.reference, 'plan-1');
        expect(rig.gateway.linkCalls.length, 1);
        expect(rig.gateway.linkCalls.single.conversationRef, 'conversation-1');
        expect(rig.gateway.linkCalls.single.kind, 'plan');
        expect(rig.gateway.linkCalls.single.reference, 'plan-1');
        expect(rig.gateway.prepareCalls.length, prepareCount);
        expect(rig.gateway.confirmCalls, isEmpty);
        expect(rig.state.lastHandoff?.kind, 'plan');
        expect(rig.state.draft.pendingPlans.single.planRef, 'plan-1');

        final ImportHandoff? missing = await rig.notifier.handoffPlan(
          'plan-missing',
        );
        expect(missing, isNull);
        expect(rig.state.errorMessage, contains('不在当前草稿'));
        expect(rig.gateway.linkCalls.length, 1);
      },
    );

    test('handoffOperation only links an already accepted operation', () async {
      final FakeImportGateway gw = FakeImportGateway()
        ..seedConversation(
          'conversation-1',
          drafts: <String, Map<String, Object?>>{
            'import': <String, Object?>{
              'schemaVersion': 1,
              'collection': '',
              'renamePattern': '',
              'warnings': <Object?>[],
              'pendingPlanRefs': <Object?>[],
              'recentOperationRefs': <String>['operation-accepted'],
            },
          },
        );
      final ImportTestRig rig = await createImportRig(gateway: gw);
      await rig.notifier.initialize();
      await rig.notifier.switchConversation('conversation-1');
      final ImportHandoff? handoff = await rig.notifier.handoffOperation(
        'operation-accepted',
      );
      expect(handoff, isNotNull);
      expect(handoff!.kind, 'operation');
      expect(handoff.reference, 'operation-accepted');
      expect(gw.linkCalls.length, 1);
      expect(gw.linkCalls.single.kind, 'operation');
      expect(gw.linkCalls.single.reference, 'operation-accepted');
      expect(gw.confirmCalls, isEmpty);
      expect(gw.prepareCalls, isEmpty);

      final ImportHandoff? foreign = await rig.notifier.handoffOperation(
        'operation-foreign',
      );
      expect(foreign, isNull);
      expect(rig.state.errorMessage, contains('不属于当前入库工作台'));
      expect(gw.linkCalls.length, 1);
    });
  });
}
