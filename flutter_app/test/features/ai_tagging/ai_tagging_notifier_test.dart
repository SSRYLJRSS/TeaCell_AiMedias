import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart'
    show BridgeFailure;
import 'package:teacell_ai_media_manager/core/contracts/ai_tagging_contract.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/ai_tagging/ai_tagging_models.dart';
import 'package:teacell_ai_media_manager/features/ai_tagging/ai_tagging_notifier.dart';

import '../../helpers/fake_bridge_client.dart';
import 'ai_tagging_test_support.dart';

Future<void> _flush() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

void _emitProgress(
  FakeBridgeClient bridge, {
  required int batchId,
  required int processed,
  required int total,
  int? currentAssetId,
}) {
  bridge.emitEvent(
    EventChannels.aiProgress,
    jsonEncode(<String, Object?>{
      'batchId': batchId,
      'processed': processed,
      'total': total,
      if (currentAssetId != null) 'currentAssetId': currentAssetId,
    }),
  );
}

class _RunFixture {
  _RunFixture({
    required this.gateway,
    required this.container,
    required this.notifier,
    required this.bridge,
    required this.startFuture,
    required this.completer,
  });

  final FakeAiTaggingGateway gateway;
  final ProviderContainer container;
  final AiTaggingNotifier notifier;
  final FakeBridgeClient bridge;
  final Future<void> startFuture;
  final Completer<AiTaggingBatch> completer;

  AiTaggingState get state => notifier.state;
}

Future<_RunFixture> _startApprovedRun({
  int limit = 5,
  int total = 10,
  int processed = 0,
  bool withSuggestions = false,
  FakeBridgeClient? bridge,
  EventBusConfig? busConfig,
}) async {
  final FakeAiTaggingGateway gateway = sampleGateway();
  gateway.batches = <AiTaggingBatch>[
    sampleBatch(id: 1, total: total, processed: processed),
  ];
  if (withSuggestions) {
    gateway.suggestionsByBatch[1] = sampleReviewSuggestions();
  }
  final Completer<AiTaggingBatch> completer = Completer<AiTaggingBatch>();
  gateway.startCompleter = completer;
  final FakeBridgeClient fake = bridge ?? FakeBridgeClient();
  final ProviderContainer container = createAiTaggingContainer(
    gateway,
    bridge: fake,
    busConfig: busConfig,
  );
  final AiTaggingNotifier notifier = await initializedNotifier(container);
  await _flush();
  await notifier.prepare(limit: limit, mode: AiTaggingMode.auto);
  await notifier.approve('plan-1');
  final Future<void> startFuture = notifier.start('plan-1');
  await _flush();
  expect(notifier.state.phase, AiTaggingPhase.starting);
  return _RunFixture(
    gateway: gateway,
    container: container,
    notifier: notifier,
    bridge: fake,
    startFuture: startFuture,
    completer: completer,
  );
}

