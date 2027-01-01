import 'package:material_ui/material_ui.dart';

enum AiTaggingMode { cloud, local, manual, auto }

/// AI 打标页内进度阶段（对应现行 `AiTaggingUiState`）。
enum AiTaggingPhase { idle, starting, running, cancelling, done, error }

@immutable
class AiTaggingSnapshot {
  const AiTaggingSnapshot({
    this.phase = AiTaggingPhase.idle,
    this.processed = 0,
    this.total = 0,
    this.currentAssetId,
    this.batchId,
    this.errorMessage,
  });

  final AiTaggingPhase phase;
  final int processed;
  final int total;
  final int? currentAssetId;
  final int? batchId;
  final String? errorMessage;
}

/// 经审批准备出的打标计划：审批与启动严格分离。
@immutable
class AiTaggingPlan {
  const AiTaggingPlan({
    required this.planRef,
    required this.operationId,
    required this.batchId,
    required this.total,
    required this.summary,
    required this.requiresApproval,
  });

  final String planRef;
  final String operationId;
  final int batchId;

  /// 前 N 张分母。
  final int total;
  final String summary;
  final bool requiresApproval;
}

/// AI 打标契约（W3-C 实现，W3-B 助手右栏复用同一 Notifier）。
///
/// 关键不变量：先审批后启动；迟到事件按 batchId 隔离；失败不假装已确认。
abstract interface class AiTaggingContract {
  AiTaggingSnapshot get snapshot;

  /// 状态变化（广播流）。
  Stream<AiTaggingSnapshot> get changes;

  Future<void> initialize();

  /// 生成打标预览 / 计划（不启动）。
  Future<AiTaggingPlan?> prepare({
    required int limit,
    AiTaggingMode mode = AiTaggingMode.cloud,
  });

  /// 审批计划。
  Future<void> approve(String planRef);

  /// 启动已审批的计划。
  Future<void> start(String planRef);

  /// 取消当前批次。
  Future<void> cancel();

  /// 审核动作：确认单条建议。
  Future<void> confirmSuggestion(int suggestionId);

  /// 审核动作：拒绝单条建议。
  Future<void> rejectSuggestion(int suggestionId);
}
