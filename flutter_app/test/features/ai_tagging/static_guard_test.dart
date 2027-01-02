import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/ai_tagging/ai_tagging_gateway.dart';

const List<String> _libDir = <String>['lib/features/ai_tagging'];
const List<String> _testDir = <String>['test/features/ai_tagging'];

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
  group('ai_tagging 静态守则', () {
    test('功能代码与测试不依赖 frb_generated / src/rust、不做平台探测、无硬编码颜色', () {
      final List<String> violations = <String>[];
      final RegExp forbidden = RegExp(
        r'frb_generated|src/rust/|Platform\.is(?:Windows|MacOS|Linux|Fuchsia|Android|IOS)'
        r'|Color\(\s*0x|\bColors\.|\bColor\.from|dart:io',
      );
      for (final String dir in _libDir) {
        for (final File file in _dartFiles(dir)) {
          final String source = _readSource(file.path);
          for (final Match match in forbidden.allMatches(source)) {
            final int line =
                '\n'.allMatches(source.substring(0, match.start)).length + 1;
            violations.add('${file.path}:$line -> ${match.group(0)}');
          }
        }
      }
      expect(violations, isEmpty, reason: violations.join('\n'));
    });

    test('测试代码不依赖 frb_generated / src/rust、不做平台探测、无硬编码颜色', () {
      final List<String> violations = <String>[];
      final RegExp forbidden = RegExp(
        r'frb_generated|src/rust/|Platform\.is(?:Windows|MacOS|Linux|Fuchsia|Android|IOS)'
        r'|Color\(\s*0x|\bColors\.|\bColor\.from',
      );
      for (final String dir in _testDir) {
        for (final File file in _dartFiles(dir)) {
          if (file.path.endsWith('static_guard_test.dart')) continue;
          final String source = _readSource(file.path);
          for (final Match match in forbidden.allMatches(source)) {
            final int line =
                '\n'.allMatches(source.substring(0, match.start)).length + 1;
            violations.add('${file.path}:$line -> ${match.group(0)}');
          }
        }
      }
      expect(violations, isEmpty, reason: violations.join('\n'));
    });

    test('页面与模型不直接 import core/bridge 或调用 invoke', () {
      final List<String> violations = <String>[];
      const List<String> guarded = <String>[
        'lib/features/ai_tagging/ai_tagging_page.dart',
        'lib/features/ai_tagging/ai_tagging_models.dart',
      ];
      for (final String path in guarded) {
        final String source = _readSource(path);
        if (source.contains('core/bridge/') ||
            source.contains('src/rust/') ||
            source.contains('frb_generated') ||
            RegExp(r'\.invoke\s*\(').hasMatch(source) ||
            RegExp(r'\binvoke\s*\(').hasMatch(source)) {
          violations.add(path);
        }
      }
      expect(violations, isEmpty, reason: violations.join(', '));
    });

    test('BridgeAiTaggingGateway 只经 ai_tagging / plans_ops / tags / settings 域适配器', () {
      final String source =
          _readSource('lib/features/ai_tagging/ai_tagging_gateway.dart');
      expect(source, contains('class BridgeAiTaggingGateway'));
      expect(source, contains('if (api is BridgeClientAdapter)'));
      expect(source, contains('return BridgeAiTaggingGateway(api.client)'));
      expect(source, contains('client.settingsBridge.listAiConnections('));
      expect(source, contains('client.settingsBridge.getAiUsageBindings('));
      expect(source, contains('client.settingsBridge.setAiUsageBinding('));
      expect(source, contains('client.tagsBridge.listAllTagFacets('));
      expect(source, contains('client.tagsBridge.restoreTagFacet('));
      expect(source, contains('client.tagsBridge.deactivateTagFacet('));
      expect(source, contains('client.aiTaggingBridge.aiCreateBatch('));
      expect(source, contains('client.aiTaggingBridge.aiPrepareBatch('));
      expect(source, contains('client.plansOpsBridge.approvePlan('));
      expect(source, contains('client.aiTaggingBridge.aiSubmitTaggingPlan('));
      expect(source, contains('client.aiTaggingBridge.aiStartTagging('));
      expect(source, contains('client.aiTaggingBridge.aiCancelBatch('));
      expect(source, contains('client.aiTaggingBridge.aiListBatches('));
      expect(source, contains('client.aiTaggingBridge.aiListSuggestions('));
      expect(source, contains('client.aiTaggingBridge.aiListSuggestionItems('));
      expect(source, contains('client.aiTaggingBridge.aiDecideSuggestionItem('));
      expect(source, contains('client.aiTaggingBridge.aiConfirmSuggestion('));
      expect(source, contains('client.aiTaggingBridge.aiRestoreSuggestion('));
      expect(source, contains('client.aiTaggingBridge.aiRejectSuggestion('));
      expect(source, contains('client.aiTaggingBridge.aiApplyTags('));
      expect(source, contains('client.aiTaggingBridge.aiConfirmAll('));
      expect(source, isNot(contains('frb_generated')));
      expect(source, isNot(contains('src/rust/')));
      expect(
        RegExp(r'\.invoke\s*\(').hasMatch(source),
        isFalse,
        reason: 'BridgeAiTaggingGateway 不得绕过域适配器直接 invoke',
      );
    });

    test('UnavailableAiTaggingGateway 所有调用按 INVALID_RESPONSE 失败', () async {
      const UnavailableAiTaggingGateway gateway =
          UnavailableAiTaggingGateway();
      final List<Future<Object?> Function()> calls =
          <Future<Object?> Function()>[
            gateway.listConnections,
            gateway.getUsageBindings,
            () => gateway.setUsageBinding('tagging', 'conn-1'),
            gateway.listAllTagFacets,
            () => gateway.setFacetActive('mood', true),
            () => gateway.createBatch(const <int>[1]),
            () => gateway.prepareBatch(batchId: 1, limit: 5),
            () => gateway.approvePlan(planRef: 'p', reviewRef: 'r'),
            () => gateway.submitTaggingPlan(planRef: 'p', idempotencyKey: 'k'),
            () => gateway.startTagging(operationId: 'o', stepId: 's'),
            () => gateway.cancelBatch(1),
            gateway.listBatches,
            () => gateway.listSuggestions(1),
            () => gateway.listSuggestionItems(1),
            () => gateway.decideSuggestionItem(itemId: 1, decision: 'accepted'),
            () => gateway.confirmSuggestion(
              id: 1,
              tags: const <String, List<String>>{},
            ),
            () => gateway.restoreSuggestion(1),
            () => gateway.rejectSuggestion(1),
            () => gateway.applyTags(
              assetIds: const <int>[1],
              tags: const <String, List<String>>{},
            ),
            () => gateway.confirmAll(1),
          ];
      for (final Future<Object?> Function() call in calls) {
        await expectLater(
          call(),
          throwsA(
            isA<BridgeFailure>().having(
              (BridgeFailure error) => error.code,
              'code',
              TeaErrorCodes.invalidResponse,
            ),
          ),
        );
      }
    });

    test('Notifier 契约 facade 与共享快照 provider 指向同一 Notifier 实例', () {
      final String source =
          _readSource('lib/features/ai_tagging/ai_tagging_notifier.dart');
      expect(
        source,
        contains('ref.watch(aiTaggingProvider.notifier)'),
      );
      expect(source, contains('aiTaggingProvider.select('));
      expect(source, contains('state.contractSnapshot'));
      expect(source, contains('implements AiTaggingContract'));
    });
  });
}