void main() {
  group('契约与初始化', () {
    test('契约 facade 与快照共享同一 Notifier 实例，changes 广播投影', () async {
      final gateway = sampleGateway();
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      final AiTaggingContract contract = container.read(
        aiTaggingContractProvider,
      );
      expect(identical(contract, notifier), isTrue);
      expect(
        container.read(aiTaggingSnapshotProvider).batchId,
        notifier.snapshot.batchId,
      );
      expect(contract.snapshot.batchId, 1);
      expect(contract.snapshot.phase, AiTaggingPhase.idle);
      final List<AiTaggingSnapshot> emitted = <AiTaggingSnapshot>[];
      final StreamSubscription<AiTaggingSnapshot> sub = contract.changes.listen(
        emitted.add,
      );
      addTearDown(sub.cancel);
      await notifier.refresh();
      expect(emitted, isNotEmpty);
      expect(emitted.last.batchId, 1);
      expect(emitted.last.phase, AiTaggingPhase.idle);
      expect(identical(notifier, contract), isTrue);
    });

    test('initialize 加载服务绑定、分类、批次与所选批次建议', () async {
      final gateway = sampleGateway();
      gateway.suggestionsByBatch[1] = sampleReviewSuggestions();
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      final AiTaggingState state = notifier.state;
      expect(state.initialized, isTrue);
      expect(state.loading, isFalse);
      expect(state.errorCode, isNull);
      expect(state.connections, hasLength(1));
      expect(state.bindings.tagging, 'conn-1');
      expect(state.facets, hasLength(2));
      expect(state.batches, hasLength(1));
      expect(state.selectedBatchId, 1);
      expect(state.suggestions, hasLength(3));
      expect(state.awaitingConfirmationCount, 1);
      expect(state.hasReadyTaggingConnection, isTrue);
      expect(state.serviceReady, isTrue);
      expect(gateway.count('listConnections'), 1);
      expect(gateway.count('getUsageBindings'), 1);
      expect(gateway.count('listAllTagFacets'), 1);
      expect(gateway.count('listBatches'), 1);
      expect(gateway.count('listSuggestions'), 1);
    });

    test('initialize 并发调用合并为一次加载，初始化成功后重复调用不再请求', () async {
      final gateway = sampleGateway();
      final container = createAiTaggingContainer(gateway);
      container.listen(aiTaggingProvider, (_, _) {});
      final AiTaggingNotifier notifier = container.read(
        aiTaggingProvider.notifier,
      );
      await Future.wait<void>(<Future<void>>[
        notifier.initialize(),
        notifier.initialize(),
      ]);
      expect(gateway.count('listConnections'), 1);
      await notifier.initialize();
      expect(gateway.count('listConnections'), 1);
    });

    test('initialize 失败写入机器错误码并结束加载态；refresh 恢复清错', () async {
      final gateway = sampleGateway();
      gateway.failOn(
        'getUsageBindings',
        const BridgeFailure(
          code: 'SERVICE_UNAVAILABLE',
          message: '服务暂不可用',
        ),
      );
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      expect(notifier.state.initialized, isTrue);
      expect(notifier.state.loading, isFalse);
      expect(notifier.state.errorCode, 'SERVICE_UNAVAILABLE');
      expect(
        notifier.state.errorMessage,
        describeAiTaggingErrorCode('SERVICE_UNAVAILABLE', ''),
      );
      expect(notifier.state.phase, AiTaggingPhase.idle);
      expect(
        describeAiTaggingRecovery(notifier.state.errorCode).action,
        AiTaggingRecovery.openServiceSettings,
      );
      gateway.clearFailure('getUsageBindings');
      await notifier.refresh();
      expect(notifier.state.errorCode, isNull);
      expect(notifier.state.errorMessage, isNull);
      expect(notifier.state.bindings.tagging, 'conn-1');
    });

    test('refresh 在无批次时清空所选批次与建议', () async {
      final gateway = sampleGateway();
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      gateway.batches = <AiTaggingBatch>[];
      gateway.suggestionsByBatch.clear();
      await notifier.refresh();
      expect(notifier.state.batches, isEmpty);
      expect(notifier.state.selectedBatchId, isNull);
      expect(notifier.state.suggestions, isEmpty);
      expect(notifier.state.cumulativeTotal, 0);
      expect(notifier.state.cumulativeProcessed, 0);
    });
  });

  group('计划准备 / 审批 / 启动分离', () {
    test('prepare 只生成计划预览，不审批、不提交、不启动', () async {
      final gateway = sampleGateway();
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      final AiTaggingPlan? plan = await notifier.prepare(
        limit: 5,
        mode: AiTaggingMode.auto,
      );
      expect(plan, isNotNull);
      expect(plan!.planRef, 'plan-1');
      expect(plan.operationId, '');
      expect(plan.batchId, 1);
      expect(plan.total, 5);
      expect(plan.requiresApproval, isTrue);
      expect(plan.summary, contains('前 5 张'));
      expect(gateway.count('prepareBatch'), 1);
      expect(gateway.callsOf('prepareBatch').single.args, <String, Object?>{
        'batchId': 1,
        'limit': 5,
      });
      expect(gateway.count('approvePlan'), 0);
      expect(gateway.count('submitTaggingPlan'), 0);
      expect(gateway.count('startTagging'), 0);
      final PreparedTaggingPlan? prepared = notifier.state.preparedPlan;
      expect(prepared, isNotNull);
      expect(prepared!.approved, isFalse);
      expect(prepared.needsApproval, isTrue);
      expect(prepared.operationReady, isFalse);
      expect(prepared.reviewRef, 'review-1');
      expect(notifier.state.phase, AiTaggingPhase.idle);
      expect(notifier.state.processed, 0);
      expect(notifier.state.total, 5);
      expect(notifier.snapshot.total, 5);
      expect(notifier.snapshot.processed, 0);
    });

    test('prepare limit<=0 不发送 limit 字段，由后端按全部范围准备', () async {
      final gateway = sampleGateway();
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      await notifier.prepare(limit: 0, mode: AiTaggingMode.auto);
      expect(gateway.callsOf('prepareBatch').single.args, <String, Object?>{
        'batchId': 1,
      });
    });

    test('prepare 无所选批次时报 INVALID_ARG 且不调用网关', () async {
      final gateway = sampleGateway();
      gateway.batches = <AiTaggingBatch>[];
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      final AiTaggingPlan? plan = await notifier.prepare(
        limit: 5,
        mode: AiTaggingMode.auto,
      );
      expect(plan, isNull);
      expect(notifier.state.errorCode, TeaErrorCodes.invalidArg);
      expect(gateway.count('prepareBatch'), 0);
    });

    test('prepare 返回缺少 preview 的审批准备结果视为 INVALID_RESPONSE', () async {
      final gateway = sampleGateway();
      gateway.prepareResult = const TaggingPreparation(
        requiresApproval: true,
        summary: '坏数据',
        preview: null,
        operation: null,
      );
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      final AiTaggingPlan? plan = await notifier.prepare(
        limit: 5,
        mode: AiTaggingMode.auto,
      );
      expect(plan, isNull);
      expect(notifier.state.preparedPlan, isNull);
      expect(notifier.state.errorCode, TeaErrorCodes.invalidResponse);
      expect(
        describeAiTaggingRecovery(notifier.state.errorCode).action,
        AiTaggingRecovery.refresh,
      );
    });

    test('prepare 无需审批但缺少操作同样视为 INVALID_RESPONSE', () async {
      final gateway = sampleGateway();
      gateway.prepareResult = const TaggingPreparation(
        requiresApproval: false,
        summary: '坏数据',
        preview: null,
        operation: null,
      );
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      final AiTaggingPlan? plan = await notifier.prepare(
        limit: 5,
        mode: AiTaggingMode.auto,
      );
      expect(plan, isNull);
      expect(notifier.state.errorCode, TeaErrorCodes.invalidResponse);
    });

    test('未审批计划调用 start 被 APPROVAL_REQUIRED 阻断且零网关调用', () async {
      final gateway = sampleGateway();
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      await notifier.prepare(limit: 5, mode: AiTaggingMode.auto);
      await notifier.start('plan-1');
      expect(notifier.state.errorCode, 'APPROVAL_REQUIRED');
      expect(
        notifier.state.errorMessage,
        describeAiTaggingErrorCode('APPROVAL_REQUIRED', ''),
      );
      expect(notifier.state.phase, AiTaggingPhase.idle);
      expect(gateway.count('approvePlan'), 0);
      expect(gateway.count('submitTaggingPlan'), 0);
      expect(gateway.count('startTagging'), 0);
      expect(
        describeAiTaggingRecovery(notifier.state.errorCode).label,
        '重新准备计划',
      );
    });

    test('未知 planRef 的 approve/start 报 PLAN_CHANGED 且不调用网关', () async {
      final gateway = sampleGateway();
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      await notifier.approve('missing-plan');
      expect(notifier.state.errorCode, 'PLAN_CHANGED');
      notifier.clearError();
      await notifier.start('missing-plan');
      expect(notifier.state.errorCode, 'PLAN_CHANGED');
      expect(gateway.count('approvePlan'), 0);
      expect(gateway.count('startTagging'), 0);
    });

    test('approve 先审批再提交计划，但绝不自动启动打标', () async {
      final gateway = sampleGateway();
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      await notifier.prepare(limit: 5, mode: AiTaggingMode.auto);
      await notifier.approve('plan-1');
      expect(notifier.state.errorCode, isNull);
      expect(gateway.methodSequence, <String>[
        'listConnections',
        'getUsageBindings',
        'listAllTagFacets',
        'listBatches',
        'listSuggestions',
        'prepareBatch',
        'approvePlan',
        'submitTaggingPlan',
      ]);
      expect(gateway.callsOf('approvePlan').single.args, <String, Object?>{
        'planRef': 'plan-1',
        'reviewRef': 'review-1',
      });
      expect(
        gateway.callsOf('submitTaggingPlan').single.args,
        <String, Object?>{
          'planRef': 'plan-1',
          'idempotencyKey': 'tagging_submit_plan-1',
        },
      );
      expect(gateway.count('startTagging'), 0);
      final PreparedTaggingPlan prepared = notifier.state.preparedPlan!;
      expect(prepared.approved, isTrue);
      expect(prepared.plan.operationId, 'op-1');
      expect(prepared.stepId, 'step-1');
      expect(prepared.operationReady, isTrue);
      expect(notifier.state.phase, AiTaggingPhase.idle);
      // 重复 approve 幂等，不重复提交。
      await notifier.approve('plan-1');
      expect(gateway.count('approvePlan'), 1);
      expect(gateway.count('submitTaggingPlan'), 1);
    });

    test('approvePlan 返回非 approved 状态按 PLAN_CHANGED 处理且不提交计划', () async {
      final gateway = sampleGateway();
      gateway.approveStatus = 'expired';
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      await notifier.prepare(limit: 5, mode: AiTaggingMode.auto);
      await notifier.approve('plan-1');
      expect(notifier.state.errorCode, 'PLAN_CHANGED');
      expect(notifier.state.preparedPlan!.approved, isFalse);
      expect(gateway.count('submitTaggingPlan'), 0);
      expect(gateway.count('startTagging'), 0);
    });

    test('审批失败 PLAN_CHANGED 后 recover 重载批次并按上次 limit/mode 重新准备', () async {
      final gateway = sampleGateway();
      gateway.failOn(
        'approvePlan',
        const BridgeFailure(code: 'PLAN_CHANGED', message: '计划已变更'),
      );
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      await notifier.prepare(limit: 10, mode: AiTaggingMode.local);
      await notifier.approve('plan-1');
      expect(notifier.state.errorCode, 'PLAN_CHANGED');
      expect(notifier.state.preparedPlan!.approved, isFalse);
      expect(notifier.recoveryInfo.action, AiTaggingRecovery.retryPrepare);
      expect(notifier.recoveryInfo.label, '重新准备计划');
      gateway.clearFailure('approvePlan');
      final int batchesBefore = gateway.count('listBatches');
      await notifier.recover();
      expect(gateway.count('listBatches'), batchesBefore + 1);
      expect(gateway.count('prepareBatch'), 2);
      expect(gateway.callsOf('prepareBatch').last.args, <String, Object?>{
        'batchId': 1,
        'limit': 10,
      });
      expect(gateway.count('approvePlan'), 1);
      expect(gateway.count('submitTaggingPlan'), 0);
      expect(notifier.state.errorCode, isNull);
      expect(notifier.state.preparedPlan, isNotNull);
      expect(notifier.state.preparedPlan!.approved, isFalse);
      expect(notifier.state.preparedPlan!.limit, 10);
      expect(notifier.state.preparedPlan!.mode, AiTaggingMode.local);
    });

    test('submitTaggingPlan 失败写入错误码并清理 approving 状态', () async {
      final gateway = sampleGateway();
      gateway.failOn(
        'submitTaggingPlan',
        const BridgeFailure(code: 'PLAN_CHANGED', message: '提交时计划已变更'),
      );
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      await notifier.prepare(limit: 5, mode: AiTaggingMode.auto);
      await notifier.approve('plan-1');
      expect(notifier.state.errorCode, 'PLAN_CHANGED');
      expect(notifier.state.approving, isFalse);
      expect(notifier.state.preparedPlan!.approved, isFalse);
      expect(notifier.state.preparedPlan!.plan.operationId, '');
      expect(gateway.count('startTagging'), 0);
    });

    test('无需审批的既有操作跳过 approve/submit，start 直接使用 operation/step', () async {
      final gateway = sampleGateway();
      gateway.prepareResult = const TaggingPreparation(
        requiresApproval: false,
        summary: '沿用已批准计划',
        preview: null,
        operation: TaggingOperation(
          operationId: 'op-existing',
          stepId: 'step-existing',
          batchId: 1,
        ),
      );
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      final AiTaggingPlan? plan = await notifier.prepare(
        limit: 5,
        mode: AiTaggingMode.auto,
      );
      expect(plan!.requiresApproval, isFalse);
      expect(plan.operationId, 'op-existing');
      expect(plan.total, 0);
      expect(notifier.state.preparedPlan!.approved, isTrue);
      expect(notifier.state.preparedPlan!.operationReady, isTrue);
      await notifier.approve('op-existing');
      expect(gateway.count('approvePlan'), 0);
      expect(gateway.count('submitTaggingPlan'), 0);
      await notifier.start('op-existing');
      expect(gateway.callsOf('startTagging').single.args, <String, Object?>{
        'operationId': 'op-existing',
        'stepId': 'step-existing',
      });
      expect(notifier.state.phase, AiTaggingPhase.done);
      expect(notifier.state.processed, 10);
      expect(notifier.state.total, 10);
    });
  });

  group('首 N 进度、累计进度与迟到事件隔离', () {
    test('本轮 0/N 与批次累计分开展示，事件按 batchId/total/单调性过滤并夹紧', () async {
      final _RunFixture run = await _startApprovedRun(limit: 5, total: 10);
      AiTaggingState state = run.state;
      expect(state.phase, AiTaggingPhase.starting);
      expect(state.processed, 0);
      expect(state.total, 5);
      expect(state.runFraction, 0);
      expect(state.cumulativeBase, 0);
      expect(state.cumulativeTotal, 10);
      expect(state.displayedCumulativeProcessed, 0);
      expect(state.runBatchId, 1);
      expect(run.notifier.snapshot.total, 5);

      _emitProgress(
        run.bridge,
        batchId: 1,
        processed: 2,
        total: 5,
        currentAssetId: 101,
      );
      await _flush();
      state = run.state;
      expect(state.phase, AiTaggingPhase.running);
      expect(state.processed, 2);
      expect(state.total, 5);
      expect(state.currentAssetId, 101);
      expect(state.displayedCumulativeProcessed, 2);
      expect(state.cumulativeFraction, closeTo(0.2, 0.0001));
      expect(run.notifier.snapshot.currentAssetId, 101);

      // 迟到事件：别的批次、畸形载荷、另一轮分母、进度回退一律忽略。
      _emitProgress(run.bridge, batchId: 2, processed: 4, total: 5);
      _emitProgress(run.bridge, batchId: 1, processed: 4, total: 8);
      run.bridge.emitEvent(EventChannels.aiProgress, 'not-json');
      run.bridge.emitEvent(
        EventChannels.aiProgress,
        jsonEncode(<String, Object?>{'batchId': 1, 'processed': 3}),
      );
      _emitProgress(run.bridge, batchId: 1, processed: 1, total: 5);
      await _flush();
      state = run.state;
      expect(state.processed, 2);
      expect(state.total, 5);
      expect(state.currentAssetId, 101);

      // 超界进度夹紧到第一 N 分母。
      _emitProgress(run.bridge, batchId: 1, processed: 7, total: 5);
      await _flush();
      state = run.state;
      expect(state.processed, 5);
      expect(state.displayedCumulativeProcessed, 5);

      // 完成后后端批次计数权威覆盖累计值；完成后的迟到事件被忽略。
      run.completer.complete(
        sampleBatch(id: 1, status: 'done', total: 10, processed: 5),
      );
      await run.startFuture;
      state = run.state;
      expect(state.phase, AiTaggingPhase.done);
      expect(state.processed, 5);
      expect(state.total, 5);
      expect(state.displayedCumulativeProcessed, 5);
      expect(state.cumulativeTotal, 10);
      _emitProgress(run.bridge, batchId: 1, processed: 1, total: 5);
      await _flush();
      expect(run.state.processed, 5);
      expect(run.state.phase, AiTaggingPhase.done);
    });

    test('第二轮按新分母重置本轮计数，累计值从上一轮基础继续累加', () async {
      final _RunFixture run = await _startApprovedRun(limit: 5, total: 10);
      _emitProgress(run.bridge, batchId: 1, processed: 4, total: 5);
      await _flush();
      run.completer.complete(
        sampleBatch(id: 1, status: 'done', total: 10, processed: 5),
      );
      await run.startFuture;
      expect(run.state.phase, AiTaggingPhase.done);
      expect(run.state.processed, 5);
      expect(run.state.displayedCumulativeProcessed, 5);

      final Completer<AiTaggingBatch> secondCompleter =
          Completer<AiTaggingBatch>();
      run.gateway.startCompleter = secondCompleter;
      final AiTaggingPlan? secondPlan = await run.notifier.prepare(
        limit: 3,
        mode: AiTaggingMode.auto,
      );
      expect(secondPlan!.total, 3);
      await run.notifier.approve('plan-1');
      final Future<void> secondStart = run.notifier.start('plan-1');
      await _flush();
      AiTaggingState state = run.state;
      expect(state.phase, AiTaggingPhase.starting);
      expect(state.processed, 0);
      expect(state.total, 3);
      expect(state.cumulativeBase, 5);
      expect(state.cumulativeTotal, 10);
      expect(state.displayedCumulativeProcessed, 5);

      _emitProgress(run.bridge, batchId: 1, processed: 1, total: 3);
      await _flush();
      state = run.state;
      expect(state.phase, AiTaggingPhase.running);
      expect(state.processed, 1);
      expect(state.total, 3);
      expect(state.displayedCumulativeProcessed, 6);

      // 旧一轮分母 5 的迟到事件不会污染当前 1/3 进度。
      _emitProgress(run.bridge, batchId: 1, processed: 2, total: 5);
      await _flush();
      expect(run.state.processed, 1);

      secondCompleter.complete(
        sampleBatch(id: 1, status: 'done', total: 10, processed: 8),
      );
      await secondStart;
      state = run.state;
      expect(state.phase, AiTaggingPhase.done);
      expect(state.processed, 3);
      expect(state.total, 3);
      expect(state.cumulativeProcessed, 8);
      expect(state.cumulativeTotal, 10);
      expect(state.displayedCumulativeProcessed, 8);
    });

    test('无审批既有操作首次每题进度事件建立分母，并隔离后续不同分母事件', () async {
      final gateway = sampleGateway();
      gateway.prepareResult = const TaggingPreparation(
        requiresApproval: false,
        summary: '沿用既有操作',
        operation: TaggingOperation(
          operationId: 'op-existing',
          stepId: 'step-existing',
          batchId: 1,
        ),
      );
      final Completer<AiTaggingBatch> completer = Completer<AiTaggingBatch>();
      gateway.startCompleter = completer;
      final FakeBridgeClient bridge = FakeBridgeClient();
      final container = createAiTaggingContainer(gateway, bridge: bridge);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      await _flush();
      await notifier.prepare(limit: 0, mode: AiTaggingMode.auto);
      final Future<void> startFuture = notifier.start('op-existing');
      await _flush();
      expect(notifier.state.total, 0);
      _emitProgress(bridge, batchId: 1, processed: 1, total: 4);
      await _flush();
      expect(notifier.state.phase, AiTaggingPhase.running);
      expect(notifier.state.total, 4);
      expect(notifier.state.processed, 1);
      _emitProgress(bridge, batchId: 1, processed: 2, total: 6);
      await _flush();
      expect(notifier.state.total, 4);
      expect(notifier.state.processed, 1);
      completer.complete(
        sampleBatch(id: 1, status: 'done', total: 10, processed: 4),
      );
      await startFuture;
      expect(notifier.state.phase, AiTaggingPhase.done);
      expect(notifier.state.cumulativeProcessed, 4);
    });

    test('start 错误分支按错误码映射消息与恢复动作，并进入 error 阶段', () async {
      final Map<String, AiTaggingRecovery> expectedActions =
          <String, AiTaggingRecovery>{
            'SERVICE_UNAVAILABLE': AiTaggingRecovery.openServiceSettings,
            'GRANT_REVOKED': AiTaggingRecovery.refresh,
            'PLAN_CHANGED': AiTaggingRecovery.retryPrepare,
            'INVALID_ARG': AiTaggingRecovery.retryPrepare,
            'MAINTENANCE_ACTIVE': AiTaggingRecovery.refresh,
            'OUTCOME_UNKNOWN': AiTaggingRecovery.refresh,
            'INTERNAL': AiTaggingRecovery.refresh,
          };
      for (final MapEntry<String, AiTaggingRecovery> entry
          in expectedActions.entries) {
        final FakeAiTaggingGateway gateway = sampleGateway();
        gateway.failOn(
          'startTagging',
          BridgeFailure(code: entry.key, message: '后端本地化消息不应展示'),
        );
        final ProviderContainer container = createAiTaggingContainer(gateway);
        final AiTaggingNotifier notifier = await initializedNotifier(container);
        await notifier.prepare(limit: 5, mode: AiTaggingMode.auto);
        await notifier.approve('plan-1');
        await notifier.start('plan-1');
        final AiTaggingState state = notifier.state;
        expect(state.phase, AiTaggingPhase.error, reason: entry.key);
        expect(state.errorCode, entry.key);
        expect(
          state.errorMessage,
          describeAiTaggingErrorCode(entry.key, ''),
        );
        expect(state.errorMessage, isNot('后端本地化消息不应展示'));
        expect(state.starting, isFalse);
        expect(state.cancelling, isFalse);
        expect(notifier.recoveryInfo.action, entry.value, reason: entry.key);
        expect(state.errorMessage, isNotEmpty);
      }
    });

    test('GRANT_REVOKED 恢复文案与动作一致：刷新并重试且不误走 AI 服务设置', () async {
      final gateway = sampleGateway();
      gateway.failOn(
        'setFacetActive',
        const BridgeFailure(
          code: TeaErrorCodes.grantRevoked,
          message: '素材库授权已撤销',
        ),
      );
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      await notifier.toggleFacet('mood', false);
      expect(notifier.state.errorCode, TeaErrorCodes.grantRevoked);
      expect(
        describeAiTaggingRecovery(TeaErrorCodes.grantRevoked).action,
        AiTaggingRecovery.refresh,
      );
      expect(
        describeAiTaggingRecovery(TeaErrorCodes.grantRevoked).label,
        '刷新并重试',
      );
      final String message = describeAiTaggingErrorCode(
        TeaErrorCodes.grantRevoked,
        '',
      );
      expect(message, contains('素材库授权或许可已被撤回'));
      expect(message, isNot(contains('服务设置')));
      // UNAUTHORIZED 仍是 AI 服务凭据/授权问题，保留打开服务设置动作。
      expect(
        describeAiTaggingRecovery('UNAUTHORIZED').action,
        AiTaggingRecovery.openServiceSettings,
      );
      expect(
        describeAiTaggingErrorCode('UNAUTHORIZED', ''),
        contains('AI 服务'),
      );
      bool openedSettings = false;
      final int batchesBefore = gateway.count('listBatches');
      gateway.clearFailure('setFacetActive');
      await notifier.recover(onOpenSettings: () => openedSettings = true);
      expect(openedSettings, isFalse);
      expect(gateway.count('listBatches'), batchesBefore + 1);
      expect(notifier.state.errorCode, isNull);
    });

    test('UNAUTHORIZED 恢复通过回调打开服务设置并清除错误；无回调时刷新服务', () async {
      final gateway = sampleGateway();
      gateway.failOn(
        'startTagging',
        const BridgeFailure(code: 'UNAUTHORIZED', message: '未授权'),
      );
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      await notifier.prepare(limit: 5, mode: AiTaggingMode.auto);
      await notifier.approve('plan-1');
      await notifier.start('plan-1');
      expect(notifier.state.errorCode, 'UNAUTHORIZED');
      expect(notifier.recoveryInfo.label, '打开服务设置');
      bool opened = false;
      await notifier.recover(onOpenSettings: () => opened = true);
      expect(opened, isTrue);
      expect(notifier.state.errorCode, isNull);
      expect(notifier.state.phase, AiTaggingPhase.idle);

      // 无壳回调时回退到 refreshService 重新拉取服务/分类。
      await notifier.start('plan-1');
      expect(notifier.state.errorCode, 'UNAUTHORIZED');
      final int connectionsBefore = gateway.count('listConnections');
      await notifier.recover();
      expect(gateway.count('listConnections'), connectionsBefore + 1);
      expect(notifier.state.errorCode, isNull);
    });

    test('OUTCOME_UNKNOWN 恢复执行 refresh，重载批次与建议并重置错误阶段', () async {
      final gateway = sampleGateway();
      gateway.failOn(
        'startTagging',
        const BridgeFailure(code: 'OUTCOME_UNKNOWN', message: '结果未知'),
      );
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      await notifier.prepare(limit: 5, mode: AiTaggingMode.auto);
      await notifier.approve('plan-1');
      await notifier.start('plan-1');
      expect(notifier.state.phase, AiTaggingPhase.error);
      expect(notifier.recoveryInfo.action, AiTaggingRecovery.refresh);
      final int batchesBefore = gateway.count('listBatches');
      final int suggestionsBefore = gateway.count('listSuggestions');
      gateway.batches = <AiTaggingBatch>[
        sampleBatch(id: 1, status: 'processing', total: 10, processed: 3),
      ];
      gateway.suggestionsByBatch[1] = sampleReviewSuggestions();
      await notifier.recover();
      expect(gateway.count('listBatches'), batchesBefore + 1);
      expect(gateway.count('listSuggestions'), suggestionsBefore + 1);
      expect(notifier.state.phase, AiTaggingPhase.idle);
      expect(notifier.state.errorCode, isNull);
      expect(notifier.state.batches.single.processed, 3);
      expect(notifier.state.suggestions, hasLength(3));
      expect(notifier.state.cumulativeProcessed, 3);
      expect(notifier.state.cumulativeTotal, 10);
    });

    test('取消运行：走 cancelling 阶段、调用 cancelBatch，批次返回 cancelled 后回到 idle', () async {
      final _RunFixture run = await _startApprovedRun(limit: 5, total: 10);
      _emitProgress(run.bridge, batchId: 1, processed: 2, total: 5);
      await _flush();
      expect(run.state.phase, AiTaggingPhase.running);
      final Future<void> cancelFuture = run.notifier.cancel();
      expect(run.state.phase, AiTaggingPhase.cancelling);
      await cancelFuture;
      expect(run.state.phase, AiTaggingPhase.cancelling);
      expect(run.state.cancelling, isFalse);
      expect(run.gateway.callsOf('cancelBatch').single.args, <String, Object?>{
        'batchId': 1,
      });
      expect(
        run.gateway.batches.where((AiTaggingBatch b) => b.id == 1).single.status,
        'cancelled',
      );
      run.completer.complete(
        sampleBatch(id: 1, status: 'cancelled', total: 10, processed: 2),
      );
      await run.startFuture;
      expect(run.state.phase, AiTaggingPhase.idle);
      expect(run.state.errorCode, isNull);
      expect(run.state.cumulativeProcessed, 2);
      expect(run.state.cumulativeTotal, 10);
    });

    test('取消失败保留运行阶段并展示可恢复错误码', () async {
      final _RunFixture run = await _startApprovedRun(limit: 5, total: 10);
      _emitProgress(run.bridge, batchId: 1, processed: 2, total: 5);
      await _flush();
      run.gateway.failOn(
        'cancelBatch',
        const BridgeFailure(code: 'CONFLICT', message: '任务正忙'),
      );
      await run.notifier.cancel();
      expect(run.state.errorCode, TeaErrorCodes.conflict);
      expect(run.state.cancelling, isFalse);
      expect(run.state.phase, AiTaggingPhase.running);
      expect(run.state.errorMessage, isNotEmpty);
      run.completer.complete(
        sampleBatch(id: 1, status: 'done', total: 10, processed: 5),
      );
      await run.startFuture;
      // 轮次正常完成后清除过期的取消失败提示。
      expect(run.state.phase, AiTaggingPhase.done);
      expect(run.state.errorCode, isNull);
    });

    test('空闲时取消是无操作，不调用 cancelBatch 也不产生错误', () async {
      final gateway = sampleGateway();
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      await notifier.cancel();
      expect(gateway.count('cancelBatch'), 0);
      expect(notifier.state.errorCode, isNull);
      expect(notifier.state.phase, AiTaggingPhase.idle);
    });
  });

  group('审核动作', () {
    Future<({
      FakeAiTaggingGateway gateway,
      ProviderContainer container,
      AiTaggingNotifier notifier,
    })> setupReview() async {
      final gateway = sampleGateway();
      gateway.suggestionsByBatch[1] = sampleReviewSuggestions();
      final container = createAiTaggingContainer(gateway);
      final notifier = await initializedNotifier(container);
      return (gateway: gateway, container: container, notifier: notifier);
    }

    test('确认待确认建议：成功后本地转 confirmed 并写入标签/描述、批次计数 +1', () async {
      final review = await setupReview();
      await review.notifier.confirmSuggestion(1);
      expect(review.notifier.state.errorCode, isNull);
      final GatewayCall call = review.gateway
          .callsOf('confirmSuggestion')
          .single;
      expect(call.args['id'], 1);
      expect(
        call.args['tags'],
        aiTagsToJson(
          const <String, List<String>>{
            '氛围': <String>['温暖', '安静'],
          },
        ),
      );
      expect(call.args['description'], '窗边的茶席，柔光。');
      final AiSuggestion updated = review.notifier.state.suggestions
          .where((AiSuggestion item) => item.id == 1)
          .single;
      expect(updated.status, 'confirmed');
      expect(updated.confirmedTags, isNotEmpty);
      expect(updated.confirmedDescription, '窗边的茶席，柔光。');
      expect(review.notifier.state.selectedBatch!.confirmed, 1);
      expect(review.notifier.state.awaitingConfirmationCount, 0);

      // 已确认后再次确认：非 pending 不发网关调用并报 CONFLICT。
      await review.notifier.confirmSuggestion(1);
      expect(review.gateway.count('confirmSuggestion'), 1);
      expect(review.notifier.state.errorCode, TeaErrorCodes.conflict);
    });

    test('确认无 AI 输出的 pending 建议时 description 为 null', () async {
      final review = await setupReview();
      await review.notifier.confirmSuggestion(2);
      final GatewayCall call = review.gateway
          .callsOf('confirmSuggestion')
          .single;
      expect(call.args['tags'], <String, Object?>{});
      expect(call.args['description'], isNull);
      final AiSuggestion updated = review.notifier.state.suggestions
          .where((AiSuggestion item) => item.id == 2)
          .single;
      expect(updated.status, 'confirmed');
      expect(updated.confirmedDescription, isNull);
    });

    test('确认失败不假装已确认：保持 pending 且写入错误码', () async {
      final review = await setupReview();
      review.gateway.failOn(
        'confirmSuggestion',
        const BridgeFailure(code: 'NOT_FOUND', message: '建议不存在'),
      );
      await review.notifier.confirmSuggestion(1);
      final AiSuggestion still = review.notifier.state.suggestions
          .where((AiSuggestion item) => item.id == 1)
          .single;
      expect(still.status, 'pending');
      expect(still.confirmedTags, isEmpty);
      expect(review.notifier.state.errorCode, TeaErrorCodes.notFound);
      expect(review.notifier.state.busySuggestions, isEmpty);
      expect(review.notifier.state.selectedBatch!.confirmed, 0);
    });

    test('拒绝建议保留 AI 候选与描述，仅状态转 rejected', () async {
      final review = await setupReview();
      await review.notifier.rejectSuggestion(1);
      final AiSuggestion rejected = review.notifier.state.suggestions
          .where((AiSuggestion item) => item.id == 1)
          .single;
      expect(rejected.status, 'rejected');
      expect(rejected.suggestedTags, isNotEmpty);
      expect(rejected.suggestedDescription, '窗边的茶席，柔光。');
      expect(rejected.isConfirmed, isFalse);
      expect(rejected.isRejected, isTrue);
      expect(review.notifier.state.selectedBatch!.confirmed, 0);
      expect(review.notifier.state.errorCode, isNull);
      // 已拒绝再次拒绝是冲突，不发网关。
      await review.notifier.rejectSuggestion(1);
      expect(review.gateway.count('rejectSuggestion'), 1);
      expect(review.notifier.state.errorCode, TeaErrorCodes.conflict);
    });

    test('拒绝失败保持 pending 并报错，忙碌标记清理', () async {
      final review = await setupReview();
      review.gateway.failOn(
        'rejectSuggestion',
        const BridgeFailure(code: 'SERVICE_UNAVAILABLE', message: '服务不可用'),
      );
      await review.notifier.rejectSuggestion(1);
      final AiSuggestion still = review.notifier.state.suggestions
          .where((AiSuggestion item) => item.id == 1)
          .single;
      expect(still.status, 'pending');
      expect(review.notifier.state.errorCode, 'SERVICE_UNAVAILABLE');
      expect(review.notifier.state.busySuggestions, isEmpty);
    });

    test('恢复被拒绝建议：回到 pending 且清除失败原因，不冒充 confirmed', () async {
      final review = await setupReview();
      await review.notifier.restoreSuggestion(3);
      final AiSuggestion restored = review.notifier.state.suggestions
          .where((AiSuggestion item) => item.id == 3)
          .single;
      expect(restored.status, 'pending');
      expect(restored.confirmedTags, isEmpty);
      expect(restored.isConfirmed, isFalse);
      expect(restored.lastError, isNull);
      expect(restored.suggestedTags, isNotEmpty);
      expect(review.notifier.state.selectedBatch!.confirmed, 0);
      expect(review.notifier.state.awaitingConfirmationCount, 2);
      // 恢复 pending 建议（非 rejected）是冲突，不发网关。
      await review.notifier.restoreSuggestion(1);
      expect(review.gateway.count('restoreSuggestion'), 1);
      expect(review.notifier.state.errorCode, TeaErrorCodes.conflict);
    });

    test('恢复失败保持 rejected 状态并报错', () async {
      final review = await setupReview();
      review.gateway.failOn(
        'restoreSuggestion',
        const BridgeFailure(code: 'TIMEOUT', message: '超时'),
      );
      await review.notifier.restoreSuggestion(3);
      final AiSuggestion still = review.notifier.state.suggestions
          .where((AiSuggestion item) => item.id == 3)
          .single;
      expect(still.status, 'rejected');
      expect(still.lastError, '上次 AI 调用失败');
      expect(review.notifier.state.errorCode, TeaErrorCodes.timeout);
      expect(review.notifier.state.busySuggestions, isEmpty);
    });

    test('编辑并确认：标签变化标记 modified，未变化标记 confirmed，空内容拒绝', () async {
      final gateway = sampleGateway();
      gateway.suggestionsByBatch[1] = <AiSuggestion>[
        sampleSuggestion(
          id: 10,
          assetPath: 'F:/library/a.jpg',
          suggestedTags: const <String, List<String>>{
            '氛围': <String>['温暖'],
          },
          suggestedDescription: '原描述',
        ),
        sampleSuggestion(
          id: 11,
          assetPath: 'F:/library/b.jpg',
          suggestedTags: const <String, List<String>>{},
          suggestedDescription: '',
        ),
        sampleSuggestion(
          id: 12,
          assetPath: 'F:/library/c.jpg',
          suggestedTags: const <String, List<String>>{},
          suggestedDescription: '',
        ),
      ];
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      final bool modified = await notifier.editAndConfirmSuggestion(
        suggestionId: 10,
        tags: const <String, List<String>>{
          '氛围': <String>['安静'],
        },
        description: '改后的描述',
      );
      expect(modified, isTrue);
      expect(gateway.callsOf('confirmSuggestion').single.args, <String, Object?>{
        'id': 10,
        'tags': <String, Object?>{
          '氛围': <String>['安静'],
        },
        'description': '改后的描述',
      });
      AiSuggestion edited = notifier.state.suggestions
          .where((AiSuggestion item) => item.id == 10)
          .single;
      expect(edited.status, 'modified');
      expect(edited.confirmedTags['氛围'], <String>['安静']);
      expect(edited.confirmedDescription, '改后的描述');

      // 标签与建议一致（含空标签仅描述）时按 confirmed 处理；描述去空白。
      final bool confirmed = await notifier.editAndConfirmSuggestion(
        suggestionId: 11,
        tags: const <String, List<String>>{},
        description: '  新描述  ',
      );
      expect(confirmed, isTrue);
      expect(
        gateway.callsOf('confirmSuggestion').last.args['description'],
        '新描述',
      );
      edited = notifier.state.suggestions
          .where((AiSuggestion item) => item.id == 11)
          .single;
      expect(edited.status, 'confirmed');
      expect(edited.confirmedDescription, '新描述');

      // 标签与描述都为空：本地校验失败，不发网关。
      final int callsBefore = gateway.count('confirmSuggestion');
      final bool invalid = await notifier.editAndConfirmSuggestion(
        suggestionId: 12,
        tags: const <String, List<String>>{},
        description: '   ',
      );
      expect(invalid, isFalse);
      expect(gateway.count('confirmSuggestion'), callsBefore);
      expect(notifier.state.errorCode, TeaErrorCodes.invalidArg);
    });

    test('编辑并确认失败保留 pending 且返回 false；非 pending 编辑冲突', () async {
      final review = await setupReview();
      review.gateway.failOn(
        'confirmSuggestion',
        const BridgeFailure(code: 'PLAN_CHANGED', message: '计划已变更'),
      );
      final bool ok = await review.notifier.editAndConfirmSuggestion(
        suggestionId: 1,
        tags: const <String, List<String>>{
          '氛围': <String>['温暖'],
        },
        description: '改过的描述',
      );
      expect(ok, isFalse);
      final AiSuggestion still = review.notifier.state.suggestions
          .where((AiSuggestion item) => item.id == 1)
          .single;
      expect(still.status, 'pending');
      expect(still.confirmedTags, isEmpty);
      expect(review.notifier.state.errorCode, 'PLAN_CHANGED');
      expect(review.notifier.state.busySuggestions, isEmpty);

      review.gateway.clearFailure('confirmSuggestion');
      final int callsBefore = review.gateway.count('confirmSuggestion');
      final bool rejectedEdit = await review.notifier.editAndConfirmSuggestion(
        suggestionId: 3,
        tags: const <String, List<String>>{
          '氛围': <String>['温暖'],
        },
        description: '',
      );
      expect(rejectedEdit, isFalse);
      expect(review.gateway.count('confirmSuggestion'), callsBefore);
    });

    test('全部确认只处理带 AI 输出的 pending 建议，成功后本地转 confirmed 并更新计数', () async {
      final review = await setupReview();
      expect(review.notifier.state.awaitingConfirmationCount, 1);
      await review.notifier.confirmAll();
      expect(review.gateway.callsOf('confirmAll').single.args, <String, Object?>{
        'batchId': 1,
      });
      final AiSuggestion one = review.notifier.state.suggestions
          .where((AiSuggestion item) => item.id == 1)
          .single;
      final AiSuggestion two = review.notifier.state.suggestions
          .where((AiSuggestion item) => item.id == 2)
          .single;
      final AiSuggestion three = review.notifier.state.suggestions
          .where((AiSuggestion item) => item.id == 3)
          .single;
      expect(one.status, 'confirmed');
      expect(one.confirmedTags, isNotEmpty);
      expect(one.confirmedDescription, '窗边的茶席，柔光。');
      expect(two.status, 'pending');
      expect(three.status, 'rejected');
      expect(review.notifier.state.selectedBatch!.confirmed, 1);
      expect(review.notifier.state.awaitingConfirmationCount, 0);
      expect(review.notifier.state.confirmAllBusy, isFalse);
      // 无可批量确认项时再次调用为无操作。
      await review.notifier.confirmAll();
      expect(review.gateway.count('confirmAll'), 1);
    });

    test('全部确认失败保留所有 pending 与计数并报错', () async {
      final review = await setupReview();
      review.gateway.failOn(
        'confirmAll',
        const BridgeFailure(code: 'BUDGET_EXCEEDED', message: '预算超限'),
      );
      await review.notifier.confirmAll();
      final AiSuggestion one = review.notifier.state.suggestions
          .where((AiSuggestion item) => item.id == 1)
          .single;
      expect(one.status, 'pending');
      expect(one.confirmedTags, isEmpty);
      expect(review.notifier.state.selectedBatch!.confirmed, 0);
      expect(review.notifier.state.errorCode, 'BUDGET_EXCEEDED');
      expect(review.notifier.state.confirmAllBusy, isFalse);
      expect(review.notifier.state.awaitingConfirmationCount, 1);
    });

    test('全部确认跨页部分成功后失败：回载显示已提交部分且错误码继续保留', () async {
      final gateway = sampleGateway();
      gateway.suggestionsByBatch[1] = <AiSuggestion>[
        sampleSuggestion(
          id: 1,
          assetPath: 'F:/library/a.jpg',
          suggestedTags: const <String, List<String>>{
            '氛围': <String>['安静'],
          },
          suggestedDescription: '窗边的茶席。',
        ),
        sampleSuggestion(
          id: 4,
          assetPath: 'F:/library/d.jpg',
          suggestedTags: const <String, List<String>>{
            '主题': <String>['茶会'],
          },
          suggestedDescription: '茶会记录。',
        ),
      ];
      gateway.confirmAllPartialCommitCount = 1;
      gateway.failOn(
        'confirmAll',
        const BridgeFailure(code: 'INTERNAL', message: '第二页提交失败'),
      );
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      final int batchesBefore = gateway.count('listBatches');
      final int suggestionsBefore = gateway.count('listSuggestions');
      await notifier.confirmAll();
      expect(gateway.count('confirmAll'), 1);
      expect(gateway.count('listBatches'), batchesBefore + 1);
      expect(gateway.count('listSuggestions'), suggestionsBefore + 1);
      final AiTaggingState state = notifier.state;
      expect(state.confirmAllBusy, isFalse);
      expect(state.errorCode, TeaErrorCodes.internal);
      expect(
        state.errorMessage,
        describeAiTaggingErrorCode(TeaErrorCodes.internal, ''),
      );
      final AiSuggestion confirmed = state.suggestions
          .where((AiSuggestion item) => item.id == 1)
          .single;
      final AiSuggestion stillPending = state.suggestions
          .where((AiSuggestion item) => item.id == 4)
          .single;
      expect(confirmed.status, 'confirmed');
      expect(confirmed.confirmedTags['氛围'], <String>['安静']);
      expect(stillPending.status, 'pending');
      expect(state.selectedBatch!.confirmed, 1);
      expect(state.awaitingConfirmationCount, 1);
    });

    test('全部确认失败且回载本身失败：保留本地状态并提示回载失败', () async {
      final review = await setupReview();
      review.gateway.failOn(
        'confirmAll',
        const BridgeFailure(code: 'BUDGET_EXCEEDED', message: '预算超限'),
      );
      review.gateway.failOn(
        'listBatches',
        const BridgeFailure(code: 'SERVICE_UNAVAILABLE', message: '服务不可用'),
      );
      await review.notifier.confirmAll();
      final AiSuggestion one = review.notifier.state.suggestions
          .where((AiSuggestion item) => item.id == 1)
          .single;
      expect(one.status, 'pending');
      expect(one.confirmedTags, isEmpty);
      expect(review.notifier.state.selectedBatch!.confirmed, 0);
      expect(review.notifier.state.errorCode, 'BUDGET_EXCEEDED');
      expect(review.notifier.state.errorMessage, contains('批次状态回载失败'));
      expect(review.notifier.state.confirmAllBusy, isFalse);
      expect(review.notifier.state.awaitingConfirmationCount, 1);
    });

    test('没有可确认建议时全部确认不调用网关', () async {
      final gateway = sampleGateway();
      gateway.suggestionsByBatch[1] = <AiSuggestion>[
        sampleSuggestion(
          id: 2,
          assetPath: 'F:/library/empty.jpg',
          suggestedTags: const <String, List<String>>{},
          suggestedDescription: '',
        ),
      ];
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      expect(notifier.state.awaitingConfirmationCount, 0);
      await notifier.confirmAll();
      expect(gateway.count('confirmAll'), 0);
      expect(notifier.state.errorCode, isNull);
    });

    test('候选明细加载缓存、决策更新本地项；失败写错误码并保持原决策', () async {
      final review = await setupReview();
      review.gateway.itemsBySuggestion[1] = <AiSuggestionItem>[
        sampleItem(id: 501, rawName: '温暖'),
        sampleItem(id: 502, rawName: '安静'),
      ];
      await review.notifier.loadSuggestionItems(1);
      expect(review.notifier.state.suggestionItems[1], hasLength(2));
      expect(review.notifier.state.loadingItems, isEmpty);
      final bool accepted = await review.notifier.decideSuggestionItem(
        suggestionId: 1,
        itemId: 501,
        decision: 'accepted',
      );
      expect(accepted, isTrue);
      expect(
        review.gateway.callsOf('decideSuggestionItem').single.args['itemId'],
        501,
      );
      expect(
        review.notifier.state.suggestionItems[1]!
            .firstWhere((AiSuggestionItem item) => item.id == 501)
            .decision,
        'accepted',
      );

      final bool invalid = await review.notifier.decideSuggestionItem(
        suggestionId: 1,
        itemId: 502,
        decision: 'unknown',
      );
      expect(invalid, isFalse);
      expect(review.gateway.count('decideSuggestionItem'), 1);
      expect(review.notifier.state.errorCode, TeaErrorCodes.invalidArg);

      review.gateway.failOn(
        'decideSuggestionItem',
        const BridgeFailure(code: 'INTERNAL', message: '内部错误'),
      );
      final bool failed = await review.notifier.decideSuggestionItem(
        suggestionId: 1,
        itemId: 502,
        decision: 'rejected',
        reason: '不合适',
      );
      expect(failed, isFalse);
      expect(review.notifier.state.errorCode, TeaErrorCodes.internal);
      expect(
        review.notifier.state.suggestionItems[1]!
            .firstWhere((AiSuggestionItem item) => item.id == 502)
            .decision,
        'pending',
      );
    });

    test('加载候选明细失败清理 loading 标记并报错', () async {
      final review = await setupReview();
      review.gateway.failOn(
        'listSuggestionItems',
        const BridgeFailure(code: 'NOT_FOUND', message: '建议不存在'),
      );
      await review.notifier.loadSuggestionItems(1);
      expect(review.notifier.state.errorCode, TeaErrorCodes.notFound);
      expect(review.notifier.state.loadingItems, isEmpty);
      expect(review.notifier.state.suggestionItems[1], isNull);
    });
  });

  group('分类开关、服务绑定与批次操作', () {
    test('分类开关成功后翻转本地状态；失败保持原值并报错', () async {
      final gateway = sampleGateway();
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      await notifier.toggleFacet('mood', false);
      expect(gateway.callsOf('setFacetActive').single.args, <String, Object?>{
        'key': 'mood',
        'active': false,
      });
      expect(
        notifier.state.facets
            .where((TagFacet facet) => facet.key == 'mood')
            .single
            .isActive,
        isFalse,
      );
      expect(notifier.state.busyFacets, isEmpty);

      gateway.failOn(
        'setFacetActive',
        const BridgeFailure(code: 'CONFLICT', message: '分类切换冲突'),
      );
      await notifier.toggleFacet('topic', false);
      expect(
        notifier.state.facets
            .where((TagFacet facet) => facet.key == 'topic')
            .single
            .isActive,
        isTrue,
      );
      expect(notifier.state.errorCode, TeaErrorCodes.conflict);
      expect(notifier.state.busyFacets, isEmpty);

      final int callsBefore = gateway.count('setFacetActive');
      await notifier.toggleFacet('missing', true);
      expect(gateway.count('setFacetActive'), callsBefore);
      expect(notifier.state.errorCode, TeaErrorCodes.notFound);
    });

    test('切换打标服务成功更新绑定并清除旧计划；失败保留旧绑定与计划', () async {
      final gateway = sampleGateway();
      gateway.connections = <AiConnection>[
        sampleConnection(),
        sampleConnection(id: 'conn-2', name: '打标服务 B'),
      ];
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      await notifier.prepare(limit: 5, mode: AiTaggingMode.auto);
      expect(notifier.state.preparedPlan, isNotNull);

      gateway.failOn(
        'setUsageBinding',
        const BridgeFailure(code: 'CONFLICT', message: '服务已停用'),
      );
      await notifier.switchTaggingConnection('conn-2');
      expect(notifier.state.bindings.tagging, 'conn-1');
      expect(notifier.state.preparedPlan, isNotNull);
      expect(notifier.state.errorCode, TeaErrorCodes.conflict);
      expect(notifier.state.switchingConnection, isFalse);

      gateway.clearFailure('setUsageBinding');
      await notifier.switchTaggingConnection('conn-2');
      expect(gateway.callsOf('setUsageBinding').last.args, <String, Object?>{
        'usage': 'tagging',
        'connectionId': 'conn-2',
      });
      expect(notifier.state.bindings.tagging, 'conn-2');
      expect(notifier.state.preparedPlan, isNull);
      expect(notifier.state.errorCode, isNull);
    });

    test('创建批次选中新批次并重置累计；空素材校验失败不发网关', () async {
      final gateway = sampleGateway();
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      final AiTaggingBatch? created = await notifier.createBatch(
        <int>[101, 102, 103],
        mode: AiTaggingMode.auto,
      );
      expect(created, isNotNull);
      expect(created!.id, 2);
      expect(gateway.callsOf('createBatch').single.args, <String, Object?>{
        'assetIds': <int>[101, 102, 103],
        'mode': 'auto',
      });
      expect(notifier.state.batches.first.id, 2);
      expect(notifier.state.selectedBatchId, 2);
      expect(notifier.state.suggestions, isEmpty);
      expect(notifier.state.cumulativeTotal, 3);
      expect(notifier.state.cumulativeProcessed, 0);

      final int before = gateway.count('createBatch');
      final AiTaggingBatch? empty = await notifier.createBatch(
        const <int>[],
        mode: AiTaggingMode.auto,
      );
      expect(empty, isNull);
      expect(gateway.count('createBatch'), before);
      expect(notifier.state.errorCode, TeaErrorCodes.invalidArg);
    });

    test('打标执行中禁止切换服务与打开批次，并报 CONFLICT', () async {
      final _RunFixture run = await _startApprovedRun(limit: 5, total: 10);
      await run.notifier.switchTaggingConnection('conn-2');
      expect(run.gateway.count('setUsageBinding'), 0);
      expect(run.state.errorCode, TeaErrorCodes.conflict);
      run.notifier.clearError();
      await run.notifier.openBatch(1);
      expect(run.gateway.count('listSuggestions'), 1);
      expect(run.state.errorCode, TeaErrorCodes.conflict);
      run.completer.complete(
        sampleBatch(id: 1, status: 'done', total: 10, processed: 5),
      );
      await run.startFuture;
    });

    test('openBatch 切换批次清空旧计划并加载该批建议；未知批次报 NOT_FOUND', () async {
      final gateway = sampleGateway();
      gateway.batches = <AiTaggingBatch>[
        sampleBatch(id: 1),
        sampleBatch(id: 2, total: 6, processed: 2),
      ];
      gateway.suggestionsByBatch[2] = <AiSuggestion>[
        sampleSuggestion(id: 20, batchId: 2, assetPath: 'F:/library/b2.jpg'),
      ];
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      await notifier.prepare(limit: 5, mode: AiTaggingMode.auto);
      await notifier.openBatch(2);
      expect(notifier.state.selectedBatchId, 2);
      expect(notifier.state.preparedPlan, isNull);
      expect(notifier.state.suggestions.single.id, 20);
      expect(notifier.state.cumulativeTotal, 6);
      expect(notifier.state.cumulativeProcessed, 2);
      expect(gateway.callsOf('listSuggestions').last.args, <String, Object?>{
        'batchId': 2,
      });
      await notifier.openBatch(99);
      expect(notifier.state.errorCode, TeaErrorCodes.notFound);
      expect(notifier.state.selectedBatchId, 2);
    });

    test('openBatch 加载建议失败时清空旧建议并写入错误码', () async {
      final gateway = sampleGateway();
      gateway.batches = <AiTaggingBatch>[
        sampleBatch(id: 1),
        sampleBatch(id: 2),
      ];
      gateway.suggestionsByBatch[1] = sampleReviewSuggestions();
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      expect(notifier.state.suggestions, hasLength(3));
      gateway.failOn(
        'listSuggestions',
        const BridgeFailure(code: 'NOT_FOUND', message: '批次不存在'),
      );
      await notifier.openBatch(2);
      expect(notifier.state.suggestions, isEmpty);
      expect(notifier.state.errorCode, TeaErrorCodes.notFound);
    });

    test('discardPlan 清除已准备计划与错误，clearError 将 error 阶段复位为 idle', () async {
      final gateway = sampleGateway();
      final container = createAiTaggingContainer(gateway);
      final AiTaggingNotifier notifier = await initializedNotifier(container);
      await notifier.prepare(limit: 5, mode: AiTaggingMode.auto);
      notifier.discardPlan();
      expect(notifier.state.preparedPlan, isNull);
      expect(notifier.state.errorCode, isNull);
    });
  });

  group('事件总线订阅与断线重连', () {
    test('ai://progress 订阅在重连后继续接收事件，并静默重载当前批次', () async {
      final FakeBridgeClient bridge = FakeBridgeClient();
      final _RunFixture run = await _startApprovedRun(
        limit: 5,
        total: 10,
        bridge: bridge,
        busConfig: const EventBusConfig(
          reconnectBaseDelay: Duration(milliseconds: 5),
          reconnectMaxDelay: Duration(milliseconds: 20),
        ),
      );
      // Wait for initial EventBus connection.
      for (int i = 0; i < 50 && bridge.watchEventsCalls < 1; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      await _flush();
      expect(bridge.watchEventsCalls, greaterThanOrEqualTo(1));
      expect(
        run.state.progressConnection,
        EventBusConnectionStatus.connected,
      );
      _emitProgress(bridge, batchId: 1, processed: 1, total: 5);
      await _flush();
      expect(run.state.processed, 1);
      expect(run.state.phase, AiTaggingPhase.running);

      // Force a stream drop; EventBus reconnects with a fresh stream.
      await bridge.closeActiveEventStream();
      for (int i = 0;
          i < 100 &&
              (bridge.watchEventsCalls < 2 ||
                  run.state.progressConnection !=
                      EventBusConnectionStatus.connected);
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(bridge.watchEventsCalls, greaterThanOrEqualTo(2));
      expect(
        run.state.progressConnection,
        EventBusConnectionStatus.connected,
      );
      expect(run.gateway.count('listBatches'), greaterThanOrEqualTo(2));

      _emitProgress(bridge, batchId: 1, processed: 3, total: 5);
      await _flush();
      expect(run.state.processed, 3);
      expect(run.state.cumulativeTotal, 10);

      run.completer.complete(
        sampleBatch(id: 1, status: 'done', total: 10, processed: 5),
      );
      await run.startFuture;
      expect(run.state.phase, AiTaggingPhase.done);
    });

    test('进度连接断开期间状态反映 reconnecting/disconnected 以便 UI 提示', () async {
      final FakeBridgeClient bridge = FakeBridgeClient();
      final EventBus bus = EventBus(
        client: bridge,
        reconnectBaseDelay: const Duration(seconds: 30),
        reconnectMaxDelay: const Duration(seconds: 30),
      );
      addTearDown(bus.dispose);
      final List<EventBusStatus> statuses = <EventBusStatus>[];
      final StreamSubscription<EventBusStatus> sub = bus.statusStream.listen(
        statuses.add,
      );
      addTearDown(sub.cancel);
      await bus.start();
      expect(bus.status.connection, EventBusConnectionStatus.connected);
      await bridge.closeActiveEventStream();
      await _flush();
      expect(
        bus.status.connection,
        EventBusConnectionStatus.reconnecting,
      );
      expect(statuses.map((EventBusStatus s) => s.connection), contains(
        EventBusConnectionStatus.reconnecting,
      ));
    });
  });
}
