import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/features/viewer/viewer_models.dart';

void main() {
  group('viewerLooksLikeVideo', () {
    test('按 MIME 判断（大小写不敏感）', () {
      expect(viewerLooksLikeVideo(mimeType: 'video/mp4'), isTrue);
      expect(viewerLooksLikeVideo(mimeType: 'VIDEO/MOV'), isTrue);
      expect(viewerLooksLikeVideo(mimeType: 'image/jpeg'), isFalse);
    });

    test('按时长正数判断', () {
      expect(viewerLooksLikeVideo(durationMs: 1), isTrue);
      expect(viewerLooksLikeVideo(durationMs: 0), isFalse);
      expect(viewerLooksLikeVideo(durationMs: -5), isFalse);
    });

    test('按扩展名判断（支持带点与大小写）', () {
      expect(viewerLooksLikeVideo(fileExt: 'mp4'), isTrue);
      expect(viewerLooksLikeVideo(fileExt: '.MOV'), isTrue);
      expect(viewerLooksLikeVideo(fileExt: 'webm'), isTrue);
      expect(viewerLooksLikeVideo(fileExt: 'jpg'), isFalse);
      expect(viewerLooksLikeVideo(fileExt: ''), isFalse);
      expect(viewerLooksLikeVideo(), isFalse);
    });
  });

  group('viewerJsonMap', () {
    test('接受 Map<String, Object?> 与泛型 Map，忽略非字符串键', () {
      expect(viewerJsonMap(<String, Object?>{'a': 1}, 'x'), <String, Object?>{'a': 1});
      final Map<Object?, Object?> raw = <Object?, Object?>{'a': 2, 3: 'bad'};
      expect(viewerJsonMap(raw, 'x'), <String, Object?>{'a': 2});
    });

    test('非 Map 抛 FormatException', () {
      expect(() => viewerJsonMap(<Object?>[], 'x'), throwsFormatException);
      expect(() => viewerJsonMap('nope', 'x'), throwsFormatException);
    });
  });

  group('ViewerAsset.fromJson', () {
    test('解析完整 camelCase 字段', () {
      final ViewerAsset asset = ViewerAsset.fromJson(<String, Object?>{
        'id': 7,
        'filePath': 'C:/lib/a.jpg',
        'fileName': 'a.jpg',
        'fileExt': 'jpg',
        'fileSize': 2048,
        'mimeType': 'image/jpeg',
        'width': 4000,
        'height': 3000,
        'durationMs': null,
        'videoCodec': null,
        'audioCodec': null,
        'takenAt': 1700000000000,
        'createdAt': 1700000001000,
        'modifiedAt': 1700000002000,
        'hash': 'abc',
        'placeholderPath': '/p/a.jpg',
        'hdThumbnailPath': '/hd/a.jpg',
        'camera': 'Sony A7',
        'lens': '50mm',
        'iso': 400,
        'aperture': 2.8,
        'shutter': '1/250',
        'focal': 50.0,
        'mediaKind': 'image',
        'containerFormat': null,
        'videoProfile': null,
        'pixelFormat': 'yuv420p',
        'bitDepth': 8,
        'frameRate': 0,
        'videoBitRate': null,
        'colorRange': 'tv',
        'colorSpace': 'srgb',
        'colorTransfer': 'iec61966-2-1',
        'colorPrimaries': 'bt709',
        'audioSampleRate': null,
        'audioChannels': null,
        'audioLayout': null,
        'rotation': 90,
        'mediaMetadataJson': '{"ffprobe":true}',
        'metadataVersion': 2,
        'metadataScannedAt': 1700000003000,
        'metadataError': null,
        'palette': <Object?>[
          <String, Object?>{
            'hex': '#112233',
            'r': 17,
            'g': 34,
            'b': 51,
            'ratio': 0.5,
          },
        ],
        'dominantHue': 210.0,
        'dominantSat': 0.4,
        'dominantLum': 0.3,
        'contentDescription': '一句话描述',
        'latitude': 31.2304,
        'longitude': 121.4737,
        'favorite': 1,
        'rating': 4,
        'userRotation': 90,
        'phash': 'ph',
        'tags': <Object?>[
          <String, Object?>{
            'id': 3,
            'name': '城市',
            'facetKey': 'scene',
            'path': '场景/城市',
            'aliases': <Object?>['都市'],
            'isSystem': false,
          },
        ],
      });
      expect(asset.id, 7);
      expect(asset.filePath, 'C:/lib/a.jpg');
      expect(asset.fileName, 'a.jpg');
      expect(asset.width, 4000);
      expect(asset.height, 3000);
      expect(asset.camera, 'Sony A7');
      expect(asset.iso, 400);
      expect(asset.aperture, 2.8);
      expect(asset.shutter, '1/250');
      expect(asset.focal, 50.0);
      expect(asset.rotation, 90);
      expect(asset.mediaMetadataJson, '{"ffprobe":true}');
      expect(asset.metadataVersion, 2);
      expect(asset.metadataError, isNull);
      expect(asset.palette.single.hex, '#112233');
      expect(asset.contentDescription, '一句话描述');
      expect(asset.hasLocation, isTrue);
      expect(asset.latitude, closeTo(31.2304, 1e-9));
      expect(asset.isFavorite, isTrue);
      expect(asset.rating, 4);
      expect(asset.isVideo, isFalse);
      expect(asset.tags.single.name, '城市');
      expect(asset.tags.single.displayLabel, '场景/城市');
    });

    test('缺省字段容错，空内容描述默认空串', () {
      final ViewerAsset asset = ViewerAsset.fromJson(<String, Object?>{'id': 9});
      expect(asset.id, 9);
      expect(asset.fileName, '');
      expect(asset.contentDescription, '');
      expect(asset.favorite, 0);
      expect(asset.rating, 0);
      expect(asset.tags, isEmpty);
      expect(asset.palette, isEmpty);
      expect(asset.hasLocation, isFalse);
    });
  });

  group('ViewerAsset', () {
    test('stub 构造与类型判断', () {
      final ViewerAsset stub = ViewerAsset.stub(12);
      expect(stub.id, 12);
      expect(stub.fileName, '#12');
      expect(stub.isVideo, isFalse);

      const ViewerAsset video = ViewerAsset(
        id: 1,
        mimeType: 'video/mp4',
        durationMs: 5000,
      );
      expect(video.isVideo, isTrue);
      const ViewerAsset byExt = ViewerAsset(id: 2, fileExt: 'mov');
      expect(byExt.isVideo, isTrue);
      const ViewerAsset byDuration = ViewerAsset(id: 3, durationMs: 10);
      expect(byDuration.isVideo, isTrue);
    });

    test('copyWith 只更新评级 / 收藏 / 标签 / 描述 / 路径等', () {
      const ViewerAsset base = ViewerAsset(
        id: 5,
        fileName: 'a.jpg',
        rating: 1,
        favorite: 0,
        contentDescription: '旧',
      );
      final ViewerAsset next = base.copyWith(
        rating: 4,
        favorite: 1,
        contentDescription: '新',
        tags: const <ViewerTag>[
          ViewerTag(id: 1, name: 'A', facetKey: 'custom'),
        ],
        filePath: 'C:/b.jpg',
        mediaMetadataJson: '{}',
      );
      expect(next.id, 5);
      expect(next.fileName, 'a.jpg');
      expect(next.rating, 4);
      expect(next.favorite, 1);
      expect(next.contentDescription, '新');
      expect(next.tags.single.name, 'A');
      expect(next.filePath, 'C:/b.jpg');
      expect(next.mediaMetadataJson, '{}');
      // 原对象不变
      expect(base.rating, 1);
      expect(base.favorite, 0);
      expect(base.contentDescription, '旧');
    });

    test('hasLocation 需要经纬度同时存在', () {
      expect(
        const ViewerAsset(id: 1, latitude: 1.0).hasLocation,
        isFalse,
      );
      expect(
        const ViewerAsset(id: 1, longitude: 2.0).hasLocation,
        isFalse,
      );
      expect(
        const ViewerAsset(id: 1, latitude: 1.0, longitude: 2.0).hasLocation,
        isTrue,
      );
    });
  });

  group('ViewerTag', () {
    test('解析与搜索：名称 / 路径 / 别名（大小写不敏感）', () {
      final ViewerTag tag = ViewerTag.fromJson(<String, Object?>{
        'id': 4,
        'name': '日落',
        'canonicalName': 'ignored',
        'facetKey': 'time',
        'path': '时间/黄金时刻/日落',
        'aliases': <Object?>['黄昏', 'sunset'],
        'isSystem': false,
        'assetCount': 2,
        'totalCount': 5,
      });
      expect(tag.name, '日落');
      expect(tag.facetKey, 'time');
      expect(tag.path, '时间/黄金时刻/日落');
      expect(tag.aliases, <String>['黄昏', 'sunset']);
      expect(tag.assetCount, 2);
      expect(tag.totalCount, 5);
      expect(tag.displayLabel, '时间/黄金时刻/日落');
      expect(tag.matchesQuery(''), isTrue);
      expect(tag.matchesQuery('日'), isTrue);
      expect(tag.matchesQuery('黄金'), isTrue);
      expect(tag.matchesQuery('SUNSET'), isTrue);
      expect(tag.matchesQuery('黄昏'), isTrue);
      expect(tag.matchesQuery('不存在'), isFalse);
    });

    test('无路径时展示名称；缺省 name 回退 #id', () {
      final ViewerTag tag = ViewerTag.fromJson(<String, Object?>{'id': 8});
      expect(tag.name, '#8');
      expect(tag.displayLabel, '#8');
      expect(tag.isSystem, isFalse);
    });

    test('按 id 判等', () {
      const ViewerTag a = ViewerTag(id: 1, name: 'A', facetKey: 'x');
      const ViewerTag b = ViewerTag(id: 1, name: 'B', facetKey: 'y');
      const ViewerTag c = ViewerTag(id: 2, name: 'A', facetKey: 'x');
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a == c, isFalse);
    });
  });

  group('ViewerTagFacet', () {
    test('解析字段与 isActive / isTagKind', () {
      final ViewerTagFacet facet = ViewerTagFacet.fromJson(<String, Object?>{
        'key': 'number',
        'displayName': '评分',
        'description': '数值分面',
        'selectionMode': 'single',
        'inputMode': 'number',
        'maxItems': 1,
        'appliesTo': 'asset',
        'facetKind': 'number',
        'numUnit': '分',
        'numDecimals': 2,
        'isSystem': true,
        'sortOrder': 3,
        'status': 'inactive',
      });
      expect(facet.key, 'number');
      expect(facet.displayName, '评分');
      expect(facet.maxItems, 1);
      expect(facet.facetKind, 'number');
      expect(facet.numUnit, '分');
      expect(facet.numDecimals, 2);
      expect(facet.isSystem, isTrue);
      expect(facet.sortOrder, 3);
      expect(facet.isActive, isFalse);
      expect(facet.isTagKind, isFalse);

      const ViewerTagFacet defaults = ViewerTagFacet(
        key: 'custom',
        displayName: '自定义',
      );
      expect(defaults.isActive, isTrue);
      expect(defaults.isTagKind, isTrue);
    });
  });

  group('ViewerAssetPage', () {
    test('解析 items / total / hasMore / warnings，坏条目被忽略', () {
      final ViewerAssetPage page = ViewerAssetPage.fromJson(<String, Object?>{
        'items': <Object?>[
          <String, Object?>{'id': 1, 'fileName': 'a.jpg'},
          'bad',
          <String, Object?>{'id': 2, 'fileName': 'b.jpg'},
        ],
        'total': 20,
        'hasMore': true,
        'warnings': <Object?>['w1', 2],
      });
      expect(page.items.map((ViewerAsset a) => a.id), <int>[1, 2]);
      expect(page.total, 20);
      expect(page.hasMore, isTrue);
      expect(page.warnings, <String>['w1']);
    });

    test('缺省 items 为空，total 回退条目数', () {
      final ViewerAssetPage page = ViewerAssetPage.fromJson(<String, Object?>{});
      expect(page.items, isEmpty);
      expect(page.total, 0);
      expect(page.hasMore, isFalse);
      expect(page.warnings, isEmpty);
    });
  });

  group('ViewerVideoProxy', () {
    test('ready + 非空 path 才算可用', () {
      const ViewerVideoProxy ready = ViewerVideoProxy(
        assetId: 1,
        variant: 'h264_mp4',
        status: 'ready',
        path: '/p/a.mp4',
      );
      expect(ready.isReady, isTrue);
      expect(ready.isCancelled, isFalse);

      const ViewerVideoProxy noPath = ViewerVideoProxy(
        assetId: 1,
        variant: 'h264_mp4',
        status: 'ready',
      );
      expect(noPath.isReady, isFalse);

      const ViewerVideoProxy failed = ViewerVideoProxy(
        assetId: 1,
        variant: 'h264_mp4',
        status: 'failed',
        path: '/p/a.mp4',
        error: '编码失败',
      );
      expect(failed.isReady, isFalse);
    });

    test('取消状态兼容 canceled / cancelled 两种拼写', () {
      const ViewerVideoProxy a = ViewerVideoProxy(
        assetId: 1,
        variant: 'vp8_webm',
        status: 'canceled',
      );
      const ViewerVideoProxy b = ViewerVideoProxy(
        assetId: 1,
        variant: 'vp8_webm',
        status: 'cancelled',
      );
      expect(a.isCancelled, isTrue);
      expect(b.isCancelled, isTrue);
    });

    test('从 JSON 解析', () {
      final ViewerVideoProxy proxy = ViewerVideoProxy.fromJson(
        <String, Object?>{
          'assetId': 9,
          'variant': 'vp8_webm',
          'status': 'ready',
          'path': '/p/a.webm',
          'error': null,
          'updatedAt': 123,
        },
      );
      expect(proxy.assetId, 9);
      expect(proxy.variant, 'vp8_webm');
      expect(proxy.status, 'ready');
      expect(proxy.path, '/p/a.webm');
      expect(proxy.updatedAt, 123);
      expect(proxy.isReady, isTrue);
    });
  });
}
