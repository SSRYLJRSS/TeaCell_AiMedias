import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_backend.dart';

import '../../../helpers/fake_bridge_client.dart';

class _StubBridgeClient implements BridgeClient {
  @override
  final AssetsBridge assetsBridge = AssetsBridge();

  @override
  final TagsBridge tagsBridge = TagsBridge();

  @override
  final SelectionsBridge selectionsBridge = SelectionsBridge();

  @override
  final ImportBridge importBridge = ImportBridge();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('LibraryBridges 默认注入', () {
    test('默认 libraryBridgesProvider 复用 bridgeClientProvider 的四个域实例', () {
      final _StubBridgeClient client = _StubBridgeClient();
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          bridgeClientProvider.overrideWithValue(BridgeClientAdapter(client)),
        ],
      );
      addTearDown(container.dispose);

      final LibraryBridges bridges = container.read(libraryBridgesProvider);
      expect(identical(bridges.assets, client.assetsBridge), isTrue);
      expect(identical(bridges.tags, client.tagsBridge), isTrue);
      expect(identical(bridges.selections, client.selectionsBridge), isTrue);
      expect(identical(bridges.imports, client.importBridge), isTrue);
      expect(
        container.read(libraryBackendProvider),
        isA<BridgeLibraryBackend>(),
      );
    });

    test('非 BridgeClientAdapter 注入时提示覆盖 libraryBackendProvider', () {
      final ProviderContainer container = ProviderContainer(
        overrides: <Override>[
          bridgeClientProvider.overrideWithValue(FakeBridgeClient()),
        ],
      );
      addTearDown(container.dispose);

      expect(
        () => container.read(libraryBridgesProvider),
        throwsA(
          predicate<Object?>(
            (Object? error) =>
                error.toString().contains('BridgeClientAdapter') &&
                error.toString().contains('libraryBridgesProvider'),
            'error message mentions BridgeClientAdapter and libraryBridgesProvider',
          ),
        ),
      );
    });
  });
}
