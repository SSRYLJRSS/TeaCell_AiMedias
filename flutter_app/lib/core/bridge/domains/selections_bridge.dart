import 'package:teacell_ai_media_manager/core/bridge/bridge_invoker.dart';
import 'package:teacell_ai_media_manager/src/rust/api/selections.dart' as rust;

/// `selections` domain adapter: 14 bridged commands.
class SelectionsBridge {
  Future<Object?> exportLocalFiles([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.exportLocalFiles, args);

  Future<Object?> listExportTasks([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listExportTasks, args);

  Future<Object?> exportReport([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.exportReport, args);

  Future<Object?> exportCsvManifest([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.exportCsvManifest, args);

  Future<Object?> cancelExport([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.cancelExport, args);

  Future<Object?> listMoveTargets([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listMoveTargets, args);

  Future<Object?> moveAssets([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.moveAssets, args);

  Future<Object?> snapshotSelection([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.snapshotSelection, args);

  Future<Object?> summarySelection([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.summarySelection, args);

  Future<Object?> pageSelection([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.pageSelection, args);

  Future<Object?> listTrash([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listTrash, args);

  Future<Object?> trashRetention([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.trashRetention, args);

  Future<Object?> restoreAssets([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.restoreAssets, args);

  Future<Object?> emptyTrash([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.emptyTrash, args);
}
