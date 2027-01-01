import 'package:material_ui/material_ui.dart';

/// 入库工作台阶段。
enum ImportWorkbenchPhase {
  idle,
  preparing,
  ready,
  submitting,
  submitted,
  error,
}

/// 入库工作台对外可见快照。
@immutable
class ImportWorkbenchSnapshot {
  const ImportWorkbenchSnapshot({
    this.phase = ImportWorkbenchPhase.idle,
    this.conversationRef,
    this.pendingPlanRefs = const <String>[],
    this.activeOperationRef,
    this.errorMessage,
  });

  final ImportWorkbenchPhase phase;
  final String? conversationRef;
  final List<String> pendingPlanRefs;
  final String? activeOperationRef;
  final String? errorMessage;
}

/// 准备（预检）结果：只预检、不自动入库。
@immutable
class ImportPrepareOutcome {
  const ImportPrepareOutcome({
    this.planRef,
    this.taskId,
    this.warnings = const <String>[],
    this.errorMessage,
  });

  final String? planRef;
  final String? taskId;
  final List<String> warnings;
  final String? errorMessage;

  bool get succeeded => planRef != null;
}

/// 独立入库工作台契约（W2-C 实现，W3-B 助手右栏复用同一实例）。
///
/// 关键不变量：拖入只预检不自动入库；提交前须经用户确认；取消 / 恢复不重放
/// 不确定结果；失败不得假装成功。
abstract interface class ImportWorkbenchContract {
  ImportWorkbenchSnapshot get snapshot;

  /// 状态变化（广播流）。
  Stream<ImportWorkbenchSnapshot> get changes;

  Future<void> initialize();

  /// 切换会话作用域（`null` 表示独立工作台）。
  Future<void> switchConversation(String? conversationRef);

  /// 更新入库偏好：目标合集与改名规则。
  Future<void> updateOptions({
    required String collection,
    required String renamePattern,
  });

  /// 预检一组文件路径（只生成计划，不入库）。
  Future<ImportPrepareOutcome> prepareFiles(
    List<String> paths, {
    String? taskId,
  });

  /// 预检一个目录来源（只生成计划，不入库）。
  Future<ImportPrepareOutcome> prepareDirectory(String sourceRef);

  /// 取消正在进行的准备。
  Future<void> cancelPreparation();

  /// 对已确认的导入计划提交执行；返回操作引用。
  Future<String?> submitPlan(String planRef);

  /// 取消进行中的入库操作。
  Future<void> cancelOperation(String operationRef);
}
