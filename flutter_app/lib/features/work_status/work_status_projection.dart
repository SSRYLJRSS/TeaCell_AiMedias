import 'package:flutter/foundation.dart' show immutable;
import 'package:teacell_ai_media_manager/core/state/global_tasks.dart';

/// 轮播间隔：与旧版 `WORK_STATUS_ROTATE_MS` 一致（缓慢自动轮播）。
const int workStatusRotateMs = 6000;

/// 手动滚动后的保持期：与旧版 `WORK_STATUS_MANUAL_HOLD_MS` 一致。
const int workStatusManualHoldMs = 8000;

enum WorkStatusTone { running, done, failed }

@immutable
class WorkStatusEntry {
  const WorkStatusEntry({
    required this.id,
    required this.label,
    required this.state,
    required this.tone,
    this.detail,
    this.error,
  });

  final String id;
  final String label;

  /// 状态短文案：进行中 / 已完成 / 未完成。
  final String state;
  final WorkStatusTone tone;
  final String? detail;
  final String? error;

  @override
  bool operator ==(Object other) {
    return other is WorkStatusEntry &&
        other.id == id &&
        other.label == label &&
        other.state == state &&
        other.tone == tone &&
        other.detail == detail &&
        other.error == error;
  }

  @override
  int get hashCode => Object.hash(id, label, state, tone, detail, error);

  @override
  String toString() =>
      'WorkStatusEntry($id, $label, $state, $tone, detail: $detail, error: $error)';
}

const Map<String, String> _importPhaseLabels = <String, String>{
  'queued': '排队中',
  'scanning': '正在扫描目录',
  'checking': '正在检查文件与缩略图',
  'hashing': '正在计算指纹',
  'processing': '正在入库',
  'previewing': '正在生成快速预览',
  'review': '检查完成，等待确认入库',
  'failed': '文件检查或入库失败',
  'error': '文件检查或入库失败',
  'cancelled': '操作已取消',
  'done': '已完成',
};

/// 入库阶段短文案；未知阶段原样返回，不丢后端信息。
String importPhaseLabel(String? phase) {
  if (phase == null || phase.isEmpty) return '正在入库';
  return _importPhaseLabels[phase] ?? phase;
}

String _operationStateLabel({
  required String state,
  String? phase,
  required num completed,
  required num failed,
  String? errorCode,
}) {
  switch (state) {
    case 'queued':
      return '排队中';
    case 'running':
      return phase == 'cancelling' ? '取消中…' : '正在入库';
    case 'succeeded':
      return '入库完成';
    case 'partially_succeeded':
      return '部分完成 · 成功 ${completed.toInt()} · 失败 ${failed.toInt()}';
    case 'failed':
      final String? code = errorCode?.trim();
      return code == null || code.isEmpty ? '入库失败' : '入库失败 · $code';
    case 'cancelled':
      return '已取消';
    case 'interrupted':
      return '应用关闭时中断，可恢复';
    case 'outcome_unknown':
      return '结果待核对，请先恢复或核对';
    default:
      return state;
  }
}

String _stringValue(Object? value) {
  return value is String ? value : '';
}

num? _numberValue(Object? value) {
  if (value is num && value.isFinite) return value;
  return null;
}

Map<String, Object?>? _mapValue(Object? value) {
  if (value is Map) {
    return <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in value.entries)
        if (entry.key is String) entry.key as String: entry.value,
    };
  }
  return null;
}

