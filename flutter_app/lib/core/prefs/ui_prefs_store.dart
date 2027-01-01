import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show immutable;
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/prefs/ui_prefs.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_api.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

@immutable
class UiPrefsLoadResult {
  const UiPrefsLoadResult({
    required this.prefs,
    required this.filePath,
    required this.existed,
    this.warnings = const <String>[],
    this.corrupted = false,
    this.needsRewrite = false,
    this.legacyV1Cleaned = false,
  });

  final UiPrefs prefs;
  final String filePath;
  final bool existed;
  final List<String> warnings;
  final bool corrupted;
  final bool needsRewrite;
  final bool legacyV1Cleaned;
}

/// File persistence for [UiPrefs] under `<dataDir>/ui_prefs.json`.
///
/// The data directory is always resolved through `bridge.getDataDir()`
/// (settings domain `getDataDir`), never `path_provider`. Writes are atomic:
/// the JSON is written to a sibling temp file (flushed) and renamed over the
/// target; the temp file is removed on failure so the previous file stays
/// intact.
class UiPrefsStore {
  UiPrefsStore({
    required this.bridge,
    Future<void> Function(File from, File to)? renameFile,
  }) : _renameFile = renameFile ?? _defaultRename;

  final BridgeClientApi bridge;
  final Future<void> Function(File from, File to) _renameFile;

  static Future<void> _defaultRename(File from, File to) async {
    await from.rename(to.path);
  }

  /// Resolve `<dataDir>/ui_prefs.json` through `bridge.getDataDir()`.
  Future<File> resolveFile() async {
    final String dataDir = await bridge.getDataDir();
    if (dataDir.trim().isEmpty) {
      throw const BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: 'getDataDir 返回空路径，无法定位 ui_prefs.json',
      );
    }
    final Uri uri = Directory(dataDir).uri.resolve(UiPrefs.fileName);
    return File(uri.toFilePath());
  }

  /// Read and tolerate corrupt files. Missing file is not an error and yields
  /// [UiPrefs.defaults].
  Future<UiPrefsLoadResult> load() async {
    final File file = await resolveFile();
    final bool exists = await file.exists();
    if (!exists) {
      return UiPrefsLoadResult(
        prefs: UiPrefs.defaults(),
        filePath: file.path,
        existed: false,
      );
    }
    String raw;
    try {
      raw = await file.readAsString();
    } catch (error) {
      return UiPrefsLoadResult(
        prefs: UiPrefs.defaults(),
        filePath: file.path,
        existed: true,
        warnings: <String>['read_failed: $error'],
        corrupted: true,
        needsRewrite: true,
      );
    }
    final UiPrefsDecodeResult decoded = UiPrefs.decode(raw);
    return UiPrefsLoadResult(
      prefs: decoded.prefs,
      filePath: file.path,
      existed: true,
      warnings: decoded.warnings,
      corrupted: decoded.corrupted,
      needsRewrite: decoded.needsRewrite,
      legacyV1Cleaned: decoded.legacyV1Cleaned,
    );
  }

  /// Atomically persist [prefs] as pretty-printed JSON.
  Future<void> save(UiPrefs prefs) async {
    final File file = await resolveFile();
    await file.parent.create(recursive: true);
    final String encoded = const JsonEncoder.withIndent(
      '  ',
    ).convert(prefs.toJson());
    final File temp = File(
      '${file.path}.tmp-$pid-${DateTime.now().microsecondsSinceEpoch}',
    );
    try {
      await temp.writeAsString(encoded, flush: true);
      await _renameFile(temp, file);
    } catch (_) {
      try {
        if (await temp.exists()) {
          await temp.delete();
        }
      } catch (_) {
        // Best-effort temp cleanup; the original error is rethrown below.
      }
      rethrow;
    }
  }

  /// Delete `ui_prefs.json` (used by "清偏好"/preferences reset). A missing
  /// file counts as success. Leftover temp files are removed best-effort.
  Future<void> delete() async {
    final File file = await resolveFile();
    try {
      await file.delete();
    } on PathNotFoundException {
      // Missing file is success.
    } on FileSystemException catch (error) {
      // Windows ERROR_FILE_NOT_FOUND = 2 / POSIX ENOENT = 2.
      if (error.osError?.errorCode == 2) return;
      rethrow;
    }
    try {
      final Directory dir = file.parent;
      if (await dir.exists()) {
        const String prefix = '${UiPrefs.fileName}.tmp-';
        await for (final FileSystemEntity entity in dir.list(
          followLinks: false,
        )) {
          if (entity is! File) continue;
          final String name = entity.uri.pathSegments.isEmpty
              ? ''
              : entity.uri.pathSegments.last;
          if (!name.startsWith(prefix)) continue;
          try {
            await entity.delete();
          } catch (_) {
            // Best-effort cleanup only.
          }
        }
      }
    } catch (_) {
      // Best-effort cleanup only.
    }
  }
}
