import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated_io.dart'
    show ExternalLibrary;
import 'package:teacell_ai_media_manager/core/bridge/bridge_models.dart';
import 'package:teacell_ai_media_manager/core/bridge/domains/agent_bridge.dart';
import 'package:teacell_ai_media_manager/core/bridge/domains/ai_tagging_bridge.dart';
import 'package:teacell_ai_media_manager/core/bridge/domains/assets_bridge.dart';
import 'package:teacell_ai_media_manager/core/bridge/domains/bootstrap_bridge.dart';
import 'package:teacell_ai_media_manager/core/bridge/domains/conversations_bridge.dart';
import 'package:teacell_ai_media_manager/core/bridge/domains/events_bridge.dart';
import 'package:teacell_ai_media_manager/core/bridge/domains/import_bridge.dart';
import 'package:teacell_ai_media_manager/core/bridge/domains/library_maintenance_bridge.dart';
import 'package:teacell_ai_media_manager/core/bridge/domains/plans_ops_bridge.dart';
import 'package:teacell_ai_media_manager/core/bridge/domains/search_bridge.dart';
import 'package:teacell_ai_media_manager/core/bridge/domains/selections_bridge.dart';
import 'package:teacell_ai_media_manager/core/bridge/domains/settings_bridge.dart';
import 'package:teacell_ai_media_manager/core/bridge/domains/tags_bridge.dart';
import 'package:teacell_ai_media_manager/core/contracts/app_lifecycle_contract.dart';
import 'package:teacell_ai_media_manager/src/rust/frb_generated.dart';

/// Single Dart entrypoint to the Rust bridge.
///
/// Holds the 13 one-domain-per-file adapters. UI and Riverpod code depend on
/// this class (and the adapters) and never import `src/rust/frb_generated.dart`
/// or `src/rust/api/*.dart` directly.
class BridgeClient implements AppLifecycleContract {
  BridgeClient._({required this.bootstrapInfo});

  static bool _rustLibInitialized = false;

  /// Whether the native bridge library has been loaded via [initialize].
  /// State-layer tests assert this stays `false` with `FakeBridgeClient`.
  static bool get isRustLibInitialized => _rustLibInitialized;

  /// Result of the `bootstrap()` call that created this client.
  final BridgeBootstrapInfo bootstrapInfo;

  final BootstrapBridge bootstrapBridge = BootstrapBridge();
  final EventsBridge eventsBridge = EventsBridge();
  final SettingsBridge settingsBridge = SettingsBridge();
  final LibraryMaintenanceBridge libraryMaintenanceBridge =
      LibraryMaintenanceBridge();
  final AssetsBridge assetsBridge = AssetsBridge();
  final TagsBridge tagsBridge = TagsBridge();
  final SelectionsBridge selectionsBridge = SelectionsBridge();
  final ImportBridge importBridge = ImportBridge();
  final SearchBridge searchBridge = SearchBridge();
  final ConversationsBridge conversationsBridge = ConversationsBridge();
  final AgentBridge agentBridge = AgentBridge();
  final PlansOpsBridge plansOpsBridge = PlansOpsBridge();
  final AiTaggingBridge aiTaggingBridge = AiTaggingBridge();

  bool _closed = false;
  BridgeShutdownReport? _lastShutdownReport;

  bool get isClosed => _closed;
  BridgeShutdownReport? get lastShutdownReport => _lastShutdownReport;

  /// Load the native bridge library, initialize FRB and call Rust
  /// `bootstrap()`. [dataDir] selects an isolated data directory for tests or
  /// development; [libraryPath] overrides the discovered native library path.
  static Future<BridgeClient> initialize({
    String? dataDir,
    String? libraryPath,
  }) async {
    if (_rustLibInitialized) {
      throw StateError(
        'BridgeClient is already initialized; call shutdown() before '
        'initializing again.',
      );
    }
    final ExternalLibrary? library = _resolveExternalLibrary(libraryPath);
    await RustLib.init(externalLibrary: library);
    _rustLibInitialized = true;
    final BootstrapBridge bootstrap = BootstrapBridge();
    try {
      final BridgeBootstrapInfo info = await bootstrap.bootstrap(
        dataDir: dataDir,
      );
      return BridgeClient._(bootstrapInfo: info);
    } catch (_) {
      RustLib.dispose();
      _rustLibInitialized = false;
      rethrow;
    }
  }

