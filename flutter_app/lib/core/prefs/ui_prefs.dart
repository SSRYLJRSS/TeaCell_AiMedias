import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;

/// Stored position of the floating assistant entry.
///
/// v2 semantics (legacy key `chabaosucai.floating-assistant.v2`): `x` is the
/// horizontal pixel coordinate and `bottomGap` is the distance from the bottom
/// edge of the placeable strip (above the bottom navigation bar). Legacy v1
/// stored absolute `{x, y}` coordinates and is discarded on read.
@immutable
class FloatingAssistantPos {
  const FloatingAssistantPos({required this.x, required this.bottomGap});

  static const double logoSize = 48;
  static const double edgeMargin = 16;
  static const double defaultBottomGap = edgeMargin;

  /// Default collapsed position: bottom-left, [edgeMargin] above the bottom bar.
  static const FloatingAssistantPos initial = FloatingAssistantPos(
    x: edgeMargin,
    bottomGap: defaultBottomGap,
  );

  final double x;
  final double bottomGap;

  /// Parse persisted v2 JSON (`{x, bottomGap}`). Returns null for malformed
  /// values and for legacy v1 `{x, y}` shapes.
  static FloatingAssistantPos? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final Object? x = raw['x'];
    final Object? gap = raw['bottomGap'];
    if (x is! num || !x.isFinite || gap is! num || !gap.isFinite) return null;
    return FloatingAssistantPos(x: x.toDouble(), bottomGap: gap.toDouble());
  }

  /// True when [raw] looks like the obsolete v1 `{x, y}` absolute coordinates.
  static bool looksLikeLegacyV1(Object? raw) {
    if (raw is! Map) return false;
    final Object? x = raw['x'];
    final Object? y = raw['y'];
    return x is num && y is num && !raw.containsKey('bottomGap');
  }

  /// Resolve to absolute coordinates inside the viewport.
  ///
  /// The entry must always stay on screen and above the bottom bar: `x` is
  /// clamped to `[edgeMargin, max(edgeMargin, width - logoSize - edgeMargin)]`
  /// and `y` to `[edgeMargin, max(edgeMargin, usableHeight - logoSize - edgeMargin)]`
  /// where `usableHeight = height - bottomBarHeight`.
  FloatingAssistantPlacement resolve({
    required double viewportWidth,
    required double viewportHeight,
    double bottomBarHeight = 0,
  }) {
    final double barHeight = bottomBarHeight.isFinite && bottomBarHeight > 0
        ? bottomBarHeight
        : 0;
    final double usableHeight = math.max(0.0, viewportHeight - barHeight);
    final double maxX = math.max(
      edgeMargin,
      viewportWidth - logoSize - edgeMargin,
    );
    final double maxY = math.max(
      edgeMargin,
      usableHeight - logoSize - edgeMargin,
    );
    final double rawY = usableHeight - logoSize - bottomGap;
    final double clampedX = x.clamp(edgeMargin, maxX).toDouble();
    final double clampedY = rawY.clamp(edgeMargin, maxY).toDouble();
    final double clampedGap = math.max(
      0.0,
      usableHeight - (clampedY + logoSize),
    );
    return FloatingAssistantPlacement(
      x: clampedX,
      y: clampedY,
      bottomGap: clampedGap,
      wasClamped: clampedX != x || clampedY != rawY,
    );
  }

  /// Normalize this position so it survives a viewport of the given size.
  FloatingAssistantPos clamped({
    required double viewportWidth,
    required double viewportHeight,
    double bottomBarHeight = 0,
  }) {
    final FloatingAssistantPlacement placement = resolve(
      viewportWidth: viewportWidth,
      viewportHeight: viewportHeight,
      bottomBarHeight: bottomBarHeight,
    );
    return FloatingAssistantPos(
      x: placement.x,
      bottomGap: placement.bottomGap,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'x': x,
    'bottomGap': bottomGap,
  };

  @override
  bool operator ==(Object other) {
    return other is FloatingAssistantPos &&
        other.x == x &&
        other.bottomGap == bottomGap;
  }

  @override
  int get hashCode => Object.hash(x, bottomGap);

  @override
  String toString() => 'FloatingAssistantPos(x: $x, bottomGap: $bottomGap)';
}

