import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_button.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_input.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_models.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_widgets.dart';

import 'settings_test_support.dart';

TeaButton _button(WidgetTester tester, String key) =>
    tester.widget<TeaButton>(find.byKey(ValueKey<String>(key)));

bool _buttonEnabled(WidgetTester tester, String key) =>
    _button(tester, key).onPressed != null;

SettingsChoiceChip _chip(WidgetTester tester, String key) =>
    tester.widget<SettingsChoiceChip>(find.byKey(ValueKey<String>(key)));

String _inputText(WidgetTester tester, String key) {
  final TeaInput input = tester.widget<TeaInput>(
    find.byKey(ValueKey<String>(key)),
  );
  return input.controller?.text ?? input.initialValue ?? '';
}

Future<SettingsHarness> _pump(
  WidgetTester tester,
  FakeSettingsGateway gateway, {
  Size size = const Size(1400, 1200),
}) {
  return pumpSettingsPage(
    tester,
    gateway: gateway,
    capabilities: windowsCapabilities(),
    size: size,
  );
}

List<TagFacet> _publicSystemFacets() => <TagFacet>[
  tagFacet(
    key: 'subject',
    displayName: '主体对象',
    description: '画面中被重点呈现的人、动物、物体',
    inputMode: 'ai_and_manual',
    selectionMode: 'multi',
    maxItems: 3,
    isSystem: true,
    sortOrder: 10,
  ),
  tagFacet(
    key: 'scene',
    displayName: '场景/地点',
    description: '画面发生的空间、环境和地点',
    inputMode: 'ai_and_manual',
    selectionMode: 'multi',
    maxItems: 3,
    isSystem: true,
    sortOrder: 20,
  ),
  tagFacet(
    key: 'composition',
    displayName: '构图/视角',
    description: '景别、视角和构图关系',
    inputMode: 'ai_and_manual',
    selectionMode: 'multi',
    maxItems: 4,
    isSystem: true,
    sortOrder: 60,
  ),
  tagFacet(
    key: 'lighting',
    displayName: '光线/时间',
    description: '光线方向、质感和时间氛围',
    inputMode: 'ai_and_manual',
    selectionMode: 'multi',
    maxItems: 3,
    isSystem: true,
    sortOrder: 70,
  ),
  tagFacet(
    key: 'people',
    displayName: '人物属性',
    description: '人物状态、人数档位等',
    inputMode: 'ai_and_manual',
    selectionMode: 'multi',
    maxItems: 8,
    isSystem: true,
    sortOrder: 80,
  ),
];

FakeSettingsGateway _standardGateway() {
  return FakeSettingsGateway()
    ..facets = <TagFacet>[
      ..._publicSystemFacets(),
      tagFacet(
        key: 'color',
        displayName: '色彩',
        description: '内部兼容分类',
        inputMode: 'manual_only',
        selectionMode: 'multi',
        maxItems: 3,
        isSystem: true,
        status: 'inactive',
        sortOrder: 50,
      ),
      tagFacet(
        key: 'custom',
        displayName: '自定义兜底',
        description: '内部兜底分类',
        inputMode: 'manual_only',
        selectionMode: 'multi',
        isSystem: true,
        sortOrder: 100,
      ),
      tagFacet(
        key: 'style',
        displayName: '风格',
        description: '画面风格',
        inputMode: 'ai_and_manual',
        selectionMode: 'multi',
        maxItems: 3,
        sortOrder: 110,
      ),
      tagFacet(
        key: 'mood',
        displayName: '情绪',
        description: '情绪基调',
        inputMode: 'manual_only',
        selectionMode: 'single',
        sortOrder: 120,
      ),
    ];
}

Finder _inGroup(String groupKey, Finder matching) => find.descendant(
  of: find.byKey(ValueKey<String>(groupKey)),
  matching: matching,
);

