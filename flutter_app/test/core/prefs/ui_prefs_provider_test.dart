import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/prefs/prefs.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';

import '../../helpers/fake_bridge_client.dart';

ProviderContainer _makeContainer(FakeBridgeClient fake) {
  final ProviderContainer container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [bridgeClientProvider.overrideWithValue(fake)],
  );
  // Keep the AsyncNotifier alive for the duration of each test.
  container.listen(uiPrefsProvider, (_, _) {});
  return container;
}

void main() {
  late Directory tempDir;
  late FakeBridgeClient fake;
  late File prefsFile;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('teacell_prefs_provider_');
    fake = FakeBridgeClient(dataDir: tempDir.path);
    prefsFile = File('${tempDir.path}${Platform.pathSeparator}ui_prefs.json');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('uiPrefsProvider load', () {
    test('loads defaults from a missing file via bridge.getDataDir()',
        () async {
      final ProviderContainer container = _makeContainer(fake);
      addTearDown(container.dispose);

      final UiPrefsState state = await container.read(uiPrefsProvider.future);

      expect(state.prefs, UiPrefs.defaults());
      expect(state.filePath, prefsFile.path);
      expect(state.recoveredFromCorruption, isFalse);
      expect(state.warnings, isEmpty);
      expect(fake.getDataDirCalls, greaterThanOrEqualTo(1));
      expect(prefsFile.existsSync(), isFalse);
      expect(BridgeClient.isRustLibInitialized, isFalse);
    });

    test('loads previously saved five preferences from disk', () async {
      final UiPrefs saved = UiPrefs.defaults()
          .withPanelWidths(<String, double>{'left': 260, 'right': 300})
          .withSuperSearchPlan(<String, Object?>{'planSchemaVersion': 3})
          .withSuperSearchRecentFields(<String>['width', 'height'])
          .withManualWorkbenchRef('conv-1')
          .withFloatingAssistantPos(
            const FloatingAssistantPos(x: 40, bottomGap: 20),
          );
      await UiPrefsStore(bridge: fake).save(saved);

      final ProviderContainer container = _makeContainer(fake);
      addTearDown(container.dispose);
      final UiPrefsState state = await container.read(uiPrefsProvider.future);

      expect(state.prefs, saved);
      expect(state.recoveredFromCorruption, isFalse);
    });

    test('corrupt file degrades to defaults and rewrites a valid document',
        () async {
      prefsFile.writeAsStringSync('{broken json');
      final ProviderContainer container = _makeContainer(fake);
      addTearDown(container.dispose);

      final UiPrefsState state = await container.read(uiPrefsProvider.future);

      expect(state.prefs, UiPrefs.defaults());
      expect(state.recoveredFromCorruption, isTrue);
      expect(state.warnings, contains('invalid_json'));
      final Object? rewritten = jsonDecode(prefsFile.readAsStringSync());
      expect(rewritten, isA<Map<Object?, Object?>>());
      expect(
        UiPrefs.decode(prefsFile.readAsStringSync()).prefs,
        UiPrefs.defaults(),
      );
    });

    test('partially invalid file keeps usable fields and repairs the file',
        () async {
      prefsFile.writeAsStringSync(
        jsonEncode(<String, Object?>{
          'version': 1,
          'panelWidths': <String, Object?>{'left': 250, 'bad': 'x'},
          'superSearchPlan': 42,
          'superSearchRecentFields': <Object?>['width', 7],
          'manualWorkbenchRef': 'conv-keep',
          'floatingAssistantPos': <String, Object?>{'x': 10, 'y': 20},
        }),
      );
      final ProviderContainer container = _makeContainer(fake);
      addTearDown(container.dispose);

      final UiPrefsState state = await container.read(uiPrefsProvider.future);

      expect(state.prefs.panelWidths, <String, double>{'left': 250});
      expect(state.prefs.superSearchPlan, isNull);
      expect(state.prefs.superSearchRecentFields, <String>['width']);
      expect(state.prefs.manualWorkbenchRef, 'conv-keep');
      expect(state.prefs.floatingAssistantPos, isNull);
      expect(state.recoveredFromCorruption, isTrue);
      expect(state.warnings, isNotEmpty);

      // Rewritten document keeps the usable values and drops legacy/bad ones.
      final UiPrefsLoadResult reloaded = await UiPrefsStore(bridge: fake).load();
      expect(reloaded.needsRewrite, isFalse);
      expect(reloaded.prefs, state.prefs);
    });

    test('getDataDir failure surfaces TeaAppError preserving code/cause',
        () async {
      fake.getDataDirError = const BridgeFailure(
        code: 'NOT_FOUND',
        message: '数据目录不存在',
        cause: 'bootstrap returned no dir',
      );
      final ProviderContainer container = _makeContainer(fake);
      addTearDown(container.dispose);

      await expectLater(
        container.read(uiPrefsProvider.future),
        throwsA(
          isA<TeaAppError>()
              .having((TeaAppError e) => e.code, 'code', 'NOT_FOUND')
              .having(
                (TeaAppError e) => e.cause,
                'cause',
                'bootstrap returned no dir',
              )
              .having(
                (TeaAppError e) => e.requestId,
                'requestId',
                startsWith('ui-prefs-load-'),
              )
              .having(
                (TeaAppError e) => e.durationMs,
                'durationMs',
                isNonNegative,
              ),
        ),
      );
      expect(BridgeClient.isRustLibInitialized, isFalse);
    });

    test('empty dataDir maps to INVALID_RESPONSE TeaAppError', () async {
      fake.dataDir = '';
      final ProviderContainer container = _makeContainer(fake);
      addTearDown(container.dispose);

      await expectLater(
        container.read(uiPrefsProvider.future),
        throwsA(
          isA<TeaAppError>().having(
            (TeaAppError e) => e.code,
            'code',
            TeaErrorCodes.invalidResponse,
          ),
        ),
      );
    });
  });

  group('uiPrefsProvider mutations', () {
    test('each of the five setters updates state and persists atomically',
        () async {
      final ProviderContainer container = _makeContainer(fake);
      addTearDown(container.dispose);
      await container.read(uiPrefsProvider.future);
      final UiPrefsNotifier notifier =
          container.read(uiPrefsProvider.notifier);

      await notifier.setPanelWidth('left', 272.5);
      await notifier.setPanelWidth('right', 336);
      await notifier.setSuperSearchPlan(<String, Object?>{
        'planSchemaVersion': 3,
      });
      await notifier.setSuperSearchRecentFields(<String>[
        'width',
        'height',
        'width',
        'taken_at',
        'mime_type',
      ]);
      await notifier.setManualWorkbenchRef('conversation-77');
      await notifier.setFloatingAssistantPos(
        const FloatingAssistantPos(x: 64, bottomGap: 24),
      );

      final UiPrefsState state = container.read(uiPrefsProvider).requireValue;
      expect(state.prefs.panelWidths, <String, double>{
        'left': 272.5,
        'right': 336.0,
      });
      expect(state.prefs.superSearchPlan, <String, Object?>{
        'planSchemaVersion': 3,
      });
      expect(
        state.prefs.superSearchRecentFields,
        <String>['width', 'height', 'taken_at'],
      );
      expect(state.prefs.manualWorkbenchRef, 'conversation-77');
      expect(
        state.prefs.floatingAssistantPos,
        const FloatingAssistantPos(x: 64, bottomGap: 24),
      );

      final UiPrefsLoadResult persisted =
          await UiPrefsStore(bridge: fake).load();
      expect(persisted.prefs, state.prefs);

      // A fresh provider container reads the same persisted preferences.
      final FakeBridgeClient secondFake = FakeBridgeClient(
        dataDir: tempDir.path,
      );
      final ProviderContainer second = _makeContainer(secondFake);
      addTearDown(second.dispose);
      final UiPrefsState reloaded = await second.read(uiPrefsProvider.future);
      expect(reloaded.prefs, state.prefs);
    });

    test('setPanelWidths / removePanelWidth / null-clearing setters', () async {
      final ProviderContainer container = _makeContainer(fake);
      addTearDown(container.dispose);
      await container.read(uiPrefsProvider.future);
      final UiPrefsNotifier notifier =
          container.read(uiPrefsProvider.notifier);

      await notifier.setPanelWidths(<String, double>{
        'left': 240,
        'right': 320,
        'bad': double.nan,
      });
      await notifier.removePanelWidth('right');
      var state = container.read(uiPrefsProvider).requireValue;
      expect(state.prefs.panelWidths, <String, double>{'left': 240});

      await notifier.setSuperSearchPlan(null);
      await notifier.setManualWorkbenchRef('   ');
      await notifier.setFloatingAssistantPos(null);
      state = container.read(uiPrefsProvider).requireValue;
      expect(state.prefs.superSearchPlan, isNull);
      expect(state.prefs.manualWorkbenchRef, isNull);
      expect(state.prefs.floatingAssistantPos, isNull);
    });

    test('placeFloatingAssistant clamps inside viewport and persists result',
        () async {
      final ProviderContainer container = _makeContainer(fake);
      addTearDown(container.dispose);
      await container.read(uiPrefsProvider.future);
      final UiPrefsNotifier notifier =
          container.read(uiPrefsProvider.notifier);

      final FloatingAssistantPos clamped = await notifier.placeFloatingAssistant(
        x: 9999,
        bottomGap: 9999,
        viewportWidth: 1280,
        viewportHeight: 800,
        bottomBarHeight: 56,
      );

      expect(clamped.x, 1280 - 48 - 16);
      expect(clamped.bottomGap, 800 - 56 - 48 - 16);
      final UiPrefsState state = container.read(uiPrefsProvider).requireValue;
      expect(state.prefs.floatingAssistantPos, clamped);
      final UiPrefsLoadResult persisted =
          await UiPrefsStore(bridge: fake).load();
      expect(persisted.prefs.floatingAssistantPos, clamped);

      // Non-finite seeds fall back to the safe initial position, still clamped.
      final FloatingAssistantPos fallback = await notifier
          .placeFloatingAssistant(
            x: double.nan,
            bottomGap: double.infinity,
            viewportWidth: 1280,
            viewportHeight: 800,
            bottomBarHeight: 56,
          );
      expect(
        fallback,
        FloatingAssistantPos.initial.clamped(
          viewportWidth: 1280,
          viewportHeight: 800,
          bottomBarHeight: 56,
        ),
      );
    });

    test('save failure surfaces TeaAppError PREFS_IO and keeps memory intact',
        () async {
      final ProviderContainer container = _makeContainer(fake);
      addTearDown(container.dispose);
      await container.read(uiPrefsProvider.future);
      final UiPrefsNotifier notifier =
          container.read(uiPrefsProvider.notifier);

      // Point dataDir under a regular file so directory creation/write fails.
      final File blocker = File(
        '${tempDir.path}${Platform.pathSeparator}blocker.txt',
      );
      blocker.writeAsStringSync('not a directory');
      fake.dataDir = '${blocker.path}${Platform.pathSeparator}nested';

      await expectLater(
        notifier.setPanelWidth('left', 300),
        throwsA(
          isA<TeaAppError>().having(
            (TeaAppError e) => e.code,
            'code',
            TeaErrorCodes.prefsIo,
          ),
        ),
      );
      final UiPrefsState state = container.read(uiPrefsProvider).requireValue;
      expect(state.prefs.panelWidths, isEmpty);
    });

    test('reload picks up external on-disk edits', () async {
      final ProviderContainer container = _makeContainer(fake);
      addTearDown(container.dispose);
      await container.read(uiPrefsProvider.future);
      final UiPrefsNotifier notifier =
          container.read(uiPrefsProvider.notifier);

      await notifier.setManualWorkbenchRef('first');
      await UiPrefsStore(bridge: fake).save(
        UiPrefs.defaults().withManualWorkbenchRef('external'),
      );
      await notifier.reload();

      final UiPrefsState state = container.read(uiPrefsProvider).requireValue;
      expect(state.prefs.manualWorkbenchRef, 'external');
    });
  });

  group('uiPrefsProvider clear / reset integration', () {
    test('clearPreferences deletes ui_prefs.json and resets memory to defaults',
        () async {
      final ProviderContainer container = _makeContainer(fake);
      addTearDown(container.dispose);
      await container.read(uiPrefsProvider.future);
      final UiPrefsNotifier notifier =
          container.read(uiPrefsProvider.notifier);

      await notifier.setPanelWidth('left', 280);
      await notifier.setManualWorkbenchRef('conversation-1');
      expect(prefsFile.existsSync(), isTrue);

      await notifier.clearPreferences();

      expect(prefsFile.existsSync(), isFalse);
      final UiPrefsState state = container.read(uiPrefsProvider).requireValue;
      expect(state.prefs, UiPrefs.defaults());
      expect(state.filePath, prefsFile.path);
      expect(state.recoveredFromCorruption, isFalse);
    });

    test(
      'resetPreferences calls reset_app_data(preferences), deletes the file '
      'and resets memory to defaults',
      () async {
        final ProviderContainer container = _makeContainer(fake);
        addTearDown(container.dispose);
        await container.read(uiPrefsProvider.future);
        final UiPrefsNotifier notifier =
            container.read(uiPrefsProvider.notifier);

        await notifier.setSuperSearchRecentFields(<String>['width']);
        await notifier.setFloatingAssistantPos(
          const FloatingAssistantPos(x: 32, bottomGap: 16),
        );
        expect(prefsFile.existsSync(), isTrue);

        await notifier.resetPreferences();

        expect(fake.resetAppDataCalls, hasLength(1));
        final Map<String, Object?> args = fake.resetAppDataCalls.single;
        final Map<String, Object?> selection =
            args['selection']! as Map<String, Object?>;
        expect(selection, <String, Object?>{'preferences': true});
        expect(prefsFile.existsSync(), isFalse);
        final UiPrefsState state = container.read(uiPrefsProvider).requireValue;
        expect(state.prefs, UiPrefs.defaults());
      },
    );

    test(
      'resetPreferences propagates bridge failure as TeaAppError and keeps '
      'the existing file and state',
      () async {
        final ProviderContainer container = _makeContainer(fake);
        addTearDown(container.dispose);
        await container.read(uiPrefsProvider.future);
        final UiPrefsNotifier notifier =
            container.read(uiPrefsProvider.notifier);
        await notifier.setManualWorkbenchRef('keep-me');
        fake.resetAppDataError = const BridgeFailure(
          code: 'MAINTENANCE_ACTIVE',
          message: '维护中',
          cause: 'reset blocked',
        );

        await expectLater(
          notifier.resetPreferences(),
          throwsA(
            isA<TeaAppError>()
                .having(
                  (TeaAppError e) => e.code,
                  'code',
                  TeaErrorCodes.maintenanceActive,
                )
                .having((TeaAppError e) => e.cause, 'cause', 'reset blocked')
                .having(
                  (TeaAppError e) => e.requestId,
                  'requestId',
                  startsWith('ui-prefs-reset-'),
                ),
          ),
        );

        expect(prefsFile.existsSync(), isTrue);
        expect(
          container.read(uiPrefsProvider).requireValue.prefs.manualWorkbenchRef,
          'keep-me',
        );
      },
    );
  });
}
