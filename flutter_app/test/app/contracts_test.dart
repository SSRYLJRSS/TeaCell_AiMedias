import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';

void main() {
  group('PlatformCapabilities 消费契约', () {
    test('占位约定按目标平台给出与后端一致的能力', () {
      final windows = PlatformCapabilities.placeholder(
        platform: TargetPlatform.windows,
      );
      expect(windows.schemaVersion, 1);
      expect(windows.os, PlatformOs.windows);
      expect(windows.managedOllama, isTrue);
      expect(windows.agentHost, isTrue);
      expect(windows.primaryModifier, PrimaryModifier.ctrl);
      expect(windows.preferredVideoProxy, VideoProxyVariant.h264Mp4);
      expect(windows.nativeWindowControls, isFalse);
      expect(windows.libraryTransferVersion, isNull);
      expect(windows.superSearchShortcutLabel, 'Ctrl+Shift+F');

      final macos = PlatformCapabilities.placeholder(
        platform: TargetPlatform.macOS,
      );
      expect(macos.os, PlatformOs.macos);
      expect(macos.managedOllama, isFalse);
      expect(macos.agentHost, isFalse);
      expect(macos.primaryModifier, PrimaryModifier.meta);
      expect(macos.preferredVideoProxy, VideoProxyVariant.h264Mp4);
      expect(macos.superSearchShortcutLabel, '⌘+Shift+F');

      final linux = PlatformCapabilities.placeholder(
        platform: TargetPlatform.linux,
      );
      expect(linux.os, PlatformOs.linux);
      expect(linux.managedOllama, isFalse);
      expect(linux.agentHost, isFalse);
      expect(linux.primaryModifier, PrimaryModifier.ctrl);
      expect(linux.preferredVideoProxy, VideoProxyVariant.vp8Webm);
      expect(linux.videoProxyLabel, 'VP8 / WebM');
    });

    test('fromBridgeJson 解析 F2 camelCase DTO，缺失字段按 false', () {
      final parsed = PlatformCapabilities.fromBridgeJson(<String, dynamic>{
        'schemaVersion': 1,
        'os': 'macos',
        'arch': 'aarch64',
        'managedOllama': false,
        'preferredVideoProxy': 'h264_mp4',
        'nativeWindowControls': false,
        'primaryModifier': 'meta',
        'libraryTransferVersion': null,
        'agentHost': false,
      });
      expect(parsed.os, PlatformOs.macos);
      expect(parsed.arch, PlatformArch.aarch64);
      expect(parsed.primaryModifier, PrimaryModifier.meta);
      expect(parsed.managedOllama, isFalse);
      expect(parsed.agentHost, isFalse);
      expect(parsed.libraryTransferVersion, isNull);
      expect(parsed.primaryModifierLabel, '⌘');

      final sparse = PlatformCapabilities.fromBridgeJson(<String, dynamic>{
        'os': 'linux',
        'arch': 'x86_64',
        'preferredVideoProxy': 'vp8_webm',
        'primaryModifier': 'ctrl',
      });
      expect(sparse.os, PlatformOs.linux);
      expect(sparse.managedOllama, isFalse);
      expect(sparse.agentHost, isFalse);
      expect(sparse.preferredVideoProxy, VideoProxyVariant.vp8Webm);
      expect(sparse.superSearchShortcutLabel, 'Ctrl+Shift+F');

      final windows = PlatformCapabilities.fromBridgeJson(<String, dynamic>{
        'schemaVersion': 1,
        'os': 'windows',
        'arch': 'x86_64',
        'managedOllama': true,
        'preferredVideoProxy': 'h264_mp4',
        'nativeWindowControls': true,
        'primaryModifier': 'ctrl',
        'libraryTransferVersion': 1,
        'agentHost': true,
      });
      expect(windows.managedOllama, isTrue);
      expect(windows.agentHost, isTrue);
      expect(windows.libraryTransferVersion, 1);
      expect(windows.osLabel, 'Windows');
    });

    test('值相等便于状态层比较', () {
      final first = PlatformCapabilities.fromBridgeJson(<String, dynamic>{
        'schemaVersion': 1,
        'os': 'windows',
        'arch': 'x86_64',
        'managedOllama': true,
        'preferredVideoProxy': 'h264_mp4',
        'nativeWindowControls': false,
        'primaryModifier': 'ctrl',
        'agentHost': true,
      });
      final second = PlatformCapabilities.placeholder(
        platform: TargetPlatform.windows,
        arch: PlatformArch.x86_64,
      );
      expect(first, second);
      expect(first.hashCode, second.hashCode);
      expect(
        first ==
            PlatformCapabilities.placeholder(
              platform: TargetPlatform.windows,
              managedOllama: false,
              arch: PlatformArch.x86_64,
            ),
        isFalse,
      );
    });
  });

  group('SelectionContract 替身', () {
    test('单击/加选、范围选、全选/反选与清空语义与现行 store 一致', () async {
      final selection = FakeSelectionContract();
      final events = <SelectionSnapshot>[];
      final subscription = selection.changes.listen(events.add);
      addTearDown(() async {
        await subscription.cancel();
        await selection.dispose();
      });

      selection.toggle(10, 0, additive: false);
      expect(selection.snapshot.selected, <int>{10});
      expect(selection.snapshot.anchorIndex, 0);

      selection.toggle(20, 1, additive: true);
      expect(selection.snapshot.selected, <int>{10, 20});
      expect(selection.snapshot.anchorIndex, 1);

      selection.toggle(10, 0, additive: true);
      expect(selection.snapshot.selected, <int>{20});

      // Shift 范围选：锚点 0 → 索引 2，闭区间 [1, 2]，全选该范围。
      selection.toggle(10, 0, additive: false);
      selection.rangeTo(2, <int>[10, 20, 30]);
      expect(selection.snapshot.selected, <int>{10, 20, 30});
      expect(selection.snapshot.anchorIndex, 2);

      // 范围内全已选 → 取消整个范围。
      selection.rangeTo(0, <int>[10, 20, 30]);
      expect(selection.snapshot.selected, <int>{});
      expect(selection.snapshot.anchorIndex, 0);

      selection.setAll(
        <int>[1, 2, 3],
        meta: const SelectionMeta(truncated: true, total: 100000),
      );
      expect(selection.snapshot.selected, <int>{1, 2, 3});
      expect(selection.snapshot.anchorIndex, 2);
      expect(selection.snapshot.truncated, isTrue);
      expect(selection.snapshot.selectionTotal, 100000);

      selection.invert(<int>[2, 3, 4]);
      expect(selection.snapshot.selected, <int>{4});
      expect(selection.snapshot.truncated, isTrue, reason: '未传 meta 时保持粘性');
      expect(selection.snapshot.selectionTotal, 3);

      selection.clear();
      expect(selection.snapshot.selected, isEmpty);
      expect(selection.snapshot.anchorIndex, isNull);
      expect(selection.snapshot.truncated, isFalse);
      expect(selection.snapshot.selectionTotal, 0);
      expect(selection.snapshot, SelectionSnapshot.empty);
      expect(events, isNotEmpty);
      expect(events.last, selection.snapshot);
    });
  });

  group('ViewerLauncher 替身', () {
    test('open 记录上下文并广播开关，close 复位', () async {
      final viewer = FakeViewerLauncher();
      final openEvents = <bool>[];
      final subscription = viewer.openChanges.listen(openEvents.add);
      addTearDown(() async {
        await subscription.cancel();
        await viewer.dispose();
      });

      expect(viewer.isOpen, isFalse);
      await viewer.open(
        assetId: 7,
        orderedAssetIds: <int>[5, 7, 9],
        startIndex: 1,
      );
      expect(viewer.isOpen, isTrue);
      expect(viewer.openCalls.single.assetId, 7);
      expect(viewer.openCalls.single.orderedAssetIds, <int>[5, 7, 9]);
      expect(viewer.openCalls.single.startIndex, 1);
      expect(openEvents, <bool>[true]);

      await viewer.close();
      expect(viewer.isOpen, isFalse);
      expect(viewer.closeCalls, 1);
      expect(openEvents, <bool>[true, false]);
    });
  });

  group('ImportWorkbenchContract 替身', () {
    test('预检只返回计划，选项/提交/取消调用可记录', () async {
      final workbench = FakeImportWorkbenchContract();
      final snapshots = <ImportWorkbenchSnapshot>[];
      final subscription = workbench.changes.listen(snapshots.add);
      addTearDown(() async {
        await subscription.cancel();
        await workbench.dispose();
      });

      await workbench.initialize();
      await workbench.switchConversation('conversation-a');
      expect(workbench.snapshot.conversationRef, 'conversation-a');
      expect(snapshots.single.conversationRef, 'conversation-a');

      await workbench.updateOptions(
        collection: '素材总仓',
        renamePattern: '{原名}',
      );
      expect(workbench.lastCollection, '素材总仓');
      expect(workbench.lastRenamePattern, '{原名}');

      final outcome = await workbench.prepareFiles(
        <String>['D:/photos/a.jpg'],
        taskId: 'task-1',
      );
      expect(outcome.succeeded, isTrue);
      expect(outcome.planRef, 'plan-1');
      expect(outcome.taskId, 'task-1');
      expect(workbench.preparedFiles.single, <String>['D:/photos/a.jpg']);
      expect(workbench.snapshot.phase, ImportWorkbenchPhase.idle,
          reason: '预检不自动入库');

      final operation = await workbench.submitPlan('plan-1');
      expect(operation, 'operation-1');
      expect(workbench.submittedPlans, <String>['plan-1']);

      await workbench.cancelPreparation();
      await workbench.cancelOperation('operation-1');
      expect(workbench.cancelledOperations, <String>['operation-1']);
      expect(
        workbench.calls,
        containsAll(<String>[
          'initialize',
          'switchConversation',
          'updateOptions',
          'prepareFiles',
          'submitPlan',
          'cancelPreparation',
          'cancelOperation',
        ]),
      );
    });

    test('可配置失败结果，不假装成功', () async {
      final workbench = FakeImportWorkbenchContract()
        ..onPrepareFiles = (_) => const ImportPrepareOutcome(
              errorMessage: '目录不可读',
            );
      addTearDown(workbench.dispose);
      final outcome = await workbench.prepareFiles(<String>['bad-path']);
      expect(outcome.succeeded, isFalse);
      expect(outcome.planRef, isNull);
      expect(outcome.errorMessage, '目录不可读');
    });
  });

  group('AiTaggingContract 替身', () {
    test('审批与启动分离，审核动作分别记录', () async {
      const plan = AiTaggingPlan(
        planRef: 'plan-1',
        operationId: 'op-1',
        batchId: 9,
        total: 20,
        summary: '前 20 张打标',
        requiresApproval: true,
      );
      final tagging = FakeAiTaggingContract(plan: plan);
      final snapshots = <AiTaggingSnapshot>[];
      final subscription = tagging.changes.listen(snapshots.add);
      addTearDown(() async {
        await subscription.cancel();
        await tagging.dispose();
      });

      await tagging.initialize();
      final prepared = await tagging.prepare(limit: 20);
      expect(prepared, same(plan));
      expect(tagging.lastLimit, 20);
      expect(tagging.lastMode, AiTaggingMode.cloud);
      expect(tagging.calls, <String>['initialize', 'prepare']);

      await tagging.approve('plan-1');
      expect(tagging.startedPlans, isEmpty, reason: '审批不自动启动');
      await tagging.start('plan-1');
      expect(tagging.approvedPlans, <String>['plan-1']);
      expect(tagging.startedPlans, <String>['plan-1']);
      expect(
        tagging.calls,
        <String>['initialize', 'prepare', 'approve', 'start'],
      );

      await tagging.confirmSuggestion(3);
      await tagging.rejectSuggestion(4);
      await tagging.cancel();
      expect(tagging.confirmedSuggestions, <int>[3]);
      expect(tagging.rejectedSuggestions, <int>[4]);
      expect(tagging.calls.last, 'cancel');

      tagging.setSnapshot(
        const AiTaggingSnapshot(
          phase: AiTaggingPhase.running,
          processed: 2,
          total: 20,
          currentAssetId: 77,
          batchId: 9,
        ),
      );
      expect(snapshots.single.processed, 2);
      expect(snapshots.single.total, 20);
      expect(snapshots.single.batchId, 9);
    });
  });

  group('TeaThemeExtension 主题 Token', () {
    test('浅色/深色按附录 D 取值，舞台与星标/遮罩不随主题翻转', () {
      const light = TeaThemeExtension.light;
      const dark = TeaThemeExtension.dark;
      expect(light.bg, const Color(0xFFFAFAF8));
      expect(light.surface, const Color(0xFFF4F3EF));
      expect(light.surfaceRaised, const Color(0xFFFFFFFF));
      expect(light.surfaceHover, const Color(0xFFECEBE5));
      expect(light.border, const Color(0xFFE5E3DC));
      expect(light.borderStrong, const Color(0xFFD3D0C7));
      expect(light.hairline, const Color.fromRGBO(0, 0, 0, 0.06));
      expect(light.text, const Color(0xFF262521));
      expect(light.textSecondary, const Color(0xFF6F6C64));
      expect(light.textTertiary, const Color(0xFF9A968D));
      expect(light.accent, const Color(0xFF2E2C27));
      expect(light.accentHover, const Color(0xFF000000));
      expect(light.onAccent, const Color(0xFFFFFFFF));
      expect(light.status, const Color(0xFFA06A30));
      expect(light.statusSoft, const Color(0xFFF3EBDD));
      expect(light.success, const Color(0xFF4F6B52));
      expect(light.danger, const Color(0xFFBF4F4C));
      expect(light.overlay, const Color.fromRGBO(20, 20, 22, 0.82));
      expect(light.rating, const Color(0xFFF5C542));
      expect(light.radiusControl, 8.0);
      expect(light.radiusCard, 10.0);

      expect(dark.bg, const Color(0xFF191919));
      expect(dark.surface, const Color(0xFF202020));
      expect(dark.surfaceRaised, const Color(0xFF232323));
      expect(dark.surfaceHover, const Color(0xFF2A2A2A));
      expect(dark.border, const Color(0xFF2F2F2F));
      expect(dark.borderStrong, const Color(0xFF404040));
      expect(dark.hairline, const Color.fromRGBO(255, 255, 255, 0.07));
      expect(dark.text, const Color(0xFFD6D5D2));
      expect(dark.textSecondary, const Color(0xFFA5A39D));
      expect(dark.textTertiary, const Color(0xFF85847E));
      expect(dark.accent, const Color(0xFFE6E5E2));
      expect(dark.accentHover, const Color(0xFFFFFFFF));
      expect(dark.onAccent, const Color(0xFF1A1A1A));
      expect(dark.status, const Color(0xFFCC9D62));
      expect(dark.statusSoft, const Color(0xFF332B21));
      expect(dark.success, const Color(0xFF93A590));
      expect(dark.danger, const Color(0xFFE06462));
      expect(dark.radiusControl, 8.0);
      expect(dark.radiusCard, 10.0);

      for (final tokens in <TeaThemeExtension>[light, dark]) {
        expect(tokens.stageImage, const Color(0xFFFFFFFF));
        expect(tokens.stageVideo, const Color(0xFF000000));
        expect(tokens.overlay, const Color.fromRGBO(20, 20, 22, 0.82));
        expect(tokens.rating, const Color(0xFFF5C542));
      }
    });

    test('中文字体按平台回退', () {
      expect(TeaTheme.fontFamilyFor(TargetPlatform.windows), 'Microsoft YaHei UI');
      expect(TeaTheme.fontFamilyFor(TargetPlatform.macOS), 'PingFang SC');
      expect(TeaTheme.fontFamilyFor(TargetPlatform.linux), 'Noto Sans CJK SC');
      expect(
        TeaTheme.fontFamilyFallbackFor(TargetPlatform.windows),
        <String>['PingFang SC', 'Noto Sans CJK SC'],
      );
      expect(
        TeaTheme.fontFamilyFallbackFor(TargetPlatform.macOS),
        <String>['Microsoft YaHei UI', 'Noto Sans CJK SC'],
      );
      expect(
        TeaTheme.fontFamilyFallbackFor(TargetPlatform.linux),
        <String>['Microsoft YaHei UI', 'PingFang SC'],
      );
    });

    test('ThemeData 挂载扩展，copyWith / lerp 正常', () {
      final lightTheme = TeaTheme.light(platform: TargetPlatform.windows);
      final darkTheme = TeaTheme.dark(platform: TargetPlatform.macOS);
      expect(
        lightTheme.extension<TeaThemeExtension>(),
        same(TeaThemeExtension.light),
      );
      expect(
        darkTheme.extension<TeaThemeExtension>(),
        same(TeaThemeExtension.dark),
      );
      expect(
        lightTheme.textTheme.bodyMedium?.fontFamily,
        'Microsoft YaHei UI',
      );
      expect(darkTheme.textTheme.bodyMedium?.fontFamily, 'PingFang SC');
      expect(lightTheme.scaffoldBackgroundColor, TeaThemeExtension.light.bg);

      final copied = TeaThemeExtension.light.copyWith(
        bg: const Color(0xFF111111),
        radiusCard: 12,
      );
      expect(copied.bg, const Color(0xFF111111));
      expect(copied.radiusCard, 12);
      expect(copied.surface, TeaThemeExtension.light.surface);

      final mid = TeaThemeExtension.light.lerp(TeaThemeExtension.dark, 0.5);
      expect(mid.radiusControl, 8.0);
      expect(mid.stageImage, const Color(0xFFFFFFFF));
      expect(mid.bg, isNot(TeaThemeExtension.light.bg));
      expect(mid.bg, isNot(TeaThemeExtension.dark.bg));
      expect(TeaThemeExtension.light.lerp(TeaThemeExtension.dark, 1).bg,
          TeaThemeExtension.dark.bg);
      expect(TeaThemeExtension.light.lerp(null, 0.5), TeaThemeExtension.light);
    });
  });
}
