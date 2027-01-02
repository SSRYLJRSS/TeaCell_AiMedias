import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';
import 'package:teacell_ai_media_manager/features/workflows/workflows.dart';

import '../../helpers/pump_tea_app.dart';
import 'workflow_test_support.dart';

Future<void> _pumpForm(
  WidgetTester tester,
  WorkflowDraftForm form, {
  Size size = TeaTestViewport.fullHd,
}) async {
  await pumpTeaPage(
    tester,
    size: size,
    page: Scaffold(
      body: SingleChildScrollView(child: form),
    ),
    overrides: const <Override>[],
  );
}

Finder _formInput(WidgetTester tester, String key) {
  return find.descendant(
    of: find.byKey(Key(key)),
    matching: find.byType(TextField),
  );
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

void main() {
  testWidgets(
    'create form adds steps from the closed catalog, shows tagging warning, and submits definition-only payload',
    (tester) async {
      final List<WorkflowDraftInput> submitted = <WorkflowDraftInput>[];
      bool cancelled = false;
      await _pumpForm(
        tester,
        WorkflowDraftForm(
          catalog: sampleWorkflowCatalog(),
          initial: const WorkflowDraftInput(
            name: '',
            description: '',
            steps: <WorkflowStepInput>[],
            parameters: <WorkflowParameterInput>[],
          ),
          submitLabel: '保存常用流程',
          busy: false,
          onSubmit: (WorkflowDraftInput draft) async => submitted.add(draft),
          onCancel: () => cancelled = true,
        ),
      );
      expect(find.byKey(const Key('workflow-form')), findsOneWidget);
      expect(find.byKey(const Key('workflow-form-steps-empty')), findsOneWidget);
      expect(find.byKey(const Key('workflow-form-needs-step')), findsOneWidget);
      expect(find.textContaining('表单里也没有素材 ID、真实路径、批准引用或凭据输入框'), findsOneWidget);
      // No input exists for secrets, asset ids, real paths or approval refs.
      final List<String> labels = <String>[
        for (final TeaInput input in tester.widgetList<TeaInput>(
          find.byType(TeaInput),
        ))
          if (input.label != null) input.label!,
      ];
      for (final String forbidden in <String>[
        '素材 ID',
        '真实路径',
        '批准引用',
        '凭据',
        '密钥',
        'assetId',
        'path',
      ]) {
        expect(labels.any((String label) => label.contains(forbidden)), isFalse);
      }
      expect(
        tester
            .widget<TeaButton>(find.byKey(const Key('workflow-form-submit')))
            .onPressed,
        isNull,
      );

      await tester.enterText(_formInput(tester, 'workflow-form-name'), '打标流程');
      await tester.enterText(
        _formInput(tester, 'workflow-form-description'),
        '先打标再导出',
      );
      await tester.pump();
      // First unused catalog step is exports.submit.
      await tester.tap(find.byKey(const Key('workflow-form-add-step')));
      await tester.pumpAndSettle();
      expect(find.text('第 1 步 · 复制导出'), findsOneWidget);
      expect(find.byKey(const Key('workflow-form-tagging-warning')), findsNothing);

      // The already-used step is not offered again.
      await tester.tap(find.byKey(const Key('workflow-form-add-step-select')));
      await tester.pumpAndSettle();
      expect(find.text('执行打标'), findsWidgets);
      // The used capability is not offered again in the add-step menu.
      expect(find.text('复制导出'), findsNothing);
      await tester.tap(find.text('执行打标').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('workflow-form-add-step')));
      await tester.pumpAndSettle();
      expect(find.text('第 2 步 · 执行打标'), findsOneWidget);
      expect(
        _textOfKey(tester, 'workflow-form-tagging-warning'),
        workflowTaggingReviewWarning,
      );

      // Step 2 depends on step 1.
      await tester.tap(find.byKey(const Key('workflow-form-step-depends-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('依赖第 1 步').last);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('workflow-form-submit')));
      await tester.tap(find.byKey(const Key('workflow-form-submit')));
      await tester.pumpAndSettle();
      expect(submitted, hasLength(1));
      final Map<String, Object?> json = submitted.first.toJson();
      expect(json.keys.toSet(), <String>{
        'name',
        'description',
        'steps',
        'parameters',
      });
      expect(json['name'], '打标流程');
      expect(json['description'], '先打标再导出');
      final List<Object?> steps = json['steps']! as List<Object?>;
      expect(steps, <Object?>[
        <String, Object?>{'capability': 'exports.submit'},
        <String, Object?>{'capability': 'tagging.submit', 'dependsOn': 0},
      ]);
      final List<Map<String, Object?>> parameters = <Map<String, Object?>>[
        for (final Object? item in json['parameters']! as List<Object?>)
          item! as Map<String, Object?>,
      ];
      expect(
        parameters.map((Map<String, Object?> p) => p['key']).toList(),
        <String>[
          'destinationRef',
          'renamePattern',
          'selectionRef',
          'serviceRef',
          'taggingInstructions',
        ],
      );
      for (final Map<String, Object?> parameter in parameters) {
        expect(parameter.keys.toSet(), <String>{
          'key',
          'required',
          'description',
        });
      }
      final String serialized = json.toString();
      for (final String forbidden in <String>[
        'assetId',
        'path',
        'approvalRef',
        'reviewRef',
        'secret',
        'credential',
      ]) {
        expect(serialized.contains(forbidden), isFalse, reason: forbidden);
      }

      // Toggle a parameter's required flag and edit its description.
      await tester.ensureVisible(
        find.byKey(const Key('workflow-form-param-required-renamePattern')),
      );
      await tester.tap(
        find.byKey(const Key('workflow-form-param-required-renamePattern')),
      );
      await tester.pump();
      final Finder serviceDesc = _formInput(
        tester,
        'workflow-form-param-desc-serviceRef',
      );
      await tester.ensureVisible(serviceDesc);
      await tester.enterText(serviceDesc, '只用这一个服务');
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('workflow-form-submit')));
      await tester.tap(find.byKey(const Key('workflow-form-submit')));
      await tester.pumpAndSettle();
      expect(submitted, hasLength(2));
      final List<Object?> second = submitted[1].toJson()['parameters']!
          as List<Object?>;
      final Map<String, Object?> rename = second
          .cast<Map<String, Object?>>()
          .firstWhere((Map<String, Object?> p) => p['key'] == 'renamePattern');
      expect(rename['required'], isTrue);
      final Map<String, Object?> service = second
          .cast<Map<String, Object?>>()
          .firstWhere((Map<String, Object?> p) => p['key'] == 'serviceRef');
      expect(service['description'], '只用这一个服务');

      await tester.ensureVisible(find.byKey(const Key('workflow-form-cancel')));
      await tester.tap(find.byKey(const Key('workflow-form-cancel')));
      await tester.pump();
      expect(cancelled, isTrue);
    },
  );

  testWidgets(
    'removing and moving steps remaps dependencies without forward references',
    (tester) async {
      final List<WorkflowDraftInput> submitted = <WorkflowDraftInput>[];
      await _pumpForm(
        tester,
        WorkflowDraftForm(
          catalog: sampleWorkflowCatalog(),
          initial: const WorkflowDraftInput(
            name: '依赖测试',
            description: '',
            steps: <WorkflowStepInput>[
              WorkflowStepInput(capability: 'tagging.submit'),
              WorkflowStepInput(capability: 'exports.submit', dependsOn: 0),
              WorkflowStepInput(capability: 'imports.submit', dependsOn: 1),
            ],
            parameters: <WorkflowParameterInput>[],
          ),
          submitLabel: '保存修改',
          busy: false,
          onSubmit: (WorkflowDraftInput draft) async => submitted.add(draft),
          onCancel: () {},
        ),
      );
      // Move step 2 (exports) above tagging: its dependency points forward and
      // must be cleared; imports now depends on the new index of tagging (1).
      await tester.tap(find.byKey(const Key('workflow-form-step-up-1')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('workflow-form-submit')));
      await tester.tap(find.byKey(const Key('workflow-form-submit')));
      await tester.pumpAndSettle();
      expect(submitted, hasLength(1));
      List<Object?> steps = submitted[0].toJson()['steps']! as List<Object?>;
      Map<String, Object?> stepAt(int index) =>
          (steps[index]! as Map<String, Object?>);
      expect(stepAt(0)['capability'], 'exports.submit');
      expect(stepAt(0).containsKey('dependsOn'), isFalse);
      expect(stepAt(1)['capability'], 'tagging.submit');
      expect(stepAt(2)['capability'], 'imports.submit');
      expect(stepAt(2)['dependsOn'], 0);

      // Remove the first step (exports): imports' dependency (0) targets a
      // removed step? It points at tagging which shifted to index 0, so it is
      // kept as 0; move imports up would be a forward reference and clears.
      await tester.tap(find.byKey(const Key('workflow-form-step-remove-0')));
      await tester.pumpAndSettle();
      expect(find.text('第 1 步 · 执行打标'), findsOneWidget);
      expect(find.text('第 2 步 · 执行导入'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('workflow-form-submit')));
      await tester.tap(find.byKey(const Key('workflow-form-submit')));
      await tester.pumpAndSettle();
      steps = submitted[1].toJson()['steps']! as List<Object?>;
      expect(stepAt(0)['capability'], 'tagging.submit');
      expect(stepAt(0).containsKey('dependsOn'), isFalse);
      expect(stepAt(1)['capability'], 'imports.submit');
      // imports depended on exports (index 0), which was removed.
      expect(stepAt(1).containsKey('dependsOn'), isFalse);

      // Moving imports above tagging clears its dependency (would be forward).
      await tester.tap(find.byKey(const Key('workflow-form-step-up-1')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('workflow-form-submit')));
      await tester.tap(find.byKey(const Key('workflow-form-submit')));
      await tester.pumpAndSettle();
      steps = submitted[2].toJson()['steps']! as List<Object?>;
      expect(stepAt(0)['capability'], 'imports.submit');
      expect(stepAt(0).containsKey('dependsOn'), isFalse);
      expect(stepAt(1)['capability'], 'tagging.submit');

      // Adding a new step sets dependencies only to earlier indices.
      await tester.ensureVisible(find.byKey(const Key('workflow-form-add-step')));
      await tester.tap(find.byKey(const Key('workflow-form-add-step')));
      await tester.pumpAndSettle();
      expect(find.text('第 2 步 · 执行打标'), findsOneWidget);
      expect(find.text('第 3 步 · 清空回收站'), findsOneWidget);
      // The tagging step is still present, so the warning stays.
      expect(
        _textOfKey(tester, 'workflow-form-tagging-warning'),
        workflowTaggingReviewWarning,
      );
      // Remove tagging (now index 1): warning disappears.
      await tester.tap(find.byKey(const Key('workflow-form-step-remove-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('workflow-form-tagging-warning')), findsNothing);
    },
  );

  testWidgets('busy form keeps values visible but disables every action', (
    tester,
  ) async {
    await _pumpForm(
      tester,
      WorkflowDraftForm(
        catalog: sampleWorkflowCatalog(),
        initial: const WorkflowDraftInput(
          name: '进行中的流程',
          description: '说明',
          steps: <WorkflowStepInput>[
            WorkflowStepInput(capability: 'exports.submit'),
          ],
          parameters: <WorkflowParameterInput>[],
        ),
        submitLabel: '保存修改',
        busy: true,
        onSubmit: (WorkflowDraftInput draft) async {},
        onCancel: () {},
      ),
    );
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
    expect(
      tester
          .widget<TeaButton>(find.byKey(const Key('workflow-form-cancel')))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<TeaButton>(find.byKey(const Key('workflow-form-add-step')))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<TeaButton>(find.byKey(const Key('workflow-form-step-remove-0')))
          .onPressed,
      isNull,
    );
  });
}
