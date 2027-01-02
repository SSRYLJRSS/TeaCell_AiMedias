import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/plans/plans.dart';
import 'package:teacell_ai_media_manager/features/workflows/workflows.dart';

import '../../helpers/pump_tea_app.dart';
import 'workflow_test_support.dart';

Future<void> _tap(WidgetTester tester, String key) async {
  final Finder finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

String _textOfKey(WidgetTester tester, String key) {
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

Finder _searchField(WidgetTester tester) {
  return find.descendant(
    of: find.byKey(const Key('workflow-search')),
    matching: find.byType(TextField),
  );
}

Finder _renameField(WidgetTester tester) {
  return find.descendant(
    of: find.byKey(const Key('workflow-rename-input')),
    matching: find.byType(TextField),
  );
}

Finder _formField(WidgetTester tester, String key) {
  return find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField));
}

bool _enabled(WidgetTester tester, String key) {
  return tester.widget<TeaButton>(find.byKey(Key(key))).onPressed != null;
}

WorkflowView _detailedV2View() {
  return workflowViewOf(
    workflowRef: 'wf-a',
    version: 2,
    name: '打标导出',
    description: '第二版说明。',
    steps: const <WorkflowStepView>[
      WorkflowStepView(
        capability: 'tagging.submit',
        label: '执行打标',
        reviewKind: 'ordinary',
        warning: workflowTaggingReviewWarning,
      ),
      WorkflowStepView(
        capability: 'exports.submit',
        label: '复制导出',
        reviewKind: 'ordinary',
      ),
      WorkflowStepView(
        capability: 'trash.empty.submit',
        label: '清空回收站',
        dependsOn: 1,
        reviewKind: 'permanent_trash',
        warning: '永久清空回收站只能由用户在回收站界面单独确认。',
      ),
    ],
    requires: const <String>['执行打标', '复制导出', '清空回收站'],
  );
}

Future<void> _letPoll(WidgetTester tester, {int cycles = 4}) async {
  for (int i = 0; i < cycles; i++) {
    await tester.pump(const Duration(milliseconds: 12));
    await tester.pump();
  }
}

