import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/prefs/prefs.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

import '../../helpers/fake_bridge_client.dart';

void main() {
  late Directory tempDir;
  late FakeBridgeClient fake;
  late UiPrefsStore store;
  late File prefsFile;

  UiPrefs samplePrefs() {
    return UiPrefs.defaults()
        .withPanelWidths(<String, double>{'left': 248, 'right': 320.5})
        .withSuperSearchPlan(<String, Object?>{
          'planSchemaVersion': 3,
          'filter': <String, Object?>{'op': 'leaf'},
        })
        .withSuperSearchRecentFields(<String>['height', 'width', 'taken_at'])
        .withManualWorkbenchRef('conversation-9')
        .withFloatingAssistantPos(
          const FloatingAssistantPos(x: 32, bottomGap: 16),
        );
  }

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('teacell_prefs_store_');
    fake = FakeBridgeClient(dataDir: tempDir.path);
    store = UiPrefsStore(bridge: fake);
    prefsFile = File('${tempDir.path}${Platform.pathSeparator}ui_prefs.json');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  List<String> tmpFilesIn(Directory dir) {
    return dir
        .listSync(followLinks: false)
        .whereType<File>()
        .map((File f) => f.uri.pathSegments.last)
        .where((String name) => name.startsWith('${UiPrefs.fileName}.tmp-'))
        .toList();
  }

  group('UiPrefsStore file resolution', () {
    test('resolves ui_prefs.json under bridge.getDataDir(), never path_provider',
        () async {
      final File file = await store.resolveFile();
      expect(file.path, prefsFile.path);
      expect(fake.getDataDirCalls, 1);
      expect(fake.calls.single.method, 'getDataDir');
    });

    test('throws BridgeFailure INVALID_RESPONSE when dataDir is empty',
        () async {
      store = UiPrefsStore(bridge: FakeBridgeClient(dataDir: '   '));
      await expectLater(
        store.load(),
        throwsA(
          isA<BridgeFailure>().having(
            (BridgeFailure e) => e.code,
            'code',
            TeaErrorCodes.invalidResponse,
          ),
        ),
      );
    });

    test('propagates getDataDir failure without touching disk', () async {
      final FakeBridgeClient failing = FakeBridgeClient(dataDir: tempDir.path)
        ..getDataDirError = const BridgeFailure(
          code: 'INTERNAL',
          message: 'data dir unavailable',
          cause: 'bootstrap missing',
        );
      store = UiPrefsStore(bridge: failing);
      await expectLater(
        store.load(),
        throwsA(
          isA<BridgeFailure>()
              .having((BridgeFailure e) => e.code, 'code', 'INTERNAL')
              .having((BridgeFailure e) => e.cause, 'cause', 'bootstrap missing'),
        ),
      );
    });
  });

  group('UiPrefsStore load defaults and round-trip', () {
    test('missing file returns defaults without creating the file', () async {
      final UiPrefsLoadResult result = await store.load();
      expect(result.prefs, UiPrefs.defaults());
      expect(result.existed, isFalse);
      expect(result.corrupted, isFalse);
      expect(result.needsRewrite, isFalse);
      expect(result.warnings, isEmpty);
      expect(result.filePath, prefsFile.path);
      expect(prefsFile.existsSync(), isFalse);
    });

    test('save then load preserves all five preferences', () async {
      final UiPrefs original = samplePrefs();
      await store.save(original);

      expect(prefsFile.existsSync(), isTrue);
      final Map<String, Object?> written =
          Map<String, Object?>.from(
            jsonDecode(prefsFile.readAsStringSync()) as Map<Object?, Object?>,
          );
      expect(written['version'], UiPrefs.schemaVersion);
      expect(
        written.keys,
        containsAll(<String>[
          UiPrefs.keyPanelWidths,
          UiPrefs.keySuperSearchPlan,
          UiPrefs.keySuperSearchRecentFields,
          UiPrefs.keyManualWorkbenchRef,
          UiPrefs.keyFloatingAssistantPos,
        ]),
      );
      expect(tmpFilesIn(tempDir), isEmpty);

      final UiPrefsLoadResult loaded = await store.load();
      expect(loaded.existed, isTrue);
      expect(loaded.corrupted, isFalse);
      expect(loaded.needsRewrite, isFalse);
      expect(loaded.prefs, original);
      expect(loaded.prefs.panelWidths, <String, double>{
        'left': 248.0,
        'right': 320.5,
      });
      expect(loaded.prefs.manualWorkbenchRef, 'conversation-9');
      expect(
        loaded.prefs.floatingAssistantPos,
        const FloatingAssistantPos(x: 32, bottomGap: 16),
      );
    });

    test('decimal separator / non-empty dataDir is resolved portably', () async {
      final String dirWithSep = '${tempDir.path}${Platform.pathSeparator}';
      store = UiPrefsStore(bridge: FakeBridgeClient(dataDir: dirWithSep));
      final UiPrefsLoadResult result = await store.load();
      expect(result.filePath, prefsFile.path);
      expect(result.prefs, UiPrefs.defaults());
    });
  });

  group('UiPrefsStore corruption tolerance', () {
    test('invalid JSON degrades to defaults and flags corrupted', () async {
      prefsFile.writeAsStringSync('{not valid json');
      final UiPrefsLoadResult result = await store.load();
      expect(result.prefs, UiPrefs.defaults());
      expect(result.existed, isTrue);
      expect(result.corrupted, isTrue);
      expect(result.needsRewrite, isTrue);
      expect(result.warnings, contains('invalid_json'));
    });

    test('bad field types drop only broken fields and keep usable ones',
        () async {
      prefsFile.writeAsStringSync(
        jsonEncode(<String, Object?>{
          'version': 1,
          'panelWidths': 'wide',
          'superSearchPlan': <String, Object?>{'planSchemaVersion': 3},
          'superSearchRecentFields': <Object?>['width', 9],
          'manualWorkbenchRef': 'conversation-keep',
          'floatingAssistantPos': <String, Object?>{'x': 12, 'y': 400},
        }),
      );
      final UiPrefsLoadResult result = await store.load();
      expect(result.prefs.panelWidths, isEmpty);
      expect(result.prefs.superSearchPlan, <String, Object?>{'planSchemaVersion': 3});
      expect(result.prefs.superSearchRecentFields, <String>['width']);
      expect(result.prefs.manualWorkbenchRef, 'conversation-keep');
      expect(result.prefs.floatingAssistantPos, isNull);
      expect(result.corrupted, isFalse);
      expect(result.needsRewrite, isTrue);
      expect(result.legacyV1Cleaned, isTrue);
      expect(
        result.warnings,
        containsAll(<String>[
          'panelWidths.invalid_type',
          'superSearchRecentFields.invalid_entry',
          'floatingAssistantPos.legacy_v1',
        ]),
      );
    });

    test('a directory at ui_prefs.json path is treated as missing safely',
        () async {
      Directory(prefsFile.path).createSync(recursive: true);
      final UiPrefsLoadResult result = await store.load();
      expect(result.prefs, UiPrefs.defaults());
      expect(result.existed, isFalse);
      expect(result.corrupted, isFalse);
      expect(result.warnings, isEmpty);
    });
  });

  group('UiPrefsStore atomic write', () {
    test('writes temp sibling first and renames over the target', () async {
      await store.save(samplePrefs().withManualWorkbenchRef('old'));
      final String before = prefsFile.readAsStringSync();

      final List<String> sources = <String>[];
      String? pathWhileInsideRename;
      String? contentWhileInsideRename;
      final UiPrefsStore inspectingStore = UiPrefsStore(
        bridge: fake,
        renameFile: (File from, File to) async {
          sources.add(from.path);
          expect(to.path, prefsFile.path);
          expect(FileSystemEntity.isFileSync(from.path), isTrue);
          pathWhileInsideRename = from.path;
          // The target still holds the previous document while the temp file
          // exists; the swap happens in one rename.
          contentWhileInsideRename = prefsFile.readAsStringSync();
          await from.rename(to.path);
        },
      );

      final UiPrefs updated = samplePrefs().withManualWorkbenchRef('new');
      await inspectingStore.save(updated);

      expect(sources, hasLength(1));
      expect(sources.single, startsWith('${prefsFile.path}.tmp-'));
      expect(
        File(sources.single).parent.path,
        prefsFile.parent.path,
      );
      expect(pathWhileInsideRename, isNot(prefsFile.path));
      expect(contentWhileInsideRename, before);
      expect(
        jsonDecode(prefsFile.readAsStringSync())['manualWorkbenchRef'],
        'new',
      );
      expect(tmpFilesIn(tempDir), isEmpty);
    });

    test('rename failure keeps previous file intact and cleans the temp file',
        () async {
      await store.save(samplePrefs().withManualWorkbenchRef('stable'));
      final String before = prefsFile.readAsStringSync();

      final UiPrefsStore failing = UiPrefsStore(
        bridge: fake,
        renameFile: (File from, File to) async {
          throw const FileSystemException('rename failed', 'ui_prefs.json');
        },
      );

      await expectLater(
        failing.save(samplePrefs().withManualWorkbenchRef('lost')),
        throwsA(isA<FileSystemException>()),
      );

      expect(prefsFile.readAsStringSync(), before);
      expect(tmpFilesIn(tempDir), isEmpty);
    });

    test('overwriting an existing file replaces it cleanly', () async {
      await store.save(samplePrefs().withManualWorkbenchRef('first'));
      await store.save(samplePrefs().withManualWorkbenchRef('second'));
      await store.save(samplePrefs().withManualWorkbenchRef('third'));

      final UiPrefsLoadResult loaded = await store.load();
      expect(loaded.prefs.manualWorkbenchRef, 'third');
      expect(tmpFilesIn(tempDir), isEmpty);
    });
  });

  group('UiPrefsStore delete', () {
    test('delete removes ui_prefs.json and reports missing file as success',
        () async {
      await store.save(samplePrefs());
      expect(prefsFile.existsSync(), isTrue);

      await store.delete();
      expect(prefsFile.existsSync(), isFalse);

      // Deleting again is idempotent.
      await store.delete();
      expect(prefsFile.existsSync(), isFalse);
    });

    test('delete cleans leftover temp files but keeps unrelated files',
        () async {
      await store.save(samplePrefs());
      final File leftover = File('${prefsFile.path}.tmp-stale');
      leftover.writeAsStringSync('partial');
      final File unrelated = File(
        '${tempDir.path}${Platform.pathSeparator}other.json',
      );
      unrelated.writeAsStringSync('keep');

      await store.delete();
      expect(prefsFile.existsSync(), isFalse);
      expect(leftover.existsSync(), isFalse);
      expect(unrelated.existsSync(), isTrue);
    });

    test('delete propagates non-NotFound file system failures', () async {
      Directory(prefsFile.path).createSync(recursive: true);
      await expectLater(
        store.delete(),
        throwsA(isA<FileSystemException>()),
      );
    });
  });
}
