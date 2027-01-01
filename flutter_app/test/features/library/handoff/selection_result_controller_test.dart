import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/features/library/handoff/handoff.dart';

void main() {
  group('selectionResultProvider', () {
    test('open / close / rememberProgress；close 保留浏览位置', () {
      final ProviderContainer container = ProviderContainer(
        retry: (_, _) => null,
      );
      addTearDown(container.dispose);

      const SelectionResultTarget first = SelectionResultTarget(
        selectionRef: 'sel_1',
        title: '交接的 2 项',
        query: '素材库中的选择',
        conversationRef: 'conv_1',
      );
      const SelectionResultTarget second = SelectionResultTarget(
        selectionRef: 'sel_2',
        title: '交接的 5 项',
        query: '搜索「猫」的结果',
        conversationRef: 'conv_2',
      );

      SelectionResultState state = container.read(selectionResultProvider);
      expect(state.target, isNull);
      expect(state.progressBySelection, isEmpty);

      container.read(selectionResultProvider.notifier).open(first);
      state = container.read(selectionResultProvider);
      expect(state.target, first);

      container
          .read(selectionResultProvider.notifier)
          .rememberProgress(
            'sel_1',
            const SelectionProgress(loadedPages: 2, scrollTop: 140),
          );
      container
          .read(selectionResultProvider.notifier)
          .rememberProgress(
            'sel_2',
            const SelectionProgress(loadedPages: 1, scrollTop: 0),
          );
      container.read(selectionResultProvider.notifier).close();
      state = container.read(selectionResultProvider);
      expect(state.target, isNull);
      expect(
        state.progressBySelection['sel_1'],
        const SelectionProgress(loadedPages: 2, scrollTop: 140),
      );
      expect(
        state.progressBySelection['sel_2'],
        const SelectionProgress(loadedPages: 1, scrollTop: 0),
      );

      container.read(selectionResultProvider.notifier).open(second);
      state = container.read(selectionResultProvider);
      expect(state.target, second);
      expect(
        state.progressBySelection['sel_1'],
        const SelectionProgress(loadedPages: 2, scrollTop: 140),
      );

      // 再次写入同一快照会覆盖旧位置，不影响其他快照。
      container
          .read(selectionResultProvider.notifier)
          .rememberProgress(
            'sel_1',
            const SelectionProgress(loadedPages: 3, scrollTop: 260),
          );
      state = container.read(selectionResultProvider);
      expect(
        state.progressBySelection['sel_1'],
        const SelectionProgress(loadedPages: 3, scrollTop: 260),
      );
      expect(
        state.progressBySelection['sel_2'],
        const SelectionProgress(loadedPages: 1, scrollTop: 0),
      );
    });
  });
}
