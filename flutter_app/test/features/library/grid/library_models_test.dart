import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_backend.dart';
import 'package:teacell_ai_media_manager/features/library/grid/library_models.dart';

void main() {
  group('JSON 解析护栏', () {
    test('libraryMap 接受字符串键 Map 并拒绝非对象/非字符串键', () {
      expect(
        libraryMap(<String, Object?>{'a': 1}, what: 't'),
        <String, Object?>{'a': 1},
      );
      expect(
        libraryMap(<Object?, Object?>{'b': 2}, what: 't'),
        <String, Object?>{'b': 2},
      );
      expect(
        () => libraryMap(<Object?, Object?>{1: 2}, what: 't'),
        throwsA(
          isA<BridgeFailure>().having(
            (BridgeFailure e) => e.code,
            'code',
            TeaErrorCodes.invalidResponse,
          ),
        ),
      );
      expect(
        () => libraryMap('nope', what: 't'),
        throwsA(
          isA<BridgeFailure>().having(
            (BridgeFailure e) => e.code,
            'code',
            TeaErrorCodes.invalidResponse,
          ),
        ),
      );
    });

    test('libraryList 接受任意 List 并拒绝非数组', () {
      expect(libraryList(<Object?>[1, 'a'], what: 't'), <Object?>[1, 'a']);
      expect(libraryList(<int>[1, 2], what: 't'), <Object?>[1, 2]);
      expect(
        () => libraryList(<String, Object?>{}, what: 't'),
        throwsA(isA<BridgeFailure>()),
      );
    });

    test('标量读取器容忍字符串数字并提供回退', () {
      final Map<String, Object?> json = <String, Object?>{
        's': 'text',
        'i': 7,
        'iStr': '42',
        'iBad': 'x',
        'd': 1.5,
        'dStr': '2.25',
        'dBad': 'y',
        'b': true,
        'bNum': 1,
        'n': null,
      };
      expect(libraryString(json, 's'), 'text');
      expect(libraryString(json, 'missing', fallback: 'fb'), 'fb');
      expect(libraryString(json, 'i', fallback: 'fb'), 'fb');
      expect(libraryNullableString(json, 'n'), isNull);
      expect(libraryInt(json, 'i'), 7);
      expect(libraryInt(json, 'iStr'), 42);
      expect(libraryInt(json, 'iBad', fallback: 3), 3);
      expect(libraryNullableInt(json, 'iStr'), 42);
      expect(libraryNullableInt(json, 'n'), isNull);
      expect(libraryNullableDouble(json, 'd'), 1.5);
      expect(libraryNullableDouble(json, 'dStr'), 2.25);
      expect(libraryNullableDouble(json, 'dBad'), isNull);
      expect(libraryBool(json, 'b'), isTrue);
      expect(libraryBool(json, 'bNum'), isTrue);
      expect(libraryBool(json, 'n', fallback: true), isTrue);
    });
  });

  group('标签 DTO', () {
    test('LibraryTag 解析 camelCase、别名过滤与缺省值', () {
      final LibraryTag tag = LibraryTag.fromJson(<String, Object?>{
        'id': 3,
        'name': '茶室',
        'facetKey': 'scene',
        'parentId': '2',
        'status': 'disabled',
        'isSystem': 1,
        'assetCount': '5',
        'totalCount': 9,
        'aliases': <Object?>['cha', 12, null],
        'path': '场景/茶室',
        'facetEffective': 0,
      });
      expect(tag.id, 3);
      expect(tag.name, '茶室');
      expect(tag.facetKey, 'scene');
      expect(tag.parentId, 2);
      expect(tag.status, 'disabled');
      expect(tag.isSystem, isTrue);
      expect(tag.assetCount, 5);
      expect(tag.totalCount, 9);
      expect(tag.aliases, <String>['cha']);
      expect(tag.path, '场景/茶室');
      expect(tag.facetEffective, isFalse);
      expect(tag.displayPath, '场景/茶室');

      final LibraryTag minimal = LibraryTag.fromJson(<String, Object?>{
        'id': 4,
        'name': '自定义',
        'path': '',
      });
      expect(minimal.facetKey, 'custom');
      expect(minimal.status, 'active');
      expect(minimal.isSystem, isFalse);
      expect(minimal.aliases, isEmpty);
      expect(minimal.facetEffective, isTrue);
      expect(minimal.displayPath, '自定义');
      expect(tag.toJson()['name'], '茶室');
      expect(tag, LibraryTag.fromJson(tag.toJson()));
      expect(tag.hashCode, LibraryTag.fromJson(tag.toJson()).hashCode);
    });

    test('LibraryTagNode 递归解析 children', () {
      final LibraryTagNode node = LibraryTagNode.fromJson(<String, Object?>{
        'tag': <String, Object?>{'id': 1, 'name': '父'},
        'children': <Object?>[
          <String, Object?>{
            'tag': <String, Object?>{'id': 2, 'name': '子'},
          },
        ],
      });
      expect(node.tag.id, 1);
      expect(node.children.length, 1);
      expect(node.children.single.tag.name, '子');
      expect(node.children.single.children, isEmpty);
      expect(
        node,
        LibraryTagNode(
          tag: node.tag,
          children: <LibraryTagNode>[node.children.single],
        ),
      );
    });

    test('LibraryTagFacet 解析排序与缺省显示名', () {
      final LibraryTagFacet facet = LibraryTagFacet.fromJson(<String, Object?>{
        'key': 'mood',
        'sortOrder': 3,
        'isSystem': 1,
      });
      expect(facet.displayName, 'mood');
      expect(facet.sortOrder, 3);
      expect(facet.isSystem, isTrue);
      expect(facet.status, 'active');
    });
  });

  group('素材 DTO', () {
    test('LibraryPaletteSegment 夹断 RGB 并回退 hex', () {
      final LibraryPaletteSegment segment = LibraryPaletteSegment.fromJson(
        <String, Object?>{'r': 300, 'g': -5, 'b': 16, 'ratio': '0.25'},
      );
      expect(segment.r, 255);
      expect(segment.g, 0);
      expect(segment.b, 16);
      expect(segment.hex, '#ff0010');
      expect(segment.ratio, 0.25);
      final LibraryPaletteSegment missingRatio = LibraryPaletteSegment.fromJson(
        <String, Object?>{'hex': '#000000'},
      );
      expect(missingRatio.ratio, 0);
    });

    test('LibraryAsset 解析 palette/tags 与视频判断', () {
      final LibraryAsset asset = LibraryAsset.fromJson(<String, Object?>{
        'id': 11,
        'filePath': 'C:/lib/a.JPG',
        'fileName': 'a.JPG',
        'fileExt': 'JPG',
        'fileSize': 2048,
        'mimeType': 'image/jpeg',
        'width': 1920,
        'height': 1080,
        'createdAt': 100,
        'modifiedAt': 200,
        'favorite': 1,
        'rating': 4,
        'palette': <Object?>[
          <String, Object?>{
            'hex': '#ff0000',
            'r': 255,
            'g': 0,
            'b': 0,
            'ratio': 1,
          },
        ],
        'tags': <Object?>[
          <String, Object?>{'id': 5, 'name': '茶'},
        ],
      });
      expect(asset.id, 11);
      expect(asset.isVideo, isFalse);
      expect(asset.isFavorite, isTrue);
      expect(asset.resolutionLabel, '1920×1080');
      expect(asset.palette.single.hex, '#ff0000');
      expect(asset.tags.single.name, '茶');
      final LibraryAsset mimeVideo = LibraryAsset.fromJson(<String, Object?>{
        'id': 12,
        'filePath': 'C:/lib/x.bin',
        'fileName': 'x.bin',
        'fileExt': 'bin',
        'fileSize': 1,
        'mimeType': 'video/mp4',
        'createdAt': 0,
        'modifiedAt': 0,
      });
      expect(mimeVideo.isVideo, isTrue);
      expect(mimeVideo.resolutionLabel, '');
      final LibraryAsset extVideo = LibraryAsset.fromJson(<String, Object?>{
        'id': 13,
        'filePath': 'C:/lib/x.MOV',
        'fileName': 'x.MOV',
        'fileExt': 'MOV',
        'fileSize': 1,
        'mimeType': 'application/octet-stream',
        'createdAt': 0,
        'modifiedAt': 0,
      });
      expect(extVideo.isVideo, isTrue);
      expect(
        asset,
        LibraryAsset.fromJson(<String, Object?>{
          'id': 11,
          'filePath': 'C:/lib/a.JPG',
          'fileName': 'a.JPG',
          'fileExt': 'JPG',
          'fileSize': 2048,
          'mimeType': 'image/jpeg',
          'width': 1920,
          'height': 1080,
          'createdAt': 100,
          'modifiedAt': 200,
          'favorite': 1,
          'rating': 4,
          'palette': <Object?>[
            <String, Object?>{
              'hex': '#ff0000',
              'r': 255,
              'g': 0,
              'b': 0,
              'ratio': 1,
            },
          ],
          'tags': <Object?>[
            <String, Object?>{'id': 5, 'name': '茶'},
          ],
        }),
      );
    });

    test('LibraryAsset copyWith 只改指定评分/收藏/标签', () {
      final LibraryAsset base = LibraryAsset.fromJson(<String, Object?>{
        'id': 1,
        'fileName': 'a.jpg',
        'createdAt': 1,
        'modifiedAt': 1,
      });
      final LibraryAsset patched = base.copyWith(rating: 5, favorite: 1);
      expect(patched.rating, 5);
      expect(patched.favorite, 1);
      expect(patched.fileName, 'a.jpg');
      expect(base.rating, 0);
      expect(patched == base, isFalse);
    });

    test('LibraryAssetPage 解析 items/total/hasMore/warnings', () {
      final LibraryAssetPage page = LibraryAssetPage.fromJson(<String, Object?>{
        'items': <Object?>[
          <String, Object?>{
            'id': 1,
            'fileName': 'a.jpg',
            'createdAt': 0,
            'modifiedAt': 0,
          },
        ],
        'total': 10,
        'hasMore': 1,
        'warnings': <Object?>['缩略图缺失', 3],
      });
      expect(page.items.single.id, 1);
      expect(page.total, 10);
      expect(page.hasMore, isTrue);
      expect(page.warnings, <String>['缩略图缺失']);
      final LibraryAssetPage empty = LibraryAssetPage.fromJson(
        const <String, Object?>{},
      );
      expect(empty.items, isEmpty);
      expect(empty.total, 0);
      expect(empty.hasMore, isFalse);
    });
  });

  group('导出与移动 DTO', () {
    test('目录授权与导出任务/明细解析', () {
      final LibraryDirectoryGrant grant = LibraryDirectoryGrant.fromJson(
        <String, Object?>{
          'grantRef': 'g1',
          'directoryRef': 'dir1',
          'displayName': '导出目录',
          'displayPath': 'D:/导出',
        },
      );
      expect(grant.grantRef, 'g1');
      expect(grant.directoryRef, 'dir1');
      expect(grant.displayPath, 'D:/导出');
      expect(grant.available, isTrue);
      final LibraryDirectoryGrant unavailable = LibraryDirectoryGrant.fromJson(
        <String, Object?>{
          'grantRef': 'g2',
          'displayName': '失效目录',
          'available': 0,
        },
      );
      expect(unavailable.available, isFalse);
      expect(unavailable.directoryRef, isNull);

      final LibraryExportReport report = LibraryExportReport.fromJson(
        <String, Object?>{
          'task': <String, Object?>{
            'id': 9,
            'status': 'done',
            'total': 3,
            'done': 2,
            'destDir': 'D:/导出',
            'warning': '部分跳过',
          },
          'counts': <String, Object?>{'copied': 1, 'failed': 1, 'skipped': 1},
          'items': <Object?>[
            <String, Object?>{'id': 1, 'fileName': 'a.jpg', 'state': 'copied'},
            <String, Object?>{
              'id': 2,
              'fileName': 'b.jpg',
              'state': 'failed',
              'errorCode': 'FILE_LOCKED',
              'errorMessage': '占用',
            },
            <String, Object?>{'id': 3, 'fileName': 'c.jpg', 'state': 'skipped'},
          ],
        },
      );
      expect(report.task.id, 9);
      expect(report.task.status, 'done');
      expect(report.task.warning, '部分跳过');
      expect(report.counts.copied, 1);
      expect(report.counts.failed, 1);
      expect(report.counts.skipped, 1);
      expect(report.items.first.isCopied, isTrue);
      expect(report.items.last.isSkipped, isTrue);
      expect(report.failedItems.single.id, 2);
      expect(report.failedItems.single.errorMessage, '占用');
    });

    test('移动目标/项/报告解析并区分 committed、failed、moved', () {
      final LibraryMoveTarget target = LibraryMoveTarget.fromJson(
        <String, Object?>{
          'collectionRef': 'col1',
          'relativePath': '分库/春茶',
          'label': '春茶',
        },
      );
      expect(target.collectionRef, 'col1');
      expect(target.relativePath, '分库/春茶');
      expect(target.label, '春茶');
      final LibraryMoveReport report = LibraryMoveReport.fromJson(
        <String, Object?>{
          'operationRef': 'op1',
          'collectionPath': '分库/春茶',
          'moved': 1,
          'failed': 1,
          'unknown': 1,
          'skipped': 0,
          'cancelled': false,
          'items': <Object?>[
            <String, Object?>{
              'itemId': 'i1',
              'assetId': 1,
              'fileName': 'a.jpg',
              'state': 'committed',
            },
            <String, Object?>{
              'itemId': 'i2',
              'assetId': 2,
              'fileName': 'b.jpg',
              'state': 'failed',
              'errorCode': 'SOURCE_MISSING',
            },
            <String, Object?>{
              'itemId': 'i3',
              'assetId': 3,
              'fileName': 'c.jpg',
              'state': 'moved',
            },
          ],
        },
      );
      expect(report.items[0].isCommitted, isTrue);
      expect(report.items[1].isFailed, isTrue);
      expect(report.items[1].errorCode, 'SOURCE_MISSING');
      expect(report.items[2].isUnknown, isTrue);
      expect(report.failedItems.single.assetId, 2);
      expect(report.unknownItems.single.assetId, 3);
      expect(
        report.unsettledItems.map((LibraryMoveItem item) => item.assetId),
        <int>[2, 3],
      );
      expect(report.allCommitted, isFalse);
      final LibraryMoveReport allOk = LibraryMoveReport.fromJson(
        <String, Object?>{
          'operationRef': 'op2',
          'collectionPath': '',
          'moved': 1,
          'failed': 0,
          'unknown': 0,
          'skipped': 0,
          'items': <Object?>[
            <String, Object?>{
              'itemId': 'i4',
              'assetId': 4,
              'fileName': 'd.jpg',
              'state': 'committed',
            },
          ],
        },
      );
      expect(allOk.allCommitted, isTrue);
      expect(allOk.cancelled, isFalse);
    });

    test('LibraryTagOp 解析批次与操作者', () {
      final LibraryTagOp op = LibraryTagOp.fromJson(<String, Object?>{
        'id': 1,
        'assetId': 2,
        'tagId': 3,
        'op': 'assign',
        'actor': 'manual',
        'batchId': '77',
        'tagName': '茶',
        'assetName': 'a.jpg',
      });
      expect(op.batchId, 77);
      expect(op.actor, 'manual');
      expect(op.tagName, '茶');
      expect(op.assetName, 'a.jpg');
    });
  });

  group('错误映射按 code 而非消息文案', () {
    TeaAppError err(String code, [String message = '']) => TeaAppError(
      code: code,
      message: message,
      requestId: 'req',
      durationMs: 0,
    );

    test('libraryErrorHint 覆盖维护/授权/非法响应/不支持/取消/默认', () {
      expect(
        libraryErrorHint(err(TeaErrorCodes.maintenanceActive, '任意后端文案')),
        contains('维护'),
      );
      expect(libraryErrorHint(err(TeaErrorCodes.grantRevoked)), contains('授权'));
      expect(
        libraryErrorHint(err(TeaErrorCodes.invalidResponse)),
        contains('无法识别'),
      );
      expect(libraryErrorHint(err(TeaErrorCodes.unsupported)), '当前平台不支持该操作。');
      expect(
        libraryErrorHint(err(TeaErrorCodes.unsupported, '平台不支持移动')),
        '平台不支持移动',
      );
      expect(libraryErrorHint(err(TeaErrorCodes.cancelled)), '操作已取消。');
      expect(libraryErrorHint(err('CUSTOM', '自定义失败')), '自定义失败');
      expect(libraryErrorHint(err('CUSTOM')), contains('CUSTOM'));
    });
  });
}
