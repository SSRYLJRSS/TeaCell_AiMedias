import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart' show immutable;

import 'workflow_models.dart';

/// One-shot request from a finished operation card to open the workflow editor
/// with a generated draft (or show the draft generation error).
@immutable
class WorkflowPanelRequestState {
  const WorkflowPanelRequestState({
    this.draft,
    this.error,
    this.token = 0,
  });

  final WorkflowDraft? draft;
  final String? error;

  /// Monotonic; the panel applies each pending request once and calls
  /// [WorkflowPanelController.markApplied].
  final int token;

  bool get hasPending => draft != null || error != null;
}

final NotifierProvider<WorkflowPanelController, WorkflowPanelRequestState>
workflowPanelControllerProvider =
    NotifierProvider<WorkflowPanelController, WorkflowPanelRequestState>(
      WorkflowPanelController.new,
    );

class WorkflowPanelController extends Notifier<WorkflowPanelRequestState> {
  @override
  WorkflowPanelRequestState build() => const WorkflowPanelRequestState();

  void showDraft(WorkflowDraft draft) {
    state = WorkflowPanelRequestState(draft: draft, token: state.token + 1);
  }

  void showError(String error) {
    state = WorkflowPanelRequestState(error: error, token: state.token + 1);
  }

  void markApplied(int token) {
    if (state.token != token || !state.hasPending) return;
    state = WorkflowPanelRequestState(token: token);
  }
}
