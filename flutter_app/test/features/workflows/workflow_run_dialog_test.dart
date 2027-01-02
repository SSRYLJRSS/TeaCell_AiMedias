import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ProviderContainer, ProviderScope;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_selection.dart';
import 'package:teacell_ai_media_manager/features/plans/operation_card.dart'
    show operationReplayNotice;
import 'package:teacell_ai_media_manager/features/workflows/workflows.dart';

import '../../helpers/pump_tea_app.dart';
import 'workflow_test_support.dart';

WorkflowView _selectionExportView() {
  return workflowViewOf(
    name: '导出选中的素材',
    description: '把选中的素材复制到目录。',
    steps: const <WorkflowStepView>[
      WorkflowStepView(
        capability: 'exports.submit',
        label: '复制导出',
        reviewKind: 'ordinary',
      ),
    ],
    parameters: const <WorkflowParameterDefinition>[
      WorkflowParameterDefinition(
        key: 'destinationRef',
        label: '导出目标',
        required: true,
        description: '选择本次要导出到的已授权目录',
      ),
    ],
    requires: const <String>['复制导出'],
    runtimeInputs: const <WorkflowRuntimeInput>[
      WorkflowRuntimeInput(
        key: 'selectionRef',
        label: '素材范围',
        required: true,
        hint: '从素材库当前选择固定快照',
      ),
      WorkflowRuntimeInput(
        key: 'destinationRef',
        label: '导出目标',
        required: true,
        hint: '选择本次要导出到的已授权目录',
      ),
    ],
  );
}

WorkflowView _simpleView() {
  return workflowViewOf(
    name: '打标导出',
    steps: const <WorkflowStepView>[
      WorkflowStepView(
        capability: 'exports.submit',
        label: '复制导出',
        reviewKind: 'ordinary',
      ),
    ],
    requires: const <String>['复制导出'],
    runtimeInputs: const <WorkflowRuntimeInput>[],
    parameters: const <WorkflowParameterDefinition>[],
  );
}

WorkflowView _exportInputView() {
  return workflowViewOf(
    name: '导出设置',
    steps: const <WorkflowStepView>[
      WorkflowStepView(
        capability: 'exports.submit',
        label: '复制导出',
        reviewKind: 'ordinary',
      ),
    ],
    requires: const <String>['复制导出'],
    parameters: const <WorkflowParameterDefinition>[
      WorkflowParameterDefinition(
        key: 'destinationRef',
        label: '导出目标',
        required: true,
        description: '选择本次要导出到的已授权目录',
      ),
      WorkflowParameterDefinition(
        key: 'renamePattern',
        label: '改名规则',
        required: false,
        description: '本次导出的文件名规则',
      ),
    ],
    runtimeInputs: const <WorkflowRuntimeInput>[
      WorkflowRuntimeInput(
        key: 'destinationRef',
        label: '导出目标',
        required: true,
        hint: '选择本次要导出到的已授权目录',
      ),
      WorkflowRuntimeInput(
        key: 'renamePattern',
        label: '改名规则',
        required: false,
        hint: '本次导出的文件名规则',
      ),
    ],
  );
}

WorkflowView _taggingOnlyView() {
  return workflowViewOf(
    name: '只打标',
    steps: const <WorkflowStepView>[
      WorkflowStepView(
        capability: 'tagging.submit',
        label: '执行打标',
        reviewKind: 'ordinary',
        warning: workflowTaggingReviewWarning,
      ),
    ],
    requires: const <String>['执行打标'],
    parameters: const <WorkflowParameterDefinition>[],
    runtimeInputs: const <WorkflowRuntimeInput>[
      WorkflowRuntimeInput(
        key: 'selectionRef',
        label: '素材范围',
        required: true,
        hint: '从素材库当前选择固定快照',
      ),
      WorkflowRuntimeInput(
        key: 'serviceRef',
        label: 'AI 服务',
        required: true,
        hint: '本次使用的 AI 服务',
      ),
    ],
  );
}

WorkflowView _moveView() {
  return workflowViewOf(
    name: '移动到分库',
    steps: const <WorkflowStepView>[
      WorkflowStepView(
        capability: 'assets.move.submit',
        label: '执行移动',
        reviewKind: 'ordinary',
      ),
    ],
    requires: const <String>['执行移动'],
    parameters: const <WorkflowParameterDefinition>[
      WorkflowParameterDefinition(
        key: 'collectionRef',
        label: '目标分库',
        required: true,
        description: '移动到的目标分库',
      ),
    ],
    runtimeInputs: const <WorkflowRuntimeInput>[
      WorkflowRuntimeInput(
        key: 'collectionRef',
        label: '目标分库',
        required: true,
        hint: '移动到的目标分库',
      ),
    ],
  );
}

WorkflowView _trashView() {
  return workflowViewOf(
    name: '导出并清理',
    steps: const <WorkflowStepView>[
      WorkflowStepView(
        capability: 'exports.submit',
        label: '复制导出',
        reviewKind: 'ordinary',
      ),
      WorkflowStepView(
        capability: 'trash.empty.submit',
        label: '清空回收站',
        reviewKind: 'permanent_trash',
      ),
    ],
    requires: const <String>['复制导出', '清空回收站'],
    parameters: const <WorkflowParameterDefinition>[
      WorkflowParameterDefinition(
        key: 'destinationRef',
        label: '导出目标',
        required: true,
        description: '选择本次要导出到的已授权目录',
      ),
    ],
    runtimeInputs: const <WorkflowRuntimeInput>[
      WorkflowRuntimeInput(
        key: 'destinationRef',
        label: '导出目标',
        required: true,
        hint: '选择本次要导出到的已授权目录',
      ),
    ],
  );
}

WorkflowView _sourceView() {
  return workflowViewOf(
    name: '从入库页导入',
    steps: const <WorkflowStepView>[
      WorkflowStepView(
        capability: 'imports.submit',
        label: '执行导入',
        reviewKind: 'ordinary',
      ),
    ],
    requires: const <String>['执行导入'],
    parameters: const <WorkflowParameterDefinition>[],
    runtimeInputs: const <WorkflowRuntimeInput>[
      WorkflowRuntimeInput(
        key: 'sourceRef',
        label: '来源目录',
        required: true,
        hint: '先在入库页选择来源目录',
      ),
      WorkflowRuntimeInput(
        key: 'selectionRef',
        label: '素材范围',
        required: true,
        hint: '从素材库当前选择固定快照',
      ),
    ],
  );
}

