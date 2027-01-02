import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/features/workflows/workflows.dart';

import 'workflow_test_support.dart';

void main() {
  group('wire parsing', () {
    test('workflow step catalog parses warning and parameters', () {
      final WorkflowStepCatalogEntry entry = WorkflowStepCatalogEntry.fromJson(
        <String, Object?>{
          'capability': 'tagging.submit',
          'label': '执行打标',
          'warning': '正式标签仍然要经可信审核界面逐条确认',
          'parameters': <Object?>[
            <String, Object?>{
              'key': 'serviceRef',
              'label': 'AI 服务',
              'required': true,
              'description': '本次使用的 AI 服务',
            },
          ],
        },
      );
      expect(entry.capability, 'tagging.submit');
      expect(entry.label, '执行打标');
      expect(entry.warning, workflowTaggingReviewWarning);
      expect(entry.parameters.single.key, 'serviceRef');
      expect(entry.parameters.single.required, isTrue);
    });

    test('workflow view parses camelCase steps, inputs and requires', () {
      final WorkflowView view = WorkflowView.fromJson(<String, Object?>{
        'workflowRef': 'wf-1',
        'version': 3,
        'name': '打标导出',
        'description': '说明',
        'archived': false,
        'updatedAt': 123,
        'needsAttention': '有一个步骤需要单独确认',
        'parameters': <Object?>[
          <String, Object?>{
            'key': 'destinationRef',
            'label': '导出目标',
            'required': true,
            'description': '导出目录',
          },
        ],
        'steps': <Object?>[
          <String, Object?>{
            'capability': 'tagging.submit',
            'label': '执行打标',
            'dependsOn': null,
            'reviewKind': 'ordinary',
            'warning': workflowTaggingReviewWarning,
          },
          <String, Object?>{
            'capability': 'exports.submit',
            'label': '复制导出',
            'dependsOn': 0,
            'reviewKind': 'ordinary',
            'warning': null,
          },
        ],
        'requires': <Object?>['执行打标', '复制导出'],
        'runtimeInputs': <Object?>[
          <String, Object?>{
            'key': 'selectionRef',
            'label': '素材范围',
            'required': true,
            'hint': '固定当前选择',
          },
        ],
      });
      expect(view.workflowRef, 'wf-1');
      expect(view.version, 3);
      expect(view.archived, isFalse);
      expect(view.needsAttention, '有一个步骤需要单独确认');
      expect(view.steps[0].dependsOn, isNull);
      expect(view.steps[1].dependsOn, 0);
      expect(view.steps[0].warning, workflowTaggingReviewWarning);
      expect(view.requires, <String>['执行打标', '复制导出']);
      expect(view.runtimeInputs.single.key, 'selectionRef');
      expect(view.parameters.single.label, '导出目标');
    });

    test('draft, preview, start and report parse wire shapes', () {
      final WorkflowDraft draft = WorkflowDraft.fromJson(<String, Object?>{
        'sourceOperationRef': 'op-1',
        'name': '草稿',
        'description': '',
        'steps': <Object?>[
          <String, Object?>{'capability': 'tagging.submit'},
        ],
        'parameters': <Object?>[
          <String, Object?>{
            'key': 'serviceRef',
            'label': 'AI 服务',
            'required': true,
            'description': '本次服务',
          },
        ],
        'requires': <Object?>['执行打标'],
        'runtimeInputs': <Object?>[
          <String, Object?>{
            'key': 'serviceRef',
            'label': 'AI 服务',
            'required': true,
            'hint': '本次服务',
          },
        ],
        'notes': <Object?>['只保存步骤定义'],
        'excluded': <Object?>[
          <String, Object?>{
            'capability': 'assets.move.submit',
            'reason': '移动步骤无法从任务记录还原',
          },
        ],
      });
      expect(draft.sourceOperationRef, 'op-1');
      expect(draft.notes, <String>['只保存步骤定义']);
      expect(draft.excluded.single.capability, 'assets.move.submit');
      expect(draft.toInput().steps.single.capability, 'tagging.submit');

      final WorkflowInstancePreviewView preview =
          WorkflowInstancePreviewView.fromJson(<String, Object?>{
            'planId': 'plan-1',
            'reviewRef': 'review-1',
            'workflowRef': 'wf-1',
            'version': 2,
            'workflowName': '打标导出',
            'summary': '摘要',
            'expiresAtUnixSeconds': 1000,
            'steps': <Object?>[
              <String, Object?>{
                'ordinal': 1,
                'capability': 'trash.empty.submit',
                'label': '清空回收站',
                'requiresSeparateAction': true,
                'dependsOn': null,
                'itemCount': 0,
                'note': '需要您单独确认',
              },
            ],
            'warnings': <Object?>['提醒一'],
          });
      expect(preview.version, 2);
      expect(preview.steps.single.requiresSeparateAction, isTrue);
      expect(preview.warnings, <String>['提醒一']);

      final WorkflowRunStart start = WorkflowRunStart.fromJson(<String, Object?>{
        'planId': 'plan-1',
        'operationId': 'op-1',
        'operationState': 'succeeded',
        'replayed': true,
        'canCancel': false,
      });
      expect(start.operationState, 'succeeded');
      expect(start.replayed, isTrue);

      final WorkflowRunReport report = WorkflowRunReport.fromJson(<String, Object?>{
        'planId': 'plan-1',
        'operationId': 'op-1',
        'operationState': 'partially_succeeded',
        'summary': '部分完成',
        'steps': <Object?>[
          <String, Object?>{
            'ordinal': 1,
            'capability': 'exports.submit',
            'label': '复制导出',
            'state': 'succeeded',
            'message': null,
            'done': 2,
            'failed': 0,
            'total': 2,
          },
        ],
      });
      expect(report.isFinished, isTrue);
      expect(report.isRunning, isFalse);
      expect(report.steps.single.state, 'succeeded');
      expect(workflowRunIsFinished('queued'), isFalse);
      expect(workflowRunIsFinished('running'), isFalse);
      expect(workflowRunIsFinished('outcome_unknown'), isTrue);
    });
  });

  group('draft serialization (QA I-19/I-20)', () {
    test('draft payload only carries name/description/steps/parameters', () {
      const WorkflowDraftInput draft = WorkflowDraftInput(
        name: '打标导出',
        description: '说明',
        steps: <WorkflowStepInput>[
          WorkflowStepInput(capability: 'tagging.submit'),
          WorkflowStepInput(capability: 'exports.submit', dependsOn: 0),
        ],
        parameters: <WorkflowParameterInput>[
          WorkflowParameterInput(
            key: 'serviceRef',
            required: true,
            description: '本次服务',
          ),
        ],
      );
      final Map<String, Object?> json = draft.toJson();
      expect(json.keys.toSet(), <String>{
        'name',
        'description',
        'steps',
        'parameters',
      });
      final List<Object?> steps = json['steps']! as List<Object?>;
      expect(
        (steps[0]! as Map<String, Object?>).keys.toSet(),
        <String>{'capability'},
      );
      expect(
        (steps[1]! as Map<String, Object?>).keys.toSet(),
        <String>{'capability', 'dependsOn'},
      );
      final Map<String, Object?> parameter =
          (json['parameters']! as List<Object?>).single!
              as Map<String, Object?>;
      expect(parameter.keys.toSet(), <String>{
        'key',
        'required',
        'description',
      });
      // No sensitive/runtime values can leak through this payload.
      final String serialized = json.toString();
      for (final String forbidden in <String>[
        'assetId',
        'asset_id',
        'path',
        'approvalRef',
        'reviewRef',
        'secret',
        'credential',
        'apiKey',
      ]) {
        expect(serialized.contains(forbidden), isFalse, reason: forbidden);
      }
    });

    test('fromView keeps only definition fields (no runtime/old values)', () {
      final WorkflowView view = workflowViewOf(version: 3);
      final WorkflowDraftInput input = WorkflowDraftInput.fromView(view);
      expect(input.name, view.name);
      expect(input.description, view.description);
      expect(input.steps.length, view.steps.length);
      expect(input.steps.first.capability, 'tagging.submit');
      expect(input.parameters.single.key, 'serviceRef');
      expect(input.parameters.single.required, isTrue);
      final Map<String, Object?> json = input.toJson();
      expect(json.keys.toSet(), <String>{
        'name',
        'description',
        'steps',
        'parameters',
      });
      expect(json.containsKey('version'), isFalse);
      expect(json.containsKey('workflowRef'), isFalse);
      expect(json.containsKey('runtimeInputs'), isFalse);
    });

    test('copyWith replaces only the requested definition field', () {
      const WorkflowDraftInput input = WorkflowDraftInput(
        name: 'a',
        description: 'b',
        steps: <WorkflowStepInput>[WorkflowStepInput(capability: 'tagging.submit')],
        parameters: <WorkflowParameterInput>[],
      );
      final WorkflowDraftInput next = input.copyWith(name: '改名');
      expect(next.name, '改名');
      expect(next.description, 'b');
      expect(next.steps, same(input.steps));
      expect(identical(next, input), isFalse);
    });
  });

  group('instance inputs and dialog helpers', () {
    test('WorkflowInstanceInputs.toJson only includes non-null keys', () {
      const WorkflowInstanceInputs empty = WorkflowInstanceInputs();
      expect(empty.toJson(), isEmpty);
      const WorkflowInstanceInputs full = WorkflowInstanceInputs(
        sourceRef: 'src',
        selectionRef: 'sel',
        collectionRef: 'col',
        destinationRef: 'dst',
        serviceRef: 'svc',
        taggingInstructions: 'tags',
        renamePattern: 'pat',
      );
      expect(full.toJson().keys.toSet(), <String>{
        'sourceRef',
        'selectionRef',
        'collectionRef',
        'destinationRef',
        'serviceRef',
        'taggingInstructions',
        'renamePattern',
      });
      const WorkflowInstanceInputs partial = WorkflowInstanceInputs(
        selectionRef: 'sel',
        renamePattern: 'pat',
      );
      expect(partial.toJson().keys.toSet(), <String>{
        'selectionRef',
        'renamePattern',
      });
    });

    test('buildInputs skips empty values and only sends requested keys', () {
      final WorkflowView view = workflowViewOf(
        runtimeInputs: const <WorkflowRuntimeInput>[
          WorkflowRuntimeInput(
            key: 'selectionRef',
            label: '素材范围',
            required: true,
            hint: 'h',
          ),
          WorkflowRuntimeInput(
            key: 'serviceRef',
            label: 'AI 服务',
            required: true,
            hint: 'h',
          ),
        ],
      );
      final WorkflowInstanceInputs inputs = workflowBuildInputs(
        view,
        <String, String>{'serviceRef': '  svc-1  ', 'destinationRef': 'dst'},
        'sel-1',
      );
      expect(inputs.serviceRef, 'svc-1');
      expect(inputs.selectionRef, 'sel-1');
      // Keys the workflow did not ask for are not forwarded.
      expect(inputs.destinationRef, isNull);
      expect(inputs.toJson().keys.toSet(), <String>{
        'selectionRef',
        'serviceRef',
      });

      final WorkflowView noSelection = workflowViewOf(
        runtimeInputs: const <WorkflowRuntimeInput>[
          WorkflowRuntimeInput(
            key: 'serviceRef',
            label: 'AI 服务',
            required: true,
            hint: 'h',
          ),
        ],
      );
      final WorkflowInstanceInputs blank = workflowBuildInputs(
        noSelection,
        <String, String>{'serviceRef': '   '},
        'sel-ignored',
      );
      expect(blank.toJson(), isEmpty);
    });

    test('describeQuery keeps "当时条件下的选择" wording', () {
      expect(workflowDescribeQuery(' 猫 '), '搜索「猫」的结果');
      expect(workflowDescribeQuery('   '), '素材库中的选择');
    });

    test('confirmBlockedReason names each missing requirement', () {
      final WorkflowView selectionView = workflowViewOf(
        runtimeInputs: const <WorkflowRuntimeInput>[
          WorkflowRuntimeInput(
            key: 'selectionRef',
            label: '素材范围',
            required: true,
            hint: 'h',
          ),
          WorkflowRuntimeInput(
            key: 'serviceRef',
            label: 'AI 服务',
            required: true,
            hint: 'h',
          ),
        ],
      );
      expect(
        workflowConfirmBlockedReason(
          view: selectionView,
          values: <String, String>{'serviceRef': 'svc-1'},
          selectionCount: 0,
        ),
        '先去素材库选择素材',
      );
      expect(
        workflowConfirmBlockedReason(
          view: selectionView,
          values: <String, String>{},
          selectionCount: 2,
        ),
        '需要先在设置里配置 AI 服务',
      );
      expect(
        workflowConfirmBlockedReason(
          view: selectionView,
          values: <String, String>{'serviceRef': 'svc-1'},
          selectionCount: 2,
        ),
        isNull,
      );

      // A no-tagging workflow does not ask for an AI service.
      final WorkflowView exportView = workflowViewOf(
        steps: const <WorkflowStepView>[
          WorkflowStepView(
            capability: 'exports.submit',
            label: '复制导出',
            reviewKind: 'ordinary',
          ),
        ],
        runtimeInputs: const <WorkflowRuntimeInput>[
          WorkflowRuntimeInput(
            key: 'destinationRef',
            label: '导出目标',
            required: true,
            hint: 'h',
          ),
        ],
      );
      expect(
        workflowConfirmBlockedReason(
          view: exportView,
          values: const <String, String>{},
          selectionCount: 0,
        ),
        '请先填写「导出目标」',
      );
      expect(
        workflowConfirmBlockedReason(
          view: exportView,
          values: const <String, String>{'destinationRef': 'dir-1'},
          selectionCount: 0,
        ),
        isNull,
      );

      final WorkflowView sourceView = workflowViewOf(
        steps: const <WorkflowStepView>[
          WorkflowStepView(
            capability: 'imports.submit',
            label: '执行导入',
            reviewKind: 'ordinary',
          ),
        ],
        runtimeInputs: const <WorkflowRuntimeInput>[
          WorkflowRuntimeInput(
            key: 'sourceRef',
            label: '来源目录',
            required: true,
            hint: 'h',
          ),
          WorkflowRuntimeInput(
            key: 'selectionRef',
            label: '素材范围',
            required: true,
            hint: 'h',
          ),
        ],
      );
      expect(
        workflowConfirmBlockedReason(
          view: sourceView,
          values: const <String, String>{},
          selectionCount: 0,
        ),
        '请先在入库页选择来源目录',
      );
    });

    test('step preview line names ordinal, label and item count', () {
      const WorkflowInstanceStepPreview step = WorkflowInstanceStepPreview(
        ordinal: 2,
        capability: 'exports.submit',
        label: '复制导出',
        requiresSeparateAction: true,
        itemCount: 3,
      );
      expect(workflowStepPreviewLine(step), '第 2 步「复制导出」（3 项）');
      const WorkflowInstanceStepPreview zero = WorkflowInstanceStepPreview(
        ordinal: 1,
        capability: 'trash.empty.submit',
        label: '清空回收站',
        requiresSeparateAction: true,
        itemCount: 0,
      );
      expect(workflowStepPreviewLine(zero), '第 1 步「清空回收站」');
    });
  });

  group('prompt and display helpers (QA I-19/I-21/I-23)', () {
    test('reuse prompt is exact and never carries old values or execution', () {
      final WorkflowView view = workflowViewOf(
        name: '打标导出',
        version: 2,
        requires: const <String>['执行打标', '复制导出'],
        runtimeInputs: const <WorkflowRuntimeInput>[
          WorkflowRuntimeInput(
            key: 'selectionRef',
            label: '素材范围',
            required: true,
            hint: '从素材库当前选择固定快照',
          ),
          WorkflowRuntimeInput(
            key: 'renamePattern',
            label: '改名规则',
            required: false,
            hint: '本次导出的文件名规则',
          ),
        ],
      );
      final String prompt = workflowReusePrompt(view);
      expect(
        prompt,
        '请按常用流程「打标导出」（第 2 版）准备一次新的计划。\n'
        '步骤：执行打标 → 复制导出\n'
        '这次还要我提供的输入：\n'
        '- 素材范围（必填）：从素材库当前选择固定快照\n'
        '- 改名规则：本次导出的文件名规则\n'
        '请只准备计划给我确认，不要直接执行；素材、目录和授权都要按本次重新选择。',
      );
      expect(prompt.contains('sel-'), isFalse);
      expect(prompt.contains('D:\\'), isFalse);
      expect(prompt.contains('review-'), isFalse);
      expect(
        prompt.contains('请只准备计划给我确认，不要直接执行'),
        isTrue,
      );

      final WorkflowView noSteps = workflowViewOf(
        name: '空',
        version: 1,
        requires: const <String>[],
        runtimeInputs: const <WorkflowRuntimeInput>[],
      );
      final String emptyPrompt = workflowReusePrompt(noSteps);
      expect(emptyPrompt, contains('步骤：（没有步骤）'));
      expect(emptyPrompt, contains('- 无额外输入'));
    });

    test('summary line reports steps and required input count', () {
      final WorkflowView view = workflowViewOf(
        requires: const <String>['执行打标', '复制导出'],
        runtimeInputs: const <WorkflowRuntimeInput>[
          WorkflowRuntimeInput(
            key: 'a',
            label: 'A',
            required: true,
            hint: 'h',
          ),
          WorkflowRuntimeInput(
            key: 'b',
            label: 'B',
            required: false,
            hint: 'h',
          ),
        ],
      );
      expect(workflowSummaryLine(view), '执行打标 → 复制导出 · 复用时还要选 1 项输入');
      final WorkflowView empty = workflowViewOf(
        requires: const <String>[],
        runtimeInputs: const <WorkflowRuntimeInput>[],
      );
      expect(workflowSummaryLine(empty), '没有步骤 · 复用时无需再选输入');
      expect(workflowVersionLabel(view), '第 1 版');
      expect(workflowVersionLabelOf(4), '第 4 版');
    });

    test('tagging warning and excluded notice', () {
      expect(
        workflowTaggingWarningForCapabilities(<String>['tagging.submit']),
        '正式标签仍然要经可信审核界面逐条确认',
      );
      expect(
        workflowTaggingWarningForCapabilities(<String>['exports.submit']),
        isNull,
      );
      expect(
        workflowTaggingWarningForCapabilities(<String>[
          'imports.submit',
          'tagging.submit',
        ]),
        workflowTaggingReviewWarning,
      );
      expect(
        excludedNotice(
          const WorkflowDraft(
            name: 'x',
            description: '',
            steps: <WorkflowStepInput>[],
            parameters: <WorkflowParameterDefinition>[],
            requires: <String>[],
            runtimeInputs: <WorkflowRuntimeInput>[],
            notes: <String>[],
            excluded: <WorkflowExcludedStep>[],
          ),
        ),
        isNull,
      );
      expect(
        excludedNotice(
          const WorkflowDraft(
            name: 'x',
            description: '',
            steps: <WorkflowStepInput>[],
            parameters: <WorkflowParameterDefinition>[],
            requires: <String>[],
            runtimeInputs: <WorkflowRuntimeInput>[],
            notes: <String>[],
            excluded: <WorkflowExcludedStep>[
              WorkflowExcludedStep(
                capability: 'assets.trash.submit',
                reason: '移入回收站无法从任务记录还原',
              ),
            ],
          ),
        ),
        '以下步骤无法保存为常用流程：assets.trash.submit。移入回收站无法从任务记录还原',
      );
    });

    test('separate action places and notices name step and UI', () {
      expect(workflowSeparateActionPlace('imports.submit'), '入库页');
      expect(workflowSeparateActionPlace('tagging.submit'), '打标界面');
      expect(workflowSeparateActionPlace('exports.submit'), '导出界面');
      expect(workflowSeparateActionPlace('assets.move.submit'), '移动界面');
      expect(workflowSeparateActionPlace('trash.empty.submit'), '回收站界面');
      expect(workflowSeparateActionPlace('assets.trash.submit'), '回收站界面');
      expect(workflowSeparateActionPlace('unknown.step'), '对应界面');

      const WorkflowInstancePreviewView preview = WorkflowInstancePreviewView(
        planId: 'plan-1',
        reviewRef: 'review-1',
        workflowRef: 'wf-1',
        version: 1,
        workflowName: '流程',
        summary: '摘要',
        expiresAtUnixSeconds: 1,
        warnings: <String>[],
        steps: <WorkflowInstanceStepPreview>[
          WorkflowInstanceStepPreview(
            ordinal: 1,
            capability: 'tagging.submit',
            label: '执行打标',
            requiresSeparateAction: true,
            itemCount: 2,
          ),
          WorkflowInstanceStepPreview(
            ordinal: 2,
            capability: 'trash.empty.submit',
            label: '清空回收站',
            requiresSeparateAction: true,
            itemCount: 0,
          ),
          WorkflowInstanceStepPreview(
            ordinal: 3,
            capability: 'exports.submit',
            label: '复制导出',
            requiresSeparateAction: false,
            itemCount: 2,
          ),
        ],
      );
      final String notice = workflowRequiresSeparateNotice(preview)!;
      expect(notice, contains('第 1 步「执行打标」需要您在打标界面单独确认，流程不会替您批准。'));
      expect(notice, contains('第 2 步「清空回收站」需要您在回收站界面单独确认，流程不会执行这一步。'));
      expect(notice, isNot(contains('第 3 步')));

      const WorkflowInstancePreviewView none = WorkflowInstancePreviewView(
        planId: 'plan-2',
        reviewRef: 'review-2',
        workflowRef: 'wf-1',
        version: 1,
        workflowName: '流程',
        summary: '摘要',
        expiresAtUnixSeconds: 1,
        warnings: <String>[],
        steps: <WorkflowInstanceStepPreview>[
          WorkflowInstanceStepPreview(
            ordinal: 1,
            capability: 'exports.submit',
            label: '复制导出',
            requiresSeparateAction: false,
            itemCount: 1,
          ),
        ],
      );
      expect(workflowRequiresSeparateNotice(none), isNull);
    });

    test('run report wording (state labels, phase, step lines, trash notice)', () {
      expect(workflowStepStateLabel('succeeded'), '已成功');
      expect(workflowStepStateLabel('failed'), '未成功');
      expect(workflowStepStateLabel('skipped'), '已跳过');
      expect(workflowStepStateLabel('cancelled'), '已取消');
      expect(workflowStepStateLabel('outcome_unknown'), '结果未知');
      expect(workflowStepStateLabel('mystery'), 'mystery');
      expect(workflowRunPhaseLabel('queued'), '已受理，正在排队等待执行');
      expect(workflowRunPhaseLabel('running'), '正在执行，请稍候');
      expect(workflowRunPhaseLabel('succeeded'), '已受理');
      expect(workflowRunOperationLabel('cancelled'), '已取消');
      expect(workflowRunOperationLabel('succeeded'), '已完成');
      expect(workflowRunOperationLabel('queued'), '排队中');
      expect(workflowRunOperationLabel('running'), '正在运行');
      expect(workflowRunOperationLabel('partially_succeeded'), '部分完成');
      expect(workflowRunOperationLabel('outcome_unknown'), '结果未知');
      expect(workflowRunOperationLabel('weird'), 'weird');

      expect(
        workflowRunStepLine(
          workflowStepResultOf(1, 'exports.submit', '复制导出'),
          0,
        ),
        '第 1 步「复制导出」：已成功',
      );
      expect(
        workflowRunStepLine(
          workflowStepResultOf(
            2,
            'imports.submit',
            '执行导入',
            state: 'failed',
            message: '前置步骤没有全部完成，本步已跳过。',
          ),
          1,
        ),
        '第 2 步「执行导入」：未成功：前置步骤没有全部完成，本步已跳过。',
      );
      // trash.empty always says it needs separate confirmation in the bin UI.
      expect(
        workflowRunStepLine(
          workflowStepResultOf(
            3,
            'trash.empty.submit',
            '清空回收站',
            state: 'skipped',
            message: null,
            done: 0,
            total: 0,
          ),
          2,
        ),
        '第 3 步「清空回收站」：已跳过：需要您在回收站界面单独确认，本流程不会执行这一步。',
      );
      expect(
        workflowRunStepLine(
          workflowStepResultOf(
            3,
            'trash.empty.submit',
            '清空回收站',
            state: 'skipped',
            message: '已跳过，不需要执行',
            done: 0,
            total: 0,
          ),
          2,
        ),
        '第 3 步「清空回收站」：已跳过：已跳过，不需要执行（需要您在回收站界面单独确认）',
      );
      expect(
        workflowRunStepLine(
          workflowStepResultOf(
            3,
            'trash.empty.submit',
            '清空回收站',
            state: 'skipped',
            message: '需要您在回收站界面单独确认，本流程不会执行这一步。',
            done: 0,
            total: 0,
          ),
          2,
        ),
        '第 3 步「清空回收站」：已跳过：需要您在回收站界面单独确认，本流程不会执行这一步。',
      );
      expect(workflowRunStepLine(workflowStepResultOf(0, 'x', '第零步', done: 1, total: 1), 0), '第 1 步「第零步」：已成功');
    });

    test('parametersForSteps merges consumed definitions in order', () {
      final List<WorkflowStepCatalogEntry> catalog = sampleWorkflowCatalog();
      final List<WorkflowParameterDefinition> parameters = parametersForSteps(
        catalog,
        <String>['tagging.submit', 'exports.submit', 'unknown.step'],
      );
      expect(
        parameters.map((WorkflowParameterDefinition p) => p.key).toList(),
        <String>[
          'selectionRef',
          'serviceRef',
          'taggingInstructions',
          'destinationRef',
          'renamePattern',
        ],
      );
      // renamePattern appears in both imports and exports; merged once, keeping
      // the first label/description and OR-ing required.
      final List<WorkflowParameterDefinition> exportAndImport = parametersForSteps(
        catalog,
        <String>['exports.submit', 'imports.submit'],
      );
      final List<WorkflowParameterDefinition> rename = exportAndImport
          .where((WorkflowParameterDefinition p) => p.key == 'renamePattern')
          .toList();
      expect(rename, hasLength(1));
      expect(rename.single.required, isFalse);
    });

    test('prompt injection exception renders its readable message', () {
      const WorkflowPromptInjectionException error =
          WorkflowPromptInjectionException('先在左侧选择一个对话');
      expect(error.toString(), '先在左侧选择一个对话');
      expect(error.message, '先在左侧选择一个对话');
    });
  });
}
