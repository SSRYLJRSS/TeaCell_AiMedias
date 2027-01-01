import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const List<String> _scopedDirs = <String>[
  'lib/features/library/handoff',
  'lib/features/library/trash',
];

const List<String> _widgetSources = <String>[
  'lib/features/library/handoff/handoff_dialog.dart',
  'lib/features/library/handoff/selection_result_view.dart',
  'lib/features/library/trash/trash_view.dart',
  'lib/features/library/trash/trash_purge_dialog.dart',
  'lib/features/library/trash/delete_assets_dialog.dart',
];

String _stripComments(String source) {
  return source
      .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
      .replaceAll(RegExp(r'//[^\n]*'), '');
}

List<File> _dartFiles(String dir) {
  final Directory directory = Directory(dir);
  expect(directory.existsSync(), isTrue, reason: '目录不存在: $dir');
  return directory
      .listSync(recursive: true)
      .whereType<File>()
      .where((File file) => file.path.endsWith('.dart'))
      .toList(growable: false);
}

String _readSource(String path) => _stripComments(File(path).readAsStringSync());

void main() {
  group('handoff/trash 静态守则', () {
    test('不直接依赖 frb_generated / src/rust、不做平台探测、不使用硬编码颜色', () {
      final List<String> violations = <String>[];
      final RegExp forbidden = RegExp(
        r'frb_generated|src/rust/|Platform\.is(?:Windows|MacOS|Linux|Fuchsia)'
        r'|Color\(\s*0x|\bColors\.|\bColor\.from',
      );
      for (final String dir in _scopedDirs) {
        for (final File file in _dartFiles(dir)) {
          final String source = _readSource(file.path);
          final Iterable<Match> matches = forbidden.allMatches(source);
          for (final Match match in matches) {
            final int line =
                '\n'.allMatches(source.substring(0, match.start)).length + 1;
            violations.add('${file.path}:$line -> ${match.group(0)}');
          }
        }
      }
      expect(violations, isEmpty, reason: violations.join('\n'));
    });

    test('Widget 不直接 import bridge 或 src/rust', () {
      final List<String> violations = <String>[];
      for (final String path in _widgetSources) {
        final String source = _readSource(path);
        if (source.contains('core/bridge/') ||
            source.contains('src/rust/') ||
            source.contains('frb_generated')) {
          violations.add(path);
        }
      }
      expect(violations, isEmpty, reason: violations.join(', '));
    });

    test('BridgeHandoffGateway 只经 selections / conversations 域适配器', () {
      final String source =
          _readSource('lib/features/library/handoff/handoff_gateway.dart');
      expect(source, contains('_client.selectionsBridge.snapshotSelection('));
      expect(source, contains('_client.selectionsBridge.summarySelection('));
      expect(source, contains('_client.selectionsBridge.pageSelection('));
      expect(source, contains('_client.conversationsBridge.createConversation('));
      expect(source, contains('_client.conversationsBridge.linkConversation('));
      expect(source, contains("'assetIds': assetIds"));
      expect(source, contains("'selectionRef': selectionRef"));
      expect(source, contains("'conversationRef': conversationRef"));
      expect(source, contains("'kind': kind"));
      expect(source, contains("'reference': reference"));
    });

    test('BridgeTrashGateway 只经 selections（回收站）与 assets 域适配器', () {
      final String source =
          _readSource('lib/features/library/trash/trash_gateway.dart');
      expect(source, contains('_client.selectionsBridge.listTrash('));
      expect(source, contains('_client.selectionsBridge.trashRetention('));
      expect(source, contains('_client.selectionsBridge.restoreAssets('));
      expect(source, contains('_client.selectionsBridge.emptyTrash('));
      expect(source, contains('_client.assetsBridge.deleteAssets('));
      expect(source, contains("'strategy': strategy.wireValue"));
      expect(source, contains("'ids': ids"));
      expect(source, contains("'assetIds': assetIds"));
    });

    test('普通删除弹窗不调用 emptyTrash / purgeIds（永久清空走独立确认）', () {
      final String source =
          _readSource('lib/features/library/trash/delete_assets_dialog.dart');
      expect(source, isNot(contains('emptyTrash')));
      expect(source, isNot(contains('purgeIds')));
      final String purgeDialogSource =
          _readSource('lib/features/library/trash/trash_purge_dialog.dart');
      expect(purgeDialogSource, contains('purgeIds('));
      expect(purgeDialogSource, isNot(contains('deleteAssets(')));
    });
  });
}