WorkStatusEntry _projectImport(GlobalTask task) {
  final Map<String, Object?> meta = task.meta;
  final Map<String, Object?>? snapshot = _mapValue(meta['operationSnapshot']);
  final String label = task.title?.trim().isNotEmpty == true
      ? task.title!.trim()
      : '入库';

  if (snapshot != null) {
    final String state = _stringValue(snapshot['state']).isEmpty
        ? 'running'
        : _stringValue(snapshot['state']);
    final String detail = _operationStateLabel(
      state: state,
      phase: _stringValue(snapshot['phase']),
      completed: _numberValue(snapshot['completed']) ?? 0,
      failed: _numberValue(snapshot['failed']) ?? 0,
      errorCode: _stringValue(snapshot['errorCode']),
    );
    final bool incomplete =
        state == 'failed' ||
        state == 'cancelled' ||
        state == 'interrupted' ||
        state == 'outcome_unknown' ||
        state == 'partially_succeeded';
    return WorkStatusEntry(
      id: task.id,
      label: label,
      state: '',
      tone: WorkStatusTone.running,
      detail: detail,
      error: incomplete ? detail : null,
    );
  }

  final String phase = _stringValue(meta['phase']);
  final String? phaseValue = phase.isEmpty ? null : phase;
  final String rawMessage = _stringValue(meta['message']).trim();
  final String? message = rawMessage.isEmpty ? null : rawMessage;
  final String rawFile = _stringValue(meta['file']).trim();
  final String? file = rawFile.isEmpty ? null : rawFile;
  final num? phaseCurrent = _numberValue(meta['phaseCurrent']);
  final num? phaseTotal = _numberValue(meta['phaseTotal']);
  final num imported = _numberValue(meta['imported']) ?? 0;
  final num duplicates = _numberValue(meta['duplicates']) ?? 0;
  final num? failedCount = _numberValue(meta['failed']);

  final bool terminalPhase =
      phaseValue == 'done' ||
      phaseValue == 'review' ||
      phaseValue == 'failed' ||
      phaseValue == 'error' ||
      phaseValue == 'cancelled';
  final bool done =
      terminalPhase ||
      task.status == GlobalTaskStatus.succeeded ||
      task.status == GlobalTaskStatus.failed ||
      task.status == GlobalTaskStatus.cancelled;

  String? error;
  if (phaseValue == 'failed' ||
      phaseValue == 'error' ||
      phaseValue == 'cancelled') {
    error = message ?? (phaseValue == 'cancelled' ? '操作已取消' : '文件检查或入库失败');
  } else if (phaseValue == 'done' && failedCount != null && failedCount > 0) {
    error =
        '成功 ${imported.toInt()} · 重复 ${duplicates.toInt()} · 失败 ${failedCount.toInt()}';
  } else if (task.status == GlobalTaskStatus.failed) {
    error = message ?? '入库失败';
  } else if (task.status == GlobalTaskStatus.cancelled) {
    error = message ?? '操作已取消';
  }

  final String phaseLabel = importPhaseLabel(phaseValue);
  String detail;
  if (message != null && !done) {
    detail = message;
  } else if (phaseValue != null) {
    if (file != null) {
      detail = '$phaseLabel · $file';
    } else if (phaseTotal != null && phaseTotal > 0) {
      detail = '${phaseCurrent?.toInt() ?? 0}/${phaseTotal.toInt()}';
    } else {
      detail = phaseLabel;
    }
  } else if (message != null) {
    detail = message;
  } else if (task.status == GlobalTaskStatus.succeeded) {
    detail = '已完成';
  } else if (task.status == GlobalTaskStatus.failed) {
    detail = '入库失败';
  } else if (task.status == GlobalTaskStatus.cancelled) {
    detail = '已取消';
  } else {
    detail = '正在入库';
  }

  return WorkStatusEntry(
    id: task.id,
    label: label,
    state: '',
    tone: WorkStatusTone.running,
    detail: detail,
    error: error,
  );
}

WorkStatusEntry _projectExport(GlobalTask task) {
  final Map<String, Object?> meta = task.meta;
  final num? done = _numberValue(meta['done']);
  final num? total = _numberValue(meta['total']);
  final bool hasTotal = total != null && total > 0;
  String? error;
  if (task.status == GlobalTaskStatus.failed) {
    error = task.message?.trim().isNotEmpty == true
        ? task.message!.trim()
        : '导出失败';
  } else if (task.status == GlobalTaskStatus.cancelled) {
    error = task.message?.trim().isNotEmpty == true
        ? task.message!.trim()
        : '已取消';
  }
  final String detail = hasTotal
      ? '${(done ?? 0).toInt()}/${total.toInt()}'
      : '${(done ?? 0).toInt()}';
  return WorkStatusEntry(
    id: task.id,
    label: task.title?.trim().isNotEmpty == true ? task.title!.trim() : '导出中',
    state: '',
    tone: WorkStatusTone.running,
    detail: detail,
    error: error,
  );
}

