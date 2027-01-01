import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void _collectDartFiles(String root, List<File> out) {
  for (final entity in Directory(root).listSync(recursive: true)) {
    if (entity is File && entity.path.endsWith('.dart')) {
      out.add(entity);
    }
  }
}

String _normalize(String path) => path.replaceAll('\\', '/');

/// 去掉行注释后再做静态正则扫描，避免文档注释里的示例触发误报。
String _codeOnly(String line) {
  final commentStart = line.indexOf('//');
  return commentStart < 0 ? line : line.substring(0, commentStart);
}

void main() {
  group('静态守则', () {
    test('lib/ 除 lib/core/theme/ 外零硬编码颜色（Color(0x / Colors.）', () {
      final files = <File>[];
      _collectDartFiles('lib', files);
      final offenders = <String>[];
      final colorHex = RegExp(r'Color\(\s*0x');
      final colorsDot = RegExp(r'\bColors\.');
      for (final file in files) {
        final path = _normalize(file.path);
        if (path.contains('lib/core/theme/')) continue;
        final lines = file.readAsLinesSync();
        for (var index = 0; index < lines.length; index++) {
          final line = _codeOnly(lines[index]);
          if (colorHex.hasMatch(line) || colorsDot.hasMatch(line)) {
            offenders.add('$path:${index + 1}: ${line.trim()}');
          }
        }
      }
      expect(offenders, isEmpty, reason: offenders.join('\n'));
    });

    test('lib/ 无 Platform.is* OS 探测；window_manager 只在系统窗口适配层引入', () {
      final files = <File>[];
      _collectDartFiles('lib', files);
      final osProbe = RegExp(r'Platform\.is(Windows|MacOS|Linux|Fuchsia)');
      final windowManagerImport = RegExp(r'package:window_manager/');
      final osOffenders = <String>[];
      final importers = <String>[];
      for (final file in files) {
        final path = _normalize(file.path);
        final lines = file.readAsLinesSync();
        for (var index = 0; index < lines.length; index++) {
          final line = _codeOnly(lines[index]);
          if (osProbe.hasMatch(line)) {
            osOffenders.add('$path:${index + 1}: ${line.trim()}');
          }
          if (windowManagerImport.hasMatch(line)) {
            importers.add(path);
          }
        }
      }
      expect(osOffenders, isEmpty, reason: osOffenders.join('\n'));
      expect(
        importers.toSet().toList(),
        <String>['lib/app/system_window_chrome.dart'],
        reason: 'widget 测试不得被迫加载原生窗口插件',
      );
    });

    test('三端 runner 身份、窗口参数、图标与桥接钩子落点齐全', () {
      String read(String path) => File(path).readAsStringSync();

      // Windows: 二进制名、窗题「茶馆」(\u8336\u9986)、1280×800、最小 960×640、桥接钩子。
      final winCmake = read('windows/CMakeLists.txt');
      expect(winCmake, contains('set(BINARY_NAME "teacell_ai_media_manager")'));
      final winMain = read('windows/runner/main.cpp');
      expect(winMain, contains('Win32Window::Size size(1280, 800);'));
      expect(winMain, contains(r'L"\u8336\u9986"'));
      final win32Window = read('windows/runner/win32_window.cpp');
      expect(win32Window, contains('WM_GETMINMAXINFO'));
      expect(win32Window, contains('kMinWindowWidth = 960'));
      expect(win32Window, contains('kMinWindowHeight = 640'));
      final winRunnerCmake = read('windows/runner/CMakeLists.txt');
      expect(
        winRunnerCmake,
        contains(
          r'include("${CMAKE_CURRENT_LIST_DIR}/teacell_bridge.cmake" OPTIONAL)',
        ),
      );
      expect(File('windows/runner/resources/app_icon.ico').existsSync(), isTrue);
      expect(
        File('windows/runner/resources/app_icon.ico').lengthSync(),
        greaterThan(1000),
      );

      // Linux: 二进制名、应用 ID、1280×800、最小 960×640、茶馆图标、桥接钩子。
      final linuxCmake = read('linux/CMakeLists.txt');
      expect(linuxCmake, contains('set(BINARY_NAME "teacell_ai_media_manager")'));
      expect(linuxCmake, contains('set(APPLICATION_ID "com.bagertea.aimdeias")'));
      expect(
        linuxCmake,
        contains(
          r'include("${CMAKE_CURRENT_LIST_DIR}/teacell_bridge.cmake" OPTIONAL)',
        ),
      );
      expect(linuxCmake, contains('runner/resources/tea_icon.png'));
      final linuxApp = read('linux/runner/my_application.cc');
      expect(linuxApp, contains('gtk_window_set_default_size(window, 1280, 800);'));
      expect(linuxApp, contains('gtk_window_set_title(window, "茶馆");'));
      expect(linuxApp, contains('geometry.min_width = 960;'));
      expect(linuxApp, contains('geometry.min_height = 640;'));
      expect(linuxApp, contains('tea_icon.png'));
      expect(File('linux/runner/resources/tea_icon.png').existsSync(), isTrue);

      // macOS: 应用名、bundle id、窗题、1280×800、最小 960×640、桥接钩子与图标集。
      final macInfo = read('macos/Runner/Configs/AppInfo.xcconfig');
      expect(macInfo, contains('PRODUCT_NAME = teacell_ai_media_manager'));
      expect(
        macInfo,
        contains('PRODUCT_BUNDLE_IDENTIFIER = com.bagertea.aimdeias'),
      );
      final macWindow = read('macos/Runner/MainFlutterWindow.swift');
      expect(macWindow, contains('self.title = "茶馆"'));
      expect(macWindow, contains('NSSize(width: 1280, height: 800)'));
      expect(macWindow, contains('minSize = NSSize(width: 960, height: 640)'));
      final macProject = read('macos/Runner.xcodeproj/project.pbxproj');
      expect(macProject, contains(r'$SRCROOT/Runner/teacell_bridge.sh'));
      for (final size in <int>[16, 32, 64, 128, 256, 512, 1024]) {
        expect(
          File(
            'macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_$size.png',
          ).existsSync(),
          isTrue,
          reason: 'macOS AppIcon $size 缺失',
        );
      }
      expect(File('assets/brand/tea_icon.png').existsSync(), isTrue);
    });

    test('pubspec 身份版本、锁文件与已批准依赖白名单', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, contains('name: teacell_ai_media_manager'));
      expect(pubspec, contains('version: 1.0.2+'));
      expect(pubspec, contains('flutter_rust_bridge: 2.13.0'));
      expect(pubspec, contains('material_ui: ^1.14.0'));
      expect(pubspec, contains('assets/brand/tea_icon.png'));
      for (final dependency in <String>[
        'flutter_riverpod',
        'window_manager',
        'desktop_drop',
        'media_kit',
        'media_kit_video',
        'media_kit_libs_windows_video',
        'media_kit_libs_macos_video',
        'media_kit_libs_linux',
        'gpt_markdown',
        'flutter_math_fork',
        're_highlight',
        'intl',
      ]) {
        expect(
          RegExp('^  $dependency:', multiLine: true).hasMatch(pubspec),
          isTrue,
          reason: '$dependency 未在 pubspec 声明',
        );
      }
      expect(pubspec.contains('flutter_lints'), isFalse);
      expect(File('pubspec.lock').existsSync(), isTrue);
      final lock = File('pubspec.lock').readAsStringSync();
      expect(lock, contains('flutter_rust_bridge:'));
      expect(lock, contains('version: "2.13.0"'));
      expect(lock, contains('material_ui:'));
    });
  });
}
