import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_button.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_models.dart';

import 'settings_test_support.dart';

TeaButton _button(WidgetTester tester, String key) =>
    tester.widget<TeaButton>(find.byKey(ValueKey<String>(key)));

bool _buttonEnabled(WidgetTester tester, String key) =>
    _button(tester, key).onPressed != null;

Future<SettingsHarness> _pump(
  WidgetTester tester,
  FakeSettingsGateway gateway,
) {
  return pumpSettingsPage(
    tester,
    gateway: gateway,
    capabilities: windowsCapabilities(),
    size: const Size(1400, 1200),
  );
}

FakeSettingsGateway _gateway({bool withDuplicates = false}) {
  return FakeSettingsGateway()
    ..facets = <TagFacet>[
      tagFacet(
        key: 'style',
        displayName: '风格',
        description: '用来描述画面风格',
        selectionMode: 'single',
        maxItems: 1,
      ),
      tagFacet(
        key: 'people',
        displayName: '人物属性',
        description: '描述人物状态与穿着',
        inputMode: 'ai_and_manual',
        selectionMode: 'multiple',
        maxItems: 3,
        isSystem: true,
      ),
    ]
    ..governance = <TagGovernanceRow>[
      const TagGovernanceRow(
        facetKey: 'style',
        tagCount: 12,
        activeTagCount: 10,
        deprecatedTagCount: 2,
        linkedAssetCount: 34,
        aliasCount: 3,
        pendingAiItemCount: 1,
      ),
    ]
    ..duplicates = withDuplicates
        ? <DuplicateGroup>[
            const DuplicateGroup(
              facetKey: 'style',
              members: <DuplicateMember>[
                DuplicateMember(tagId: 11, name: '日系', assetCount: 8),
                DuplicateMember(tagId: 12, name: '日式', assetCount: 2),
              ],
            ),
          ]
        : <DuplicateGroup>[];
}

