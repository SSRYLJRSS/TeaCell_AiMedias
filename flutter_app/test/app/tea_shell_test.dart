import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/app/app.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';

import 'app_test_support.dart';

void main() {
  group('五项纯文字底栏', () {
    testWidgets('固定顺序渲染 入库/素材库/助手/打标/百宝箱 且无图标', (tester) async {
      await pumpTeaApp(tester, initialTab: TeaTab.library);

      expect(find.byType(TeaBottomBar), findsOneWidget);
      final labels = <String>['入库', '素材库', '助手', '打标', '百宝箱'];
      for (final tab in TeaTab.values) {
        expect(tab.label, labels[tab.index]);
        expect(find.byKey(ValueKey<String>('nav-${tab.id}')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(TeaBottomBar),
            matching: find.text(tab.label),
          ),
          findsOneWidget,
        );
      }
      // 五项等距纯文字，底栏内不出现图标或圆球按钮。
      expect(
        find.descendant(
          of: find.byType(TeaBottomBar),
          matching: find.byType(Icon),
        ),
        findsNothing,
      );
      final xs = TeaTab.values
          .map(
            (tab) => tester
                .getTopLeft(find.byKey(ValueKey<String>('nav-${tab.id}')))
                .dx,
          )
          .toList();
      final sorted = List<double>.of(xs)..sort();
      expect(xs, sorted);
      expect(xs.toSet().length, 5);
    });

    testWidgets('单击底栏逐项切换页面', (tester) async {
      await pumpTeaApp(tester, initialTab: TeaTab.library);
      expect(find.byKey(const ValueKey<String>('page-library')), findsOneWidget);

      for (final tab in <TeaTab>[
        TeaTab.import,
        TeaTab.assistant,
        TeaTab.tagging,
        TeaTab.treasure,
        TeaTab.library,
      ]) {
        await tester.tap(find.byKey(ValueKey<String>('nav-${tab.id}')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(ValueKey<String>('page-${tab.id}')),
          findsOneWidget,
          reason: 'tap ${tab.label}',
        );
        for (final other in TeaTab.values.where((item) => item != tab)) {
          expect(
            find.byKey(ValueKey<String>('page-${other.id}')),
            findsNothing,
            reason: '${other.label} should be hidden when ${tab.label} active',
          );
        }
      }
    });

    testWidgets('单击素材库只切换页面，不误触发超级搜索', (tester) async {
      await pumpTeaApp(tester, initialTab: TeaTab.import);
      await tester.tap(find.byKey(const ValueKey<String>('nav-library')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('page-library')), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('page-super-search')),
        findsNothing,
      );
    });
  });

  group('设置', () {
    testWidgets('顶栏设置进入，返回回到原页面', (tester) async {
      await pumpTeaApp(tester, initialTab: TeaTab.library);

      await tester.tap(find.byKey(const ValueKey<String>('settings-button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('page-settings')),
        findsOneWidget,
      );
      expect(find.text('设置'), findsOneWidget);
      expect(find.text('外观'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('page-library')), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey<String>('settings-back-button')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('page-library')), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('page-settings')),
        findsNothing,
      );
    });

    testWidgets('从打标进入设置，返回回到打标', (tester) async {
      await pumpTeaApp(tester, initialTab: TeaTab.library);
      await tester.tap(find.byKey(const ValueKey<String>('nav-tagging')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('settings-button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('page-settings')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('settings-back-button')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('page-tagging')), findsOneWidget);
    });

    testWidgets('设置页按后端能力显示托管 Ollama 与可用本机助手', (tester) async {
      await pumpTeaApp(
        tester,
        capabilities: windowsCapabilities(
          managedOllama: true,
          agentHost: true,
        ),
      );
      await tester.tap(find.byKey(const ValueKey<String>('settings-button')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('capability-managed-ollama')),
        findsOneWidget,
      );
      expect(find.text('托管 Ollama'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('capability-agent-host-enabled')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('capability-agent-host-disabled')),
        findsNothing,
      );
      expect(find.text('当前平台不可用'), findsNothing);
    });

    testWidgets('设置页隐藏托管 Ollama 并给出本机助手禁用提示', (tester) async {
      await pumpTeaApp(
        tester,
        capabilities: windowsCapabilities(
          managedOllama: false,
          agentHost: false,
        ),
      );
      await tester.tap(find.byKey(const ValueKey<String>('settings-button')));
      await tester.pumpAndSettle();

      expect(find.text('托管 Ollama'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('capability-managed-ollama')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('capability-agent-host-disabled')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('capability-agent-host-enabled')),
        findsNothing,
      );
      expect(find.text('当前平台不可用'), findsOneWidget);
    });

    testWidgets('助手页按能力提示本机助手不可用（非 Windows）', (tester) async {
      await pumpTeaApp(
        tester,
        capabilities: macosCapabilities(),
        initialTab: TeaTab.assistant,
      );
      expect(
        find.textContaining('当前平台不提供本机 AI 助手'),
        findsOneWidget,
      );
      expect(find.textContaining('本机 Agent Host 可用'), findsNothing);
    });
  });

  group('超级搜索入口', () {
    testWidgets('双击底栏「素材库」进入超级搜索，返回回到素材库', (tester) async {
      await pumpTeaApp(tester, initialTab: TeaTab.library);
      await doubleTapKey(tester, const ValueKey<String>('nav-library'));

      expect(
        find.byKey(const ValueKey<String>('page-super-search')),
        findsOneWidget,
      );
      expect(find.text('超级搜索'), findsOneWidget);
      expect(find.text('超级搜索入口已就绪'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('super-search-ai-input')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('super-search-zone-summary')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('super-search-back')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('page-library')), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('page-super-search')),
        findsNothing,
      );
    });

    testWidgets('从其他页双击素材库进入超级搜索，返回落在素材库', (tester) async {
      await pumpTeaApp(tester, initialTab: TeaTab.import);
      await doubleTapKey(tester, const ValueKey<String>('nav-library'));
      expect(
        find.byKey(const ValueKey<String>('page-super-search')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('super-search-back')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('page-library')), findsOneWidget);
    });

    testWidgets('Ctrl+Shift+F 打开超级搜索，Esc 关闭', (tester) async {
      await pumpTeaApp(
        tester,
        capabilities: windowsCapabilities(primaryModifier: PrimaryModifier.ctrl),
        initialTab: TeaTab.library,
      );

      await sendSuperSearchShortcut(
        tester,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      expect(
        find.byKey(const ValueKey<String>('page-super-search')),
        findsOneWidget,
      );
      expect(find.text('Ctrl+Shift+F'), findsOneWidget);
      expect(find.textContaining('⌘'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('page-super-search')), findsNothing);
      expect(find.byKey(const ValueKey<String>('page-library')), findsOneWidget);
    });

    testWidgets('macOS 能力用 ⌘+Shift+F，Ctrl+Shift+F 不触发', (tester) async {
      await pumpTeaApp(
        tester,
        capabilities: macosCapabilities(),
        initialTab: TeaTab.library,
      );

      await sendSuperSearchShortcut(
        tester,
        modifier: LogicalKeyboardKey.controlLeft,
      );
      expect(
        find.byKey(const ValueKey<String>('page-super-search')),
        findsNothing,
      );

      await sendSuperSearchShortcut(
        tester,
        modifier: LogicalKeyboardKey.metaLeft,
      );
      expect(
        find.byKey(const ValueKey<String>('page-super-search')),
        findsOneWidget,
      );
      expect(find.text('⌘+Shift+F'), findsOneWidget);
    });

    testWidgets('Esc 优先关闭超级搜索，再关闭设置', (tester) async {
      await pumpTeaApp(tester);
      await doubleTapKey(tester, const ValueKey<String>('nav-library'));
      expect(
        find.byKey(const ValueKey<String>('page-super-search')),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('page-library')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('settings-button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('page-settings')),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('page-library')), findsOneWidget);
    });

    testWidgets('超搜里打开设置，关闭设置后仍回到超级搜索', (tester) async {
      await pumpTeaApp(tester);
      await doubleTapKey(tester, const ValueKey<String>('nav-library'));
      expect(
        find.byKey(const ValueKey<String>('page-super-search')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey<String>('settings-button')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('page-settings')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('page-super-search')),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('settings-back-button')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('page-super-search')),
        findsOneWidget,
        reason: '从超搜进入设置，返回应回到超搜',
      );

      // Esc 关闭设置同样回到超搜，再按 Esc 才关闭超搜回到素材库。
      await tester.tap(find.byKey(const ValueKey<String>('settings-button')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('page-super-search')),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('page-library')), findsOneWidget);
    });
  });

  group('浅深色切换', () {
    testWidgets('顶栏主题按钮切换浅色/深色并更新语义 Token', (tester) async {
      await pumpTeaApp(tester, initialThemeMode: ThemeMode.light);
      var context = tester.element(
        find.byKey(const ValueKey<String>('page-library')),
      );
      expect(Theme.of(context).brightness, Brightness.light);
      expect(
        Theme.of(context).extension<TeaThemeExtension>(),
        same(TeaThemeExtension.light),
      );
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        TeaThemeExtension.light.bg,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('theme-toggle-button')),
      );
      await tester.pumpAndSettle();
      context = tester.element(
        find.byKey(const ValueKey<String>('page-library')),
      );
      final darkTokens = Theme.of(context).extension<TeaThemeExtension>()!;
      expect(Theme.of(context).brightness, Brightness.dark);
      expect(darkTokens, same(TeaThemeExtension.dark));
      expect(darkTokens.bg, const Color(0xFF191919));
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        TeaThemeExtension.dark.bg,
      );
      // 查看器舞台不随主题翻转。
      expect(darkTokens.stageImage, TeaThemeExtension.light.stageImage);
      expect(darkTokens.stageVideo, TeaThemeExtension.light.stageVideo);

      await tester.tap(
        find.byKey(const ValueKey<String>('theme-toggle-button')),
      );
      await tester.pumpAndSettle();
      context = tester.element(
        find.byKey(const ValueKey<String>('page-library')),
      );
      expect(Theme.of(context).brightness, Brightness.light);
    });

    testWidgets('设置页外观分段可切深色并返回浅色', (tester) async {
      await pumpTeaApp(tester, initialThemeMode: ThemeMode.light);
      await tester.tap(find.byKey(const ValueKey<String>('settings-button')));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('settings-theme-dark')),
      );
      await tester.pumpAndSettle();
      var context = tester.element(
        find.byKey(const ValueKey<String>('page-settings')),
      );
      expect(Theme.of(context).brightness, Brightness.dark);
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        TeaThemeExtension.dark.bg,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('settings-theme-light')),
      );
      await tester.pumpAndSettle();
      context = tester.element(
        find.byKey(const ValueKey<String>('page-settings')),
      );
      expect(Theme.of(context).brightness, Brightness.light);
    });

    testWidgets('可注入初始深色主题', (tester) async {
      await pumpTeaApp(tester, initialThemeMode: ThemeMode.dark);
      final context = tester.element(
        find.byKey(const ValueKey<String>('page-library')),
      );
      expect(Theme.of(context).brightness, Brightness.dark);
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        TeaThemeExtension.dark.bg,
      );
    });
  });

  group('自绘无边框窗口控制', () {
    testWidgets('最小化 / 最大化 / 关闭按钮走 WindowChromeController', (tester) async {
      final chrome = RecordingWindowChrome(
        showsWindowButtons: true,
        supportsResizeHandles: true,
      );
      await pumpTeaApp(tester, chrome: chrome);

      expect(find.byKey(const ValueKey<String>('window-minimize')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('window-minimize')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('window-maximize')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('window-close')));
      await tester.pumpAndSettle();

      expect(chrome.calls, <String>['minimize', 'toggleMaximize', 'close']);
    });

    testWidgets('macOS 风格（保留红绿灯安全区）不渲染自绘窗口按钮', (tester) async {
      final chrome = RecordingWindowChrome(
        showsWindowButtons: false,
        leadingInset: AppIdentity.macosTrafficLightInset,
        supportsResizeHandles: true,
      );
      await pumpTeaApp(tester, chrome: chrome);

      expect(find.byKey(const ValueKey<String>('window-minimize')), findsNothing);
      expect(find.byKey(const ValueKey<String>('window-maximize')), findsNothing);
      expect(find.byKey(const ValueKey<String>('window-close')), findsNothing);
      expect(find.byKey(const ValueKey<String>('settings-button')), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('theme-toggle-button')),
        findsOneWidget,
      );
      // 品牌图标仍在顶栏左侧可见。
      final icon = tester.widget<Image>(
        find.byWidgetPredicate(
          (widget) =>
              widget is Image &&
              widget.semanticLabel == '${AppIdentity.displayName}图标',
        ),
      );
      expect(icon.width, 20);
      expect(icon.height, 20);
    });
  });

  group('三档窗口尺寸无 overflow', () {
    const sizes = <Size>[
      Size(960, 640),
      Size(1366, 768),
      Size(1920, 1080),
    ];

    for (final size in sizes) {
      testWidgets('${size.width.toInt()}×${size.height.toInt()} 五页/设置/超搜无 overflow',
          (tester) async {
        final chrome = RecordingWindowChrome(
          showsWindowButtons: true,
          supportsResizeHandles: true,
        );
        await pumpTeaApp(
          tester,
          chrome: chrome,
          initialTab: TeaTab.import,
          size: size,
        );
        expect(tester.takeException(), isNull);

        for (final tab in TeaTab.values) {
          await tester.tap(find.byKey(ValueKey<String>('nav-${tab.id}')));
          await tester.pumpAndSettle();
          expect(
            find.byKey(ValueKey<String>('page-${tab.id}')),
            findsOneWidget,
          );
          expect(
            tester.takeException(),
            isNull,
            reason: '${tab.label} overflow at ${size.width}×${size.height}',
          );
        }

        await tester.tap(find.byKey(const ValueKey<String>('settings-button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('page-settings')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        await tester.tap(
          find.byKey(const ValueKey<String>('settings-back-button')),
        );
        await tester.pumpAndSettle();

        await doubleTapKey(tester, const ValueKey<String>('nav-library'));
        expect(
          find.byKey(const ValueKey<String>('page-super-search')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('960×640 macOS 红绿灯安全区仍无 overflow', (tester) async {
      final chrome = RecordingWindowChrome(
        showsWindowButtons: false,
        leadingInset: AppIdentity.macosTrafficLightInset,
        supportsResizeHandles: true,
      );
      await pumpTeaApp(
        tester,
        capabilities: macosCapabilities(),
        chrome: chrome,
        size: const Size(960, 640),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey<String>('settings-button')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(
        find.byKey(const ValueKey<String>('settings-back-button')),
      );
      await tester.pumpAndSettle();
      await doubleTapKey(tester, const ValueKey<String>('nav-library'));
      expect(tester.takeException(), isNull);
    });
  });
}
