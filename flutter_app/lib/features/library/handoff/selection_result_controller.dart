import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'handoff_models.dart';

/// 素材库「本次结果视图」的全局单槽状态。
///
/// 只保存看哪一份快照与每份快照的浏览位置；素材与分页游标由
/// [SelectionResultView] 按 `selectionRef` 自己读取，避免污染素材库状态。
@immutable
class SelectionResultState {
  const SelectionResultState({
    this.target,
    this.progressBySelection = const <String, SelectionProgress>{},
  });

  static const Object _noChange = Object();

  final SelectionResultTarget? target;
  final Map<String, SelectionProgress> progressBySelection;

  SelectionResultState copyWith({
    Object? target = _noChange,
    Map<String, SelectionProgress>? progressBySelection,
  }) {
    return SelectionResultState(
      target: identical(target, _noChange)
          ? this.target
          : target as SelectionResultTarget?,
      progressBySelection:
          progressBySelection ?? this.progressBySelection,
    );
  }
}

class SelectionResultNotifier extends Notifier<SelectionResultState> {
  @override
  SelectionResultState build() => const SelectionResultState();

  void open(SelectionResultTarget target) {
    state = state.copyWith(target: target);
  }

  void close() {
    state = state.copyWith(target: null);
  }

  void rememberProgress(String selectionRef, SelectionProgress progress) {
    // 卸载后延后的微任务写回可能在容器销毁后才执行，此时静默丢弃即可。
    if (!ref.mounted) return;
    final Map<String, SelectionProgress> next =
        <String, SelectionProgress>{
          ...state.progressBySelection,
          selectionRef: progress,
        };
    state = state.copyWith(
      progressBySelection: Map<String, SelectionProgress>.unmodifiable(next),
    );
  }
}

final NotifierProvider<SelectionResultNotifier, SelectionResultState>
selectionResultProvider =
    NotifierProvider<SelectionResultNotifier, SelectionResultState>(
      SelectionResultNotifier.new,
    );