  /// Stop owned Rust background services (Agent Host, MCP bridge, managed
  /// Ollama), cancel event streams and release FRB. Idempotent.
  Future<BridgeShutdownReport> stop() async {
    if (_closed) {
      return const BridgeShutdownReport(shutdownMs: 0, wasRunning: false);
    }
    _closed = true;
    try {
      final BridgeShutdownReport report = await bootstrapBridge.shutdown();
      _lastShutdownReport = report;
      return report;
    } finally {
      if (_rustLibInitialized) {
        RustLib.dispose();
        _rustLibInitialized = false;
      }
    }
  }

  @override
  Future<void> shutdown() async {
    await stop();
  }
}

String _bridgeLibraryFileName() {
  switch (Platform.operatingSystem) {
    case 'windows':
      return 'teacell_bridge.dll';
    case 'macos':
      return 'libteacell_bridge.dylib';
    default:
      return 'libteacell_bridge.so';
  }
}

String _joinPath(String base, String child) {
  if (base.endsWith(Platform.pathSeparator)) {
    return '$base$child';
  }
  return '$base${Platform.pathSeparator}$child';
}

List<String> _candidateLibraryPaths(String fileName) {
  final List<String> candidates = <String>[];
  void addFile(String path) {
    if (!candidates.contains(path)) candidates.add(path);
  }

  final Directory exeDir = File(Platform.resolvedExecutable).parent;
  final String exePath = exeDir.path;
  // Packaged bundles: Windows/Linux beside the executable; macOS .app bundle.
  addFile(_joinPath(exePath, fileName));
  addFile(_joinPath(_joinPath(exeDir.parent.path, 'Frameworks'), fileName));
  addFile(_joinPath(_joinPath(exePath, 'lib'), fileName));

  // Development and test layouts relative to the current working directory.
  final List<String> roots = <String>[];
  Directory cursor = Directory.current;
  for (var depth = 0; depth < 4; depth++) {
    roots.add(cursor.path);
    roots.add(_joinPath(cursor.path, 'flutter_app'));
    final Directory parent = cursor.parent;
    if (parent.path == cursor.path) break;
    cursor = parent;
  }

  for (final String root in roots) {
    for (final String profile in <String>['debug', 'release']) {
      addFile(
        _joinPath(
          _joinPath(_joinPath(root, 'build-cache'), 'target'),
          _joinPath(profile, fileName),
        ),
      );
      addFile(
        _joinPath(_joinPath(root, 'target'), _joinPath(profile, fileName)),
      );
      addFile(
        _joinPath(
          _joinPath(_joinPath(root, 'crates'), 'teacell-bridge'),
          _joinPath(_joinPath('target', profile), fileName),
        ),
      );
    }
    for (final String config in <String>['Debug', 'Profile', 'Release']) {
      addFile(
        _joinPath(
          _joinPath(
            _joinPath(_joinPath(_joinPath(root, 'build'), 'windows'), 'x64'),
            _joinPath('runner', config),
          ),
          fileName,
        ),
      );
    }
    for (final String mode in <String>['debug', 'release']) {
      addFile(
        _joinPath(
          _joinPath(
            _joinPath(_joinPath(_joinPath(root, 'build'), 'linux'), 'x64'),
            mode,
          ),
          _joinPath(_joinPath('bundle', 'lib'), fileName),
        ),
      );
    }
  }
  return candidates;
}

ExternalLibrary? _resolveExternalLibrary(String? explicitPath) {
  final String? envPath = Platform.environment['TEACELL_BRIDGE_LIBRARY'];
  final String? requestedPath =
      (explicitPath != null && explicitPath.isNotEmpty)
      ? explicitPath
      : envPath;
  final List<String> candidates = <String>[];
  if (requestedPath != null && requestedPath.isNotEmpty) {
    candidates.add(requestedPath);
  } else {
    candidates.addAll(_candidateLibraryPaths(_bridgeLibraryFileName()));
  }
  for (final String candidate in candidates) {
    if (File(candidate).existsSync()) {
      return ExternalLibrary.open(candidate);
    }
  }
  if (requestedPath != null && requestedPath.isNotEmpty) {
    throw StateError(
      'teacell_bridge native library not found at $requestedPath',
    );
  }
  // Let FRB's default loader try the OS search path and report its diagnostic.
  return null;
}
