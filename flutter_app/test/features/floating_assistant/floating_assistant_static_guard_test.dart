import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

List<File> _dartFiles(String dir) {
  final Directory directory = Directory(dir);
  expect(directory.existsSync(), isTrue, reason: '目录不存在: $dir');
  return directory
      .listSync(recursive: true)
      .whereType<File>()
      .where((File file) => file.path.endsWith('.dart'))
      .toList(growable: false);
}

String _stripComments(String source) {
  return source
      .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
      .replaceAll(RegExp(r'//[^\n]*'), '');
}

String _normalize(String path) => path.replaceAll('\\', '/');

/// 规范里禁止出现在库内的助手网关/会话契约方法名。
///
/// `approvePlan\w*` 等前缀形式同时覆盖网关的 `approvePlan(...)` 与会话契约的
/// `approvePlanCard(...)`；`send`/`stop`/`ensureOpen` 是契约方法，不能再用
/// `\b` 卡住后缀。必须对任何标识符前缀（`Plan...`/`Operation...`/`Card`）都命中。
final RegExp forbiddenAssistantCalls = RegExp(
  r'\b(?:approvePlan\w*|rejectPlan\w*|cancelOperation\w*|resumeOperation\w*|'
  r'startOperation\w*|sendAgentMessage|ensureHost|recoverHost|ensureOpen|'
  r'send|stop|agentHostStart|openAgentConversation|listPendingPlans)\b',
);

void main() {
  group('floating_assistant 静态守则', () {
    test('不依赖 frb_generated / src/rust / dart:ffi / 文件 IO，不做平台探测与硬编码颜色', () {
      final List<File> files = _dartFiles('lib/features/floating_assistant');
      expect(files, isNotEmpty);
      final RegExp colorHex = RegExp(r'Color\(\s*0x');
      final RegExp colorsDot = RegExp(r'\bColors\.');
      for (final File file in files) {
        final String path = _normalize(file.path);
        final String code = _stripComments(file.readAsStringSync());
        for (final String forbidden in <String>[
          'frb_generated',
          'src/rust',
          'dart:ffi',
          'dart:io',
          'Platform.isWindows',
          'Platform.isMacOS',
          'Platform.isLinux',
        ]) {
          expect(
            code.contains(forbidden),
            isFalse,
            reason: '$path 不应包含 $forbidden',
          );
        }
        expect(colorHex.hasMatch(code), isFalse, reason: '$path 存在硬编码颜色');
        expect(colorsDot.hasMatch(code), isFalse, reason: '$path 存在 Colors.*');
      }
    });

    test('widget 层不直接引用桥接，整个库不调用审批/取消/执行/发送网关或渲染审批类按钮', () {
      final List<String> widgetFiles = <String>[
        'lib/features/floating_assistant/floating_assistant_overlay.dart',
        'lib/features/floating_assistant/floating_assistant_settings_switch.dart',
      ];
      for (final String path in widgetFiles) {
        final File file = File(path);
        expect(file.existsSync(), isTrue, reason: '文件不存在: $path');
        final String code = _stripComments(file.readAsStringSync());
        for (final String forbidden in <String>[
          'core/bridge',
          'bridge_client',
          'bridgeClientProvider',
          'invoke',
        ]) {
          expect(
            code.contains(forbidden),
            isFalse,
            reason: '$path 不应包含 $forbidden',
          );
        }
      }

      final RegExp forbiddenLabels = RegExp(
        r"'[^']*(批准|全部确认|拒绝|取消|清空)[^']*'",
      );
      for (final File file in _dartFiles('lib/features/floating_assistant')) {
        final String path = _normalize(file.path);
        final String code = _stripComments(file.readAsStringSync());
        expect(
          forbiddenAssistantCalls.hasMatch(code),
          isFalse,
          reason: '$path 出现禁止的助手网关方法引用',
        );
        expect(
          forbiddenLabels.hasMatch(code),
          isFalse,
          reason: '$path 出现审批类按钮文案',
        );
      }
    });

    test('守则正则自证：命中网关与契约的实际方法名，且不误伤允许的会话调用', () {
      const List<String> forbiddenSamples = <String>[
        'await contract.approvePlanCard(planId, reviewRef);',
        'await contract.rejectPlanCard(planId, reviewRef);',
        'await contract.cancelOperationCard(operationRef);',
        'await contract.resumeOperationCard(operationRef);',
        'await contract.startOperationCard(operationRef);',
        'await contract.send(conversationRef, text);',
        'await contract.stop(conversationRef);',
        'await contract.ensureOpen(conversationRef);',
        'await gateway.approvePlan(planId, reviewRef);',
        'await gateway.rejectPlan(planId, reviewRef);',
        'await gateway.cancelOperation(operationRef);',
        'await gateway.resumeOperation(operationRef);',
        'await gateway.startOperation(operationRef);',
        'await gateway.sendAgentMessage(conversationRef, text);',
        'await gateway.listPendingPlans();',
        'await contract.ensureHost();',
        'await contract.recoverHost();',
        'await gateway.agentHostStart(recoverStrandedHost: true);',
        'await gateway.openAgentConversation(ref, mode, permission);',
      ];
      for (final String sample in forbiddenSamples) {
        expect(
          forbiddenAssistantCalls.hasMatch(sample),
          isTrue,
          reason: '守则正则漏掉：$sample',
        );
      }

      // 允许的会话契约调用（open/hydrate）不能被误伤。
      for (final String allowed in <String>[
        'await contract.open(target);',
        'await contract.hydrate(target);',
        'await conversations.select(target);',
      ]) {
        expect(
          forbiddenAssistantCalls.hasMatch(allowed),
          isFalse,
          reason: '守则正则误伤：$allowed',
        );
      }
    });

    test('测试与实现都限定在 floating_assistant 目录内', () {
      final List<File> tests = _dartFiles(
        'test/features/floating_assistant',
      );
      expect(tests, isNotEmpty);
      for (final File file in tests) {
        final String path = _normalize(file.path);
        expect(
          path.contains('test/features/floating_assistant/'),
          isTrue,
          reason: path,
        );
      }
    });
  });
}
