import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/app/app_shell.dart' show TeaShell;
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_providers.dart'
    show assistantGatewayProvider, assistantRetryDelayProvider;
import 'package:teacell_ai_media_manager/features/floating_assistant/floating_assistant.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_backend.dart'
    show libraryBackendProvider;
import 'package:teacell_ai_media_manager/features/library/grid/library_models.dart'
    show LibraryAsset;
import 'package:teacell_ai_media_manager/features/library/handoff/handoff.dart'
    show handoffGatewayProvider;
import 'package:teacell_ai_media_manager/features/library/trash/trash.dart'
    show trashGatewayProvider;

import '../features/assistant/chat/assistant_test_support.dart'
    show FakeAssistantGateway;
import '../features/library/grid/support.dart'
    show FakeLibraryBackend, buildAsset;
import '../features/library/handoff/support.dart'
    show FakeHandoffGateway, FakeTrashGateway;
import '../helpers/pump_tea_app.dart';

class _FloatingGateway implements FloatingAssistantSettingsGateway {
  @override
  Future<bool> loadEnabled() async => true;

  @override
  Future<void> saveEnabled(bool enabled) async {}
}

bool _focusInsideKey(Key key) {
  final BuildContext? focused = FocusManager.instance.primaryFocus?.context;
  if (focused is! Element) return false;
  bool inside = false;
  focused.visitAncestorElements((Element ancestor) {
    if (ancestor.widget.key == key) {
      inside = true;
      return false;
    }
    return true;
  });
  return inside;
}

void main() {
  testWidgets('输入框聚焦时页面评级/收藏快捷键不触发，Ctrl+J 只聚焦助手且输入框文本不变', (
    WidgetTester tester,
  ) async {
    final FakeLibraryBackend backend = FakeLibraryBackend(
      assets: <LibraryAsset>[for (int i = 1; i <= 3; i += 1) buildAsset(i)],
    );
    await pumpTeaApp(
      tester,
      overrides: <Override>[
        libraryBackendProvider.overrideWithValue(backend),
        handoffGatewayProvider.overrideWithValue(FakeHandoffGateway()),
        trashGatewayProvider.overrideWithValue(FakeTrashGateway()),
        floatingAssistantSettingsGatewayProvider.overrideWithValue(
          _FloatingGateway(),
        ),
        assistantGatewayProvider.overrideWithValue(FakeAssistantGateway()),
        assistantRetryDelayProvider.overrideWithValue(Duration.zero),
      ],
    );
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(TeaShell)),
    );
    final Finder searchInput = find.descendant(
      of: find.byKey(const ValueKey<String>('library-search')),
      matching: find.byType(EditableText),
    );
    expect(searchInput, findsOneWidget);
    await tester.tap(searchInput);
    await tester.pump();
    await tester.enterText(searchInput, '茶');
    await tester.pump();
    expect(tester.widget<EditableText>(searchInput).controller.text, '茶');

    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pumpAndSettle();
    expect(backend.setRatingCalls, isEmpty);
    expect(backend.setFavoriteCalls, isEmpty);

    final String textBefore = tester
        .widget<EditableText>(searchInput)
        .controller
        .text;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(find.byKey(FloatingAssistantKeys.panel), findsOneWidget);
    expect(container.read(floatingAssistantOpenProvider), isTrue);
    expect(_focusInsideKey(FloatingAssistantKeys.panel), isTrue);
    expect(
      tester.widget<EditableText>(searchInput).controller.text,
      textBefore,
    );
  });
}