const Map<WorkStatusTone, String> _toneLabels = <WorkStatusTone, String>{
  WorkStatusTone.running: '进行中',
  WorkStatusTone.failed: '未完成',
  WorkStatusTone.done: '已完成',
};

/// 把全局任务投影成顶栏工作状态条目：
/// - 只投影入库/导出（AI 打标等其它任务不进入全局任务条，M-13）；
/// - 每类只保留最新一条（旧 store 单入库槽 + 单导出槽，上界 2 条）；
/// - 排序固定为 进行中 → 未完成（失败/取消/中断）→ 已完成，各段内保持原顺序；
/// - 不编造百分比：未知总量只显示阶段/计数文本。
List<WorkStatusEntry> projectWorkStatus(List<GlobalTask> tasks) {
  int lastImport = -1;
  int lastExport = -1;
  for (int i = 0; i < tasks.length; i += 1) {
    final GlobalTask task = tasks[i];
    if (task.kind == GlobalTaskKind.import) {
      lastImport = i;
    } else if (task.kind == GlobalTaskKind.export) {
      lastExport = i;
    }
  }

  final List<WorkStatusEntry> running = <WorkStatusEntry>[];
  final List<WorkStatusEntry> failed = <WorkStatusEntry>[];
  final List<WorkStatusEntry> done = <WorkStatusEntry>[];
  for (int i = 0; i < tasks.length; i += 1) {
    final GlobalTask task = tasks[i];
    WorkStatusEntry? parsed;
    if (i == lastImport) {
      parsed = _projectImport(task);
    } else if (i == lastExport) {
      parsed = _projectExport(task);
    }
    if (parsed == null) continue;
    final WorkStatusTone tone;
    if (parsed.error != null) {
      tone = WorkStatusTone.failed;
    } else if (task.kind == GlobalTaskKind.export) {
      tone = _isExportFinished(task)
          ? WorkStatusTone.done
          : WorkStatusTone.running;
    } else {
      tone = _isImportDone(task) ? WorkStatusTone.done : WorkStatusTone.running;
    }
    final WorkStatusEntry entry = WorkStatusEntry(
      id: parsed.id,
      label: parsed.label,
      state: _toneLabels[tone]!,
      tone: tone,
      detail: parsed.detail,
      error: parsed.error,
    );
    if (tone == WorkStatusTone.running) {
      running.add(entry);
    } else if (tone == WorkStatusTone.failed) {
      failed.add(entry);
    } else {
      done.add(entry);
    }
  }
  return <WorkStatusEntry>[...running, ...failed, ...done];
}

bool _isImportDone(GlobalTask task) {
  final String phase = _stringValue(task.meta['phase']);
  if (phase == 'done' ||
      phase == 'review' ||
      phase == 'failed' ||
      phase == 'error' ||
      phase == 'cancelled') {
    return true;
  }
  if (_mapValue(task.meta['operationSnapshot']) != null) {
    final String state = _stringValue(
      _mapValue(task.meta['operationSnapshot'])!['state'],
    );
    return state != 'queued' && state != 'running';
  }
  return task.status != GlobalTaskStatus.running;
}

bool _isExportFinished(GlobalTask task) {
  final num? done = _numberValue(task.meta['done']);
  final num? total = _numberValue(task.meta['total']);
  if (total != null && total > 0 && done != null && done >= total) return true;
  return task.status == GlobalTaskStatus.succeeded;
}

/// 列表缩短/越界时把轮播游标夹回合法范围；渲染与序号共用，避免出现 `3/2`。
int clampWorkStatusIndex(int index, int length) {
  if (length <= 0) return 0;
  if (index < 0) return 0;
  return index.clamp(0, length - 1);
}
