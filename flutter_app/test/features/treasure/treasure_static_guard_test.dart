import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const String _featureDir = 'lib/features/treasure';
const String _pagePath = 'lib/features/treasure/treasure_page.dart';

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

void main() {
  group('treasure 静态守则（R09 无扩展点）', () {
    test('不访问后端/平台探测/硬编码颜色/外链与可执行文件入口', () {
      final List<String> violations = <String>[];
      final RegExp forbidden = RegExp(
        r'frb_generated|src/rust/|core/bridge/|Platform\.is(?:Windows|MacOS|Linux|Fuchsia)'
        r'|Color\(\s*0x|\bColors\.|\bColor\.from'
        r'|url_launcher|package:http/|dart:io|dart:html|Process\.|launchUrl'
        r'|WebView|InAppWebView|iframe|<script|HttpClient|Socket',
      );
      for (final File file in _dartFiles(_featureDir)) {
        final String source = _stripComments(file.readAsStringSync());
        for (final Match match in forbidden.allMatches(source)) {
          final int line =
              '\n'.allMatches(source.substring(0, match.start)).length + 1;
          violations.add('${file.path}:$line -> ${match.group(0)}');
        }
      }
      expect(violations, isEmpty, reason: violations.join('\n'));
    });

    test('页面只提供说明与可选设置出口，不含插件列表/安装/输入框等扩展点', () {
      final String source = _stripComments(
        File(_pagePath).readAsStringSync(),
      );
      expect(source, contains('class TreasurePage'));
      expect(source, contains('onOpenSettings'));
      expect('TeaButton('.allMatches(source).length, 1);
      expect(source, isNot(contains('TeaInput')));
      expect(source, isNot(contains('TextField')));
      expect(source, isNot(contains('ListView')));
      expect(source, isNot(contains('GridView')));
      expect(source, isNot(contains('ListTile')));
      expect(source, isNot(contains('InkWell')));
      expect(source, isNot(contains('GestureDetector')));
      expect(source, isNot(contains('onTap')));
      expect(source, isNot(contains('Uri.'))); // 不接受任意 URL
      expect(source, isNot(contains('http://')));
      expect(source, isNot(contains('https://')));
    });
  });
}