@immutable
class FloatingAssistantPlacement {
  const FloatingAssistantPlacement({
    required this.x,
    required this.y,
    required this.bottomGap,
    required this.wasClamped,
  });

  final double x;
  final double y;
  final double bottomGap;
  final bool wasClamped;
}

@immutable
class UiPrefsDecodeResult {
  const UiPrefsDecodeResult({
    required this.prefs,
    this.warnings = const <String>[],
    this.corrupted = false,
    this.needsRewrite = false,
    this.legacyV1Cleaned = false,
  });

  final UiPrefs prefs;
  final List<String> warnings;

  /// True when the JSON itself was unreadable (invalid syntax or root type);
  /// all prefs fell back to defaults.
  final bool corrupted;

  /// True when legacy keys were present or invalid values were dropped, so
  /// the file should be rewritten in the current schema.
  final bool needsRewrite;

  /// True when a legacy floating assistant v1 record was cleaned up.
  final bool legacyV1Cleaned;
}

/// The five local UI preferences persisted in `<dataDir>/ui_prefs.json`.
@immutable
class UiPrefs {
  const UiPrefs({
    required this.panelWidths,
    required this.superSearchPlan,
    required this.superSearchRecentFields,
    required this.manualWorkbenchRef,
    required this.floatingAssistantPos,
  });

  factory UiPrefs.defaults() {
    return const UiPrefs(
      panelWidths: <String, double>{},
      superSearchPlan: null,
      superSearchRecentFields: <String>[],
      manualWorkbenchRef: null,
      floatingAssistantPos: null,
    );
  }

  static const String fileName = 'ui_prefs.json';
  static const int schemaVersion = 1;
  static const int maxRecentFields = 3;

  /// Legacy WebView localStorage keys that define each preference's format.
  static const String legacyPanelLayoutKey =
      'chabaosucai.panel-layout.v1';
  static const String legacySuperSearchConditionsKey =
      'super-search-conditions';
  static const String legacyRecentFieldsKey = 'qb:recent-fields';
  static const String legacyManualWorkbenchRefKey =
      'chabaosucai.import-workbench-conversation.v1';
  static const String legacyFloatingAssistantV2Key =
      'chabaosucai.floating-assistant.v2';
  static const String legacyFloatingAssistantV1Key =
      'chabaosucai.floating-assistant.v1';

  /// Decoded underscore-named file keys for the five preferences.
  static const String keyPanelWidths = 'panelWidths';
  static const String keySuperSearchPlan = 'superSearchPlan';
  static const String keySuperSearchRecentFields = 'superSearchRecentFields';
  static const String keyManualWorkbenchRef = 'manualWorkbenchRef';
  static const String keyFloatingAssistantPos = 'floatingAssistantPos';

  /// 1. Panel widths: panel key -> pixels. Default `{}`.
  final Map<String, double> panelWidths;

  /// 2. Super search plan (raw JSON object, `null` = no saved condition).
  final Map<String, Object?>? superSearchPlan;

  /// 3. Recently used super search fields (max [maxRecentFields]). Default `[]`.
  final List<String> superSearchRecentFields;

  /// 4. Conversation reference of the manual import workbench. Default `null`.
  final String? manualWorkbenchRef;

  /// 5. Floating assistant position (v2 `{x, bottomGap}`). Default `null`
  /// (caller falls back to [FloatingAssistantPos.initial]).
  final FloatingAssistantPos? floatingAssistantPos;

  static const Object _unset = Object();

  UiPrefs copyWith({
    Map<String, double>? panelWidths,
    Object? superSearchPlan = _unset,
    List<String>? superSearchRecentFields,
    Object? manualWorkbenchRef = _unset,
    Object? floatingAssistantPos = _unset,
  }) {
    return UiPrefs(
      panelWidths: panelWidths ?? this.panelWidths,
      superSearchPlan: identical(superSearchPlan, _unset)
          ? this.superSearchPlan
          : superSearchPlan as Map<String, Object?>?,
      superSearchRecentFields:
          superSearchRecentFields ?? this.superSearchRecentFields,
      manualWorkbenchRef: identical(manualWorkbenchRef, _unset)
          ? this.manualWorkbenchRef
          : manualWorkbenchRef as String?,
      floatingAssistantPos: identical(floatingAssistantPos, _unset)
          ? this.floatingAssistantPos
          : floatingAssistantPos as FloatingAssistantPos?,
    );
  }

