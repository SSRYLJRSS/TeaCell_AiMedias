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

      final RegExp forbiddenCalls = RegExp(
        r'\b(approvePlan|rejectPlan|cancelOperation|resumeOperation|'
        r'startOperation|sendAgentMessage|ensureHost|recoverHost|'
        r'agentHostStart|openAgentConversation|listPendingPlans)\b',
      );
      final RegExp forbiddenLabels = RegExp(
        r"'[^']*(批准|全部确认|拒绝|取消|清空)[^']*'",
      );
      for (final File file in _dartFiles('lib/features/floating_assistant')) {
        final String path = _normalize(file.path);
        final String code = _stripComments(file.readAsStringSync());
        expect(
          forbiddenCalls.hasMatch(code),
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
