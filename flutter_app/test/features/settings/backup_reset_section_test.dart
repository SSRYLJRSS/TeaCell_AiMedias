import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_button.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_models.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_widgets.dart';

import '../../helpers/fake_bridge_client.dart';
import 'settings_test_support.dart';

TeaButton _button(WidgetTester tester, String key) =>
    tester.widget<TeaButton>(find.byKey(ValueKey<String>(key)));

bool _buttonEnabled(WidgetTester tester, String key) =>
    _button(tester, key).onPressed != null;

SettingsCheckOption _check(WidgetTester tester, String key) =>
    tester.widget<SettingsCheckOption>(find.byKey(ValueKey<String>(key)));

void main() {
  late Directory tempDir;
  late File prefsFile;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('tea_settings_prefs_');
    prefsFile = File('${tempDir.path}${Platform.pathSeparator}ui_prefs.json');
    // 预置一个已存在的 ui_prefs.json，供“重置清偏好”分支验证被同步删除。
    await prefsFile.writeAsString('{}', flush: true);
  });

  tearDown(() async {
    try {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    } catch (_) {
      // Best-effort cleanup; Windows may hold the directory briefly.
    }
  });

  Future<SettingsHarness> pumpSection(
    WidgetTester tester,
    FakeSettingsGateway gateway, {
    FakeBridgeClient? bridge,
    Size size = const Size(1400, 1200),
  }) {
    final FakeBridgeClient resolved =
        bridge ?? FakeBridgeClient(dataDir: tempDir.path);
    return pumpSettingsPage(
      tester,
      gateway: gateway,
      bridge: resolved,
      capabilities: windowsCapabilities(),
      size: size,
    );
  }

  Future<void> selectResetOptions(
    WidgetTester tester,
    List<String> keys,
  ) async {
    for (final String key in keys) {
      await tapVisible(
        tester,
        find.byKey(ValueKey<String>('reset-option-$key')),
      );
    }
  }

  Future<void> runResetToFinalStage(WidgetTester tester) async {
    await tapVisible(
      tester,
      find.byKey(const ValueKey<String>('reset-run-button')),
    );
    expect(find.text('重置应用数据'), findsOneWidget);
    await tapVisible(
      tester,
      find.byKey(const ValueKey<String>('reset-confirm-1')),
    );
    expect(find.text('最终确认重置'), findsOneWidget);
  }

  Future<void> runResetFully(WidgetTester tester) async {
    await runResetToFinalStage(tester);
    await tapVisible(
      tester,
      find.byKey(const ValueKey<String>('reset-confirm-2')),
    );
  }

  /// `testWidgets` 默认运行在 FakeAsync 中，真实文件 IO 不会自己推进。
  /// 因此让真实事件循环与 fake 微任务交替前进，直到 `ui_prefs.json` 被
  /// F5 偏好契约删除（或超时），再 pump 界面渲染最终状态。
  Future<bool> confirmResetAndWaitPrefsDeleted(WidgetTester tester) async {
    // 不用 tapVisible（它会 pumpAndSettle，而真实 IO 需要 runAsync 推进）。
    await tester.tap(find.byKey(const ValueKey<String>('reset-confirm-2')));
    var deleted = false;
    for (var i = 0; i < 80; i++) {
      await tester.pump();
      final bool exists =
          await tester.runAsync<bool>(() => prefsFile.exists()) ?? true;
      if (!exists) deleted = true;
      // UiPrefsStore.delete() 在删文件之后还会清理目录里的临时文件（真实 IO），
      // 因此要等界面真正进入“成功报告 / 清理失败”终态，而不只看文件消失。
      final bool settled =
          find
              .byKey(const ValueKey<String>('reset-report'))
              .evaluate()
              .isNotEmpty ||
          find
              .byKey(const ValueKey<String>('reset-prefs-clear-error'))
              .evaluate()
              .isNotEmpty;
      if (deleted && settled) break;
      await tester.runAsync<void>(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
    }
    await tester.pumpAndSettle();
    return deleted;
  }

  Future<bool> prefsFileExists(WidgetTester tester) async {
    final bool? exists = await tester.runAsync<bool>(() => prefsFile.exists());
    return exists ?? false;
  }

  group('备份与恢复', () {
    testWidgets('备份走 saveFile 选择目标；取消不写库，确认后调用 backupDb 并提示路径', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      await pumpSection(tester, gateway);

      // 取消保存对话框。
      gateway.saveFilePath = null;
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('backup-button')),
      );
      expect(gateway.saveFileCalls, hasLength(1));
      final ({String? title, String? defaultPath, List<String>? extensions})
      call = gateway.saveFileCalls.single;
      expect(call.title, '备份数据库');
      expect(call.extensions, <String>['db']);
      expect(call.defaultPath, isNotNull);
      expect(
        call.defaultPath,
        matches(RegExp(r'^library-backup-\d{8}-\d{6}\.db$')),
      );
      expect(gateway.backupCalls, isEmpty);
      expect(find.textContaining('已取消备份。'), findsOneWidget);

      // 确认后写入所选路径。
      gateway.saveFilePath = r'D:\backups\茶馆-2026.db';
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('backup-button')),
      );
      expect(gateway.backupCalls, <String>[r'D:\backups\茶馆-2026.db']);
      expect(
        find.textContaining(r'已备份数据库到 D:\backups\茶馆-2026.db。'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('backup-action-error')),
        findsNothing,
      );
    });

    testWidgets('备份失败展示错误码且不显示成功通知', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..saveFilePath = r'D:\backups\target.db'
        ..backupError = const BridgeFailure(
          code: 'FILE_LOCKED',
          message: '目标文件被其他程序占用',
        );
      await pumpSection(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('backup-button')),
      );
      final Finder error = find.byKey(
        const ValueKey<String>('backup-action-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('文件被占用（FILE_LOCKED）：目标文件被其他程序占用'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('已备份数据库到'), findsNothing);
    });

    testWidgets('恢复备份两段确认；返回可退回第一段，取消不调用 restoreDb', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..pickedFiles = <String>[
          r'D:\backups\first.db',
          r'D:\backups\second.db',
        ];
      await pumpSection(tester, gateway);

      // 取消选择文件。
      gateway.pickedFiles = <String>[];
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('restore-pick-button')),
      );
      expect(gateway.pickFilesCalls, hasLength(1));
      expect(gateway.pickFilesCalls.single.title, '选择数据库备份');
      expect(gateway.pickFilesCalls.single.extensions, <String>['db']);
      expect(find.textContaining('已取消选择备份文件。'), findsOneWidget);
      expect(gateway.restoreCalls, isEmpty);

      // 第一段取消。
      gateway.pickedFiles = <String>[r'D:\backups\my-backup.db'];
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('restore-pick-button')),
      );
      expect(find.text('恢复数据库备份'), findsOneWidget);
      expect(find.textContaining('恢复前的目录授权与未完成计划将失效，需要重新核验总仓'), findsWidgets);
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('restore-cancel-button')),
      );
      expect(gateway.restoreCalls, isEmpty);
      expect(find.textContaining('已取消恢复备份。'), findsOneWidget);

      // 完整两段：第一段 -> 第二段 -> 返回第一段 -> 第二段 -> 确认。
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('restore-pick-button')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('restore-confirm-1')),
      );
      expect(find.text('最终确认恢复'), findsOneWidget);
      expect(find.textContaining('恢复会替换当前数据库并重启应用'), findsOneWidget);
      expect(gateway.restoreCalls, isEmpty);
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('restore-back-button')),
      );
      expect(find.text('恢复数据库备份'), findsOneWidget);
      expect(gateway.restoreCalls, isEmpty);
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('restore-confirm-1')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('restore-confirm-2')),
      );
      expect(gateway.restoreCalls, <String>[r'D:\backups\my-backup.db']);
      expect(find.textContaining('已开始恢复：应用即将重启。恢复后请重新核验总仓'), findsOneWidget);
    });

    testWidgets('恢复失败展示错误码，不显示“已开始恢复”', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..pickedFiles = <String>[r'D:\backups\bad.db']
        ..restoreError = const BridgeFailure(
          code: 'CONFLICT',
          message: '备份校验失败',
        );
      await pumpSection(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('restore-pick-button')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('restore-confirm-1')),
      );
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('restore-confirm-2')),
      );
      final Finder error = find.byKey(
        const ValueKey<String>('backup-action-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('操作冲突（CONFLICT）：备份校验失败'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('已开始恢复'), findsNothing);
      expect(gateway.restoreCalls, <String>[r'D:\backups\bad.db']);
    });
  });

  group('重置数据 · 两段确认与 ui_prefs.json 清理', () {
    testWidgets('重置范围文案在卡片与两段确认中列明 ui_prefs.json 的 5 项偏好（O-3）', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      await pumpSection(tester, gateway);

      const List<String> prefScope = <String>[
        '面板宽度',
        '超级搜索条件',
        '最近字段',
        '手工入库工作台引用',
        '悬浮助手位置',
      ];
      final Finder resetCard = find.byKey(const ValueKey<String>('reset-card'));
      expect(
        find.descendant(
          of: resetCard,
          matching: find.textContaining('5 项本地偏好'),
        ),
        findsWidgets,
      );
      for (final String item in prefScope) {
        expect(
          find.descendant(of: resetCard, matching: find.textContaining(item)),
          findsWidgets,
          reason: '重置卡片说明应列出偏好项：$item',
        );
      }

      await selectResetOptions(tester, <String>['preferences']);
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('reset-run-button')),
      );
      expect(find.text('重置应用数据'), findsOneWidget);
      expect(
        find.textContaining('同时会删除 ui_prefs.json，并清除其中全部 5 项本地偏好'),
        findsOneWidget,
      );
      for (final String item in prefScope) {
        expect(
          find.textContaining(item),
          findsWidgets,
          reason: '第一段确认应列出偏好项：$item',
        );
      }

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('reset-confirm-1')),
      );
      expect(find.text('最终确认重置'), findsOneWidget);
      expect(find.textContaining('ui_prefs.json 也会被删除（包含面板宽度'), findsOneWidget);
      for (final String item in prefScope) {
        expect(
          find.textContaining(item),
          findsWidgets,
          reason: '第二段确认应列出偏好项：$item',
        );
      }
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('reset-confirm-back')),
      );
      expect(find.text('重置应用数据'), findsOneWidget);
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('reset-confirm-cancel')),
      );
      expect(gateway.resetCalls, isEmpty);
    });

    testWidgets('未选分类时重置按钮禁用；非破坏性重置两段确认后按精确选择提交，并删除 ui_prefs.json', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      await pumpSection(tester, gateway);

      // 初始未选：按钮禁用。
      expect(_buttonEnabled(tester, 'reset-run-button'), isFalse);
      expect(find.text('请至少勾选一类数据'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('reset-destructive-warning')),
        findsNothing,
      );

      // 选素材 + 标签（标签会清偏好）：不涉及删除原始文件，无需输入短语。
      await selectResetOptions(tester, <String>['assets', 'tags']);
      expect(_buttonEnabled(tester, 'reset-run-button'), isTrue);
      expect(find.textContaining('已选 2 类数据'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('reset-destructive-warning')),
        findsNothing,
      );

      await runResetToFinalStage(tester);
      expect(
        find.byKey(const ValueKey<String>('reset-phrase-input')),
        findsNothing,
      );
      expect(_buttonEnabled(tester, 'reset-confirm-2'), isTrue);

      // 第二段可返回第一段；第一段取消不执行重置。
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('reset-confirm-back')),
      );
      expect(find.text('重置应用数据'), findsOneWidget);
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('reset-confirm-cancel')),
      );
      expect(gateway.resetCalls, isEmpty);

      await runResetToFinalStage(tester);
      final bool deleted = await confirmResetAndWaitPrefsDeleted(tester);
      expect(deleted, isTrue, reason: 'ui_prefs.json 应在重置后同步删除');
      expect(gateway.resetCalls, hasLength(1));
      final ResetSelection selection = gateway.resetCalls.single;
      expect(selection.assets, isTrue);
      expect(selection.tags, isTrue);
      expect(selection.assetFiles, isFalse);
      expect(selection.exportTasks, isFalse);
      expect(selection.aiTasks, isFalse);
      expect(selection.aiConnections, isFalse);
      expect(selection.preferences, isFalse);
      expect(selection.searchState, isFalse);
      expect(selection.caches, isFalse);
      expect(selection.logs, isFalse);

      // ui_prefs.json 经 F5 偏好契约同步删除。
      expect(await prefsFileExists(tester), isFalse);
      final Finder report = find.byKey(const ValueKey<String>('reset-report'));
      expect(report, findsOneWidget);
      expect(
        find.descendant(
          of: report,
          matching: find.textContaining('重置完成：已清除素材 2 条，设置已恢复默认'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('reset-prefs-clear-error')),
        findsNothing,
      );
      expect(gateway.maintenanceStatusCalls, greaterThanOrEqualTo(2));
    });

    testWidgets('不涉及偏好/搜索/标签的重置不会删除 ui_prefs.json', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      await pumpSection(tester, gateway);

      await selectResetOptions(tester, <String>['assets']);
      await runResetFully(tester);
      expect(gateway.resetCalls, hasLength(1));
      expect(gateway.resetCalls.single.assets, isTrue);
      expect(gateway.resetCalls.single.clearsUiPrefs, isFalse);
      // 未勾选偏好类：ui_prefs.json 原样保留。
      expect(await prefsFileExists(tester), isTrue);
      expect(
        find.byKey(const ValueKey<String>('reset-report')),
        findsOneWidget,
      );
    });

    testWidgets('勾选原始文件必须输入「删除原文件」；短语不匹配时确认按钮禁用', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      await pumpSection(tester, gateway);

      await selectResetOptions(tester, <String>['assetFiles']);
      final Finder warning = find.byKey(
        const ValueKey<String>('reset-destructive-warning'),
      );
      expect(warning, findsOneWidget);
      expect(
        find.descendant(
          of: warning,
          matching: find.textContaining('最终确认需输入「删除原文件」'),
        ),
        findsOneWidget,
      );

      await runResetToFinalStage(tester);
      expect(
        find.byKey(const ValueKey<String>('reset-phrase-input')),
        findsOneWidget,
      );
      expect(_buttonEnabled(tester, 'reset-confirm-2'), isFalse);
      expect(gateway.resetCalls, isEmpty);

      // 不匹配短语：仍然禁用，回车也不提交。
      await tester.enterText(
        find.byKey(const ValueKey<String>('reset-phrase-input')),
        '删除原文件吧',
      );
      await tester.pumpAndSettle();
      expect(_buttonEnabled(tester, 'reset-confirm-2'), isFalse);

      await tester.enterText(
        find.byKey(const ValueKey<String>('reset-phrase-input')),
        '删除原文件',
      );
      await tester.pumpAndSettle();
      expect(_buttonEnabled(tester, 'reset-confirm-2'), isTrue);

      // 再改错又立刻禁用（没有记住“曾经匹配”）。
      await tester.enterText(
        find.byKey(const ValueKey<String>('reset-phrase-input')),
        '恢复出厂设置',
      );
      await tester.pumpAndSettle();
      expect(_buttonEnabled(tester, 'reset-confirm-2'), isFalse);

      await tester.enterText(
        find.byKey(const ValueKey<String>('reset-phrase-input')),
        '删除原文件',
      );
      await tester.pumpAndSettle();
      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('reset-confirm-2')),
      );
      expect(gateway.resetCalls, hasLength(1));
      final ResetSelection selection = gateway.resetCalls.single;
      expect(selection.assetFiles, isTrue);
      expect(selection.assets, isFalse);
      expect(selection.allSelected, isFalse);
      expect(selection.requiredPhrase, '删除原文件');
    });

    testWidgets('全选需要输入「恢复出厂设置」，确认后提交全部 10 类并删除 ui_prefs.json', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      await pumpSection(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('reset-select-all')),
      );
      expect(_check(tester, 'reset-select-all').value, isTrue);
      expect(_check(tester, 'reset-option-assets').value, isTrue);
      expect(_check(tester, 'reset-option-assetFiles').value, isTrue);
      expect(_check(tester, 'reset-option-logs').value, isTrue);
      final Finder warning = find.byKey(
        const ValueKey<String>('reset-destructive-warning'),
      );
      expect(warning, findsOneWidget);
      expect(
        find.descendant(
          of: warning,
          matching: find.textContaining('最终确认需输入「恢复出厂设置」'),
        ),
        findsOneWidget,
      );

      await runResetToFinalStage(tester);
      expect(_buttonEnabled(tester, 'reset-confirm-2'), isFalse);
      await tester.enterText(
        find.byKey(const ValueKey<String>('reset-phrase-input')),
        '删除原文件',
      );
      await tester.pumpAndSettle();
      expect(_buttonEnabled(tester, 'reset-confirm-2'), isFalse);

      await tester.enterText(
        find.byKey(const ValueKey<String>('reset-phrase-input')),
        '恢复出厂设置',
      );
      await tester.pumpAndSettle();
      expect(_buttonEnabled(tester, 'reset-confirm-2'), isTrue);
      final bool deleted = await confirmResetAndWaitPrefsDeleted(tester);
      expect(deleted, isTrue, reason: '全选重置后应删除 ui_prefs.json');

      expect(gateway.resetCalls, hasLength(1));
      final ResetSelection selection = gateway.resetCalls.single;
      expect(selection.allSelected, isTrue);
      expect(
        selection.toJson().values.every((Object? value) => value == true),
        isTrue,
      );
      expect(selection.toJson().keys, hasLength(10));
      expect(await prefsFileExists(tester), isFalse);
      expect(
        find.byKey(const ValueKey<String>('reset-report')),
        findsOneWidget,
      );
    });

    testWidgets('重置失败展示错误码，不删除 ui_prefs.json，不显示完成报告', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..resetError = const BridgeFailure(
          code: 'INTERNAL',
          message: '数据库被占用，无法清理',
        );
      await pumpSection(tester, gateway);

      await selectResetOptions(tester, <String>['preferences']);
      await runResetFully(tester);
      expect(gateway.resetCalls, hasLength(1));
      final Finder error = find.byKey(
        const ValueKey<String>('backup-action-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('数据库被占用，无法清理（INTERNAL）'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey<String>('reset-report')), findsNothing);
      // 后端重置失败时不应提前清本地偏好。
      expect(await prefsFileExists(tester), isTrue);
    });

    testWidgets('reset_app_data 成功但删除 ui_prefs.json 失败时如实报错而不假成功', (
      WidgetTester tester,
    ) async {
      final FakeBridgeClient bridge = FakeBridgeClient(dataDir: tempDir.path);
      final FakeSettingsGateway gateway = FakeSettingsGateway();
      await pumpSection(tester, gateway, bridge: bridge);

      // 让 F5 偏好契约读取数据目录失败，从而无法删除 ui_prefs.json。
      bridge.getDataDirError = const BridgeFailure(
        code: 'FILE_LOCKED',
        message: 'ui_prefs.json 被其他程序占用',
      );

      await selectResetOptions(tester, <String>['preferences']);
      await runResetFully(tester);

      // 后端重置确实执行了。
      expect(gateway.resetCalls, hasLength(1));
      expect(gateway.resetCalls.single.preferences, isTrue);
      final Finder prefsError = find.byKey(
        const ValueKey<String>('reset-prefs-clear-error'),
      );
      expect(prefsError, findsOneWidget);
      expect(
        find.descendant(
          of: prefsError,
          matching: find.textContaining('本地偏好清理失败'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: prefsError,
          matching: find.textContaining(
            '文件被占用（FILE_LOCKED）：ui_prefs.json 被其他程序占用',
          ),
        ),
        findsOneWidget,
      );
      // 绝不显示假成功。
      expect(find.byKey(const ValueKey<String>('reset-report')), findsNothing);
      expect(find.textContaining('重置完成'), findsNothing);
      // 文件确实还在（未被删除）。
      expect(await prefsFileExists(tester), isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  group('备份与重置 · 维护门与打开数据目录（I-51）', () {
    testWidgets('维护中禁用备份/恢复/重置与选项，打开数据目录仍可用', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..maintenanceStatus = const LibraryMaintenanceStatus(
          active: true,
          reason: '总仓迁移中',
          migration: null,
        );
      await pumpSection(tester, gateway);

      expect(_buttonEnabled(tester, 'backup-button'), isFalse);
      expect(_buttonEnabled(tester, 'restore-pick-button'), isFalse);
      expect(_buttonEnabled(tester, 'reset-run-button'), isFalse);
      expect(_buttonEnabled(tester, 'open-data-dir-button'), isTrue);
      expect(_check(tester, 'reset-select-all').enabled, isFalse);
      expect(_check(tester, 'reset-option-assets').enabled, isFalse);
      expect(
        find.textContaining('总仓维护中：备份与恢复已暂停，避免捕获到半迁移数据库状态。'),
        findsOneWidget,
      );
      expect(find.textContaining('总仓维护中：重置数据已暂停；只读查看仍可用。'), findsOneWidget);
      expect(gateway.saveFileCalls, isEmpty);
      expect(gateway.pickFilesCalls, isEmpty);
      expect(gateway.resetCalls, isEmpty);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('open-data-dir-button')),
      );
      expect(gateway.openDataDirCalls, 1);
    });

    testWidgets('维护门在写入时拒绝：备份返回 MAINTENANCE_ACTIVE 显示错误码并刷新状态', (
      WidgetTester tester,
    ) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..saveFilePath = r'D:\backups\x.db'
        ..backupError = const BridgeFailure(
          code: 'MAINTENANCE_ACTIVE',
          message: '维护期间不能备份',
        );
      await pumpSection(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('backup-button')),
      );
      final Finder error = find.byKey(
        const ValueKey<String>('backup-action-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('总仓维护中（MAINTENANCE_ACTIVE）：维护期间不能备份'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('打开数据目录失败展示错误码', (WidgetTester tester) async {
      final FakeSettingsGateway gateway = FakeSettingsGateway()
        ..openDataDirError = const BridgeFailure(
          code: 'NOT_FOUND',
          message: '数据目录不存在',
        );
      await pumpSection(tester, gateway);

      await tapVisible(
        tester,
        find.byKey(const ValueKey<String>('open-data-dir-button')),
      );
      final Finder error = find.byKey(
        const ValueKey<String>('backup-action-error'),
      );
      expect(error, findsOneWidget);
      expect(
        find.descendant(
          of: error,
          matching: find.textContaining('未找到（NOT_FOUND）：数据目录不存在'),
        ),
        findsOneWidget,
      );
    });
  });
}