  UiPrefs withPanelWidth(String key, double width) {
    if (key.trim().isEmpty || !width.isFinite) return this;
    return copyWith(
      panelWidths: Map<String, double>.unmodifiable(
        <String, double>{...panelWidths, key: width},
      ),
    );
  }

  UiPrefs withoutPanelWidth(String key) {
    if (!panelWidths.containsKey(key)) return this;
    final Map<String, double> next = <String, double>{...panelWidths}
      ..remove(key);
    return copyWith(panelWidths: Map<String, double>.unmodifiable(next));
  }

  UiPrefs withPanelWidths(Map<String, double> widths) {
    return copyWith(panelWidths: sanitizePanelWidths(widths));
  }

  UiPrefs withSuperSearchPlan(Map<String, Object?>? plan) {
    return copyWith(
      superSearchPlan: plan == null ? null : sanitizeJsonMap(plan),
    );
  }

  UiPrefs withSuperSearchRecentFields(List<String> fields) {
    return copyWith(superSearchRecentFields: sanitizeRecentFields(fields));
  }

  UiPrefs withManualWorkbenchRef(String? ref) {
    final String? sanitized = sanitizeWorkbenchRef(ref);
    return copyWith(manualWorkbenchRef: sanitized);
  }

  UiPrefs withFloatingAssistantPos(FloatingAssistantPos? pos) {
    return copyWith(floatingAssistantPos: pos);
  }

  Map<String, Object?> toJson() {
    return <String, Object?>{
      'version': schemaVersion,
      keyPanelWidths: panelWidths,
      keySuperSearchPlan: superSearchPlan,
      keySuperSearchRecentFields: superSearchRecentFields,
      keyManualWorkbenchRef: manualWorkbenchRef,
      keyFloatingAssistantPos: floatingAssistantPos?.toJson(),
    };
  }