void main() {
  group('标签治理 · 给 AI 的分类说明', () {
    testWidgets('分类说明可见；只按契约字段写回说明且保留其余分类字段', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = _gateway();
      await _pump(tester, gateway);

      expect(
        find.byKey(const ValueKey<String>('settings-tags-section')),
        findsOneWidget,
      );
      // 每个分类都有可见的“给 AI 的分类说明”。
      expect(
        find.byKey(const ValueKey<String>('tag-facet-style')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('tag-description-style')),
            )
            .data,
        '用来描述画面风格',
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('tag-description-people')),
            )
            .data,
        '描述人物状态与穿着',
      );
      expect(find.text('给 AI 的分类说明'), findsNWidgets(2));
      // 系统/自定义、单选/多选、最多项等标签如实显示。
      expect(find.text('系统分类'), findsOneWidget);
      expect(find.text('自定义分类'), findsOneWidget);
      expect(find.text('多选'), findsOneWidget);
      expect(find.text('最多 3 项'), findsOneWidget);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('tag-facet-edit-style')),
      );
      expect(
        find.byKey(const ValueKey<String>('tag-description-input-style')),
        findsOneWidget,
      );
      expect(find.textContaining('作为该分类唯一的业务语义输入'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey<String>('tag-description-input-style')),
        '用来描述画面风格；例如日系、写实、胶片。',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('tag-description-save-style')),
      );

      expect(gateway.updateFacetCalls, hasLength(1));
      final ({TagFacet facet, String description}) call =
          gateway.updateFacetCalls.single;
      expect(call.facet.key, 'style');
      expect(call.facet.displayName, '风格');
      // 其余字段原样保留，只改说明。
      expect(call.facet.selectionMode, 'single');
      expect(call.facet.maxItems, 1);
      expect(call.facet.isSystem, isFalse);
      expect(call.facet.sortOrder, 1);
      expect(call.facet.status, 'active');
      expect(call.facet.appliesTo, 'all');
      expect(call.facet.inputMode, 'manual_only');
      expect(call.description, '用来描述画面风格；例如日系、写实、胶片。');
      expect(find.textContaining('已保存「风格」给 AI 的分类说明。'), findsOneWidget);
      // 重载后展示新说明。
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('tag-description-style')),
            )
            .data,
        '用来描述画面风格；例如日系、写实、胶片。',
      );
    });

    testWidgets('说明未变化时保存不写库；取消编辑不改值', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = _gateway();
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('tag-facet-edit-style')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('tag-description-save-style')),
      );
      expect(gateway.updateFacetCalls, isEmpty);
      expect(find.textContaining('分类说明未变化，未写入。'), findsOneWidget);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('tag-facet-edit-style')),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('tag-description-input-style')),
        '临时改动',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('tag-description-cancel-style')),
      );
      expect(gateway.updateFacetCalls, isEmpty);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('tag-description-style')),
            )
            .data,
        '用来描述画面风格',
      );
    });

    testWidgets('保存分类说明失败显示错误码，保留编辑态可重试', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = _gateway()
        ..updateFacetError = const BridgeFailure(
          code: 'CONFLICT',
          message: '分类说明被其他窗口修改',
        );
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('tag-facet-edit-style')),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('tag-description-input-style')),
        '新说明',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('tag-description-save-style')),
      );
      final Finder error = find.byKey(
        const ValueKey<String>('tags-action-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('操作冲突（CONFLICT）：分类说明被其他窗口修改'),
        ),
        findsOneWidget,
      );
      // 仍在编辑态，没有假装保存成功。
      expect(
        find.byKey(const ValueKey<String>('tag-description-input-style')),
        findsOneWidget,
      );
      expect(find.textContaining('已保存「风格」'), findsNothing);
    });
  });

  group('标签治理 · 词表统计与重复合并', () {
    testWidgets('词表统计按分类展示', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = _gateway();
      await _pump(tester, gateway);

      final Text row = tester.widget<Text>(
        find.byKey(const ValueKey<String>('tag-governance-style')),
      );
      expect(row.data, contains('标签 12'));
      expect(row.data, contains('有效 10'));
      expect(row.data, contains('已停用 2'));
      expect(row.data, contains('关联素材 34'));
      expect(row.data, contains('别名 3'));
      expect(row.data, contains('待确认 AI 建议 1'));
    });

    testWidgets('扫描疑似重复不自动合并；合并需二次确认并保留别名，源为未保留项', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = _gateway(withDuplicates: true);
      await _pump(tester, gateway);

      expect(gateway.scanDuplicatesCalls, 0);
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('tags-scan-duplicates-button')),
      );
      expect(gateway.scanDuplicatesCalls, 1);
      expect(find.textContaining('发现 1 组疑似重复标签（不会自动合并）。'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('duplicate-group-0')),
        findsOneWidget,
      );
      expect(gateway.mergeCalls, isEmpty);

      // 默认保留第一位（日系）作为目标，源为「日式」。
      expect(find.textContaining('将「日式」并入「日系」，并保留「日式」为别名。'), findsOneWidget);
      final Finder mergeButton = find.byKey(
        const ValueKey<String>('duplicate-merge-0'),
      );
      await tapVisible(tester, mergeButton);
      // 第一次点击只是进入确认态，绝不调用合并。
      expect(gateway.mergeCalls, isEmpty);
      expect(tester.widget<TeaButton>(mergeButton).label, '确认合并并保留别名');
      expect(find.textContaining('再次点击确认'), findsOneWidget);

      await tapVisible(tester, mergeButton);
      expect(gateway.mergeCalls, hasLength(1));
      expect(gateway.mergeCalls.single.srcId, 12);
      expect(gateway.mergeCalls.single.dstId, 11);
      expect(find.textContaining('已将「日式」并入「日系」，并保留「日式」为别名。'), findsOneWidget);
      // 合并后重载分类并静默重扫重复。
      expect(gateway.scanDuplicatesCalls, 2);
    });

    testWidgets('切换保留目标后源随之交换，合并参数按所选方向', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = _gateway(withDuplicates: true);
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('tags-scan-duplicates-button')),
      );
      // 选择保留「日式」（tagId 12）：源变为「日系」（tagId 11）。
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('duplicate-dst-0-12')),
      );
      expect(find.textContaining('将「日系」并入「日式」，并保留「日系」为别名。'), findsOneWidget);
      final Finder mergeButton = find.byKey(
        const ValueKey<String>('duplicate-merge-0'),
      );
      await tapVisible(tester, mergeButton);
      await tapVisible(tester, mergeButton);
      expect(gateway.mergeCalls, hasLength(1));
      expect(gateway.mergeCalls.single.srcId, 11);
      expect(gateway.mergeCalls.single.dstId, 12);
    });

    testWidgets('扫描无重复给出空结果；合并失败如实显示错误码', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = _gateway(withDuplicates: false);
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('tags-scan-duplicates-button')),
      );
      expect(find.textContaining('未发现疑似重复标签。'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('tag-duplicates-card')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('duplicate-group-0')),
        findsNothing,
      );

      // 失败分支：扫描返回错误码。
      gateway.scanDuplicatesError = const BridgeFailure(
        code: 'CONFLICT',
        message: '已有扫描任务运行中',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('tags-scan-duplicates-button')),
      );
      final Finder error = find.byKey(
        const ValueKey<String>('tags-action-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('操作冲突（CONFLICT）：已有扫描任务运行中'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('合并失败如实报错，不显示成功通知', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = _gateway(withDuplicates: true)
        ..mergeTagsError = const BridgeFailure(
          code: 'INVALID_ARG',
          message: '目标标签已停用',
        );
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('tags-scan-duplicates-button')),
      );
      final Finder mergeButton = find.byKey(
        const ValueKey<String>('duplicate-merge-0'),
      );
      await tapVisible(tester, mergeButton);
      await tapVisible(tester, mergeButton);
      final Finder error = find.byKey(
        const ValueKey<String>('tags-action-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('参数无效（INVALID_ARG）：目标标签已停用'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('已将「日式」并入「日系」'), findsNothing);
    });
  });

  group('I-51 维护门（标签治理区）', () {
    testWidgets('维护中禁用说明编辑与合并按钮，仍可查看分类/统计/扫描', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = _gateway(withDuplicates: true)
        ..maintenanceStatus = const LibraryMaintenanceStatus(
          active: true,
          reason: '总仓迁移中',
          migration: null,
        );
      await _pump(tester, gateway);

      expect(
        find.byKey(const ValueKey<String>('tag-facet-style')),
        findsOneWidget,
      );
      expect(_buttonEnabled(tester, 'tag-facet-edit-style'), isFalse);
      expect(_buttonEnabled(tester, 'tag-facet-edit-people'), isFalse);
      expect(
        find.textContaining('总仓维护中：分类说明编辑与合并等写操作已暂停；查看仍可用。'),
        findsOneWidget,
      );

      // 扫描是读取操作，仍可执行；合并按钮保持禁用。
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('tags-scan-duplicates-button')),
      );
      expect(gateway.scanDuplicatesCalls, 1);
      expect(_buttonEnabled(tester, 'duplicate-merge-0'), isFalse);
      expect(gateway.mergeCalls, isEmpty);
    });

    testWidgets('编辑说明时若被维护门拒绝，显示 MAINTENANCE_ACTIVE 并刷新维护状态', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = _gateway()
        ..updateFacetError = const BridgeFailure(
          code: 'MAINTENANCE_ACTIVE',
          message: '维护期间不能修改分类说明',
        );
      await _pump(tester, gateway);
      final int before = gateway.maintenanceStatusCalls;

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('tag-facet-edit-style')),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('tag-description-input-style')),
        '修改后的说明',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('tag-description-save-style')),
      );
      final Finder error = find.byKey(
        const ValueKey<String>('tags-action-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining(
            '总仓维护中（MAINTENANCE_ACTIVE）：维护期间不能修改分类说明',
          ),
        ),
        findsOneWidget,
      );
      expect(gateway.maintenanceStatusCalls, greaterThan(before));
    });

    testWidgets('读取标签治理数据失败显示错误码并可重试', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = _gateway()
        ..listFacetsError = const BridgeFailure(
          code: 'INTERNAL',
          message: '标签表读取失败',
        );
      await _pump(tester, gateway);

      final Finder error = find.byKey(
        const ValueKey<String>('tags-load-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('标签表读取失败（INTERNAL）'),
        ),
        findsOneWidget,
      );

      gateway.listFacetsError = null;
      await tapVisible(
        tester,
        find.descendant(of: error, matching: find.text('重试')),
      );
      expect(
        find.byKey(const ValueKey<String>('tags-load-error')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('tag-facet-style')),
        findsOneWidget,
      );
    });
  });
}
