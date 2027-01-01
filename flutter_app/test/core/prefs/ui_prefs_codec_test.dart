import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/prefs/prefs.dart';

void main() {
  group('UiPrefs defaults', () {
    test('all five preferences default to empty/null', () {
      final UiPrefs prefs = UiPrefs.defaults();
      expect(prefs.panelWidths, isEmpty);
      expect(prefs.superSearchPlan, isNull);
      expect(prefs.superSearchRecentFields, isEmpty);
      expect(prefs.manualWorkbenchRef, isNull);
      expect(prefs.floatingAssistantPos, isNull);

      final UiPrefsDecodeResult decoded = UiPrefs.decode(null);
      expect(decoded.prefs, UiPrefs.defaults());
      expect(decoded.warnings, isEmpty);
      expect(decoded.corrupted, isFalse);
      expect(decoded.needsRewrite, isFalse);
      expect(UiPrefs.decode('').prefs, UiPrefs.defaults());
    });

    test('toJson stores schema version and the five named keys', () {
      final UiPrefs prefs = UiPrefs.defaults();
      final Map<String, Object?> json = prefs.toJson();
      expect(json['version'], UiPrefs.schemaVersion);
      expect(json.keys, containsAll(<String>[
        'version',
        'panelWidths',
        'superSearchPlan',
        'superSearchRecentFields',
        'manualWorkbenchRef',
        'floatingAssistantPos',
      ]));
    });
  });

  group('UiPrefs round-trip', () {
    test('encode -> decode preserves all five preferences', () {
      final UiPrefs original = UiPrefs.defaults()
          .withPanelWidth('left', 280.5)
          .withPanelWidth('right', 340)
          .withSuperSearchPlan(<String, Object?>{
            'planSchemaVersion': 3,
            'filter': <String, Object?>{
              'op': 'leaf',
              'cond': <String, Object?>{'type': 'metadata'},
            },
            'should': <Object?>[
              <String, Object?>{'op': 'leaf'},
            ],
          })
          .withSuperSearchRecentFields(<String>['height', 'width', 'taken_at'])
          .withManualWorkbenchRef('conversation-42')
          .withFloatingAssistantPos(
            const FloatingAssistantPos(x: 16, bottomGap: 12.5),
          );

      final String encoded = jsonEncode(original.toJson());
      final UiPrefsDecodeResult decoded = UiPrefs.decode(encoded);

      expect(decoded.corrupted, isFalse);
      expect(decoded.needsRewrite, isFalse);
      expect(decoded.warnings, isEmpty);
      expect(decoded.prefs, original);
      expect(decoded.prefs.panelWidths, <String, double>{
        'left': 280.5,
        'right': 340.0,
      });
      expect(
        (decoded.prefs.superSearchPlan!['filter'] as Map<String, Object?>)['op'],
        'leaf',
      );
      expect(
        decoded.prefs.superSearchRecentFields,
        <String>['height', 'width', 'taken_at'],
      );
      expect(decoded.prefs.manualWorkbenchRef, 'conversation-42');
      expect(
        decoded.prefs.floatingAssistantPos,
        const FloatingAssistantPos(x: 16, bottomGap: 12.5),
      );
    });
  });

  group('UiPrefs corrupt / invalid degrade', () {
    test('invalid JSON falls back to defaults without throwing', () {
      final UiPrefsDecodeResult decoded = UiPrefs.decode('{not valid json');
      expect(decoded.prefs, UiPrefs.defaults());
      expect(decoded.corrupted, isTrue);
      expect(decoded.needsRewrite, isTrue);
      expect(decoded.warnings, contains('invalid_json'));
    });

    test('non-object root falls back to defaults', () {
      final UiPrefsDecodeResult listRoot = UiPrefs.decode('[1, 2, 3]');
      expect(listRoot.prefs, UiPrefs.defaults());
      expect(listRoot.corrupted, isTrue);
      expect(listRoot.warnings, contains('invalid_root'));

      final UiPrefsDecodeResult stringRoot = UiPrefs.decode('"hello"');
      expect(stringRoot.prefs, UiPrefs.defaults());
      expect(stringRoot.corrupted, isTrue);
    });

    test('field type errors degrade only the broken fields and keep usable ones',
        () {
      final String raw = jsonEncode(<String, Object?>{
        'version': 1,
        'panelWidths': <String, Object?>{'left': 240},
        'superSearchPlan': 'not-an-object',
        'superSearchRecentFields': <String, Object?>{'bad': true},
        'manualWorkbenchRef': 'conversation-7',
        'floatingAssistantPos': <Object?>[1, 2],
      });

      final UiPrefsDecodeResult decoded = UiPrefs.decode(raw);

      expect(decoded.corrupted, isFalse);
      expect(decoded.needsRewrite, isTrue);
      expect(decoded.prefs.panelWidths, <String, double>{'left': 240.0});
      expect(decoded.prefs.superSearchPlan, isNull);
      expect(decoded.prefs.superSearchRecentFields, isEmpty);
      expect(decoded.prefs.manualWorkbenchRef, 'conversation-7');
      expect(decoded.prefs.floatingAssistantPos, isNull);
      expect(
        decoded.warnings,
        containsAll(<String>[
          'superSearchPlan.invalid_json',
          'superSearchRecentFields.invalid_type',
          'floatingAssistantPos.invalid',
        ]),
      );
    });

    test('every field wrong type yields full defaults with warnings', () {
      final String raw = jsonEncode(<String, Object?>{
        'panelWidths': 'x',
        'superSearchPlan': 42,
        'superSearchRecentFields': 1,
        'manualWorkbenchRef': 3.5,
        'floatingAssistantPos': true,
      });

      final UiPrefsDecodeResult decoded = UiPrefs.decode(raw);
      expect(decoded.prefs, UiPrefs.defaults());
      expect(decoded.corrupted, isFalse);
      expect(decoded.needsRewrite, isTrue);
      expect(decoded.warnings, hasLength(5));
    });

    test('panelWidths drops non-finite and non-numeric entries, keeps valid',
        () {
      final UiPrefsDecodeResult decoded = UiPrefs.decode(
        jsonEncode(<String, Object?>{
          'panelWidths': <String, Object?>{
            'left': 280,
            'right': 320.0,
            'bad-string': 'wide',
            'bad-null': null,
            '': 100,
          },
        }),
      );
      expect(decoded.prefs.panelWidths, <String, double>{
        'left': 280.0,
        'right': 320.0,
      });
      expect(decoded.warnings, contains('panelWidths.invalid_entry'));
      expect(decoded.needsRewrite, isTrue);
    });

    test('recent fields filter invalid entries, dedupe and cap at 3', () {
      final UiPrefs withFields = UiPrefs.defaults()
          .withSuperSearchRecentFields(<String>[
            'height',
            'width',
            'height',
            'excludeTag',
            '  ',
            'mime_type',
            'taken_at',
            'upscale',
          ]);
      expect(withFields.superSearchRecentFields, <String>[
        'height',
        'width',
        'mime_type',
      ]);

      final UiPrefsDecodeResult decoded = UiPrefs.decode(
        jsonEncode(<String, Object?>{
          'superSearchRecentFields': <Object?>[
            'width',
            123,
            'width',
            'file_size',
          ],
        }),
      );
      expect(decoded.prefs.superSearchRecentFields, <String>[
        'width',
        'file_size',
      ]);
      expect(
        decoded.warnings,
        contains('superSearchRecentFields.invalid_entry'),
      );
      expect(decoded.needsRewrite, isTrue);
    });

    test('manualWorkbenchRef empty/whitespace becomes null', () {
      final UiPrefsDecodeResult decoded = UiPrefs.decode(
        jsonEncode(<String, Object?>{'manualWorkbenchRef': '   '}),
      );
      expect(decoded.prefs.manualWorkbenchRef, isNull);
      expect(decoded.needsRewrite, isFalse);
    });

    test('setter methods sanitize invalid inputs', () {
      final UiPrefs prefs = UiPrefs.defaults()
          .withPanelWidth('left', double.nan)
          .withPanelWidth('', 100)
          .withPanelWidth('right', double.infinity);
      expect(prefs.panelWidths, isEmpty);
    });
  });

  group('FloatingAssistantPos', () {
    test('v2 {x, bottomGap} parses; v1 {x, y} is rejected and cleaned', () {
      expect(
        FloatingAssistantPos.tryParse(<String, Object?>{
          'x': 16,
          'bottomGap': 8,
        }),
        const FloatingAssistantPos(x: 16, bottomGap: 8),
      );
      expect(
        FloatingAssistantPos.tryParse(<String, Object?>{'x': 16, 'y': 455}),
        isNull,
      );
      expect(
        FloatingAssistantPos.looksLikeLegacyV1(<String, Object?>{
          'x': 16,
          'y': 455,
        }),
        isTrue,
      );

      final UiPrefsDecodeResult decoded = UiPrefs.decode(
        jsonEncode(<String, Object?>{
          'floatingAssistantPos': <String, Object?>{'x': 16, 'y': 455},
        }),
      );
      expect(decoded.prefs.floatingAssistantPos, isNull);
      expect(decoded.legacyV1Cleaned, isTrue);
      expect(decoded.needsRewrite, isTrue);
      expect(decoded.warnings, contains('floatingAssistantPos.legacy_v1'));
    });

    test('top-level legacy v1 key is scrubbed on decode', () {
      final UiPrefsDecodeResult decoded = UiPrefs.decode(
        jsonEncode(<String, Object?>{
          'version': 1,
          UiPrefs.legacyFloatingAssistantV1Key: <String, Object?>{
            'x': 16,
            'y': 455,
          },
          'floatingAssistantPos': <String, Object?>{
            'x': 32,
            'bottomGap': 8,
          },
        }),
      );
      expect(decoded.legacyV1Cleaned, isTrue);
      expect(decoded.needsRewrite, isTrue);
      expect(
        decoded.prefs.floatingAssistantPos,
        const FloatingAssistantPos(x: 32, bottomGap: 8),
      );
      // Re-encoding drops the legacy key.
      expect(
        UiPrefs.decode(jsonEncode(decoded.prefs.toJson())).prefs,
        decoded.prefs,
      );
    });

    test('clamps inside viewport and above the bottom bar', () {
      const FloatingAssistantPos pos = FloatingAssistantPos(
        x: 5000,
        bottomGap: 9999,
      );
      final FloatingAssistantPlacement placed = pos.resolve(
        viewportWidth: 1280,
        viewportHeight: 800,
        bottomBarHeight: 56,
      );
      expect(placed.wasClamped, isTrue);
      expect(placed.x, 1280 - 48 - 16);
      expect(placed.y, 16);
      expect(placed.y + FloatingAssistantPos.logoSize, lessThanOrEqualTo(800 - 56));
      expect(placed.bottomGap, 800 - 56 - 48 - 16);

      const FloatingAssistantPos negative = FloatingAssistantPos(
        x: -50,
        bottomGap: -20,
      );
      final FloatingAssistantPlacement negPlaced = negative.resolve(
        viewportWidth: 1280,
        viewportHeight: 800,
        bottomBarHeight: 56,
      );
      expect(negPlaced.x, 16);
      expect(negPlaced.y, greaterThanOrEqualTo(16));
      expect(
        negPlaced.y + FloatingAssistantPos.logoSize,
        lessThanOrEqualTo(800 - 56),
      );
      expect(negPlaced.bottomGap, greaterThanOrEqualTo(0));
    });

    test('default initial position sits bottom-left above the bottom bar', () {
      final FloatingAssistantPlacement placed =
          FloatingAssistantPos.initial.resolve(
            viewportWidth: 1280,
            viewportHeight: 800,
            bottomBarHeight: 56,
          );
      expect(placed.wasClamped, isFalse);
      expect(placed.x, 16);
      expect(placed.y, 800 - 56 - 48 - 16);
      expect(placed.bottomGap, 16);
    });

    test('tiny viewport still stays inside bounds', () {
      final FloatingAssistantPlacement placed =
          const FloatingAssistantPos(x: 900, bottomGap: 900).resolve(
            viewportWidth: 40,
            viewportHeight: 40,
            bottomBarHeight: 56,
          );
      expect(placed.x, 16);
      expect(placed.y, 16);
      expect(placed.bottomGap, 0);
    });

    test('clamped() returns normalized stored position', () {
      final FloatingAssistantPos clamped =
          const FloatingAssistantPos(x: 5000, bottomGap: 9999).clamped(
            viewportWidth: 1280,
            viewportHeight: 800,
            bottomBarHeight: 56,
          );
      expect(clamped.x, 1216);
      expect(clamped.bottomGap, 680);
      // Idempotent when resolved again.
      final FloatingAssistantPlacement placed = clamped.resolve(
        viewportWidth: 1280,
        viewportHeight: 800,
        bottomBarHeight: 56,
      );
      expect(placed.wasClamped, isFalse);
      expect(placed.y, 16);
    });
  });

  group('Legacy flat keys migration', () {
    test('migrates legacy localStorage-shaped keys and marks needsRewrite', () {
      final UiPrefsDecodeResult decoded = UiPrefs.decode(
        jsonEncode(<String, Object?>{
          UiPrefs.legacyPanelLayoutKey: <String, Object?>{'left': 260},
          UiPrefs.legacySuperSearchConditionsKey: jsonEncode(<String, Object?>{
            'state': <String, Object?>{
              'plan': <String, Object?>{'planSchemaVersion': 3},
              'query': <String, Object?>{'sortBy': 'taken_at'},
            },
            'version': 2,
          }),
          UiPrefs.legacyRecentFieldsKey: <Object?>['width', 'height'],
          UiPrefs.legacyManualWorkbenchRefKey: 'legacy-conv',
          UiPrefs.legacyFloatingAssistantV2Key: <String, Object?>{
            'x': 24,
            'bottomGap': 10,
          },
        }),
      );

      expect(decoded.needsRewrite, isTrue);
      expect(decoded.prefs.panelWidths, <String, double>{'left': 260.0});
      expect(
        decoded.prefs.superSearchPlan,
        <String, Object?>{'planSchemaVersion': 3},
      );
      expect(
        decoded.prefs.superSearchRecentFields,
        <String>['width', 'height'],
      );
      expect(decoded.prefs.manualWorkbenchRef, 'legacy-conv');
      expect(
        decoded.prefs.floatingAssistantPos,
        const FloatingAssistantPos(x: 24, bottomGap: 10),
      );

      // Rewritten JSON uses only the new keys.
      final Map<String, Object?> migrated = decoded.prefs.toJson();
      expect(migrated.containsKey(UiPrefs.legacyPanelLayoutKey), isFalse);
      expect(migrated.containsKey(UiPrefs.legacyRecentFieldsKey), isFalse);
    });

    test('new key wins over legacy key; legacy key still triggers rewrite',
        () {
      final UiPrefsDecodeResult decoded = UiPrefs.decode(
        jsonEncode(<String, Object?>{
          'panelWidths': <String, Object?>{'left': 300},
          UiPrefs.legacyPanelLayoutKey: <String, Object?>{'left': 100},
        }),
      );
      expect(decoded.prefs.panelWidths, <String, double>{'left': 300.0});
      expect(decoded.needsRewrite, isTrue);
    });
  });
}
