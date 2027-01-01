import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/features/viewer/viewer.dart';

class _RecordingAssetsBridge extends AssetsBridge {
  final List<String> order = <String>[];
  final Map<String, List<Map<String, Object?>>> calls =
      <String, List<Map<String, Object?>>>{};
  final Map<String, Object?> results = <String, Object?>{};
  final Map<String, Object> errors = <String, Object>{};

  Future<Object?> _handle(String method, Map<String, Object?> args) async {
    order.add(method);
    calls.putIfAbsent(method, () => <Map<String, Object?>>[]).add(
      Map<String, Object?>.of(args),
    );
    final Object? error = errors[method];
    if (error != null) throw error;
    final Object? result = results[method];
    if (result is Future<Object?>) return result;
    return result;
  }

  @override
  Future<Object?> getAsset([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => _handle('getAsset', args);

  @override
  Future<Object?> listAssets([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => _handle('listAssets', args);

  @override
  Future<Object?> getThumbnail([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => _handle('getThumbnail', args);

  @override
  Future<Object?> ensureVideoProxy([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => _handle('ensureVideoProxy', args);

  @override
  Future<Object?> cancelVideoProxy([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => _handle('cancelVideoProxy', args);

  @override
  Future<Object?> setRating([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => _handle('setRating', args);

  @override
  Future<Object?> setFavorite([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => _handle('setFavorite', args);

  @override
  Future<Object?> rescanAssetMetadata([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => _handle('rescanAssetMetadata', args);

  @override
  Future<Object?> rescanAssetPalette([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => _handle('rescanAssetPalette', args);
}

class _RecordingTagsBridge extends TagsBridge {
  final List<String> order = <String>[];
  final Map<String, List<Map<String, Object?>>> calls =
      <String, List<Map<String, Object?>>>{};
  final Map<String, Object?> results = <String, Object?>{};
  final Map<String, Object> errors = <String, Object>{};

  Future<Object?> _handle(String method, Map<String, Object?> args) async {
    order.add(method);
    calls.putIfAbsent(method, () => <Map<String, Object?>>[]).add(
      Map<String, Object?>.of(args),
    );
    final Object? error = errors[method];
    if (error != null) throw error;
    return results[method];
  }

  @override
  Future<Object?> listTags([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => _handle('listTags', args);

  @override
  Future<Object?> listTagFacets([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => _handle('listTagFacets', args);

  @override
  Future<Object?> createCanonicalTag([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => _handle('createCanonicalTag', args);

  @override
  Future<Object?> assignTags([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => _handle('assignTags', args);

  @override
  Future<Object?> removeTags([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => _handle('removeTags', args);
}

Map<String, Object?> _assetJson(int id) => <String, Object?>{
  'id': id,
  'filePath': 'C:/lib/$id.jpg',
  'fileName': '$id.jpg',
  'fileExt': 'jpg',
  'mimeType': 'image/jpeg',
  'width': 100,
  'height': 200,
  'rating': 2,
  'favorite': 0,
};

void main() {
  late _RecordingAssetsBridge assets;
  late _RecordingTagsBridge tags;
  late BridgeViewerGateway gateway;

  setUp(() {
    assets = _RecordingAssetsBridge();
    tags = _RecordingTagsBridge();
    gateway = BridgeViewerGateway(assets: assets, tags: tags);
  });

  group('资产命令参数与解析', () {
    test('getAsset 传 {id} 并解析返回', () async {
      assets.results['getAsset'] = _assetJson(7);
      final ViewerAsset asset = await gateway.getAsset(7);
      expect(assets.calls['getAsset']!.single, <String, Object?>{'id': 7});
      expect(asset.id, 7);
      expect(asset.fileName, '7.jpg');
      expect(asset.rating, 2);
    });

    test('listAssets 传 {filter:{offset,limit}} 并解析分页', () async {
      assets.results['listAssets'] = <String, Object?>{
        'items': <Object?>[_assetJson(1), _assetJson(2)],
        'total': 9,
        'hasMore': true,
        'warnings': <Object?>['w'],
      };
      final ViewerAssetPage page = await gateway.listAssets(
        offset: 10,
        limit: 50,
      );
      expect(assets.calls['listAssets']!.single, <String, Object?>{
        'filter': <String, Object?>{'offset': 10, 'limit': 50},
      });
      expect(page.items.map((ViewerAsset a) => a.id), <int>[1, 2]);
      expect(page.total, 9);
      expect(page.hasMore, isTrue);
      expect(page.warnings, <String>['w']);
    });

    test('getHdThumbnailPath 传 kind=hd / size 并返回本地路径', () async {
      assets.results['getThumbnail'] = '/cache/hd/7.jpg';
      final String path = await gateway.getHdThumbnailPath(7);
      expect(assets.calls['getThumbnail']!.single, <String, Object?>{
        'assetId': 7,
        'kind': 'hd',
        'size': 1920,
      });
      expect(path, '/cache/hd/7.jpg');

      await gateway.getHdThumbnailPath(8, size: 1280);
      expect(assets.calls['getThumbnail']!.last['size'], 1280);
    });

    test('getHdThumbnailPath 返回非字符串或空串 → invalidResponse', () async {
      assets.results['getThumbnail'] = '';
      await expectLater(
        gateway.getHdThumbnailPath(7),
        throwsA(
          isA<TeaAppError>().having(
            (TeaAppError e) => e.code,
            'code',
            TeaErrorCodes.invalidResponse,
          ),
        ),
      );
      assets.results['getThumbnail'] = 123;
      await expectLater(
        gateway.getHdThumbnailPath(7),
        throwsA(
          isA<TeaAppError>().having(
            (TeaAppError e) => e.code,
            'code',
            TeaErrorCodes.invalidResponse,
          ),
        ),
      );
    });

    test('ensureVideoProxy 传 {assetId,variant} 并解析状态', () async {
      assets.results['ensureVideoProxy'] = <String, Object?>{
        'assetId': 7,
        'variant': 'vp8_webm',
        'status': 'ready',
        'path': '/proxy/7.webm',
        'error': null,
        'updatedAt': 11,
      };
      final ViewerVideoProxy proxy = await gateway.ensureVideoProxy(
        7,
        variant: 'vp8_webm',
      );
      expect(assets.calls['ensureVideoProxy']!.single, <String, Object?>{
        'assetId': 7,
        'variant': 'vp8_webm',
      });
      expect(proxy.isReady, isTrue);
      expect(proxy.path, '/proxy/7.webm');
      expect(proxy.variant, 'vp8_webm');
    });

    test('cancelVideoProxy 传 {assetId,variant}', () async {
      assets.results['cancelVideoProxy'] = null;
      await gateway.cancelVideoProxy(7, variant: 'h264_mp4');
      expect(assets.calls['cancelVideoProxy']!.single, <String, Object?>{
        'assetId': 7,
        'variant': 'h264_mp4',
      });
    });

    test('setRating / setFavorite 传矩列表与值', () async {
      assets.results['setRating'] = 2;
      assets.results['setFavorite'] = 1;
      expect(await gateway.setRating(<int>[1, 2], 4), 2);
      expect(await gateway.setFavorite(<int>[3], true), 1);
      expect(assets.calls['setRating']!.single, <String, Object?>{
        'ids': <int>[1, 2],
        'rating': 4,
      });
      expect(assets.calls['setFavorite']!.single, <String, Object?>{
        'ids': <int>[3],
        'favorite': true,
      });
    });

    test('setFavorite false 传布尔 false', () async {
      await gateway.setFavorite(<int>[3], false);
      expect(assets.calls['setFavorite']!.single['favorite'], false);
    });
  });

  group('标签命令参数与解析', () {
    test('assignTags / removeTags 传 {assetIds,tagIds}', () async {
      await gateway.assignTags(<int>[1, 2], <int>[3, 4]);
      await gateway.removeTags(<int>[1], <int>[3]);
      expect(tags.calls['assignTags']!.single, <String, Object?>{
        'assetIds': <int>[1, 2],
        'tagIds': <int>[3, 4],
      });
      expect(tags.calls['removeTags']!.single, <String, Object?>{
        'assetIds': <int>[1],
        'tagIds': <int>[3],
      });
    });

    test('listTags 展开 TagNode 树为扁平列表', () async {
      tags.results['listTags'] = <Object?>[
        <String, Object?>{
          'tag': <String, Object?>{
            'id': 1,
            'name': '场景',
            'facetKey': 'scene',
            'path': '场景',
            'isSystem': false,
          },
          'children': <Object?>[
            <String, Object?>{
              'tag': <String, Object?>{
                'id': 2,
                'name': '城市',
                'facetKey': 'scene',
                'path': '场景/城市',
                'aliases': <Object?>['都市'],
              },
              'children': <Object?>[],
            },
          ],
        },
        <String, Object?>{
          'tag': <String, Object?>{
            'id': 3,
            'name': '系统',
            'facetKey': 'system',
            'isSystem': true,
          },
          'children': <Object?>[],
        },
      ];
      final List<ViewerTag> list = await gateway.listTags();
      expect(list.map((ViewerTag t) => t.id), <int>[1, 2, 3]);
      expect(list[1].displayLabel, '场景/城市');
      expect(list[1].aliases, <String>['都市']);
      expect(list[2].isSystem, isTrue);
    });

    test('listTagFacets 解析数组并忽略非对象项', () async {
      tags.results['listTagFacets'] = <Object?>[
        <String, Object?>{
          'key': 'scene',
          'displayName': '场景',
          'status': 'active',
          'facetKind': 'tag',
        },
        'bad',
        <String, Object?>{
          'key': 'num',
          'displayName': '数值',
          'status': 'inactive',
          'facetKind': 'number',
        },
      ];
      final List<ViewerTagFacet> facets = await gateway.listTagFacets();
      expect(facets.length, 2);
      expect(facets.first.key, 'scene');
      expect(facets.first.isActive, isTrue);
      expect(facets.last.isActive, isFalse);
      expect(facets.last.isTagKind, isFalse);
    });

    test('listTagFacets 非数组返回空列表', () async {
      tags.results['listTagFacets'] = null;
      expect(await gateway.listTagFacets(), isEmpty);
    });

    test('createCanonicalTag 传 {name,facetKey,parentId:null}', () async {
      tags.results['createCanonicalTag'] = <String, Object?>{
        'id': 21,
        'name': '桥',
        'facetKey': 'custom',
        'path': '桥',
      };
      final ViewerTag tag = await gateway.createCanonicalTag(
        name: '桥',
        facetKey: 'custom',
      );
      expect(tags.calls['createCanonicalTag']!.single, <String, Object?>{
        'name': '桥',
        'facetKey': 'custom',
        'parentId': null,
      });
      expect(tag.id, 21);
      expect(tag.name, '桥');
    });
  });

  group('rescanMetadataAndPalette', () {
    test('依次重扫元数据、色板并重新读取素材', () async {
      assets.results['rescanAssetMetadata'] = null;
      assets.results['rescanAssetPalette'] = null;
      assets.results['getAsset'] = _assetJson(7);
      final ViewerAsset fresh = await gateway.rescanMetadataAndPalette(7);
      expect(assets.order, <String>[
        'rescanAssetMetadata',
        'rescanAssetPalette',
        'getAsset',
      ]);
      expect(assets.calls['rescanAssetMetadata']!.single, <String, Object?>{
        'ids': <int>[7],
        'scope': 'ids',
      });
      expect(assets.calls['rescanAssetPalette']!.single, <String, Object?>{
        'ids': <int>[7],
        'scope': 'ids',
      });
      expect(assets.calls['getAsset']!.single, <String, Object?>{'id': 7});
      expect(fresh.id, 7);
    });
  });

  group('错误映射', () {
    test('桥接 BridgeFailure 保留 code / message 并包装成 TeaAppError', () async {
      assets.errors['setRating'] = const BridgeFailure(
        code: TeaErrorCodes.conflict,
        message: '评级冲突',
        cause: 'busy',
      );
      await expectLater(
        gateway.setRating(<int>[1], 3),
        throwsA(
          isA<TeaAppError>()
              .having((TeaAppError e) => e.code, 'code', TeaErrorCodes.conflict)
              .having((TeaAppError e) => e.message, 'message', '评级冲突')
              .having((TeaAppError e) => e.cause, 'cause', 'busy'),
        ),
      );
    });

    test('标签错误同样保留 code', () async {
      tags.errors['assignTags'] = const BridgeFailure(
        code: TeaErrorCodes.notFound,
        message: '标签不存在',
      );
      await expectLater(
        gateway.assignTags(<int>[1], <int>[9]),
        throwsA(
          isA<TeaAppError>().having(
            (TeaAppError e) => e.code,
            'code',
            TeaErrorCodes.notFound,
          ),
        ),
      );
    });

    test('非 BridgeFailure 意外错误转为 UNEXPECTED 并保留原文', () async {
      assets.errors['getAsset'] = StateError('boom');
      await expectLater(
        gateway.getAsset(1),
        throwsA(
          isA<TeaAppError>()
              .having(
                (TeaAppError e) => e.code,
                'code',
                TeaErrorCodes.unexpected,
              )
              .having((TeaAppError e) => e.message, 'message', contains('boom')),
        ),
      );
    });
  });

  group('BridgeViewerGateway.fromApi', () {
    test('非 BridgeClientAdapter 抛 StateError 且提示覆盖 provider', () {
      expect(
        () => BridgeViewerGateway.fromApi(_NotAdapter()),
        throwsA(
          isA<StateError>().having(
            (StateError e) => e.message,
            'message',
            contains('viewerGatewayProvider'),
          ),
        ),
      );
    });
  });
}

class _NotAdapter implements BridgeClientApi {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
