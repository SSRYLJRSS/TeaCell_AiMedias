import 'package:teacell_ai_media_manager/core/bridge/bridge_invoker.dart';
import 'package:teacell_ai_media_manager/src/rust/api/library_maintenance.dart'
    as rust;

/// `library_maintenance` domain adapter: 7 bridged commands.
class LibraryMaintenanceBridge {
  Future<Object?> preflightLibraryMigration([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.preflightLibraryMigration, args);

  Future<Object?> libraryTaskImpact([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.libraryTaskImpact, args);

  Future<Object?> startLibraryMigration([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.startLibraryMigration, args);

  Future<Object?> cancelLibraryMigration([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.cancelLibraryMigration, args);

  Future<Object?> libraryMaintenanceStatus([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.libraryMaintenanceStatus, args);

  Future<Object?> libraryMigrationReport([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.libraryMigrationReport, args);

  Future<Object?> resumeLibraryMigration([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.resumeLibraryMigration, args);
}
