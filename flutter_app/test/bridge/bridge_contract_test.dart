import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Command counts per bridge domain (12 command domains, 240 commands total).
const Map<String, int> _expectedCommandCounts = <String, int>{
  'bootstrap': 3,
  'settings': 55,
  'library_maintenance': 7,
  'assets': 33,
  'tags': 38,
  'selections': 14,
  'import': 28,
  'search': 5,
  'conversations': 12,
  'agent': 8,
  'plans_ops': 21,
  'ai_tagging': 16,
};

const List<String> _bootstrapLifecycleFns = <String>[
  'bootstrap',
  'bootstrapWithDataDir',
  'shutdown',
];

const List<String> _eventFns = <String>[
  'subscribeEvents',
  'unsubscribeEvents',
  'eventChannels',
];

/// Open EventHub/bridge contract: 12 command domains + events = 13 domain
/// adapters, each mapping every generated FRB function without reimplementing
/// command bodies or importing `frb_generated.dart` directly from UI code.
void main() {
  final RegExp generatedFunction = RegExp(
    r'^(?:Future|Stream)<.+> ([a-zA-Z0-9_]+)\(',
    multiLine: true,
  );

  List<String> functionsIn(File file) {
    expect(file.existsSync(), isTrue, reason: 'missing ${file.path}');
    return generatedFunction
        .allMatches(file.readAsStringSync())
        .map((RegExpMatch match) => match.group(1)!)
        .toList();
  }

  File generatedApiFile(String domain) =>
      File('lib/src/rust/api/$domain.dart');

  File adapterFile(String domain) =>
      File('lib/core/bridge/domains/${domain}_bridge.dart');

  bool adapterCalls(String adapterSource, String fn) =>
      RegExp('rust\\s*\\.\\s*$fn\\b').hasMatch(adapterSource);

  test('13 domain adapters exist, one file per domain', () {
    final List<File> adapters = Directory('lib/core/bridge/domains')
        .listSync()
        .whereType<File>()
        .where((File file) => file.path.endsWith('_bridge.dart'))
        .toList();
    expect(adapters.length, 13);

    for (final String domain in <String>[
      ..._expectedCommandCounts.keys,
      'events',
    ]) {
      expect(
        adapterFile(domain).existsSync(),
        isTrue,
        reason: 'missing adapter for domain $domain',
      );
    }
  });

  test('240 generated commands map one-to-one to domain adapters', () {
    var total = 0;
    for (final MapEntry<String, int> entry
        in _expectedCommandCounts.entries) {
      final String domain = entry.key;
      final List<String> generated =
          functionsIn(generatedApiFile(domain));
      final List<String> commands = domain == 'bootstrap'
          ? generated
              .where((String name) => !_bootstrapLifecycleFns.contains(name))
              .toList()
          : generated;
      expect(
        commands.length,
        entry.value,
        reason: 'generated command count for $domain',
      );
      total += commands.length;

      final String adapter = adapterFile(domain).readAsStringSync();
      for (final String fn in commands) {
        expect(
          adapterCalls(adapter, fn),
          isTrue,
          reason: '$domain adapter does not call rust.$fn',
        );
      }
    }
    expect(total, 240);
  });

  test('bootstrap lifecycle and events functions are wired to adapters', () {
    final List<String> bootstrapFns =
        functionsIn(generatedApiFile('bootstrap'));
    final String bootstrapAdapter =
        adapterFile('bootstrap').readAsStringSync();
    for (final String fn in _bootstrapLifecycleFns) {
      expect(bootstrapFns, contains(fn));
      expect(
        adapterCalls(bootstrapAdapter, fn),
        isTrue,
        reason: 'bootstrap adapter does not call rust.$fn',
      );
    }

    final List<String> eventFns = functionsIn(generatedApiFile('events'));
    expect(eventFns.toSet(), _eventFns.toSet());
    final String eventsAdapter = adapterFile('events').readAsStringSync();
    expect(adapterCalls(eventsAdapter, 'subscribeEvents'), isTrue);
    expect(adapterCalls(eventsAdapter, 'unsubscribeEvents'), isTrue);
    expect(adapterCalls(eventsAdapter, 'eventChannels'), isTrue);
  });

  test('UI and barrel never import frb_generated.dart directly', () {
    final String barrel =
        File('lib/core/bridge/bridge.dart').readAsStringSync();
    expect(barrel.contains('src/rust/'), isFalse);

    final List<File> uiFiles = <File>[];
    final Directory appDir = Directory('lib/app');
    if (appDir.existsSync()) {
      uiFiles.addAll(appDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((File file) => file.path.endsWith('.dart')));
    }
    for (final File file in uiFiles) {
      expect(
        file.readAsStringSync().contains('src/rust/'),
        isFalse,
        reason: '${file.path} must consume the bridge via lib/core/bridge',
      );
    }

    for (final File file in Directory('lib/core/bridge/domains')
        .listSync()
        .whereType<File>()
        .where((File file) => file.path.endsWith('.dart'))) {
      final String source = file.readAsStringSync();
      expect(
        source.contains('frb_generated'),
        isFalse,
        reason: '${file.path} must not import frb_generated.dart',
      );
    }
  });
}