Future<TeaAppHarness> _pumpDialog(
  WidgetTester tester,
  FakeWorkflowGateway gateway,
  WorkflowView view, {
  String? resumePlanId,
  VoidCallback? onClose,
  VoidCallback? onPlanPrepared,
  InMemorySelectionContract? selection,
  bool settle = true,
}) {
  if (gateway.versions[view.workflowRef]?[view.version] == null) {
    gateway.seedWorkflow(view);
  }
  final InMemorySelectionContract effectiveSelection =
      selection ?? InMemorySelectionContract();
  return pumpTeaPage(
    tester,
    size: TeaTestViewport.fullHd,
    page: Scaffold(
      body: WorkflowRunDialog(
        key: UniqueKey(),
        view: view,
        resumePlanId: resumePlanId,
        onClose: onClose ?? () {},
        onPlanPrepared: onPlanPrepared,
      ),
    ),
    overrides: <Override>[
      workflowGatewayProvider.overrideWithValue(gateway),
      workflowRunPollIntervalProvider.overrideWithValue(
        const Duration(milliseconds: 10),
      ),
      librarySelectionContractProvider.overrideWithValue(effectiveSelection),
    ],
    settle: settle,
  );
}

String _textOf(WidgetTester tester, String key) {
  final Finder finder = find.byKey(Key(key));
  final Widget widget = tester.widget(finder);
  if (widget is Text) return widget.data ?? '';
  return tester
      .widget<Text>(
        find.descendant(of: finder, matching: find.byType(Text)).first,
      )
      .data ??
      '';
}

Future<TeaAppHarness> _pumpSingle(
  WidgetTester tester,
  FakeWorkflowGateway gateway,
  WorkflowView view, {
  int selected = 0,
  String? resumePlanId,
  VoidCallback? onClose,
  VoidCallback? onPlanPrepared,
}) {
  return _pumpDialog(
    tester,
    gateway,
    view,
    resumePlanId: resumePlanId,
    onClose: onClose,
    onPlanPrepared: onPlanPrepared,
    selection: selected == 0
        ? null
        : InMemorySelectionContract(
            selected: <int>{for (int i = 1; i <= selected; i++) i},
            selectionTotal: selected,
          ),
  );
}

