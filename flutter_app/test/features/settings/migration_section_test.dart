import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_button.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_models.dart';

import 'settings_test_support.dart';

const ValueKey<String> _migrationSectionKey = ValueKey<String>(
  'settings-migration-section',
);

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

MigrationReport _report({
  String runId = 'run_1',
  String phase = 'copying',
  String targetRoot = r'E:\new-library',
  int totalItems = 5,
  int verifiedItems = 2,
  int failedItems = 0,
  String? errorCode,
  String? errorMessage,
  List<MigrationItem> failed = const <MigrationItem>[],
  List<MigrationItem> items = const <MigrationItem>[],
}) {
  return MigrationReport(
    runId: runId,
    kind: 'migrate',
    phase: phase,
    sourceRoot: r'D:\old-library',
    targetRoot: targetRoot,
    totalItems: totalItems,
    verifiedItems: verifiedItems,
    failedItems: failedItems,
    errorCode: errorCode,
    errorMessage: errorMessage,
    failed: failed,
    items: items,
  );
}

void main() {
  group('I-16 / I-17 总仓迁移向导', () {
    testWidgets('两条入口互不替代；目标只来自原生目录选择器，页面无可编辑路径输入框', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      await _pump(tester, gateway);

      expect(
        find.byKey(const ValueKey<String>('migration-kind-migrate')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('migration-kind-relocate')),
        findsOneWidget,
      );
      expect(find.text('让软件迁移总仓'), findsOneWidget);
      expect(find.text('我已经搬好了，重新定位'), findsOneWidget);
      // 两个入口的说明不同：迁移是复制并核验，重新定位只核验并切换。
      expect(
        find.descendant(
          of: find.byKey(_migrationSectionKey),
          matching: find.textContaining('软件把已登记的素材复制到新位置'),
        ),
        findsOneWidget,
      );

      // 目标位置只读展示；迁移区里不存在可编辑并提交的路径输入框。
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('migration-target-value')),
            )
            .data,
        '尚未选择目录',
      );
      expect(
        find.descendant(
          of: find.byKey(_migrationSectionKey),
          matching: find.byType(TextField),
        ),
        findsNothing,
      );

      // 未选目录：检查目标与开始迁移均禁用。
      expect(_buttonEnabled(tester, 'migration-preflight-button'), isFalse);
      expect(_buttonEnabled(tester, 'migration-start-button'), isFalse);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-pick-button')),
      );
      expect(gateway.pickFolderCalls, 1);
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('migration-target-value')),
            )
            .data,
        r'E:\new-library',
      );
      expect(
        find.byKey(const ValueKey<String>('migration-notice')),
        findsOneWidget,
      );

      // 仅选目录还不够，必须先预检。
      expect(_buttonEnabled(tester, 'migration-preflight-button'), isTrue);
      expect(_buttonEnabled(tester, 'migration-start-button'), isFalse);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-preflight-button')),
      );
      expect(gateway.preflightCalls, hasLength(1));
      expect(gateway.preflightCalls.single.targetRoot, r'E:\new-library');
      expect(gateway.preflightCalls.single.kind, 'migrate');
      expect(
        find.byKey(const ValueKey<String>('migration-preflight-card')),
        findsOneWidget,
      );
      expect(find.textContaining('共 12 个文件'), findsOneWidget);
      expect(_buttonEnabled(tester, 'migration-start-button'), isTrue);
    });

    testWidgets('切换迁移类型后旧预检立即作废，不能用旧计划开始', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-pick-button')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-preflight-button')),
      );
      expect(gateway.preflightCalls.single.kind, 'migrate');
      expect(_buttonEnabled(tester, 'migration-start-button'), isTrue);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-kind-relocate')),
      );
      // 预检作废：预检卡消失且开始按钮禁用。
      expect(
        find.byKey(const ValueKey<String>('migration-preflight-card')),
        findsNothing,
      );
      expect(_buttonEnabled(tester, 'migration-start-button'), isFalse);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-preflight-button')),
      );
      expect(gateway.preflightCalls, hasLength(2));
      expect(gateway.preflightCalls.last.kind, 'relocate');
      expect(_buttonEnabled(tester, 'migration-start-button'), isTrue);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-start-button')),
      );
      expect(gateway.startCalls, hasLength(1));
      expect(gateway.startCalls.single.kind, 'relocate');
      expect(gateway.startCalls.single.targetRoot, r'E:\new-library');
      // 完成后显示报告卡与阶段标签。
      expect(
        find.byKey(const ValueKey<String>('migration-report-card')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey<String>('migration-phase')))
            .data,
        '已完成',
      );
      expect(find.textContaining('总仓迁移已完成。源目录仍然完整保留。'), findsOneWidget);
      // 开始后重新读取维护状态（后端才是有权释放维护门的一方）。
      expect(gateway.maintenanceStatusCalls, greaterThanOrEqualTo(2));
    });

    testWidgets('影响预检显示任务影响；阻塞时禁用开始且绝不静默取消任务', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..taskImpact = const MigrationTaskImpact(
          runningOperations: 2,
          runningByCapability: <MigrationCapabilityCount>[
            MigrationCapabilityCount(capability: 'export', count: 2),
          ],
          pendingAiBatches: 1,
          importRunning: true,
          refillRunning: false,
          runningExports: 2,
          blocking: true,
          messages: <String>['还有 2 个操作未结束', '迁移期间暂停写入'],
        );
      await _pump(tester, gateway);

      expect(
        find.byKey(const ValueKey<String>('migration-impact-card')),
        findsOneWidget,
      );
      final Text summary = tester.widget<Text>(
        find.byKey(const ValueKey<String>('migration-impact-summary')),
      );
      expect(summary.data, contains('当前代次未结束的操作 2 个'));
      expect(summary.data, contains('待处理打标批次 1 个'));
      expect(summary.data, contains('入库进行中'));
      expect(summary.data, contains('导出 2 个'));
      expect(
        find.byKey(const ValueKey<String>('migration-impact-blocking')),
        findsOneWidget,
      );
      expect(find.textContaining('本向导不会静默取消这些任务'), findsWidgets);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-pick-button')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-preflight-button')),
      );
      expect(
        find.byKey(const ValueKey<String>('migration-preflight-card')),
        findsOneWidget,
      );
      // 预检发现阻塞：开始禁用，且没有任何取消任务的调用。
      expect(_buttonEnabled(tester, 'migration-start-button'), isFalse);
      expect(gateway.startCalls, isEmpty);
      expect(gateway.cancelCalls, isEmpty);
      expect(find.textContaining('本向导不会替你取消这些任务'), findsWidgets);
    });

    testWidgets('迁移进行中显示复制中与停止按钮，停止请求提交当前目标', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..maintenanceStatus = LibraryMaintenanceStatus(
          active: true,
          reason: '总仓迁移进行中',
          migration: _report(phase: 'copying'),
        );
      await _pump(tester, gateway);

      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey<String>('migration-phase')))
            .data,
        '复制中',
      );
      expect(
        find.byKey(const ValueKey<String>('migration-cancel-button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('migration-resume-button')),
        findsNothing,
      );
      // 迁移进行中不允许再开始一次新的迁移。
      expect(_buttonEnabled(tester, 'migration-start-button'), isFalse);
      expect(_buttonEnabled(tester, 'migration-pick-button'), isFalse);
      // 维护门锁定时仍可请求停止正在进行的迁移。
      expect(_buttonEnabled(tester, 'migration-cancel-button'), isTrue);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-cancel-button')),
      );
      expect(gateway.cancelCalls, <String>[r'E:\new-library']);
      expect(find.textContaining('已请求停止：正在复制的那一个文件会写完再停'), findsOneWidget);
      expect(gateway.maintenanceStatusCalls, greaterThanOrEqualTo(2));
    });

    testWidgets(
      'I-17 恢复不重放：switched 只调 resume_library_migration，不新建迁移，outcome_unknown 不重跑',
      (WidgetTester tester) async {
        final FakeSettingsGateway gateway = FakeSettingsGateway()
          ..maintenanceStatus = LibraryMaintenanceStatus(
            active: true,
            reason: '等待收尾对账',
            migration: _report(
              phase: 'switched',
              totalItems: 4,
              verifiedItems: 2,
              failedItems: 0,
              items: const <MigrationItem>[
                MigrationItem(
                  itemId: 'i1',
                  relativePath: 'a.jpg',
                  byteSize: 10,
                  state: 'verified',
                  errorCode: null,
                ),
                MigrationItem(
                  itemId: 'i2',
                  relativePath: 'b.jpg',
                  byteSize: 20,
                  state: 'outcome_unknown',
                  errorCode: 'INTERRUPTED',
                ),
                MigrationItem(
                  itemId: 'i3',
                  relativePath: 'c.jpg',
                  byteSize: 30,
                  state: 'pending',
                  errorCode: null,
                ),
              ],
            ),
          )
          ..reportResult = _report(
            phase: 'completed',
            totalItems: 4,
            verifiedItems: 3,
          );
        await _pump(tester, gateway);

        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey<String>('migration-phase')),
              )
              .data,
          '已切换定位，待收尾',
        );
        expect(
          find.byKey(const ValueKey<String>('migration-resume-button')),
          findsOneWidget,
        );
        // 收尾阶段禁止新建迁移/重新选目录。
        expect(_buttonEnabled(tester, 'migration-start-button'), isFalse);
        expect(_buttonEnabled(tester, 'migration-pick-button'), isFalse);

        // 结果未知的步骤单独列为“不会自动重跑”，不混入已核验，也不当作失败项。
        final Finder unknownBanner = find.byKey(
          const ValueKey<String>('migration-outcome-unknown'),
        );
        expect(unknownBanner, findsOneWidget);
        expect(
          find.descendant(
            of: unknownBanner,
            matching: find.textContaining('结果未知的步骤（不会自动重跑）'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: unknownBanner,
            matching: find.textContaining('b.jpg'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: unknownBanner,
            matching: find.textContaining('不会重新执行它们'),
          ),
          findsOneWidget,
        );
        expect(find.text('未通过核验的文件'), findsNothing);
        expect(find.textContaining('已核验 2 / 4 个文件'), findsOneWidget);

        await tapVisible(
          tester,
          find.byKey(const ValueKey<String>('migration-resume-button')),
        );

        // 核心不变量：只调用 resume，绝不调用 start；随后按 runId 刷新报告。
        expect(gateway.startCalls, isEmpty);
        expect(gateway.resumeCalls, 1);
        expect(gateway.reportCalls, <String>['run_1']);
        expect(
          find.textContaining('已收尾 1 次未完成的迁移（不会重跑结果未知的步骤）'),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Text>(
                find.byKey(const ValueKey<String>('migration-phase')),
              )
              .data,
          '已完成',
        );
        expect(
          find.byKey(const ValueKey<String>('migration-resume-button')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('migration-outcome-unknown')),
          findsNothing,
        );
        expect(gateway.maintenanceStatusCalls, greaterThanOrEqualTo(2));
      },
    );

    testWidgets('cleaning 阶段同样只允许继续收尾，取消按钮不出现', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..maintenanceStatus = LibraryMaintenanceStatus(
          active: true,
          reason: '收尾中',
          migration: _report(phase: 'cleaning'),
        );
      await _pump(tester, gateway);

      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey<String>('migration-phase')))
            .data,
        '收尾中',
      );
      expect(
        find.byKey(const ValueKey<String>('migration-resume-button')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('migration-cancel-button')),
        findsNothing,
      );
      expect(_buttonEnabled(tester, 'migration-start-button'), isFalse);
    });

    testWidgets('收尾失败如实显示错误码且不调用 start', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..maintenanceStatus = LibraryMaintenanceStatus(
          active: true,
          reason: '等待收尾',
          migration: _report(phase: 'switched'),
        )
        ..resumeError = const BridgeFailure(
          code: 'CONFLICT',
          message: '收尾对账未完成',
        );
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-resume-button')),
      );
      final Finder error = find.byKey(
        const ValueKey<String>('migration-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('操作冲突（CONFLICT）：收尾对账未完成'),
        ),
        findsOneWidget,
      );
      expect(gateway.resumeCalls, 1);
      expect(gateway.startCalls, isEmpty);
      // 失败后仍停留在可继续收尾的状态，没有被误判为已完成。
      expect(
        find.byKey(const ValueKey<String>('migration-resume-button')),
        findsOneWidget,
      );
    });

    testWidgets('失败报告显示阶段、错误码、失败项原因与下一步建议', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..maintenanceStatus = LibraryMaintenanceStatus(
          active: false,
          reason: null,
          migration: _report(
            phase: 'failed',
            totalItems: 3,
            verifiedItems: 1,
            failedItems: 1,
            errorCode: 'IO_ERROR',
            errorMessage: '目标目录不可写',
            failed: const <MigrationItem>[
              MigrationItem(
                itemId: 'bad',
                relativePath: 'broken.jpg',
                byteSize: 10,
                state: 'failed',
                errorCode: 'CHECKSUM_MISMATCH',
              ),
            ],
          ),
        );
      await _pump(tester, gateway);

      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey<String>('migration-phase')))
            .data,
        '失败',
      );
      final Finder reportError = find.byKey(
        const ValueKey<String>('migration-report-error'),
      );
      expect(reportError, findsOneWidget);
      expect(
        find.descendant(
          of: reportError,
          matching: find.textContaining('迁移未完成 · IO_ERROR'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: reportError, matching: find.text('目标目录不可写')),
        findsOneWidget,
      );
      expect(find.text('未通过核验的文件'), findsOneWidget);
      expect(
        find.textContaining('broken.jpg — 内容校验不一致（CHECKSUM_MISMATCH）'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey<String>('migration-next-step')),
            )
            .data,
        contains('总仓位置没有改变'),
      );
      expect(
        find.byKey(const ValueKey<String>('migration-resume-button')),
        findsNothing,
      );
    });
  });

  group('I-16 / I-51 迁移错误分支', () {
    testWidgets('维护门拒绝预检时显示 MAINTENANCE_ACTIVE 并重新读取维护状态', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..preflightError = const BridgeFailure(
          code: 'MAINTENANCE_ACTIVE',
          message: '总仓维护中，暂不能检查目标',
        );
      await _pump(tester, gateway);
      final int before = gateway.maintenanceStatusCalls;

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-pick-button')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-preflight-button')),
      );

      final Finder error = find.byKey(
        const ValueKey<String>('migration-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('总仓维护中（MAINTENANCE_ACTIVE）'),
        ),
        findsOneWidget,
      );
      expect(gateway.maintenanceStatusCalls, greaterThan(before));
      expect(gateway.startCalls, isEmpty);
      // 失败后没有预检结果，不能开始。
      expect(_buttonEnabled(tester, 'migration-start-button'), isFalse);
    });

    testWidgets('开始迁移失败显示参数错误码并刷新维护状态', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..startError = const BridgeFailure(
          code: 'INVALID_ARG',
          message: '目标位置不可用',
        );
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-pick-button')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-preflight-button')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-start-button')),
      );

      expect(gateway.startCalls, hasLength(1));
      final Finder error = find.byKey(
        const ValueKey<String>('migration-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('参数无效（INVALID_ARG）：目标位置不可用'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('migration-report-card')),
        findsNothing,
      );
    });

    testWidgets('目录选择取消与失败分别提示', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..pickedFolder = null;
      await _pump(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-pick-button')),
      );
      expect(find.textContaining('已取消选择目录。'), findsOneWidget);
      expect(gateway.preflightCalls, isEmpty);
      expect(_buttonEnabled(tester, 'migration-preflight-button'), isFalse);

      gateway.pickFolderError = const BridgeFailure(
        code: 'CANCELLED',
        message: '选择器被关闭',
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('migration-pick-button')),
      );
      expect(find.textContaining('已取消（CANCELLED）：选择器被关闭'), findsOneWidget);
      expect(gateway.pickFolderCalls, 2);
    });
  });
}
