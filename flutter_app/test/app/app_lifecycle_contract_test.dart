import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/app/window_chrome.dart';
import 'package:teacell_ai_media_manager/core/contracts/contracts.dart';

void main() {
  group('AppLifecycleContract 替身', () {
    test('FakeAppLifecycleContract 记录 shutdown 次数并支持钩子', () async {
      var hookCalls = 0;
      final fake = FakeAppLifecycleContract(
        onShutdown: () async => hookCalls++,
      );
      expect(fake.wasShutdown, isFalse);
      await fake.shutdown();
      await fake.shutdown();
      expect(fake.shutdownCalls, 2);
      expect(fake.wasShutdown, isTrue);
      expect(hookCalls, 2);
    });
  });

  group('TeaWindowCloseHandler（onWindowClose 只依赖 AppLifecycleContract）', () {
    test('关闭请求先 await shutdown，再 completeClose', () async {
      final events = <String>[];
      final shutdownGate = Completer<void>();
      final lifecycle = FakeAppLifecycleContract(
        onShutdown: () async {
          events.add('shutdown-start');
          await shutdownGate.future;
          events.add('shutdown-end');
        },
      );
      final handler = TeaWindowCloseHandler(lifecycle: lifecycle);

      final pending = handler.onWindowClose(
        completeClose: () async => events.add('complete-close'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(events, <String>['shutdown-start']);
      expect(handler.isShutdownStarted, isTrue);

      shutdownGate.complete();
      await pending;
      expect(events, <String>[
        'shutdown-start',
        'shutdown-end',
        'complete-close',
      ]);
      expect(lifecycle.shutdownCalls, 1);
    });

    test('并发重复关闭共享一次 shutdown，但每个请求都会收到 completeClose', () async {
      final shutdownGate = Completer<void>();
      final lifecycle = FakeAppLifecycleContract(
        onShutdown: () => shutdownGate.future,
      );
      final handler = TeaWindowCloseHandler(lifecycle: lifecycle);
      var completed = 0;

      final first = handler.onWindowClose(
        completeClose: () async => completed++,
      );
      final second = handler.onWindowClose(
        completeClose: () async => completed++,
      );
      await Future<void>.delayed(Duration.zero);
      expect(completed, 0);
      expect(lifecycle.shutdownCalls, 1);

      shutdownGate.complete();
      await Future.wait(<Future<void>>[first, second]);
      expect(lifecycle.shutdownCalls, 1);
      expect(completed, 2);
    });

    test('shutdown 抛错时仍执行 completeClose 并向外报告失败', () async {
      var completeCalls = 0;
      final lifecycle = FakeAppLifecycleContract(
        onShutdown: () async => throw StateError('shutdown failed'),
      );
      final handler = TeaWindowCloseHandler(lifecycle: lifecycle);

      await expectLater(
        handler.onWindowClose(
          completeClose: () async => completeCalls++,
        ),
        throwsA(isA<StateError>()),
      );
      expect(completeCalls, 1);
      expect(lifecycle.shutdownCalls, 1);
    });
  });
}