Future<void> _tapSettled(WidgetTester tester, Key key) async {
  final Finder finder = find.byKey(key);
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _tapNoSettle(WidgetTester tester, Key key) async {
  final Finder finder = find.byKey(key);
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pump();
}

Future<void> _prepare(WidgetTester tester) async {
  await _tapSettled(tester, const Key('workflow-run-prepare'));
}

Future<void> _confirmAndStart(WidgetTester tester) async {
  final Finder finder = find.byKey(const Key('workflow-run-confirm'));
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

Future<void> _letPoll(WidgetTester tester, {int cycles = 4}) async {
  for (int i = 0; i < cycles; i++) {
    await tester.pump(const Duration(milliseconds: 12));
    await tester.pump();
  }
}

void main() {
  group('WorkflowRunDialog fresh inputs & preview (I-19/I-22)', () {
    testWidgets(
      'starts blank, snapshots the current selection and creates a new pending plan per prepare without running',
      (tester) async {
        final FakeWorkflowGateway gateway = FakeWorkflowGateway();
        final InMemorySelectionContract selection = InMemorySelectionContract(
          selected: <int>{1, 2},
          selectionTotal: 2,
        );
        int prepared = 0;
        await _pumpDialog(
          tester,
          gateway,
          _selectionExportView(),
          selection: selection,
          onPlanPrepared: () => prepared += 1,
        );
        expect(
          find.textContaining('用本次输入开始 · 导出选中的素材（第 1 版）'),
          findsOneWidget,
        );
        expect(
          find.textContaining('每次准备都会生成新的待审计划，不复用上一次的批准'),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('workflow-run-selection-count')),
              )
              .data,
          '已在素材库选中 2 项',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('workflow-run-blocked'))).data,
          '请先填写「导出目标」',
        );
        expect(
          tester
              .widget<TeaButton>(find.byKey(const Key('workflow-run-prepare')))
              .onPressed,
          isNull,
        );

        await _tapSettled(tester, const Key('workflow-run-pick-destination'));
        expect(gateway.callsOf('pickDirectoryGrant').length, 1);
        expect(gateway.lastCallOf('pickDirectoryGrant')!.args, <String, Object?>{
          'purpose': 'export_destination',
          'remembered': false,
        });
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('workflow-run-destination-label')),
              )
              .data,
          'D:\\Exports',
        );
        expect(find.byKey(const Key('workflow-run-blocked')), findsNothing);

        await _prepare(tester);
        expect(prepared, 1);
        expect(find.byKey(const Key('workflow-run-preview')), findsOneWidget);
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('workflow-run-preview-plan-id')),
              )
              .data,
          '计划编号：plan-wf-1',
        );
        expect(
          _textOf(tester, 'workflow-run-preview-step-1'),
          contains('第 1 步「复制导出」（2 项）'),
        );
        expect(
          find.textContaining('每次点击「准备计划」都会生成一份新的待审计划'),
          findsOneWidget,
        );
        expect(gateway.callsOf('snapshotSelection').length, 1);
        expect(gateway.lastCallOf('snapshotSelection')!.args, <String, Object?>{
          'query': '素材库中的选择',
          'assetIds': <int>[1, 2],
          'total': 2,
        });
        expect(gateway.lastCallOf('prepareWorkflowInstance')!.args, <String, Object?>{
          'workflowRef': 'wf-1',
          'version': 1,
          'inputs': <String, Object?>{
            'selectionRef': 'sel-snapshot-1',
            'destinationRef': 'dir-export-1',
          },
        });
        // Nothing has run or been approved before the explicit confirm.
        expect(gateway.callsOf('runWorkflowInstance'), isEmpty);
        expect(find.byKey(const Key('workflow-run-confirm')), findsOneWidget);

        // The grid selection changes, then a second prepare makes a new plan.
        selection.setAll(<int>[2, 3, 4]);
        await tester.pump();
        await _prepare(tester);
        await tester.pump();
        expect(prepared, 2);
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('workflow-run-preview-plan-id')),
              )
              .data,
          '计划编号：plan-wf-2',
        );
        expect(gateway.callsOf('snapshotSelection').length, 2);
        expect(gateway.callsOf('snapshotSelection')[1].args, <String, Object?>{
          'query': '素材库中的选择',
          'assetIds': <int>[2, 3, 4],
          'total': 3,
        });
        expect(gateway.callsOf('prepareWorkflowInstance').length, 2);
        expect(
          (gateway.callsOf('prepareWorkflowInstance')[1].args['inputs']!
                  as Map<String, Object?>)['selectionRef'],
          'sel-snapshot-2',
        );
        expect(gateway.callsOf('runWorkflowInstance'), isEmpty);

        // Confirm runs exactly the plan currently previewed.
        gateway.reports['plan-wf-2'] = workflowReportOf(
          'plan-wf-2',
          operationId: 'op-plan-wf-2',
          operationState: 'succeeded',
          steps: <WorkflowRunStepResult>[
            workflowStepResultOf(1, 'exports.submit', '复制导出'),
          ],
          summary: '全部步骤已成功。',
        );
        await _confirmAndStart(tester);
        await _letPoll(tester);
        expect(gateway.callsOf('runWorkflowInstance').length, 1);
        expect(gateway.lastCallOf('runWorkflowInstance')!.args, <String, Object?>{
          'planId': 'plan-wf-2',
        });
        expect(find.byKey(const Key('workflow-run-preview')), findsNothing);
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('workflow-run-session-plan-id')),
              )
              .data,
          '本次计划编号：plan-wf-2',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('workflow-run-operation-id')),
              )
              .data,
          '任务编号：op-plan-wf-2',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-result-state')))
              .data,
          '运行结果：已完成',
        );
        expect(find.byKey(const Key('workflow-run-summary-text')), findsOneWidget);
        await _letPoll(tester);
      },
    );

    testWidgets(
      'editing an input discards the old preview and a reopened dialog starts blank',
      (tester) async {
        final FakeWorkflowGateway gateway = FakeWorkflowGateway();
        await _pumpSingle(tester, gateway, _exportInputView());
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('workflow-run-destination-label')),
              )
              .data,
          '还没有选择目标目录',
        );
        await _tapSettled(tester, const Key('workflow-run-pick-destination'));
        await _prepare(tester);
        expect(find.byKey(const Key('workflow-run-preview')), findsOneWidget);
        expect(find.byKey(const Key('workflow-run-confirm')), findsOneWidget);

        // Changing the rename pattern invalidates the preview.
        final Finder renameField = find.descendant(
          of: find.byKey(const Key('workflow-run-rename-pattern')),
          matching: find.byType(TextField),
        );
        await tester.ensureVisible(renameField);
        await tester.enterText(renameField, 'renamed-{n}');
        await tester.pump();
        expect(find.byKey(const Key('workflow-run-preview')), findsNothing);
        expect(find.byKey(const Key('workflow-run-confirm')), findsNothing);
        expect(gateway.callsOf('runWorkflowInstance'), isEmpty);

        await _prepare(tester);
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('workflow-run-preview-plan-id')),
              )
              .data,
          '计划编号：plan-wf-2',
        );
        expect(
          (gateway.lastCallOf('prepareWorkflowInstance')!.args['inputs']!
              as Map<String, Object?>)['renamePattern'],
          'renamed-{n}',
        );

        // Re-open with a fresh state: inputs and preview are blank again.
        await _pumpSingle(tester, gateway, _exportInputView());
        await tester.pump();
        expect(find.byKey(const Key('workflow-run-preview')), findsNothing);
        expect(find.byKey(const Key('workflow-run-confirm')), findsNothing);
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('workflow-run-destination-label')),
              )
              .data,
          '还没有选择目标目录',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('workflow-run-blocked')),
              )
              .data,
          '请先填写「导出目标」',
        );
        final EditableText field = tester.widget<EditableText>(
          find.descendant(
            of: find.byKey(const Key('workflow-run-rename-pattern')),
            matching: find.byType(EditableText),
          ),
        );
        expect(field.controller.text, isEmpty);
      },
    );

    testWidgets(
      'truncated selection wording and snapshot total (I-22)',
      (tester) async {
        final FakeWorkflowGateway gateway = FakeWorkflowGateway();
        final InMemorySelectionContract selection = InMemorySelectionContract(
          selected: <int>{5, 6},
          truncated: true,
          selectionTotal: 40,
        );
        await _pumpDialog(
          tester,
          gateway,
          _selectionExportView(),
          selection: selection,
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('workflow-run-selection-count')),
              )
              .data,
          '已在素材库选中 2 项（当前条件共 40 项，只加载了 2 项）',
        );
        await _tapSettled(tester, const Key('workflow-run-pick-destination'));
        await _prepare(tester);
        expect(gateway.lastCallOf('snapshotSelection')!.args, <String, Object?>{
          'query': '素材库中的选择',
          'assetIds': <int>[5, 6],
          'total': 40,
        });
        expect(
          (gateway.lastCallOf('prepareWorkflowInstance')!.args['inputs']!
              as Map<String, Object?>)['selectionRef'],
          'sel-snapshot-1',
        );
      },
    );

    testWidgets(
      'trash.empty preview names the separate UI and skipped result says it was not executed (I-23)',
      (tester) async {
        final FakeWorkflowGateway gateway = FakeWorkflowGateway();
        await _pumpSingle(tester, gateway, _trashView());
        await _tapSettled(tester, const Key('workflow-run-pick-destination'));
        await _prepare(tester);
        expect(
          _textOf(tester, 'workflow-run-separate-notice'),
          '第 2 步「清空回收站」需要您在回收站界面单独确认，流程不会执行这一步。',
        );
        expect(
          _textOf(tester, 'workflow-run-preview-step-2'),
          contains('（需单独确认）'),
        );
        expect(
          _textOf(tester, 'workflow-run-preview-step-2'),
          contains('第 2 步「清空回收站」'),
        );
        expect(
          _textOf(tester, 'workflow-run-preview-step-2'),
          contains('回收站界面单独确认'),
        );
        expect(find.byKey(const Key('workflow-run-confirm')), findsOneWidget);

        // Re-confirm of a finished plan returns the report immediately.
        gateway.reports['plan-wf-1'] = workflowReportOf(
          'plan-wf-1',
          operationId: 'op-plan-wf-1',
          operationState: 'succeeded',
          steps: <WorkflowRunStepResult>[
            workflowStepResultOf(1, 'exports.submit', '复制导出'),
            workflowStepResultOf(
              2,
              'trash.empty.submit',
              '清空回收站',
              state: 'skipped',
              done: 0,
              total: 0,
            ),
          ],
          summary: '已完成可执行步骤；清空回收站需要您单独确认。',
        );
        gateway.startQueue.add(
          const WorkflowRunStart(
            planId: 'plan-wf-1',
            operationId: 'op-plan-wf-1',
            operationState: 'succeeded',
            replayed: false,
            canCancel: false,
          ),
        );
        await _confirmAndStart(tester);
        await tester.pumpAndSettle();
        expect(gateway.callsOf('runWorkflowInstance').length, 1);
        expect(find.byKey(const Key('workflow-run-preview')), findsNothing);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-result-state')))
              .data,
          '运行结果：已完成',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('workflow-run-step-2'))).data,
          '第 2 步「清空回收站」：已跳过：需要您在回收站界面单独确认，本流程不会执行这一步。',
        );
        expect(find.byKey(const Key('workflow-run-partial-note')), findsNothing);
      },
    );

    testWidgets(
      'prepare and start disable their buttons while pending; one response one action',
      (tester) async {
        final FakeWorkflowGateway gateway = FakeWorkflowGateway();
        await _pumpSingle(tester, gateway, _simpleView());
        final Completer<void> prepareGate = gateway.holdNext(
          'prepareWorkflowInstance',
        );
        final Completer<void> startGate = gateway.holdNext(
          'runWorkflowInstance',
        );

        await _tapNoSettle(tester, const Key('workflow-run-prepare'));
        expect(
          tester
              .widget<TeaButton>(find.byKey(const Key('workflow-run-prepare')))
              .label,
          '正在准备计划…',
        );
        expect(
          tester
              .widget<TeaButton>(find.byKey(const Key('workflow-run-prepare')))
              .onPressed,
          isNull,
        );
        expect(find.byKey(const Key('workflow-run-confirm')), findsNothing);
        prepareGate.complete();
        await tester.pumpAndSettle();
        expect(gateway.callsOf('prepareWorkflowInstance').length, 1);
        expect(find.byKey(const Key('workflow-run-confirm')), findsOneWidget);

        gateway.reports['plan-wf-1'] = workflowReportOf(
          'plan-wf-1',
          operationId: 'op-plan-wf-1',
          operationState: 'succeeded',
          steps: <WorkflowRunStepResult>[
            workflowStepResultOf(1, 'exports.submit', '复制导出'),
          ],
        );
        await tester.ensureVisible(find.byKey(const Key('workflow-run-confirm')));
        await tester.tap(find.byKey(const Key('workflow-run-confirm')));
        await tester.pump();
        expect(
          tester
              .widget<TeaButton>(find.byKey(const Key('workflow-run-confirm')))
              .label,
          '正在确认…',
        );
        expect(
          tester
              .widget<TeaButton>(find.byKey(const Key('workflow-run-confirm')))
              .onPressed,
          isNull,
        );
        startGate.complete();
        await tester.pump();
        await tester.pump();
        await _letPoll(tester);
        expect(gateway.callsOf('runWorkflowInstance').length, 1);
        expect(find.byKey(const Key('workflow-run-summary')), findsOneWidget);
        await _letPoll(tester);
      },
    );
  });

  group('WorkflowRunDialog blocked/error branches', () {
    testWidgets('archived, source, missing service and required blockers (I-24)', (
      tester,
    ) async {
      final FakeWorkflowGateway gateway = FakeWorkflowGateway();
      bool closed = false;
      await _pumpSingle(
        tester,
        gateway,
        workflowViewOf(name: '旧流程', archived: true, runtimeInputs: const []),
        onClose: () => closed = true,
      );
      expect(
        _textOf(tester, 'workflow-run-archived'),
        '这个常用流程已停用：不能产生新计划，历史版本仍可查看。',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('workflow-run-blocked')))
            .data,
        '这个常用流程已停用，不能产生新计划；历史版本仍可查看。',
      );
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('workflow-run-prepare')))
            .onPressed,
        isNull,
      );
      await _tapSettled(tester, const Key('workflow-run-close'));
      expect(closed, isTrue);

      await _pumpSingle(tester, gateway, _sourceView());
      await tester.pump();
      expect(
        tester
            .widget<Text>(find.byKey(const Key('workflow-run-source-readonly')))
            .data,
        '请先在入库页选择来源目录',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const Key('workflow-run-blocked')))
            .data,
        '请先在入库页选择来源目录',
      );
      expect(
        find.text('来源目录不构成授权，流程也不会替您挑；请在入库页选好目录后再从那里开始。'),
        findsWidgets,
      );
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('workflow-run-prepare')))
            .onPressed,
        isNull,
      );

      // No AI connection configured -> service is blocked and named.
      gateway.connections = const <WorkflowAiService>[];
      await _pumpSingle(
        tester,
        gateway,
        _taggingOnlyView(),
        selected: 1,
      );
      await tester.pump();
      expect(find.text('需要先在设置里配置 AI 服务'), findsWidgets);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('workflow-run-blocked')))
            .data,
        '需要先在设置里配置 AI 服务',
      );
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('workflow-run-prepare')))
            .onPressed,
        isNull,
      );
    });

    testWidgets(
      'AI service dropdown labels missing credentials and tagging preview warns',
      (tester) async {
        final FakeWorkflowGateway gateway = FakeWorkflowGateway();
        await _pumpSingle(
          tester,
          gateway,
          _taggingOnlyView(),
          selected: 1,
        );
        await tester.pumpAndSettle();
        final Finder dropdown = find.byKey(
          const Key('workflow-run-service-dropdown'),
        );
        await tester.ensureVisible(dropdown);
        await tester.tap(dropdown);
        await tester.pumpAndSettle();
        expect(find.text('云端视觉'), findsWidgets);
        expect(find.text('本地模型（凭据不可用）'), findsWidgets);
        await tester.tap(find.text('云端视觉').last);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('workflow-run-blocked')), findsNothing);

        await _prepare(tester);
        expect(
          _textOf(tester, 'workflow-run-preview-step-1'),
          contains('第 1 步「执行打标」（2 项）（需单独确认）'),
        );
        expect(
          _textOf(tester, 'workflow-run-separate-notice'),
          contains('第 1 步「执行打标」需要您在打标界面单独确认，流程不会替您批准。'),
        );
        // The catalog warning about trusted review is shown in the preview.
        expect(find.text(workflowTaggingReviewWarning), findsOneWidget);
      },
    );

    testWidgets(
      'destination pick refusals/failures and prepare errors never show a preview',
      (tester) async {
        final FakeWorkflowGateway gateway = FakeWorkflowGateway();
        await _pumpSingle(tester, gateway, _exportInputView());
        // Picking returns null: still unset and still blocked, no error.
        gateway.pickedGrant = null;
        await _tapSettled(tester, const Key('workflow-run-pick-destination'));
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('workflow-run-destination-label')),
              )
              .data,
          '还没有选择目标目录',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-blocked')))
              .data,
          '请先填写「导出目标」',
        );
        expect(find.byKey(const Key('workflow-run-error')), findsNothing);

        // Picking fails: reason is prefixed and the grant stays unset.
        gateway.failNext(
          'pickDirectoryGrant',
          const BridgeFailure(
            code: TeaErrorCodes.grantRevoked,
            message: 'revoked',
          ),
        );
        await _tapSettled(tester, const Key('workflow-run-pick-destination'));
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-error')))
              .data,
          contains('选择导出目标失败：目录授权已被撤销'),
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-blocked')))
              .data,
          '请先填写「导出目标」',
        );

        // Prepare GRANT_REVOKED shows mapped error with no preview/no run.
        final FakeWorkflowGateway gateway2 = FakeWorkflowGateway();
        await _pumpSingle(tester, gateway2, _simpleView());
        gateway2.failNext(
          'prepareWorkflowInstance',
          const BridgeFailure(
            code: TeaErrorCodes.grantRevoked,
            message: 'revoked',
          ),
        );
        await _prepare(tester);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-error')))
              .data,
          '准备计划失败：目录授权已被撤销，请重新选择并授权目录后再试。',
        );
        expect(find.byKey(const Key('workflow-run-preview')), findsNothing);
        expect(find.byKey(const Key('workflow-run-confirm')), findsNothing);
        expect(gateway2.callsOf('runWorkflowInstance'), isEmpty);

        // Edited workflow -> PLAN_CHANGED wording, still no preview.
        gateway2.failNext(
          'prepareWorkflowInstance',
          const BridgeFailure(code: TeaErrorCodes.planChanged, message: 'x'),
        );
        await _prepare(tester);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-error')))
              .data,
          '准备计划失败：流程内容已变化，请重新准备。',
        );
        expect(find.byKey(const Key('workflow-run-preview')), findsNothing);
        expect(gateway2.callsOf('runWorkflowInstance'), isEmpty);
      },
    );

    testWidgets(
      'list loading failures surface and collection defaults to the root target',
      (tester) async {
        final FakeWorkflowGateway gateway = FakeWorkflowGateway();
        await _pumpSingle(tester, gateway, _moveView());
        await tester.pumpAndSettle();
        expect(find.text('全部素材'), findsWidgets);
        expect(find.byKey(const Key('workflow-run-blocked')), findsNothing);
        await _prepare(tester);
        expect(
          (gateway.lastCallOf('prepareWorkflowInstance')!.args['inputs']!
              as Map<String, Object?>)['collectionRef'],
          'collection-root',
        );

        // Collection list failure.
        final FakeWorkflowGateway failingMove = FakeWorkflowGateway();
        failingMove.failNext(
          'listMoveTargets',
          const BridgeFailure(code: 'INTERNAL', message: '读不到分库'),
        );
        await _pumpSingle(tester, failingMove, _moveView());
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-error')))
              .data,
          contains('读取分库失败：'),
        );
        expect(find.text('请选择分库…'), findsWidgets);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-blocked')))
              .data,
          '请先填写「目标分库」',
        );

        // Service list failure.
        final FakeWorkflowGateway failingService = FakeWorkflowGateway();
        failingService.failNext(
          'listAiConnections',
          const BridgeFailure(code: 'INTERNAL', message: '读不到服务'),
        );
        await _pumpSingle(
          tester,
          failingService,
          _taggingOnlyView(),
          selected: 1,
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-error')))
              .data,
          contains('读取 AI 服务失败：'),
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-blocked')))
              .data,
          '需要先在设置里配置 AI 服务',
        );
      },
    );

    testWidgets(
      'run start failure keeps the dialog out of the run view and retry works',
      (tester) async {
        final FakeWorkflowGateway gateway = FakeWorkflowGateway();
        await _pumpSingle(tester, gateway, _simpleView());
        await _prepare(tester);
        expect(find.byKey(const Key('workflow-run-preview')), findsOneWidget);
        gateway.failNext(
          'runWorkflowInstance',
          const BridgeFailure(code: TeaErrorCodes.planChanged, message: 'x'),
        );
        await _confirmAndStart(tester);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-error')))
              .data,
          '执行失败：流程内容已变化，请重新准备。',
        );
        expect(find.byKey(const Key('workflow-run-preview')), findsOneWidget);
        expect(find.byKey(const Key('workflow-run-progress')), findsNothing);
        expect(find.byKey(const Key('workflow-run-confirm')), findsOneWidget);
        expect(gateway.callsOf('runWorkflowInstance').length, 1);

        // Retry succeeds as an idempotent terminal replay and reads the report.
        gateway.reports['plan-wf-1'] = workflowReportOf(
          'plan-wf-1',
          operationId: 'op-plan-wf-1',
          operationState: 'succeeded',
          steps: <WorkflowRunStepResult>[
            workflowStepResultOf(1, 'exports.submit', '复制导出'),
          ],
        );
        gateway.startQueue.add(
          const WorkflowRunStart(
            planId: 'plan-wf-1',
            operationId: 'op-plan-wf-1',
            operationState: 'succeeded',
            replayed: false,
            canCancel: false,
          ),
        );
        await _confirmAndStart(tester);
        await tester.pumpAndSettle();
        expect(gateway.callsOf('runWorkflowInstance').length, 2);
        expect(find.byKey(const Key('workflow-run-summary')), findsOneWidget);
      },
    );
  });

  group('WorkflowRunDialog running/cancel/report states', () {
    testWidgets(
      'progress, cancel request stays disabled, and cancelled report keeps completed items (I-26)',
      (tester) async {
        final FakeWorkflowGateway gateway = FakeWorkflowGateway();
        await _pumpSingle(tester, gateway, _simpleView());
        await _prepare(tester);
        expect(find.byKey(const Key('workflow-run-preview')), findsOneWidget);

        // Running report with partial progress.
        gateway.reports['plan-wf-1'] = workflowReportOf(
          'plan-wf-1',
          operationId: 'op-plan-wf-1',
          operationState: 'running',
          steps: <WorkflowRunStepResult>[
            workflowStepResultOf(
              1,
              'exports.submit',
              '复制导出',
              state: 'running',
              done: 1,
              total: 3,
            ),
          ],
          summary: '正在执行：复制导出',
        );
        await _confirmAndStart(tester);
        await _letPoll(tester);
        expect(
          tester.widget<Text>(find.byKey(const Key('workflow-run-phase'))).data,
          '正在执行，请稍候 · 正在运行',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-progress-count')))
              .data,
          '已完成 1 / 3',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('workflow-run-progress-step-1')),
              )
              .data,
          '第 1 步「复制导出」：已完成 1 / 3',
        );
        expect(
          tester.widget<TeaButton>(find.byKey(const Key('workflow-run-cancel'))).label,
          '取消任务',
        );

        final Completer<void> cancelGate = gateway.holdNext(
          'cancelWorkflowInstance',
        );
        await _tapNoSettle(tester, const Key('workflow-run-cancel'));
        expect(
          tester.widget<TeaButton>(find.byKey(const Key('workflow-run-cancel'))).label,
          '正在取消…',
        );
        expect(
          tester
              .widget<TeaButton>(find.byKey(const Key('workflow-run-cancel')))
              .onPressed,
          isNull,
        );
        cancelGate.complete();
        await tester.pump();
        await tester.pump();
        expect(gateway.lastCallOf('cancelWorkflowInstance')!.args, <String, Object?>{
          'operationId': 'op-plan-wf-1',
        });
        expect(
          tester.widget<TeaButton>(find.byKey(const Key('workflow-run-cancel'))).label,
          '已请求取消',
        );
        expect(
          tester
              .widget<TeaButton>(find.byKey(const Key('workflow-run-cancel')))
              .onPressed,
          isNull,
        );
        // Until the report decides, the run is still shown as running.
        expect(find.byKey(const Key('workflow-run-progress')), findsOneWidget);
        expect(find.byKey(const Key('workflow-run-summary')), findsNothing);

        // The next poll returns the cancelled report with completed items kept.
        gateway.reports['plan-wf-1'] = workflowReportOf(
          'plan-wf-1',
          operationId: 'op-plan-wf-1',
          operationState: 'cancelled',
          steps: <WorkflowRunStepResult>[
            workflowStepResultOf(
              1,
              'exports.submit',
              '复制导出',
              state: 'succeeded',
              done: 2,
              total: 3,
            ),
            workflowStepResultOf(
              2,
              'exports.submit',
              '复制导出（剩余）',
              state: 'cancelled',
              done: 0,
              total: 1,
            ),
          ],
          summary: '已取消；已完成的项保留。',
        );
        await _letPoll(tester, cycles: 5);
        expect(find.byKey(const Key('workflow-run-progress')), findsNothing);
        expect(find.byKey(const Key('workflow-run-summary')), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-result-state')))
              .data,
          '运行结果：已取消',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-cancelled-note')))
              .data,
          '任务已取消：已完成的项保留，未开始的项不再执行。',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('workflow-run-step-1'))).data,
          '第 1 步「复制导出」：已成功',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('workflow-run-step-2'))).data,
          contains('已取消'),
        );
        await _letPoll(tester);
        // No extra cancellation was requested by polling.
        expect(gateway.callsOf('cancelWorkflowInstance').length, 1);
        // A cancelled run has no legitimate retry/re-confirm action here.
        expect(find.byKey(const Key('workflow-run-reconfirm')), findsNothing);
      },
    );

    testWidgets(
      'cancel failure shows a mapped error and keeps cancel available (I-26)',
      (tester) async {
        final FakeWorkflowGateway gateway = FakeWorkflowGateway();
        await _pumpSingle(tester, gateway, _simpleView());
        await _prepare(tester);
        gateway.reports['plan-wf-1'] = workflowReportOf(
          'plan-wf-1',
          operationId: 'op-plan-wf-1',
          operationState: 'running',
          steps: <WorkflowRunStepResult>[
            workflowStepResultOf(
              1,
              'exports.submit',
              '复制导出',
              state: 'running',
              done: 0,
              total: 2,
            ),
          ],
          summary: '执行中',
        );
        await _confirmAndStart(tester);
        await _letPoll(tester);
        gateway.failNext(
          'cancelWorkflowInstance',
          const BridgeFailure(code: TeaErrorCodes.grantRevoked, message: 'x'),
        );
        await _tapNoSettle(tester, const Key('workflow-run-cancel'));
        await tester.pump();
        await tester.pump();
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-cancel-error')))
              .data,
          contains('取消失败：目录授权已被撤销'),
        );
        final TeaButton cancel = tester.widget<TeaButton>(
          find.byKey(const Key('workflow-run-cancel')),
        );
        expect(cancel.label, '取消任务');
        expect(cancel.onPressed, isNotNull);
        expect(find.byKey(const Key('workflow-run-progress')), findsOneWidget);

        // Let the run finish so no timers remain.
        gateway.reports['plan-wf-1'] = workflowReportOf(
          'plan-wf-1',
          operationId: 'op-plan-wf-1',
          operationState: 'cancelled',
          steps: <WorkflowRunStepResult>[
            workflowStepResultOf(
              1,
              'exports.submit',
              '复制导出',
              state: 'succeeded',
              done: 2,
              total: 2,
            ),
          ],
        );
        await _letPoll(tester, cycles: 5);
        expect(find.byKey(const Key('workflow-run-summary')), findsOneWidget);
        await _letPoll(tester);
      },
    );

    testWidgets(
      'partially_succeeded keeps independent success, shows skipped prerequisite and partial note (I-27)',
      (tester) async {
        final FakeWorkflowGateway gateway = FakeWorkflowGateway();
        await _pumpSingle(tester, gateway, _simpleView());
        await _prepare(tester);
        gateway.reports['plan-wf-1'] = workflowReportOf(
          'plan-wf-1',
          operationId: 'op-plan-wf-1',
          operationState: 'partially_succeeded',
          steps: <WorkflowRunStepResult>[
            workflowStepResultOf(1, 'imports.submit', '执行导入'),
            workflowStepResultOf(
              2,
              'tagging.submit',
              '执行打标',
              state: 'skipped',
              message: '前置步骤没有全部完成，本步已跳过。',
              done: 0,
              total: 2,
            ),
            workflowStepResultOf(
              3,
              'exports.submit',
              '复制导出',
              state: 'succeeded',
              done: 1,
              total: 1,
            ),
          ],
          summary: '第 1、3 步完成；第 2 步已跳过。',
        );
        await _confirmAndStart(tester);
        await _letPoll(tester);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-result-state')))
              .data,
          '运行结果：部分完成',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-partial-note')))
              .data,
          '部分步骤未完成，未完成的步骤保持原样，不会自动重试。',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('workflow-run-step-1'))).data,
          '第 1 步「执行导入」：已成功',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('workflow-run-step-2'))).data,
          '第 2 步「执行打标」：已跳过：前置步骤没有全部完成，本步已跳过。',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('workflow-run-step-3'))).data,
          '第 3 步「复制导出」：已成功',
        );
        expect(find.byKey(const Key('workflow-run-reconfirm')), findsOneWidget);
        expect(gateway.callsOf('runWorkflowInstance').length, 1);
        await _letPoll(tester);
      },
    );

    testWidgets(
      'outcome_unknown shows its notice and offers no reconfirm or retry in the run view',
      (tester) async {
        final FakeWorkflowGateway gateway = FakeWorkflowGateway();
        await _pumpSingle(tester, gateway, _simpleView());
        await _prepare(tester);
        gateway.reports['plan-wf-1'] = workflowReportOf(
          'plan-wf-1',
          operationId: 'op-plan-wf-1',
          operationState: 'outcome_unknown',
          steps: <WorkflowRunStepResult>[
            workflowStepResultOf(
              1,
              'exports.submit',
              '复制导出',
              state: 'outcome_unknown',
              done: 0,
              total: 2,
            ),
          ],
          summary: '写入结果未知，需要核对。',
        );
        gateway.startQueue.add(
          const WorkflowRunStart(
            planId: 'plan-wf-1',
            operationId: 'op-plan-wf-1',
            operationState: 'outcome_unknown',
            replayed: false,
            canCancel: false,
          ),
        );
        await _confirmAndStart(tester);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('workflow-run-outcome-unknown-note')),
              )
              .data,
          '部分步骤结果未知，请到任务记录里核对后再决定是否重试。',
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-result-state')))
              .data,
          '运行结果：结果未知',
        );
        expect(gateway.callsOf('runWorkflowInstance').length, 1);
        // The backend only returns the same terminal operation for a re-submit
        // of this plan; outcome reconciliation belongs to the task card and
        // must not be faked as a fresh run from this dialog.
        expect(find.byKey(const Key('workflow-run-reconfirm')), findsNothing);
        await _letPoll(tester);
        expect(gateway.callsOf('runWorkflowInstance').length, 1);
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('workflow-run-outcome-unknown-note')),
              )
              .data,
          '部分步骤结果未知，请到任务记录里核对后再决定是否重试。',
        );
      },
    );

    testWidgets(
      'failed report offers no reconfirm or retry button in the run view',
      (tester) async {
        final FakeWorkflowGateway gateway = FakeWorkflowGateway();
        await _pumpSingle(tester, gateway, _simpleView());
        await _prepare(tester);
        gateway.reports['plan-wf-1'] = workflowReportOf(
          'plan-wf-1',
          operationId: 'op-plan-wf-1',
          operationState: 'failed',
          steps: <WorkflowRunStepResult>[
            workflowStepResultOf(
              1,
              'exports.submit',
              '复制导出',
              state: 'failed',
              done: 0,
              total: 1,
            ),
          ],
          summary: '执行失败，未完成的项保持原样。',
        );
        gateway.startQueue.add(
          const WorkflowRunStart(
            planId: 'plan-wf-1',
            operationId: 'op-plan-wf-1',
            operationState: 'failed',
            replayed: false,
            canCancel: false,
          ),
        );
        await _confirmAndStart(tester);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-result-state')))
              .data,
          '运行结果：失败',
        );
        expect(find.byKey(const Key('workflow-run-reconfirm')), findsNothing);
        expect(gateway.callsOf('runWorkflowInstance').length, 1);
        await _letPoll(tester);
        expect(gateway.callsOf('runWorkflowInstance').length, 1);
        expect(find.byKey(const Key('workflow-run-reconfirm')), findsNothing);
      },
    );

    testWidgets(
      'succeeded report re-confirm replays the same plan and shows the replay notice',
      (tester) async {
        final FakeWorkflowGateway gateway = FakeWorkflowGateway();
        await _pumpSingle(tester, gateway, _simpleView());
        await _prepare(tester);
        gateway.reports['plan-wf-1'] = workflowReportOf(
          'plan-wf-1',
          operationId: 'op-plan-wf-1',
          operationState: 'succeeded',
          steps: <WorkflowRunStepResult>[
            workflowStepResultOf(1, 'exports.submit', '复制导出'),
          ],
        );
        gateway.startQueue.add(
          const WorkflowRunStart(
            planId: 'plan-wf-1',
            operationId: 'op-plan-wf-1',
            operationState: 'succeeded',
            replayed: false,
            canCancel: false,
          ),
        );
        await _confirmAndStart(tester);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-result-state')))
              .data,
          '运行结果：已完成',
        );
        expect(find.byKey(const Key('workflow-run-reconfirm')), findsOneWidget);
        expect(find.byKey(const Key('workflow-run-replay-notice')), findsNothing);
        expect(find.text('任务编号：op-plan-wf-1'), findsOneWidget);

        // Re-confirming a succeeded plan is an idempotent replay of the same
        // operation (replayed: true), not a new task.
        gateway.startQueue.add(
          const WorkflowRunStart(
            planId: 'plan-wf-1',
            operationId: 'op-plan-wf-1',
            operationState: 'succeeded',
            replayed: true,
            canCancel: false,
          ),
        );
        await _tapSettled(tester, const Key('workflow-run-reconfirm'));
        expect(gateway.callsOf('runWorkflowInstance'), hasLength(2));
        expect(
          gateway.lastCallOf('runWorkflowInstance')!.args,
          <String, Object?>{'planId': 'plan-wf-1'},
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-replay-notice')))
              .data,
          operationReplayNotice,
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-result-state')))
              .data,
          '运行结果：已完成',
        );
        expect(find.text('任务编号：op-plan-wf-1'), findsOneWidget);
        expect(find.byKey(const Key('workflow-run-reconfirm')), findsOneWidget);
      },
    );

    testWidgets(
      'replayed start receipt shows the exact replay notice (I-28)',
      (tester) async {
        final FakeWorkflowGateway gateway = FakeWorkflowGateway();
        await _pumpSingle(tester, gateway, _simpleView());
        await _prepare(tester);
        gateway.reports['plan-wf-1'] = workflowReportOf(
          'plan-wf-1',
          operationId: 'op-plan-wf-1',
          operationState: 'succeeded',
          steps: <WorkflowRunStepResult>[
            workflowStepResultOf(1, 'exports.submit', '复制导出'),
          ],
        );
        gateway.startQueue.add(
          const WorkflowRunStart(
            planId: 'plan-wf-1',
            operationId: 'op-plan-wf-1',
            operationState: 'running',
            replayed: true,
            canCancel: true,
          ),
        );
        await _confirmAndStart(tester);
        await _letPoll(tester);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-replay-notice')))
              .data,
          operationReplayNotice,
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('workflow-run-session-plan-id')),
              )
              .data,
          '本次计划编号：plan-wf-1',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('workflow-run-operation-id')),
              )
              .data,
          '任务编号：op-plan-wf-1',
        );
        await _letPoll(tester);
      },
    );

    testWidgets(
      'live poll error keeps the previous report and clears after a later success (I-29)',
      (tester) async {
        final FakeWorkflowGateway gateway = FakeWorkflowGateway();
        await _pumpSingle(tester, gateway, _simpleView());
        await _prepare(tester);
        gateway.reports['plan-wf-1'] = workflowReportOf(
          'plan-wf-1',
          operationId: 'op-plan-wf-1',
          operationState: 'running',
          steps: <WorkflowRunStepResult>[
            workflowStepResultOf(
              1,
              'exports.submit',
              '复制导出',
              state: 'running',
              done: 1,
              total: 2,
            ),
          ],
        );
        await _confirmAndStart(tester);
        await _letPoll(tester);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-progress-count')))
              .data,
          '已完成 1 / 2',
        );

        gateway.failNext(
          'workflowRunInstanceReport',
          const BridgeFailure(code: 'INTERNAL', message: '网络抖动'),
        );
        // Two poll calls fail so that the failure state is still visible even
        // if a second poll fires within the same 12ms pump window.
        gateway.failNext(
          'workflowRunInstanceReport',
          const BridgeFailure(code: 'INTERNAL', message: '网络抖动'),
        );
        await tester.pump(const Duration(milliseconds: 12));
        await tester.pump();
        await tester.pump();
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-live-error')))
              .data,
          contains('读取进度失败（仍会继续重试）：'),
        );
        // The previous report is not wiped by one poll failure.
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-progress-count')))
              .data,
          '已完成 1 / 2',
        );
        expect(find.byKey(const Key('workflow-run-cancel')), findsOneWidget);

        gateway.reports['plan-wf-1'] = workflowReportOf(
          'plan-wf-1',
          operationId: 'op-plan-wf-1',
          operationState: 'succeeded',
          steps: <WorkflowRunStepResult>[
            workflowStepResultOf(1, 'exports.submit', '复制导出'),
          ],
          summary: '已完成。',
        );
        await _letPoll(tester, cycles: 5);
        expect(find.byKey(const Key('workflow-run-live-error')), findsNothing);
        expect(find.byKey(const Key('workflow-run-summary')), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-result-state')))
              .data,
          '运行结果：已完成',
        );
        await _letPoll(tester);
      },
    );

    testWidgets(
      'resumed running plan backfills operation id from the report and can be cancelled',
      (tester) async {
        final FakeWorkflowGateway gateway = FakeWorkflowGateway();
        gateway.reports['plan-live'] = workflowReportOf(
          'plan-live',
          operationId: 'op-live',
          operationState: 'running',
          steps: <WorkflowRunStepResult>[
            workflowStepResultOf(
              1,
              'exports.submit',
              '复制导出',
              state: 'running',
              done: 0,
              total: 1,
            ),
          ],
          summary: '正在执行。',
        );
        await _pumpDialog(
          tester,
          gateway,
          _simpleView(),
          resumePlanId: 'plan-live',
          onClose: () {},
          settle: false,
        );
        final ProviderContainer container = ProviderScope.containerOf(
          tester.element(find.byType(WorkflowRunDialog)),
        );
        await _letPoll(tester);
        final WorkflowRunSession? session = container
            .read(workflowRunControllerProvider)
            .sessionOf('plan-live');
        expect(session, isNotNull);
        expect(session!.operationId, 'op-live');
        expect(session.canCancel, isTrue);
        expect(find.text('任务编号：op-live'), findsOneWidget);
        expect(find.byKey(const Key('workflow-run-progress')), findsOneWidget);
        expect(find.byKey(const Key('workflow-run-cancel')), findsOneWidget);
        expect(find.byKey(const Key('workflow-run-cancel-error')), findsNothing);
        expect(gateway.callsOf('cancelWorkflowInstance'), isEmpty);

        await _tapNoSettle(tester, const Key('workflow-run-cancel'));
        await tester.pump();
        await tester.pump();
        expect(gateway.callsOf('cancelWorkflowInstance'), hasLength(1));
        expect(
          gateway.lastCallOf('cancelWorkflowInstance')!.args,
          <String, Object?>{'operationId': 'op-live'},
        );
        final WorkflowRunSession? afterCancel = container
            .read(workflowRunControllerProvider)
            .sessionOf('plan-live');
        expect(afterCancel!.cancelRequested, isTrue);
        expect(afterCancel.cancelError, isNull);
        expect(find.byKey(const Key('workflow-run-cancel-error')), findsNothing);
        expect(find.textContaining('任务尚未受理'), findsNothing);

        // Let the report finish so the test leaves no live polling behind.
        gateway.reports['plan-live'] = workflowReportOf(
          'plan-live',
          operationId: 'op-live',
          operationState: 'cancelled',
          steps: <WorkflowRunStepResult>[
            workflowStepResultOf(
              1,
              'exports.submit',
              '复制导出',
              state: 'cancelled',
            ),
          ],
          summary: '已取消。',
        );
        await _letPoll(tester, cycles: 5);
        expect(find.byKey(const Key('workflow-run-cancel-error')), findsNothing);
        expect(
          find.byKey(const Key('workflow-run-cancelled-note')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('workflow-run-reconfirm')), findsNothing);
      },
    );

    testWidgets(
      'resume mode reads the same plan without replaying writes or cancelling (I-29)',
      (tester) async {
        final FakeWorkflowGateway gateway = FakeWorkflowGateway();
        gateway.reports['plan-old'] = workflowReportOf(
          'plan-old',
          operationId: 'op-old',
          operationState: 'succeeded',
          steps: <WorkflowRunStepResult>[
            workflowStepResultOf(1, 'exports.submit', '复制导出'),
          ],
          summary: '上次已成功。',
        );
        final Completer<void> reportGate = gateway.holdNext(
          'workflowRunInstanceReport',
        );
        await _pumpDialog(
          tester,
          gateway,
          _simpleView(),
          resumePlanId: 'plan-old',
          onClose: () {},
        );
        await tester.pump();
        // While the report is still being read, no summary/inputs are shown yet.
        expect(find.byKey(const Key('workflow-run-summary')), findsNothing);
        expect(find.byKey(const Key('workflow-run-preview')), findsNothing);
        expect(find.byKey(const Key('workflow-run-prepare')), findsNothing);
        expect(gateway.callsOf('runWorkflowInstance'), isEmpty);
        reportGate.complete();
        await tester.pumpAndSettle();
        expect(
          find.textContaining('运行记录 · 打标导出（第 1 版）'),
          findsOneWidget,
        );
        expect(
          find.textContaining('关闭窗口不会取消任务；这次是重新查看同一份计划，没有新建任务。'),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Text>(find.byKey(const Key('workflow-run-replay-notice')))
              .data,
          operationReplayNotice,
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('workflow-run-session-plan-id')),
              )
              .data,
          '本次计划编号：plan-old',
        );
        expect(
          tester.widget<Text>(find.byKey(const Key('workflow-run-result-state'))).data,
          '运行结果：已完成',
        );
        // Resume shows only the run record: fresh inputs are absent.
        expect(find.byKey(const Key('workflow-run-preview')), findsNothing);
        expect(find.byKey(const Key('workflow-run-prepare')), findsNothing);
        expect(find.byKey(const Key('workflow-run-confirm')), findsNothing);
        expect(find.byKey(const Key('workflow-run-selection')), findsNothing);
        expect(find.byKey(const Key('workflow-run-close')), findsOneWidget);
        expect(gateway.callsOf('runWorkflowInstance'), isEmpty);
        expect(gateway.callsOf('cancelWorkflowInstance'), isEmpty);
        // The report was read exactly once for a terminal plan.
        expect(gateway.callsOf('workflowRunInstanceReport').length, 1);
      },
    );
  });
}