  /// Tolerant decode: invalid/corrupt fields fall back to their defaults while
  /// every usable field is preserved. Never throws.
  static UiPrefsDecodeResult decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return UiPrefsDecodeResult(prefs: UiPrefs.defaults());
    }
    final Object? parsed;
    try {
      parsed = jsonDecode(raw);
    } catch (_) {
      return UiPrefsDecodeResult(
        prefs: UiPrefs.defaults(),
        warnings: const <String>['invalid_json'],
        corrupted: true,
        needsRewrite: true,
      );
    }
    if (parsed is! Map) {
      return UiPrefsDecodeResult(
        prefs: UiPrefs.defaults(),
        warnings: const <String>['invalid_root'],
        corrupted: true,
        needsRewrite: true,
      );
    }
    return _decodeMap(Map<Object?, Object?>.from(parsed));
  }

  static UiPrefsDecodeResult _decodeMap(Map<Object?, Object?> raw) {
    final Map<String, Object?> json = <String, Object?>{
      for (final MapEntry<Object?, Object?> entry in raw.entries)
        if (entry.key is String) entry.key as String: entry.value,
    };
    final List<String> warnings = <String>[];
    var needsRewrite = json.keys.any(
      (String key) => key != 'version' && !_currentKeys.contains(key),
    );
    var legacyV1Cleaned = false;

    Object? readField(
      String key,
      List<String> legacyKeys, {
      Object? Function(Object? legacyValue)? migrateLegacy,
    }) {
      if (json.containsKey(key)) return json[key];
      for (final String legacyKey in legacyKeys) {
        if (!json.containsKey(legacyKey)) continue;
        needsRewrite = true;
        final Object? legacyValue = json[legacyKey];
        if (migrateLegacy != null) return migrateLegacy(legacyValue);
        return legacyValue;
      }
      return null;
    }

    // An explicit legacy v1 record in the file is always scrubbed.
    if (json.containsKey(legacyFloatingAssistantV1Key)) {
      legacyV1Cleaned = true;
      needsRewrite = true;
    }

    // 1. panelWidths
    Map<String, double> panelWidths = <String, double>{};
    final Object? rawWidths = readField(keyPanelWidths, <String>[
      legacyPanelLayoutKey,
    ]);
    if (rawWidths != null) {
      if (rawWidths is Map) {
        for (final MapEntry<Object?, Object?> entry in rawWidths.entries) {
          final Object? key = entry.key;
          final Object? value = entry.value;
          if (key is String &&
              key.trim().isNotEmpty &&
              value is num &&
              value.isFinite) {
            panelWidths[key] = value.toDouble();
          } else {
            warnings.add('panelWidths.invalid_entry');
            needsRewrite = true;
          }
        }
      } else {
        warnings.add('panelWidths.invalid_type');
        needsRewrite = true;
      }
    }
    panelWidths = Map<String, double>.unmodifiable(panelWidths);

    // 2. superSearchPlan
    Map<String, Object?>? superSearchPlan;
    final Object? rawPlan = readField(
      keySuperSearchPlan,
      <String>[legacySuperSearchConditionsKey],
      migrateLegacy: _migrateLegacySuperSearch,
    );
    if (rawPlan != null) {
      if (rawPlan is Map) {
        superSearchPlan = sanitizeJsonMap(
          Map<Object?, Object?>.from(rawPlan),
        );
      } else if (rawPlan is String) {
        // Legacy zustand persist stored a JSON string.
        try {
          final Object? legacy = jsonDecode(rawPlan);
          if (legacy is Map) {
            superSearchPlan = sanitizeJsonMap(
              Map<Object?, Object?>.from(legacy),
            );
          } else {
            warnings.add('superSearchPlan.invalid_type');
            needsRewrite = true;
          }
        } catch (_) {
          warnings.add('superSearchPlan.invalid_json');
          needsRewrite = true;
        }
      } else {
        warnings.add('superSearchPlan.invalid_type');
        needsRewrite = true;
      }
    }

    // 3. superSearchRecentFields
    List<String> recentFields = const <String>[];
    final Object? rawRecent = readField(keySuperSearchRecentFields, <String>[
      legacyRecentFieldsKey,
    ]);
    if (rawRecent != null) {
      if (rawRecent is List) {
        final List<String> strings = <String>[];
        for (final Object? item in rawRecent) {
          if (item is String) {
            strings.add(item);
          } else {
            warnings.add('superSearchRecentFields.invalid_entry');
            needsRewrite = true;
          }
        }
        recentFields = sanitizeRecentFields(strings);
        if (!_stringListEquals(recentFields, strings)) {
          needsRewrite = true;
        }
      } else {
        warnings.add('superSearchRecentFields.invalid_type');
        needsRewrite = true;
      }
    }

    // 4. manualWorkbenchRef
    String? manualWorkbenchRef;
    final Object? rawRef = readField(keyManualWorkbenchRef, <String>[
      legacyManualWorkbenchRefKey,
    ]);
    if (rawRef != null) {
      if (rawRef is String) {
        manualWorkbenchRef = sanitizeWorkbenchRef(rawRef);
      } else {
        warnings.add('manualWorkbenchRef.invalid_type');
        needsRewrite = true;
      }
    }

    // 5. floatingAssistantPos
    FloatingAssistantPos? floatingAssistantPos;
    final Object? rawPos = readField(keyFloatingAssistantPos, <String>[
      legacyFloatingAssistantV2Key,
    ]);
    if (rawPos != null) {
      if (FloatingAssistantPos.looksLikeLegacyV1(rawPos)) {
        legacyV1Cleaned = true;
        needsRewrite = true;
        warnings.add('floatingAssistantPos.legacy_v1');
      } else {
        floatingAssistantPos = FloatingAssistantPos.tryParse(rawPos);
        if (floatingAssistantPos == null) {
          warnings.add('floatingAssistantPos.invalid');
          needsRewrite = true;
        }
      }
    }

    return UiPrefsDecodeResult(
      prefs: UiPrefs(
        panelWidths: panelWidths,
        superSearchPlan: superSearchPlan,
        superSearchRecentFields: List<String>.unmodifiable(recentFields),
        manualWorkbenchRef: manualWorkbenchRef,
        floatingAssistantPos: floatingAssistantPos,
      ),
      warnings: List<String>.unmodifiable(warnings),
      needsRewrite: needsRewrite,
      legacyV1Cleaned: legacyV1Cleaned,
    );
  }

  static const Set<String> _currentKeys = <String>{
    'version',
    keyPanelWidths,
    keySuperSearchPlan,
    keySuperSearchRecentFields,
    keyManualWorkbenchRef,
    keyFloatingAssistantPos,
  };

  static Object? _migrateLegacySuperSearch(Object? legacyValue) {
    Object? candidate = legacyValue;
    if (candidate is String) {
      try {
        candidate = jsonDecode(candidate);
      } catch (_) {
        return legacyValue;
      }
    }
    if (candidate is Map) {
      final Object? state = candidate['state'];
      if (state is Map && state.containsKey('plan')) {
        return state['plan'];
      }
    }
    return candidate;
  }

  static Map<String, double> sanitizePanelWidths(Map<String, double> widths) {
    final Map<String, double> out = <String, double>{};
    for (final MapEntry<String, double> entry in widths.entries) {
      if (entry.key.trim().isEmpty || !entry.value.isFinite) continue;
      out[entry.key] = entry.value;
    }
    return Map<String, double>.unmodifiable(out);
  }

  static List<String> sanitizeRecentFields(Iterable<String> fields) {
    final List<String> out = <String>[];
    for (final String raw in fields) {
      final String value = raw.trim();
      if (value.isEmpty || value == 'excludeTag' || out.contains(value)) {
        continue;
      }
      out.add(value);
      if (out.length >= maxRecentFields) break;
    }
    return List<String>.unmodifiable(out);
  }

  static String? sanitizeWorkbenchRef(String? ref) {
    if (ref == null) return null;
    final String trimmed = ref.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static Map<String, Object?> sanitizeJsonMap(Map<Object?, Object?> map) {
    final Map<String, Object?> out = <String, Object?>{};
    for (final MapEntry<Object?, Object?> entry in map.entries) {
      final Object? key = entry.key;
      if (key is! String) continue;
      out[key] = _sanitizeJsonValue(entry.value);
    }
    return Map<String, Object?>.unmodifiable(out);
  }

  static Object? _sanitizeJsonValue(Object? value) {
    if (value == null || value is bool || value is String) return value;
    if (value is num) return value.isFinite ? value : null;
    if (value is List) {
      return List<Object?>.unmodifiable(
        value.map(_sanitizeJsonValue),
      );
    }
    if (value is Map) {
      return sanitizeJsonMap(Map<Object?, Object?>.from(value));
    }
    return value.toString();
  }

  static bool _stringListEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is UiPrefs &&
        mapEquals(panelWidths, other.panelWidths) &&
        deepEquals(superSearchPlan, other.superSearchPlan) &&
        _stringListEquals(superSearchRecentFields, other.superSearchRecentFields) &&
        manualWorkbenchRef == other.manualWorkbenchRef &&
        floatingAssistantPos == other.floatingAssistantPos;
  }

  @override
  int get hashCode => Object.hash(
    Object.hashAll(
      panelWidths.entries.map(
        (MapEntry<String, double> e) => Object.hash(e.key, e.value),
      ),
    ),
    superSearchPlan == null ? null : jsonEncode(superSearchPlan),
    Object.hashAll(superSearchRecentFields),
    manualWorkbenchRef,
    floatingAssistantPos,
  );

  @override
  String toString() {
    return 'UiPrefs(panelWidths: $panelWidths, superSearchPlan: $superSearchPlan, '
        'superSearchRecentFields: $superSearchRecentFields, '
        'manualWorkbenchRef: $manualWorkbenchRef, '
        'floatingAssistantPos: $floatingAssistantPos)';
  }
}

bool mapEquals<K, V>(Map<K, V> a, Map<K, V> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (final MapEntry<K, V> entry in a.entries) {
    if (!b.containsKey(entry.key) || b[entry.key] != entry.value) {
      return false;
    }
  }
  return true;
}

bool deepEquals(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final Object? key in a.keys) {
      if (!b.containsKey(key) || !deepEquals(a[key], b[key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
