import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const List<String> _libDirs = <String>[
  'lib/features/assistant/panel',
  'lib/features/plans',
  'lib/features/workflows',
];
const List<String> _testDirs = <String>[
  'test/features/assistant/panel',
  'test/features/plans',
  'test/features/workflows',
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

List<String> _matches(String source, RegExp pattern) {
  final List<String> results = <String>[];
  for (final Match match in pattern.allMatches(source)) {
    final int line = '\n'.allMatches(source.substring(0, match.start)).length + 1;
    results.add('line $line -> ${match.group(0)}');
  }
  return results;
}

void main() {
  group('W3-B1 静态守则', () {
    test('功能代码不依赖 frb_generated / src/rust、不做平台探测、无硬编码颜色、无直接 invoke', () {
      final List<String> violations = <String>[];
      final RegExp forbidden = RegExp(
        r'frb_generated|src/rust/|Platform\.is(?:Windows|MacOS|Linux|Fuchsia|Android|IOS)'
        r'|Color\(\s*0x|\bColors\.|\bColor\.from|dart:io'
        r'|\.invoke\s*\(',
      );
      for (final String dir in _libDirs) {
        for (final File file in _dartFiles(dir)) {
          for (final String hit in _matches(_readSource(file.path), forbidden)) {
            violations.add('${file.path}: $hit');
          }
        }
      }
      expect(violations, isEmpty, reason: violations.join('\n'));
    });

    test('测试代码不依赖 frb_generated / src/rust、不做平台探测、无硬编码颜色、无直接 invoke', () {
      final List<String> violations = <String>[];
      final RegExp forbidden = RegExp(
        r'frb_generated|src/rust/|Platform\.is(?:Windows|MacOS|Linux|Fuchsia|Android|IOS)'
        r'|Color\(\s*0x|\bColors\.|\bColor\.from'
        r'|\.invoke\s*\(',
      );
      for (final String dir in _testDirs) {
        for (final File file in _dartFiles(dir)) {
          if (file.path.endsWith('static_guard_test.dart')) continue;
          for (final String hit in _matches(_readSource(file.path), forbidden)) {
            violations.add('${file.path}: $hit');
          }
        }
      }
      expect(violations, isEmpty, reason: violations.join('\n'));
    });

    test('面板/计划/流程模型不直接 import core/bridge，只有 gateway 接缝可以', () {
      final List<String> violations = <String>[];
      final List<String> sources = <String>[
        ..._dartFiles('lib/features/assistant/panel').map((File f) => f.path),
        ..._dartFiles('lib/features/plans').map((File f) => f.path),
        'lib/features/workflows/workflow_models.dart',
      ];
      for (final String path in sources) {
        final String source = _readSource(path);
        if (source.contains('core/bridge/') ||
            source.contains('bridge_client_adapter.dart') ||
            source.contains('bridge_client_api.dart')) {
          violations.add('$path 直接 import 了桥接实现');
        }
      }
      expect(violations, isEmpty, reason: violations.join('\n'));
    });

    test('gateway 只通过 BridgeClientAdapter 接缝接入生产实现', () {
      final String source = _readSource(
        'lib/features/workflows/workflow_gateway.dart',
      );
      expect(source.contains('api is BridgeClientAdapter'), isTrue);
      expect(source.contains('BridgeWorkflowGateway(api.client)'), isTrue);
      expect(source.contains('UnavailableWorkflowGateway'), isTrue);
      expect(
        RegExp(r'\bBridgeClientAdapter\b').allMatches(source).length,
        greaterThanOrEqualTo(2),
      );
    });

    test('面板复用共享 notifier/状态，不重复定义工作台与对话状态类', () {
      final List<String> violations = <String>[];
      final RegExp duplicated = RegExp(
        r'\bclass\s+(AiTaggingNotifier|AiTaggingState|ImportWorkbenchNotifier|'
        r'ImportWorkbenchState|AssistantConversationsNotifier|'
        r'AssistantSessionNotifier)\b',
      );
      for (final File file in _dartFiles('lib/features/assistant/panel')) {
        final String source = _readSource(file.path);
        for (final String hit in _matches(source, duplicated)) {
          violations.add('${file.path}: $hit');
        }
      }
      expect(violations, isEmpty, reason: violations.join('\n'));
      final String workbench = _readSource(
        'lib/features/assistant/panel/assistant_workbench_tab.dart',
      );
      expect(
        workbench.contains('features/import/import_workbench_notifier.dart'),
        isTrue,
        reason: '工作台页必须复用共享的 ImportWorkbenchNotifier（见 import_workbench_notifier.dart）',
      );
      expect(
        workbench.contains('features/ai_tagging/ai_tagging_notifier.dart'),
        isTrue,
        reason: '工作台页必须复用共享的 AiTaggingNotifier（见 ai_tagging_notifier.dart）',
      );
      final String pending = _readSource(
        'lib/features/assistant/panel/pending_plans_controller.dart',
      );
      expect(
        pending.contains('features/assistant/chat/assistant_providers.dart'),
        isTrue,
        reason: '待审计划控制器必须复用共享的 assistantGatewayProvider 与对话状态',
      );
      final String injection = _readSource(
        'lib/features/assistant/panel/workflow_prompt_injection.dart',
      );
      expect(
        injection.contains('../chat/assistant_providers.dart'),
        isTrue,
        reason: '流程输入清单注入必须写回共享的对话草稿状态',
      );
    });
  });
}