void main() {
  testWidgets('lists workflows, filters archived/search, and maps load errors', (
    tester,
  ) async {
    final FakeWorkflowGateway gateway = FakeWorkflowGateway();
    gateway.seedWorkflow(
      workflowViewOf(workflowRef: 'wf-a', name: '打标导出'),
    );
    gateway.seedWorkflow(
      workflowViewOf(
        workflowRef: 'wf-b',
        name: '归档流程',
        archived: true,
        steps: const <WorkflowStepView>[
          WorkflowStepView(
            capability: 'exports.submit',
            label: '复制导出',
            reviewKind: 'ordinary',
          ),
        ],
        requires: const <String>['复制导出'],
        parameters: const <WorkflowParameterDefinition>[],
        runtimeInputs: const <WorkflowRuntimeInput>[],
      ),
    );
    await pumpWorkflowPanel(tester, gateway);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('workflow-item-wf-a')), findsOneWidget);
    expect(find.byKey(const Key('workflow-item-wf-b')), findsNothing);
    expect(
      gateway.lastCallOf('listWorkflows')!.args,
      <String, Object?>{'includeArchived': false, 'nameQuery': null},
    );
    expect(find.text('第 1 版'), findsOneWidget);
    expect(find.text('执行打标 → 复制导出 · 复用时还要选 2 项输入'), findsOneWidget);

    await _tap(tester, 'workflow-include-archived');
    expect(
      gateway.lastCallOf('listWorkflows')!.args,
      <String, Object?>{'includeArchived': true, 'nameQuery': null},
    );
    expect(find.byKey(const Key('workflow-item-wf-b')), findsOneWidget);
    expect(
      _textOfKey(tester, 'workflow-archived-badge-wf-b'),
      '已停用',
    );

    await tester.enterText(_searchField(tester), '打标');
    await tester.pump();
    await _tap(tester, 'workflow-search-submit');
    expect(
      gateway.lastCallOf('listWorkflows')!.args,
      <String, Object?>{'includeArchived': true, 'nameQuery': '打标'},
    );
    expect(find.byKey(const Key('workflow-item-wf-a')), findsOneWidget);
    expect(find.byKey(const Key('workflow-item-wf-b')), findsNothing);

    // A failed refresh keeps the existing list and maps the error.
    const BridgeFailure failure = BridgeFailure(
      code: TeaErrorCodes.grantRevoked,
      message: '授权撤销',
    );
    gateway.failNext('listWorkflows', failure);
    await tester.enterText(_searchField(tester), '');
    await tester.pump();
    await _tap(tester, 'workflow-search-submit');
    expect(
      _textOfKey(tester, 'workflow-panel-error'),
      '刷新列表失败：${planActionErrorText(failure)}',
    );
    expect(find.byKey(const Key('workflow-item-wf-a')), findsOneWidget);
    expect(find.byKey(const Key('workflow-panel-notice')), findsNothing);
  });

  testWidgets('empty list is rendered truthfully', (
    tester,
  ) async {
    final FakeWorkflowGateway emptyGateway = FakeWorkflowGateway();
    await pumpWorkflowPanel(tester, emptyGateway);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('workflow-empty')), findsOneWidget);
    expect(find.textContaining('还没有常用流程'), findsOneWidget);
  });

  testWidgets('initial load failure is rendered truthfully', (tester) async {
    final FakeWorkflowGateway failingGateway = FakeWorkflowGateway();
    const BridgeFailure failure = BridgeFailure(
      code: TeaErrorCodes.internal,
      message: '读取失败',
    );
    failingGateway.failNext('listWorkflows', failure);
    await pumpWorkflowPanel(tester, failingGateway);
    await tester.pumpAndSettle();
    expect(
      _textOfKey(tester, 'workflow-panel-error'),
      '读取常用流程失败：${planActionErrorText(failure)}',
    );
    expect(find.byKey(const Key('workflow-empty')), findsOneWidget);
  });

  testWidgets(
    'detail shows steps, tagging warning, parameters and read-only history (I-25)',
    (tester) async {
      final FakeWorkflowGateway gateway = FakeWorkflowGateway();
      gateway.seedWorkflow(workflowViewOf(workflowRef: 'wf-a', version: 1));
      gateway.seedWorkflow(_detailedV2View());
      await pumpWorkflowPanel(tester, gateway);
      await tester.pumpAndSettle();
      await _tap(tester, 'workflow-item-wf-a');
      expect(find.byKey(const Key('workflow-detail-wf-a')), findsOneWidget);
      expect(_textOfKey(tester, 'workflow-detail-title'), '打标导出 · 第 2 版');
      expect(
        _textOfKey(tester, 'workflow-detail-step-1'),
        '第 1 步「执行打标」（需确认）：$workflowTaggingReviewWarning',
      );
      expect(
        _textOfKey(tester, 'workflow-detail-step-2'),
        '第 2 步「复制导出」（需确认）',
      );
      expect(
        _textOfKey(tester, 'workflow-detail-step-3'),
        '第 3 步「清空回收站」（依赖第 2 步）（永久删除，需逐条审核）：永久清空回收站只能由用户在回收站界面单独确认。',
      );
      expect(
        find.text('复用顺序：执行打标 → 复制导出 → 清空回收站'),
        findsOneWidget,
      );
      expect(
        _textOfKey(tester, 'workflow-detail-tagging-warning'),
        workflowTaggingReviewWarning,
      );
      expect(
        _textOfKey(tester, 'workflow-detail-param-serviceRef'),
        '- AI 服务（必填）：本次使用的 AI 服务',
      );
      expect(find.textContaining('- 素材范围（必填）'), findsOneWidget);
      expect(find.textContaining('- AI 服务（必填）：本次使用的 AI 服务'), findsWidgets);
      expect(find.byKey(const Key('workflow-version-1')), findsOneWidget);
      expect(find.byKey(const Key('workflow-version-2')), findsOneWidget);

      await _tap(tester, 'workflow-version-1');
      expect(
        gateway.lastCallOf('getWorkflow')!.args,
        <String, Object?>{'workflowRef': 'wf-a', 'version': 1},
      );
      expect(find.byKey(const Key('workflow-history-view')), findsOneWidget);
      expect(
        _textOfKey(tester, 'workflow-history-notice'),
        '正在查看第 1 版（历史版本，只读）；当前第 2 版。历史版本仍可查看，旧版本快照不受后续修改影响。',
      );
      expect(_textOfKey(tester, 'workflow-history-title'), '打标导出 · 第 1 版');
      expect(find.byKey(const Key('workflow-history-step-1')), findsOneWidget);
      expect(find.byKey(const Key('workflow-history-step-2')), findsOneWidget);
      expect(find.byKey(const Key('workflow-history-step-3')), findsNothing);
      expect(_enabled(tester, 'workflow-action-reuse'), isFalse);
      expect(_enabled(tester, 'workflow-action-run'), isFalse);
      expect(_enabled(tester, 'workflow-action-edit'), isFalse);
      expect(_enabled(tester, 'workflow-action-rename'), isFalse);
      expect(_enabled(tester, 'workflow-action-archive'), isTrue);

      await _tap(tester, 'workflow-history-back');
      expect(find.byKey(const Key('workflow-history-view')), findsNothing);
      expect(_enabled(tester, 'workflow-action-reuse'), isTrue);
      expect(find.byKey(const Key('workflow-detail-wf-a')), findsOneWidget);

      // Failed history load keeps the detail and shows a mapped error.
      gateway.failNext(
        'getWorkflow',
        const BridgeFailure(code: TeaErrorCodes.notFound, message: '旧版本丢失'),
      );
      await _tap(tester, 'workflow-version-1');
      expect(
        _textOfKey(tester, 'workflow-panel-error'),
        startsWith('读取历史版本失败：'),
      );
      expect(find.byKey(const Key('workflow-history-view')), findsNothing);
      expect(find.byKey(const Key('workflow-detail-wf-a')), findsOneWidget);
    },
  );

  testWidgets('reuse prompt delegates the exact checklist without planning (I-21)', (
    tester,
  ) async {
    final FakeWorkflowGateway gateway = FakeWorkflowGateway();
    final WorkflowView view = workflowViewOf(workflowRef: 'wf-a');
    gateway.seedWorkflow(view);
    final List<String> prompts = <String>[];
    await pumpWorkflowPanel(
      tester,
      gateway,
      onReusePrompt: (String prompt) async => prompts.add(prompt),
    );
    await tester.pumpAndSettle();
    await _tap(tester, 'workflow-item-wf-a');
    await _tap(tester, 'workflow-action-reuse');
    expect(prompts, hasLength(1));
    expect(prompts.single, workflowReusePrompt(view));
    expect(
      _textOfKey(tester, 'workflow-panel-notice'),
      '已把「这次还要填什么」放回输入框；执行前仍会重新准备计划并经你确认。',
    );
    expect(
      gateway.calls.map((WorkflowCall c) => c.method).toSet(),
      <String>{'listWorkflows', 'stepCatalog'},
    );
    expect(find.byKey(const Key('workflow-run-dialog')), findsNothing);
  });

  testWidgets('reuse without a conversation or with failures reports errors', (
    tester,
  ) async {
    final FakeWorkflowGateway gateway = FakeWorkflowGateway();
    gateway.seedWorkflow(workflowViewOf(workflowRef: 'wf-a'));
    await pumpWorkflowPanel(tester, gateway);
    await tester.pumpAndSettle();
    await _tap(tester, 'workflow-item-wf-a');
    await _tap(tester, 'workflow-action-reuse');
    expect(
      _textOfKey(tester, 'workflow-panel-error'),
      '先在左侧选择一个对话，再把这个流程的输入清单放回输入框。',
    );
    expect(find.byKey(const Key('workflow-panel-notice')), findsNothing);

    await pumpWorkflowPanel(
      tester,
      gateway,
      onReusePrompt: (String prompt) async {
        throw const WorkflowPromptInjectionException(
          '没能把输入清单放回输入框：对话已关闭',
        );
      },
    );
    await tester.pumpAndSettle();
    await _tap(tester, 'workflow-item-wf-a');
    await _tap(tester, 'workflow-action-reuse');
    expect(
      _textOfKey(tester, 'workflow-panel-error'),
      '没能把输入清单放回输入框：对话已关闭',
    );
    expect(find.byKey(const Key('workflow-panel-notice')), findsNothing);

    const BridgeFailure failure = BridgeFailure(
      code: TeaErrorCodes.planChanged,
      message: '旧流程',
    );
    await pumpWorkflowPanel(
      tester,
      gateway,
      onReusePrompt: (String prompt) async => throw failure,
    );
    await tester.pumpAndSettle();
    await _tap(tester, 'workflow-item-wf-a');
    await _tap(tester, 'workflow-action-reuse');
    expect(
      _textOfKey(tester, 'workflow-panel-error'),
      planActionErrorText(failure),
    );
  });

  testWidgets(
    'create form saves only the closed definition and keeps the form on failure (I-19/I-20)',
    (tester) async {
      final FakeWorkflowGateway gateway = FakeWorkflowGateway();
      await pumpWorkflowPanel(
        tester,
        gateway,
        onReusePrompt: (String prompt) async {},
      );
      await tester.pumpAndSettle();
      await _tap(tester, 'workflow-new');
      expect(_textOfKey(tester, 'workflow-form-title'), '新建常用流程');
      expect(
        _textOfKey(tester, 'workflow-panel-notice'),
        '常用流程只保存「允许的步骤 + 参数定义」，不保存这次的素材、目录授权或密钥。',
      );
      expect(
        find.textContaining('表单里也没有素材 ID、真实路径、批准引用或凭据输入框'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('workflow-form-needs-step')), findsOneWidget);
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('workflow-form-submit')))
            .onPressed,
        isNull,
      );

      await tester.enterText(_formField(tester, 'workflow-form-name'), '导出流程');
      await tester.enterText(
        _formField(tester, 'workflow-form-description'),
        '先导出这一批',
      );
      await tester.pump();
      await _tap(tester, 'workflow-form-add-step');
      expect(find.text('第 1 步 · 复制导出'), findsOneWidget);
      await _tap(tester, 'workflow-form-add-step-select');
      expect(find.text('执行打标'), findsWidgets);
      expect(find.text('复制导出'), findsNothing);
      await tester.tap(find.text('执行打标').last);
      await tester.pumpAndSettle();
      await _tap(tester, 'workflow-form-add-step');
      expect(find.text('第 2 步 · 执行打标'), findsOneWidget);
      expect(
        _textOfKey(tester, 'workflow-form-tagging-warning'),
        workflowTaggingReviewWarning,
      );

      await _tap(tester, 'workflow-form-submit');
      expect(gateway.callsOf('createWorkflow'), hasLength(1));
      final Map<String, Object?> payload = gateway
          .lastCallOf('createWorkflow')!
          .args['draft']! as Map<String, Object?>;
      expect(payload.keys.toSet(), <String>{
        'name',
        'description',
        'steps',
        'parameters',
      });
      expect(payload['name'], '导出流程');
      expect(payload['description'], '先导出这一批');
      final List<Object?> steps = payload['steps']! as List<Object?>;
      expect(
        steps.map((Object? s) => (s! as Map<String, Object?>)['capability']),
        <String>['exports.submit', 'tagging.submit'],
      );
      final String serialized = payload.toString();
      for (final String forbidden in <String>[
        'assetId',
        'realPath',
        'approvalRef',
        'reviewRef',
        'credential',
        'secret',
      ]) {
        expect(serialized.contains(forbidden), isFalse, reason: forbidden);
      }
      expect(
        _textOfKey(tester, 'workflow-panel-notice'),
        '已保存「导出流程」（第 1 版）。',
      );
      expect(find.byKey(const Key('workflow-item-wf-new-1')), findsOneWidget);
      expect(_textOfKey(tester, 'workflow-detail-title'), '导出流程 · 第 1 版');

      // Failed save keeps the form open with the typed values.
      await _tap(tester, 'workflow-new');
      await tester.enterText(_formField(tester, 'workflow-form-name'), '失败流程');
      await tester.pump();
      await _tap(tester, 'workflow-form-add-step');
      const BridgeFailure failure = BridgeFailure(
        code: TeaErrorCodes.grantRevoked,
        message: '授权撤销',
      );
      gateway.failNext('createWorkflow', failure);
      await _tap(tester, 'workflow-form-submit');
      expect(
        _textOfKey(tester, 'workflow-panel-error'),
        '保存失败：${planActionErrorText(failure)}',
      );
      expect(find.byKey(const Key('workflow-form-title')), findsOneWidget);
      expect(find.byKey(const Key('workflow-panel-notice')), findsNothing);
      final EditableText nameField = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(const Key('workflow-form-name')),
          matching: find.byType(EditableText),
        ),
      );
      expect(nameField.controller.text, '失败流程');

      // Busy label while the save future is pending.
      final Completer<void> gate = gateway.holdNext('createWorkflow');
      await _tap(tester, 'workflow-form-submit');
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('workflow-form-submit')))
            .label,
        '正在保存…',
      );
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('workflow-form-submit')))
            .onPressed,
        isNull,
      );
      gate.complete();
      await tester.pumpAndSettle();
      expect(gateway.callsOf('createWorkflow'), hasLength(3));
      expect(find.byKey(const Key('workflow-detail-wf-new-2')), findsOneWidget);
    },
  );

  testWidgets(
    'edit uses CAS, versions history, rename keeps version, archive/restore only flips availability (I-20/I-49)',
    (tester) async {
      final FakeWorkflowGateway gateway = FakeWorkflowGateway();
      gateway.seedWorkflow(workflowViewOf(workflowRef: 'wf-a', version: 1));
      await pumpWorkflowPanel(
        tester,
        gateway,
        onReusePrompt: (String prompt) async {},
      );
      await tester.pumpAndSettle();
      await _tap(tester, 'workflow-item-wf-a');
      await _tap(tester, 'workflow-action-edit');
      expect(_textOfKey(tester, 'workflow-form-title'), '编辑常用流程');
      final EditableText initialName = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(const Key('workflow-form-name')),
          matching: find.byType(EditableText),
        ),
      );
      expect(initialName.controller.text, '打标导出');
      await tester.enterText(_formField(tester, 'workflow-form-name'), '打标导出 2');
      await tester.pump();
      await _tap(tester, 'workflow-form-submit');
      expect(
        gateway.lastCallOf('updateWorkflow')!.args['workflowRef'],
        'wf-a',
      );
      expect(
        gateway.lastCallOf('updateWorkflow')!.args['expectedVersion'],
        1,
      );
      expect(
        _textOfKey(tester, 'workflow-panel-notice'),
        '已保存为第 2 版；旧版本快照与其在途任务不受影响，历史版本仍可查看。',
      );
      expect(_textOfKey(tester, 'workflow-detail-title'), '打标导出 2 · 第 2 版');
      expect(find.byKey(const Key('workflow-version-1')), findsOneWidget);
      expect(find.byKey(const Key('workflow-version-2')), findsOneWidget);

      await _tap(tester, 'workflow-version-1');
      expect(_textOfKey(tester, 'workflow-history-title'), '打标导出 · 第 1 版');
      await _tap(tester, 'workflow-history-back');

      // CAS / stale edit failure keeps the form open with values.
      await _tap(tester, 'workflow-action-edit');
      await tester.enterText(_formField(tester, 'workflow-form-name'), '有冲突的草稿');
      await tester.pump();
      const BridgeFailure stale = BridgeFailure(
        code: TeaErrorCodes.planChanged,
        message: '流程已被其他窗口修改',
      );
      gateway.failNext('updateWorkflow', stale);
      await _tap(tester, 'workflow-form-submit');
      expect(
        _textOfKey(tester, 'workflow-panel-error'),
        '保存失败：${planActionErrorText(stale)}',
      );
      expect(find.byKey(const Key('workflow-form-title')), findsOneWidget);
      final EditableText conflictName = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(const Key('workflow-form-name')),
          matching: find.byType(EditableText),
        ),
      );
      expect(conflictName.controller.text, '有冲突的草稿');
      expect(find.byKey(const Key('workflow-panel-notice')), findsNothing);
      await _tap(tester, 'workflow-form-cancel');
      expect(find.byKey(const Key('workflow-form-title')), findsNothing);

      // Rename: empty name rejected; success does not create a version.
      await _tap(tester, 'workflow-action-rename');
      expect(find.byKey(const Key('workflow-rename-input')), findsOneWidget);
      await tester.enterText(_renameField(tester), '   ');
      await tester.pump();
      await _tap(tester, 'workflow-rename-save');
      expect(
        _textOfKey(tester, 'workflow-panel-error'),
        '改名失败：名称不能为空。',
      );
      expect(gateway.callsOf('renameWorkflow'), isEmpty);
      await tester.enterText(_renameField(tester), '新名字');
      await tester.pump();
      await _tap(tester, 'workflow-rename-save');
      expect(
        gateway.lastCallOf('renameWorkflow')!.args,
        <String, Object?>{'workflowRef': 'wf-a', 'name': '新名字'},
      );
      expect(
        _textOfKey(tester, 'workflow-panel-notice'),
        '已改名。改名只调整列表显示，不会产生新版本，也不改动在途任务用的快照。',
      );
      expect(_textOfKey(tester, 'workflow-detail-title'), '新名字 · 第 2 版');
      expect(find.byKey(const Key('workflow-version-3')), findsNothing);

      // Rename failure maps and keeps the inline input open.
      await _tap(tester, 'workflow-action-rename');
      await tester.enterText(_renameField(tester), '改名失败');
      await tester.pump();
      const BridgeFailure renameFailure = BridgeFailure(
        code: TeaErrorCodes.grantRevoked,
        message: '授权撤销',
      );
      gateway.failNext('renameWorkflow', renameFailure);
      await _tap(tester, 'workflow-rename-save');
      expect(
        _textOfKey(tester, 'workflow-panel-error'),
        '改名失败：${planActionErrorText(renameFailure)}',
      );
      expect(find.byKey(const Key('workflow-rename-input')), findsOneWidget);
      await _tap(tester, 'workflow-rename-cancel');
      expect(find.byKey(const Key('workflow-rename-input')), findsNothing);

      // Archive requires confirmation; cancel does nothing.
      await _tap(tester, 'workflow-action-archive');
      expect(find.text('停用常用流程'), findsOneWidget);
      expect(
        find.textContaining('停用后不能再保存新版本或发起新实例'),
        findsOneWidget,
      );
      await _tap(tester, 'workflow-archive-cancel');
      expect(gateway.callsOf('setWorkflowArchived'), isEmpty);
      expect(find.byKey(const Key('workflow-detail-wf-a')), findsOneWidget);

      await _tap(tester, 'workflow-action-archive');
      await _tap(tester, 'workflow-archive-confirm');
      expect(
        gateway.lastCallOf('setWorkflowArchived')!.args,
        <String, Object?>{'workflowRef': 'wf-a', 'archived': true},
      );
      expect(
        _textOfKey(tester, 'workflow-panel-notice'),
        '已停用：不能再保存新版本或发起新实例；历史版本仍可查看，已在途任务仍按原版本号运行。',
      );
      // Archived row disappears from the default (non-archived) list.
      expect(find.byKey(const Key('workflow-item-wf-a')), findsNothing);
      expect(find.byKey(const Key('workflow-detail-wf-a')), findsNothing);

      await _tap(tester, 'workflow-include-archived');
      expect(find.byKey(const Key('workflow-item-wf-a')), findsOneWidget);
      expect(
        _textOfKey(tester, 'workflow-archived-badge-wf-a'),
        '已停用',
      );
      await _tap(tester, 'workflow-item-wf-a');
      expect(
        _textOfKey(tester, 'workflow-archived-note'),
        '已停用：不能产生新计划，也不能再保存新版本；历史版本仍可查看，已在途的任务仍按原版本号运行。',
      );
      expect(_enabled(tester, 'workflow-action-reuse'), isFalse);
      expect(_enabled(tester, 'workflow-action-run'), isFalse);
      expect(_enabled(tester, 'workflow-action-edit'), isFalse);
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('workflow-action-archive')))
            .label,
        '恢复可用',
      );

      // Restore only flips availability: version stays 2 and no plan/approval
      // or new version is produced.
      final int prepareBefore = gateway.callsOf('prepareWorkflowInstance').length;
      final int runBefore = gateway.callsOf('runWorkflowInstance').length;
      await _tap(tester, 'workflow-action-archive');
      expect(
        gateway.lastCallOf('setWorkflowArchived')!.args,
        <String, Object?>{'workflowRef': 'wf-a', 'archived': false},
      );
      expect(_textOfKey(tester, 'workflow-panel-notice'), '已恢复可用。');
      expect(find.byKey(const Key('workflow-archived-note')), findsNothing);
      expect(_textOfKey(tester, 'workflow-detail-title'), '新名字 · 第 2 版');
      expect(_enabled(tester, 'workflow-action-reuse'), isTrue);
      expect(_enabled(tester, 'workflow-action-run'), isTrue);
      expect(_enabled(tester, 'workflow-action-edit'), isTrue);
      expect(
        gateway.callsOf('prepareWorkflowInstance').length,
        prepareBefore,
      );
      expect(gateway.callsOf('runWorkflowInstance').length, runBefore);
      expect(gateway.callsOf('updateWorkflow'), hasLength(2));
      expect(find.byKey(const Key('workflow-version-3')), findsNothing);
    },
  );

  testWidgets(
    'draft request from a task opens the create form with excluded steps and notes',
    (tester) async {
      final FakeWorkflowGateway gateway = FakeWorkflowGateway();
      const WorkflowDraft draft = WorkflowDraft(
        sourceOperationRef: 'op-1',
        name: '来自任务的流程',
        description: '把这次任务的业务步骤保存为模板',
        steps: <WorkflowStepInput>[
          WorkflowStepInput(capability: 'tagging.submit'),
        ],
        parameters: <WorkflowParameterDefinition>[
          WorkflowParameterDefinition(
            key: 'serviceRef',
            label: 'AI 服务',
            required: true,
            description: '这次使用哪个 AI 服务',
          ),
        ],
        requires: <String>['执行打标'],
        runtimeInputs: <WorkflowRuntimeInput>[
          WorkflowRuntimeInput(
            key: 'serviceRef',
            label: 'AI 服务',
            required: true,
            hint: '这次使用哪个 AI 服务',
          ),
        ],
        notes: <String>['只保存打标步骤定义，不保存素材与模型输出。'],
        excluded: <WorkflowExcludedStep>[
          WorkflowExcludedStep(
            capability: 'assets.move.submit',
            reason: '移动步骤无法从任务记录还原',
          ),
        ],
      );
      await pumpTeaPage(
        tester,
        page: const _DraftRequestHost(draft: draft),
        overrides: <Override>[
          workflowGatewayProvider.overrideWithValue(gateway),
          workflowRunPollIntervalProvider.overrideWithValue(
            const Duration(milliseconds: 10),
          ),
        ],
      );
      await tester.pumpAndSettle();
      expect(gateway.callsOf('workflowRunInstanceReport'), isEmpty);
      await _tap(tester, 'inject-draft');
      expect(_textOfKey(tester, 'workflow-form-title'), '新建常用流程');
      expect(
        _textOfKey(tester, 'workflow-panel-notice'),
        '已根据这次任务的业务步骤生成草稿，确认后再保存。',
      );
      expect(
        _textOfKey(tester, 'workflow-form-excluded'),
        '以下步骤无法保存为常用流程：assets.move.submit。移动步骤无法从任务记录还原',
      );
      expect(find.textContaining('只保存打标步骤定义，不保存素材与模型输出。'), findsOneWidget);
      expect(find.text('第 1 步 · 执行打标'), findsOneWidget);
      expect(
        _textOfKey(tester, 'workflow-form-tagging-warning'),
        workflowTaggingReviewWarning,
      );
      final EditableText name = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(const Key('workflow-form-name')),
          matching: find.byType(EditableText),
        ),
      );
      expect(name.controller.text, '来自任务的流程');

      await _tap(tester, 'workflow-form-submit');
      final Map<String, Object?> payload = gateway
          .lastCallOf('createWorkflow')!
          .args['draft']! as Map<String, Object?>;
      expect(payload.keys.toSet(), <String>{
        'name',
        'description',
        'steps',
        'parameters',
      });
      expect(payload['name'], '来自任务的流程');
      expect(
        (payload['steps']! as List<Object?>).length,
        1,
      );
      expect(payload.toString().contains('sourceOperationRef'), isFalse);
      expect(find.byKey(const Key('workflow-item-wf-new-1')), findsOneWidget);

      await _tap(tester, 'inject-error');
      expect(
        _textOfKey(tester, 'workflow-panel-error'),
        '生成草稿失败：网络错误',
      );
      expect(find.byKey(const Key('workflow-form-title')), findsNothing);
    },
  );

  testWidgets(
    'starting a run from the panel keeps polling after close and reopens the same plan to read its report (I-29)',
    (tester) async {
      final FakeWorkflowGateway gateway = FakeWorkflowGateway();
      gateway.seedWorkflow(
        workflowViewOf(
          workflowRef: 'wf-run',
          name: '导出流程',
          steps: const <WorkflowStepView>[
            WorkflowStepView(
              capability: 'exports.submit',
              label: '复制导出',
              reviewKind: 'ordinary',
            ),
          ],
          parameters: const <WorkflowParameterDefinition>[],
          runtimeInputs: const <WorkflowRuntimeInput>[],
          requires: const <String>['复制导出'],
        ),
      );
      int prepared = 0;
      await pumpWorkflowPanel(
        tester,
        gateway,
        onPlanPrepared: () => prepared += 1,
      );
      await tester.pumpAndSettle();
      await _tap(tester, 'workflow-item-wf-run');
      await _tap(tester, 'workflow-action-run');
      expect(find.byKey(const Key('workflow-run-dialog')), findsOneWidget);
      expect(find.text('用本次输入开始 · 导出流程（第 1 版）'), findsOneWidget);

      await _tap(tester, 'workflow-run-prepare');
      expect(prepared, 1);
      expect(
        _textOfKey(tester, 'workflow-run-preview-plan-id'),
        '计划编号：plan-wf-1',
      );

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
        summary: '正在执行。',
      );
      // Confirm and start; keep the dialog open while polling.
      final Finder confirm = find.byKey(const Key('workflow-run-confirm'));
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await _letPoll(tester);
      expect(
        _textOfKey(tester, 'workflow-run-progress-count'),
        '已完成 1 / 2',
      );
      expect(gateway.callsOf('runWorkflowInstance'), hasLength(1));

      // Closing the dialog neither cancels nor stops background polling.
      await _tapNoSettle(tester, 'workflow-run-close');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(find.byKey(const Key('workflow-run-dialog')), findsNothing);
      expect(gateway.callsOf('cancelWorkflowInstance'), isEmpty);
      final int reportsAfterClose =
          gateway.callsOf('workflowRunInstanceReport').length;

      gateway.reports['plan-wf-1'] = workflowReportOf(
        'plan-wf-1',
        operationId: 'op-plan-wf-1',
        operationState: 'succeeded',
        steps: <WorkflowRunStepResult>[
          workflowStepResultOf(1, 'exports.submit', '复制导出'),
        ],
        summary: '全部完成。',
      );
      await _letPoll(tester, cycles: 8);
      expect(
        gateway.callsOf('workflowRunInstanceReport').length,
        greaterThan(reportsAfterClose),
      );
      expect(gateway.callsOf('runWorkflowInstance'), hasLength(1));
      expect(gateway.callsOf('cancelWorkflowInstance'), isEmpty);
      expect(find.text('上次运行：plan-wf-1'), findsOneWidget);
      expect(find.byKey(const Key('workflow-last-run')), findsOneWidget);

      // Reopening reads the same terminal plan; no second run, no cancel.
      await _tap(tester, 'workflow-last-run');
      expect(find.byKey(const Key('workflow-run-dialog')), findsOneWidget);
      expect(
        find.text('运行记录 · 导出流程（第 1 版）'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('workflow-run-summary')), findsOneWidget);
      expect(
        _textOfKey(tester, 'workflow-run-result-state'),
        '运行结果：已完成',
      );
      expect(
        _textOfKey(tester, 'workflow-run-replay-notice'),
        operationReplayNotice,
      );
      expect(gateway.callsOf('runWorkflowInstance'), hasLength(1));
      expect(gateway.callsOf('cancelWorkflowInstance'), isEmpty);
      expect(find.byKey(const Key('workflow-run-preview')), findsNothing);
      expect(find.byKey(const Key('workflow-run-cancel')), findsNothing);
    },
  );
}

class _DraftRequestHost extends ConsumerWidget {
  const _DraftRequestHost({required this.draft});

  final WorkflowDraft draft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Column(
        children: <Widget>[
          TextButton(
            key: const Key('inject-draft'),
            onPressed: () {
              ref.read(workflowPanelControllerProvider.notifier).showDraft(draft);
            },
            child: const Text('inject draft'),
          ),
          TextButton(
            key: const Key('inject-error'),
            onPressed: () {
              ref
                  .read(workflowPanelControllerProvider.notifier)
                  .showError('生成草稿失败：网络错误');
            },
            child: const Text('inject error'),
          ),
          Expanded(
            child: WorkflowPanel(
              onReusePrompt: (String prompt) async {},
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _tapNoSettle(WidgetTester tester, String key) async {
  final Finder finder = find.byKey(Key(key));
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pump();
}