void main() {
  group('D-01 系统分面完整性', () {
    testWidgets('五个公开内置 AI 分面固定在 AI 组，不可删除；内部兼容分类不显示；画面摘要无管理操作', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = _standardGateway();
      await _pump(tester, gateway);

      expect(find.text('分面管理'), findsOneWidget);
      for (final String key in const <String>[
        'subject',
        'scene',
        'composition',
        'lighting',
        'people',
      ]) {
        expect(
          _inGroup(
            'facet-group-ai',
            find.byKey(ValueKey<String>('facet-manage-row-$key')),
          ),
          findsOneWidget,
          reason: '$key 应固定在 AI 自动打标分组',
        );
        expect(
          find.byKey(ValueKey<String>('facet-delete-$key')),
          findsNothing,
          reason: '公开内置 AI 分面不可删除',
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(ValueKey<String>('facet-manage-name-$key')),
              )
              .data,
          isNotEmpty,
        );
      }
      // 内部兼容分类（color/custom）不显示，也不出现在画面摘要行。
      expect(
        find.byKey(const ValueKey<String>('facet-manage-row-color')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('facet-manage-row-custom')),
        findsNothing,
      );
      expect(find.text('色彩'), findsNothing);
      expect(find.text('自定义兜底'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('facet-manage-row-description')),
        findsNothing,
      );
      // 画面摘要行仅说明，没有任何管理按钮。
      final Finder summary = find.byKey(
        const ValueKey<String>('facet-summary-row-description'),
      );
      expect(summary, findsOneWidget);
      expect(
        find.descendant(of: summary, matching: find.text('画面摘要（一句话描述）')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: summary, matching: find.byType(TeaButton)),
        findsNothing,
      );
      expect(
        find.descendant(of: summary, matching: find.byType(Text)),
        findsWidgets,
      );
      // 自定义分面有删除入口，并可分组展示。
      expect(
        _inGroup(
          'facet-group-ai',
          find.byKey(const ValueKey<String>('facet-manage-row-style')),
        ),
        findsOneWidget,
      );
      expect(
        _inGroup(
          'facet-group-manual',
          find.byKey(const ValueKey<String>('facet-manage-row-mood')),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('facet-delete-style')),
        findsOneWidget,
      );
    });

    testWidgets('公开内置 AI 分面可编辑说明与显式规则（一次保存），不可改分组', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = _standardGateway();
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-edit-subject')),
      );
      expect(find.textContaining('编辑分面：主体对象'), findsOneWidget);
      expect(_chip(tester, 'facet-editor-mode-ai').onTap, isNull);
      expect(_chip(tester, 'facet-editor-mode-manual').onTap, isNull);
      expect(find.textContaining('内置 AI 分类固定参与 AI 自动打标'), findsOneWidget);
      // 内置分面不提供转换入口，只说明不可转换。
      expect(
        find.byKey(const ValueKey<String>('facet-editor-convert-button')),
        findsNothing,
      );
      expect(find.textContaining('内置分面固定为标签型，不可转换为数值型'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-description')),
        '主体对象：画面中重点呈现的对象（修改后）',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-max-items')),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-max-items')),
        '4',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-applies-image')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-submit')),
      );

      expect(gateway.saveFacetCalls, hasLength(1));
      final FacetSaveRequest request = gateway.saveFacetCalls.single;
      expect(request.key, 'subject');
      expect(request.displayName, '主体对象');
      expect(request.description, '主体对象：画面中重点呈现的对象（修改后）');
      expect(request.inputMode, 'ai_and_manual');
      expect(request.selectionMode, 'multi');
      expect(request.maxItems, 4);
      expect(request.appliesTo, 'image');
      expect(request.facetKind, 'tag');
      expect(
        find.byKey(const ValueKey<String>('facet-editor-dialog')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('facet-manage-notice')),
        findsOneWidget,
      );
      expect(find.textContaining('已保存「主体对象」'), findsOneWidget);
      expect(
        tester
            .widget<Text>(
              find.byKey(
                const ValueKey<String>('facet-manage-description-subject'),
              ),
            )
            .data,
        '主体对象：画面中重点呈现的对象（修改后）',
      );
    });

    testWidgets('公开内置 AI 分面可停用并在「已停用的分面」折叠区恢复', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = _standardGateway();
      await _pump(tester, gateway);

      expect(
        find.byKey(const ValueKey<String>('facet-inactive-toggle')),
        findsNothing,
        reason: '内部兼容 color 虽为 inactive，但不应计入可见的已停用分组',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-deactivate-subject')),
      );
      expect(gateway.deactivateFacetCalls, <String>['subject']);
      expect(find.textContaining('已停用「主体对象」'), findsOneWidget);
      expect(
        _inGroup(
          'facet-group-ai',
          find.byKey(const ValueKey<String>('facet-manage-row-subject')),
        ),
        findsNothing,
      );
      final Finder toggle = find.byKey(
        const ValueKey<String>('facet-inactive-toggle'),
      );
      expect(toggle, findsOneWidget);
      expect(find.textContaining('已停用的分面（1）'), findsOneWidget);
      await tapVisible(tester, toggle);
      expect(
        _inGroup(
          'facet-group-inactive',
          find.byKey(const ValueKey<String>('facet-manage-row-subject')),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('facet-delete-subject')),
        findsNothing,
        reason: '停用的系统分面仍不可删除',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-restore-subject')),
      );
      expect(gateway.restoreFacetCalls, <String>['subject']);
      expect(find.textContaining('已恢复「主体对象」'), findsOneWidget);
      expect(
        _inGroup(
          'facet-group-ai',
          find.byKey(const ValueKey<String>('facet-manage-row-subject')),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('facet-inactive-toggle')),
        findsNothing,
      );
    });

    testWidgets('内部兼容分类即使在停用/后端管理分类中也不进入分面管理列表', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..facets = <TagFacet>[
          tagFacet(
            key: 'color',
            displayName: '色彩',
            inputMode: 'manual_only',
            isSystem: true,
          ),
          tagFacet(
            key: 'custom',
            displayName: '自定义',
            inputMode: 'manual_only',
            isSystem: true,
          ),
          tagFacet(
            key: 'description',
            displayName: '画面摘要',
            inputMode: 'ai_and_manual',
            isSystem: true,
          ),
          tagFacet(
            key: 'legacy_system',
            displayName: '旧内部系统分面',
            inputMode: 'manual_only',
            isSystem: true,
          ),
        ];
      await _pump(tester, gateway);

      expect(
        find.byKey(const ValueKey<String>('facet-manage-card')),
        findsOneWidget,
      );
      for (final String key in const <String>[
        'color',
        'custom',
        'description',
        'legacy_system',
      ]) {
        expect(
          find.byKey(ValueKey<String>('facet-manage-row-$key')),
          findsNothing,
          reason: '$key 不应显示在分面管理',
        );
      }
      expect(find.text('色彩'), findsNothing);
      expect(find.text('旧内部系统分面'), findsNothing);
      // 画面摘要固定行仍在，且没有管理按钮。
      expect(
        find.byKey(const ValueKey<String>('facet-summary-row-description')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('facet-inactive-toggle')),
        findsNothing,
      );
    });
  });

  group('D-02 自定义分面创建与编辑', () {
    testWidgets(
      '创建自定义手工分面：名称/标识/说明/input_mode/max_items/适用范围一次通过 save_tag_facet 提交',
      (WidgetTester tester) async {
        final FakeSettingsGateway gateway = _standardGateway();
        await _pump(tester, gateway);

        await tapVisible(
          tester,
          find.byKey(const ValueKey<String>('facet-create-manual')),
        );
        expect(find.text('新增分面（手工填写）'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('facet-editor-key-input')),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const ValueKey<String>('facet-editor-name')),
          '服装颜色',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('facet-editor-description')),
          '人物服装的主色调',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('facet-editor-key-input')),
          'clothing_color',
        );
        await tapVisible(
          tester,
          find.byKey(const ValueKey<String>('facet-editor-selection-multi')),
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('facet-editor-max-items')),
          '3',
        );
        await tapVisible(
          tester,
          find.byKey(const ValueKey<String>('facet-editor-applies-image')),
        );
        expect(_chip(tester, 'facet-editor-mode-manual').selected, isTrue);
        await tapVisible(
          tester,
          find.byKey(const ValueKey<String>('facet-editor-submit')),
        );

        expect(gateway.saveFacetCalls, hasLength(1));
        final FacetSaveRequest request = gateway.saveFacetCalls.single;
        expect(request.key, 'clothing_color');
        expect(request.displayName, '服装颜色');
        expect(request.description, '人物服装的主色调');
        expect(request.inputMode, 'manual_only');
        expect(request.selectionMode, 'multi');
        expect(request.maxItems, 3);
        expect(request.appliesTo, 'image');
        expect(request.facetKind, 'tag');
        expect(request.numMin, isNull);
        expect(request.numStep, 1);
        expect(find.textContaining('已创建「服装颜色」'), findsOneWidget);
        expect(
          _inGroup(
            'facet-group-manual',
            find.byKey(
              const ValueKey<String>('facet-manage-row-clothing_color'),
            ),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('手工填写 · 多选 ≤3 · 只图片'), findsOneWidget);
      },
    );

    testWidgets('创建校验：纯中文名自动生成合法兜底 key；显式清空标识报错；AI 组说明必填', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = _standardGateway();
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-create-ai')),
      );
      expect(find.text('新增分面（AI 自动打标）'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-name')),
        '人物服装颜色',
      );
      expect(
        _inputText(tester, 'facet-editor-key-input'),
        matches(RegExp(r'^facet_[a-z0-9]+$')),
      );
      // AI 组说明必填：缺失时不调用后端、报错不静默。
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-submit')),
      );
      final Finder validation = find.byKey(
        const ValueKey<String>('facet-editor-validation'),
      );
      expect(validation, findsOneWidget);
      expect(find.textContaining('必须填写分类说明'), findsOneWidget);
      expect(gateway.saveFacetCalls, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-description')),
        '人物服装的主色调',
      );
      // 多选上限 0 / 负数 / 小数均被拒绝（按契约正整数或留空）。
      for (final String invalid in const <String>['0', '-2', '1.5']) {
        await tester.enterText(
          find.byKey(const ValueKey<String>('facet-editor-max-items')),
          invalid,
        );
        await tapVisible(
          tester,
          find.byKey(const ValueKey<String>('facet-editor-submit')),
        );
        expect(
          find.textContaining('多选上限必须是正整数'),
          findsOneWidget,
          reason: 'max_items=$invalid 应被拒绝',
        );
        expect(gateway.saveFacetCalls, isEmpty);
      }
      // 留空表示不限，可创建；key 使用自动兜底。
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-max-items')),
        '',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-submit')),
      );
      expect(gateway.saveFacetCalls, hasLength(1));
      final FacetSaveRequest created = gateway.saveFacetCalls.single;
      expect(created.key, matches(RegExp(r'^facet_[a-z0-9]+$')));
      expect(created.inputMode, 'ai_and_manual');
      expect(created.selectionMode, 'multi');
      expect(created.maxItems, isNull);
      expect(created.description, '人物服装的主色调');

      // 手工分面：显式输入标识后又清空 → 明确报错，不创建。
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-create-manual')),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-name')),
        '服装颜色',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-key-input')),
        'clothing_color',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-key-input')),
        '',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-submit')),
      );
      expect(find.textContaining('英文标识不能为空'), findsOneWidget);
      expect(gateway.saveFacetCalls, hasLength(1));
    });

    testWidgets('创建数值分面：min/max/unit/decimals/step 提交；负数/0/越界按契约校验', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = _standardGateway();
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-create-ai')),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-name')),
        '人数',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-description')),
        '画面中的人数',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-key-input')),
        'people_count',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-kind-number')),
      );
      expect(
        find.byKey(const ValueKey<String>('facet-editor-num-min')),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-num-min')),
        '0',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-num-max')),
        '50',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-num-unit')),
        '人',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-num-decimals')),
        '0',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-num-step')),
        '1',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-submit')),
      );
      expect(gateway.saveFacetCalls, hasLength(1));
      final FacetSaveRequest saved = gateway.saveFacetCalls.single;
      expect(saved.key, 'people_count');
      expect(saved.facetKind, 'number');
      expect(saved.inputMode, 'ai_and_manual');
      expect(saved.numMin, 0);
      expect(saved.numMax, 50);
      expect(saved.numUnit, '人');
      expect(saved.numDecimals, 0);
      expect(saved.numStep, 1);
      expect(find.textContaining('数值型 0–50 · 单位 人'), findsOneWidget);

      // 数值配置校验：下限大于上限、步进 0/负数、小数位越界均拒绝。
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-create-manual')),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-name')),
        '评分',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-key-input')),
        'score',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-kind-number')),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-num-min')),
        '10',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-num-max')),
        '1',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-submit')),
      );
      expect(find.textContaining('数值下限不能大于上限'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-num-max')),
        '100',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-num-step')),
        '0',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-submit')),
      );
      expect(find.textContaining('数值步进必须是大于 0'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-num-step')),
        '-1',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-submit')),
      );
      expect(find.textContaining('数值步进必须是大于 0'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-num-step')),
        '0.5',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-num-decimals')),
        '11',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-submit')),
      );
      expect(find.textContaining('小数位必须是 0 到 10 的整数'), findsOneWidget);
      expect(gateway.saveFacetCalls, hasLength(1));
    });

    testWidgets('创建失败按 TeaAppError.code 提示、保留表单可重试且不假成功', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = _standardGateway()
        ..saveFacetError = const BridgeFailure(
          code: 'CONFLICT',
          message: '分面 key 已存在（创建后不可修改）',
        );
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-create-manual')),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-name')),
        '服装颜色',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-key-input')),
        'clothing_color',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-submit')),
      );
      expect(
        find.byKey(const ValueKey<String>('facet-editor-dialog')),
        findsOneWidget,
      );
      final Finder error = find.byKey(
        const ValueKey<String>('facet-editor-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('操作冲突（CONFLICT）：分面 key 已存在'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('facet-manage-notice')),
        findsNothing,
      );
      expect(
        _inGroup(
          'facet-group-manual',
          find.byKey(const ValueKey<String>('facet-manage-row-clothing_color')),
        ),
        findsNothing,
      );
      // 保留表单，清错后可重试成功。
      gateway.saveFacetError = null;
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-submit')),
      );
      expect(gateway.saveFacetCalls, hasLength(2));
      expect(find.textContaining('已创建「服装颜色」'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('facet-editor-dialog')),
        findsNothing,
      );
    });

    testWidgets('编辑自定义分面：说明/显式规则/适用范围/分组一次原子保存；max_items 0/负数被拒', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = _standardGateway();
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-edit-style')),
      );
      expect(find.textContaining('英文标识（创建后不可修改）：style'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-description')),
        '画面风格（新版说明）',
      );
      // 多选时 max_items 0 / 负数拒绝。
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-max-items')),
        '0',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-submit')),
      );
      expect(find.textContaining('多选上限必须是正整数'), findsOneWidget);
      expect(gateway.saveFacetCalls, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-max-items')),
        '-3',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-submit')),
      );
      expect(find.textContaining('多选上限必须是正整数'), findsOneWidget);
      expect(gateway.saveFacetCalls, isEmpty);

      // 切单选 → max_items 强制为 1；切手工组 + 只视频。
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-selection-single')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-mode-manual')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-applies-video')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-submit')),
      );
      expect(gateway.saveFacetCalls, hasLength(1));
      final FacetSaveRequest saved = gateway.saveFacetCalls.single;
      expect(saved.key, 'style');
      expect(saved.description, '画面风格（新版说明）');
      expect(saved.inputMode, 'manual_only');
      expect(saved.selectionMode, 'single');
      expect(saved.maxItems, 1);
      expect(saved.appliesTo, 'video');
      expect(saved.facetKind, 'tag');
      expect(find.textContaining('已保存「风格」'), findsOneWidget);
      expect(
        _inGroup(
          'facet-group-manual',
          find.byKey(const ValueKey<String>('facet-manage-row-style')),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('手工填写 · 单选 · 只视频'), findsOneWidget);
    });
  });

  group('分面排序与类型转换', () {
    testWidgets('排序：上移/下移只提交完整有序 key 列表，保留未显示的内部兼容分面位置', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..facets = <TagFacet>[
          tagFacet(
            key: 'subject',
            displayName: '主体对象',
            inputMode: 'ai_and_manual',
            isSystem: true,
            sortOrder: 10,
          ),
          tagFacet(
            key: 'color',
            displayName: '色彩',
            inputMode: 'manual_only',
            isSystem: true,
            sortOrder: 50,
          ),
          tagFacet(
            key: 'style',
            displayName: '风格',
            inputMode: 'ai_and_manual',
            sortOrder: 110,
          ),
          tagFacet(
            key: 'lighting',
            displayName: '光线/时间',
            inputMode: 'ai_and_manual',
            isSystem: true,
            sortOrder: 120,
          ),
        ];
      await _pump(tester, gateway);

      expect(_buttonEnabled(tester, 'facet-move-up-style'), isTrue);
      expect(_buttonEnabled(tester, 'facet-move-down-lighting'), isFalse);
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-move-up-style')),
      );
      expect(gateway.reorderFacetCalls, hasLength(1));
      expect(gateway.reorderFacetCalls.single, <String>[
        'style',
        'color',
        'subject',
        'lighting',
      ]);
      expect(find.textContaining('已调整分面顺序'), findsOneWidget);
      expect(_buttonEnabled(tester, 'facet-move-up-style'), isFalse);
      expect(_buttonEnabled(tester, 'facet-move-down-style'), isTrue);
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-move-down-style')),
      );
      expect(gateway.reorderFacetCalls, hasLength(2));
      expect(gateway.reorderFacetCalls.last, <String>[
        'subject',
        'color',
        'style',
        'lighting',
      ]);
    });

    testWidgets('排序失败按错误码提示并刷新维护状态，不假成功', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..facets = <TagFacet>[
          tagFacet(
            key: 'style',
            displayName: '风格',
            inputMode: 'ai_and_manual',
            sortOrder: 10,
          ),
          tagFacet(
            key: 'mood',
            displayName: '情绪',
            inputMode: 'ai_and_manual',
            sortOrder: 20,
          ),
        ]
        ..reorderFacetsError = const BridgeFailure(
          code: 'MAINTENANCE_ACTIVE',
          message: '维护期间不能调整分面顺序',
        );
      final SettingsHarness harness = await _pump(tester, gateway);
      final int before = gateway.maintenanceStatusCalls;

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-move-down-style')),
      );
      final Finder error = find.byKey(
        const ValueKey<String>('facet-manage-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining(
            '总仓维护中（MAINTENANCE_ACTIVE）：维护期间不能调整分面顺序',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('facet-manage-notice')),
        findsNothing,
      );
      expect(gateway.maintenanceStatusCalls, greaterThan(before));
      expect(harness.gateway, same(gateway));
    });

    testWidgets('类型转换：dry-run 预览冲突/歧义时禁用执行；清空后可 danger 确认执行', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = _standardGateway()
        ..conversionReport = const FacetConversionReport(
          facetKey: 'style',
          parsed: <FacetConvertedValue>[
            FacetConvertedValue(tagId: 1, name: '5人', value: 5),
          ],
          ambiguous: <FacetAmbiguousEntry>[
            FacetAmbiguousEntry(tagId: 2, name: '多人', reason: '无法确定人数'),
          ],
          unparseable: <FacetUnparseableEntry>[
            FacetUnparseableEntry(tagId: 3, name: '合影', assetCount: 7),
          ],
          conflicts: <FacetConflictEntry>[
            FacetConflictEntry(
              assetId: 99,
              candidates: <FacetConflictCandidate>[
                FacetConflictCandidate(
                  tagId: 1,
                  value: 5,
                  reviewState: 'manual',
                ),
                FacetConflictCandidate(
                  tagId: 2,
                  value: 3,
                  reviewState: 'ai_reviewed',
                ),
              ],
            ),
          ],
          hierarchyLoss: 1,
          aliasLoss: 2,
          pendingRejected: 3,
        );
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-edit-style')),
      );
      expect(
        find.byKey(const ValueKey<String>('facet-editor-convert-button')),
        findsOneWidget,
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-convert-button')),
      );
      expect(gateway.convertFacetCalls, hasLength(1));
      expect(gateway.convertFacetCalls.single.key, 'style');
      expect(gateway.convertFacetCalls.single.dryRun, isTrue);
      expect(
        find.byKey(const ValueKey<String>('facet-convert-report')),
        findsOneWidget,
      );
      expect(find.textContaining('可解析 1 条 · 歧义 1 条'), findsOneWidget);
      expect(find.textContaining('不可解析 1 条 · 冲突 1 处'), findsOneWidget);
      expect(find.textContaining('「多人」：无法确定人数'), findsOneWidget);
      expect(find.textContaining('素材 #99'), findsOneWidget);
      expect(find.textContaining('层级丢失 1 条 · 别名丢弃 2 条'), findsOneWidget);
      final Finder blockedExecute = find.byKey(
        const ValueKey<String>('facet-convert-execute'),
      );
      expect(_buttonEnabled(tester, 'facet-convert-execute'), isFalse);
      expect(find.textContaining('存在冲突/歧义，先处理'), findsOneWidget);
      expect(
        _button(tester, 'facet-convert-execute').variant,
        TeaButtonVariant.danger,
      );
      // 取消预览回到编辑对话框；没有执行写库。
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-convert-cancel')),
      );
      expect(
        find.byKey(const ValueKey<String>('facet-editor-dialog')),
        findsOneWidget,
      );
      expect(gateway.convertFacetCalls, hasLength(1));

      // 清空冲突/歧义后重新预览 → 可执行；先模拟执行失败，再重试成功。
      gateway.conversionReport = const FacetConversionReport(
        facetKey: 'style',
        parsed: <FacetConvertedValue>[
          FacetConvertedValue(tagId: 1, name: '5人', value: 5),
        ],
        ambiguous: <FacetAmbiguousEntry>[],
        unparseable: <FacetUnparseableEntry>[],
        conflicts: <FacetConflictEntry>[],
        hierarchyLoss: 0,
        aliasLoss: 0,
        pendingRejected: 0,
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-convert-button')),
      );
      expect(gateway.convertFacetCalls, hasLength(2));
      expect(gateway.convertFacetCalls.last.dryRun, isTrue);
      expect(
        find.byKey(const ValueKey<String>('facet-convert-execute')),
        findsOneWidget,
      );
      expect(_buttonEnabled(tester, 'facet-convert-execute'), isTrue);
      expect(find.textContaining('确认转换（不可撤销）'), findsOneWidget);
      expect(
        _button(tester, 'facet-convert-execute').variant,
        TeaButtonVariant.danger,
      );

      gateway.convertFacetError = const BridgeFailure(
        code: 'UNSUPPORTED',
        message: '后端不支持类型转换',
      );
      await tapVisible(tester, blockedExecute);
      final Finder convertError = find.byKey(
        const ValueKey<String>('facet-convert-error'),
      );
      expect(convertError, findsOneWidget);
      expect(
        find.descendant(
          of: convertError,
          matching: find.textContaining('当前平台不支持（UNSUPPORTED）：后端不支持类型转换'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('facet-convert-dialog')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('facet-manage-notice')),
        findsNothing,
      );

      gateway.convertFacetError = null;
      await tapVisible(tester, blockedExecute);
      expect(gateway.convertFacetCalls, hasLength(4));
      expect(gateway.convertFacetCalls.last.dryRun, isFalse);
      expect(
        find.byKey(const ValueKey<String>('facet-convert-dialog')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('facet-editor-dialog')),
        findsNothing,
      );
      expect(find.textContaining('已转换为数值型'), findsOneWidget);
      expect(find.textContaining('数值型'), findsWidgets);
    });

    testWidgets('转换预览失败展示错误码且禁用执行，不调用写库', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = _standardGateway()
        ..convertFacetError = const BridgeFailure(
          code: 'UNSUPPORTED',
          message: '后端不支持类型转换',
        );
      await _pump(tester, gateway);
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-edit-style')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-convert-button')),
      );
      final Finder error = find.byKey(
        const ValueKey<String>('facet-convert-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('当前平台不支持（UNSUPPORTED）'),
        ),
        findsOneWidget,
      );
      expect(gateway.convertFacetCalls, hasLength(1));
      expect(gateway.convertFacetCalls.single.dryRun, isTrue);
      expect(_buttonEnabled(tester, 'facet-convert-execute'), isFalse);
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-convert-cancel')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-cancel')),
      );
      expect(gateway.convertFacetCalls, hasLength(1));
      expect(
        find.byKey(const ValueKey<String>('facet-manage-notice')),
        findsNothing,
      );
    });
  });

  group('I-10 删除分面（先影响、二次确认）', () {
    testWidgets('I-10 删除自定义分面：先读 impact 展示数量；两段确认并输入名称后才 delete_tag_facet', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = _standardGateway()
        ..facetImpact = const FacetImpact(
          tagCount: 2,
          assetCount: 3,
          aiSuggestionItemCount: 1,
          tagOpCount: 4,
          aliasCount: 5,
          numberCount: 6,
        )
        ..facetDeleteReport = const FacetDeleteReport(
          tagsDeleted: 2,
          unlinked: 3,
          opsDeleted: 4,
          itemsDeleted: 1,
          numbersDeleted: 6,
        );
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-delete-style')),
      );
      expect(gateway.facetImpactCalls, <String>['style']);
      expect(gateway.deleteFacetCalls, isEmpty);
      final Finder impact = find.byKey(
        const ValueKey<String>('facet-delete-impact'),
      );
      expect(impact, findsOneWidget);
      for (final String line in const <String>[
        '将删除 2 个标签',
        '解除 3 个素材的关联',
        '清除 1 条 AI 候选记录、4 条操作流水',
        '删除 5 条别名',
        '删除 6 条数值（级联，不可恢复）',
      ]) {
        expect(
          find.descendant(of: impact, matching: find.textContaining(line)),
          findsOneWidget,
          reason: line,
        );
      }
      expect(find.textContaining('此操作不可恢复'), findsOneWidget);
      expect(find.textContaining('素材文件本身不会被删除'), findsOneWidget);
      expect(_buttonEnabled(tester, 'facet-delete-continue'), isTrue);
      // 第一段继续前不删除。
      expect(gateway.deleteFacetCalls, isEmpty);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-delete-continue')),
      );
      expect(find.textContaining('最终确认删除分面「风格」'), findsOneWidget);
      final Finder phrase = find.byKey(
        const ValueKey<String>('facet-delete-phrase-input'),
      );
      expect(phrase, findsOneWidget);
      expect(_buttonEnabled(tester, 'facet-delete-confirm'), isFalse);
      await tester.enterText(phrase, '风格');
      await tester.pumpAndSettle();
      expect(_buttonEnabled(tester, 'facet-delete-confirm'), isTrue);
      // 确认按钮不是默认焦点（防回车误触），且为危险按钮。
      expect(_button(tester, 'facet-delete-confirm').autofocus, isFalse);
      expect(
        _button(tester, 'facet-delete-confirm').variant,
        TeaButtonVariant.danger,
      );
      expect(gateway.deleteFacetCalls, isEmpty);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-delete-confirm')),
      );
      expect(gateway.deleteFacetCalls, <String>['style']);
      expect(
        find.byKey(const ValueKey<String>('facet-manage-row-style')),
        findsNothing,
      );
      final Finder notice = find.byKey(
        const ValueKey<String>('facet-manage-notice'),
      );
      expect(notice, findsOneWidget);
      expect(
        find.descendant(
          of: notice,
          matching: find.textContaining(
            '已删除「风格」：标签 2 个、素材关联 3 条、操作流水 4 条、AI 候选 1 条、数值记录 6 条',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('facet-delete-dialog')),
        findsNothing,
      );
      // 系统分面不提供删除按钮。
      expect(
        find.byKey(const ValueKey<String>('facet-delete-subject')),
        findsNothing,
      );
    });

    testWidgets('I-10 影响读取失败不显示为 0 影响：展示错误码、禁用继续并可重试', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = _standardGateway()
        ..facetImpactError = const BridgeFailure(
          code: 'FILE_LOCKED',
          message: '数据库忙，无法读取影响范围',
        );
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-delete-style')),
      );
      expect(gateway.facetImpactCalls, <String>['style']);
      final Finder error = find.byKey(
        const ValueKey<String>('facet-delete-impact-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('文件被占用（FILE_LOCKED）：数据库忙，无法读取影响范围'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('facet-delete-impact')),
        findsNothing,
        reason: '读不到影响面时不能渲染成 0 影响的假数字',
      );
      expect(find.textContaining('将删除 0 个标签'), findsNothing);
      expect(_buttonEnabled(tester, 'facet-delete-continue'), isFalse);
      expect(gateway.deleteFacetCalls, isEmpty);

      // 重试成功后展示真实影响，才允许继续。
      gateway.facetImpactError = null;
      final Finder retry = find.descendant(
        of: error,
        matching: find.text('重试读取影响'),
      );
      await tapVisible(tester, retry);
      expect(gateway.facetImpactCalls, <String>['style', 'style']);
      expect(
        find.byKey(const ValueKey<String>('facet-delete-impact')),
        findsOneWidget,
      );
      expect(_buttonEnabled(tester, 'facet-delete-continue'), isTrue);
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-delete-cancel')),
      );
      expect(gateway.deleteFacetCalls, isEmpty);
    });

    testWidgets('I-10 删除失败按 TeaAppError.code 提示、不假成功、不关闭确认框', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = _standardGateway()
        ..deleteFacetError = const BridgeFailure(
          code: 'CONFLICT',
          message: '分面仍被引用，删除被拒绝',
        );
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-delete-style')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-delete-continue')),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-delete-phrase-input')),
        '风格',
      );
      await tester.pumpAndSettle();
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-delete-confirm')),
      );
      expect(gateway.deleteFacetCalls, <String>['style']);
      final Finder error = find.byKey(
        const ValueKey<String>('facet-delete-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('操作冲突（CONFLICT）：分面仍被引用，删除被拒绝'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('facet-delete-dialog')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('facet-manage-notice')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('facet-manage-row-style')),
        findsOneWidget,
        reason: '删除失败时不得从界面移除分面',
      );
      // 重试删除成功才关闭并给出报告。
      gateway.deleteFacetError = null;
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-delete-confirm')),
      );
      expect(gateway.deleteFacetCalls, <String>['style', 'style']);
      expect(
        find.byKey(const ValueKey<String>('facet-manage-row-style')),
        findsNothing,
      );
      expect(find.textContaining('已删除「风格」'), findsOneWidget);
    });
  });

  group('I-51 维护门（分面管理）', () {
    testWidgets('I-51 维护中禁用新建/编辑/停用/恢复/排序/删除，仍可查看分面与画面摘要', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = _standardGateway()
        ..maintenanceStatus = const LibraryMaintenanceStatus(
          active: true,
          reason: '总仓迁移进行中',
          migration: null,
        );
      await _pump(tester, gateway);

      expect(
        find.byKey(const ValueKey<String>('facet-manage-card')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('facet-manage-locked')),
        findsOneWidget,
      );
      expect(
        find.textContaining('分面新建、编辑、停用/恢复、排序、转换与删除等写操作已暂停'),
        findsOneWidget,
      );
      for (final String key in const <String>[
        'facet-create-ai',
        'facet-create-manual',
        'facet-edit-style',
        'facet-edit-subject',
        'facet-move-up-style',
        'facet-deactivate-style',
        'facet-delete-style',
        'facet-deactivate-subject',
      ]) {
        expect(find.byKey(ValueKey<String>(key)), findsOneWidget, reason: key);
        expect(_buttonEnabled(tester, key), isFalse, reason: '$key 应禁用');
      }
      expect(
        find.byKey(const ValueKey<String>('facet-manage-row-style')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('facet-summary-row-description')),
        findsOneWidget,
      );
      expect(gateway.saveFacetCalls, isEmpty);
      expect(gateway.deleteFacetCalls, isEmpty);
      expect(gateway.deactivateFacetCalls, isEmpty);
      expect(gateway.reorderFacetCalls, isEmpty);
      expect(gateway.facetImpactCalls, isEmpty);
    });

    testWidgets('I-51 分面保存被维护门拒绝时显示 MAINTENANCE_ACTIVE 并刷新维护状态', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = _standardGateway()
        ..saveFacetError = const BridgeFailure(
          code: 'MAINTENANCE_ACTIVE',
          message: '维护期间不能保存分类配置',
        );
      final SettingsHarness harness = await _pump(tester, gateway);
      final int before = gateway.maintenanceStatusCalls;

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-edit-style')),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('facet-editor-description')),
        '维护中仍尝试保存',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-editor-submit')),
      );
      final Finder error = find.byKey(
        const ValueKey<String>('facet-editor-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining(
            '总仓维护中（MAINTENANCE_ACTIVE）：维护期间不能保存分类配置',
          ),
        ),
        findsOneWidget,
      );
      expect(gateway.maintenanceStatusCalls, greaterThan(before));
      expect(harness.gateway.maintenanceStatusCalls, greaterThan(before));
      expect(
        find.byKey(const ValueKey<String>('facet-editor-dialog')),
        findsOneWidget,
        reason: '失败时保留编辑态可重试，不假成功',
      );
      expect(
        find.byKey(const ValueKey<String>('facet-manage-notice')),
        findsNothing,
      );
    });

    testWidgets('停用被后端以 UNSUPPORTED 拒绝时显示错误码且不改变分面状态', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = _standardGateway()
        ..deactivateFacetError = const BridgeFailure(
          code: 'UNSUPPORTED',
          message: '该系统分面由应用内部管理，不能停用',
        );
      await _pump(tester, gateway);
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('facet-deactivate-subject')),
      );
      final Finder error = find.byKey(
        const ValueKey<String>('facet-manage-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining(
            '当前平台不支持（UNSUPPORTED）：该系统分面由应用内部管理，不能停用',
          ),
        ),
        findsOneWidget,
      );
      expect(
        _inGroup(
          'facet-group-ai',
          find.byKey(const ValueKey<String>('facet-manage-row-subject')),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('facet-manage-notice')),
        findsNothing,
      );
    });
  });
}
