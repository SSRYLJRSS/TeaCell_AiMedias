import 'dart:convert';

import 'package:cross_file/cross_file.dart' show FileSystemXDirectory;
import 'package:cross_file_io/cross_file_io.dart' show CrossFileIO;
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/features/import/import_models.dart';

void main() {
  setUpAll(CrossFileIO.registerWith);

  group('extractDropPaths', () {
    test('keeps first-seen order, deduplicates, and accepts folders', () {
      final List<DropItem> items = <DropItem>[
        DropFileItem.fromPath(r'C:\photos\b.jpg'),
        DropFileItem.fromPath(r'C:\photos\a.png'),
        DropFileItem.fromPath(r'C:\photos\b.jpg'),
        DropDirectoryItem(
          directory: FileSystemXDirectory('/photos/trip'),
          name: 'trip',
          localPath: '/photos/trip',
        ),
      ];
      expect(extractDropPaths(items), <String>[
        r'C:\photos\b.jpg',
        r'C:\photos\a.png',
        '/photos/trip',
      ]);
    });

    test('ignores virtual items without a concrete local path', () {
      final List<DropItem> items = <DropItem>[
        DropFileItem(
          file: XFile.fileSystem(path: '/virtual/virtual.jpg'),
          name: 'virtual.jpg',
        ),
        const DropStringItem(mimeType: 'text/plain', value: 'hello'),
        DropFileItem.fromPath('/real/a.jpg'),
      ];
      expect(extractDropPaths(items), <String>['/real/a.jpg']);
    });
  });

  group('ImportDraft persistence', () {
    test('serializes only path-free pointers and options', () {
      const ImportDraft draft = ImportDraft(
        collection: '旅行',
        renamePattern: '{分库}_{原名}_{序号:3}',
        warnings: <String>['扫描提示 1：有文件无法读取或已跳过'],
        pendingPlans: <PendingPlanEntry>[
          PendingPlanEntry(planRef: 'plan-1'),
          PendingPlanEntry(
            planRef: 'plan-2',
            idempotencyKey: 'import_submit_abc',
          ),
        ],
        recentOperationRefs: <String>['operation-1'],
      );
      final Map<String, Object?> json = draft.toJson();
      expect(json['schemaVersion'], ImportDraft.schemaVersion);
      expect(json['collection'], '旅行');
      expect(json['renamePattern'], '{分库}_{原名}_{序号:3}');
      expect(
        (json['pendingPlanRefs']! as List<Object?>).first,
        <String, Object?>{'planRef': 'plan-1'},
      );
      expect(
        (json['pendingPlanRefs']! as List<Object?>).last,
        <String, Object?>{
          'planRef': 'plan-2',
          'idempotencyKey': 'import_submit_abc',
        },
      );
      expect(json['recentOperationRefs'], <String>['operation-1']);
      const Set<String> allowedKeys = <String>{
        'schemaVersion',
        'collection',
        'renamePattern',
        'warnings',
        'pendingPlanRefs',
        'recentOperationRefs',
      };
      expect(json.keys.toSet(), allowedKeys);
      final String encoded = jsonEncode(json);
      expect(encoded.contains('C:'), isFalse);
      expect(encoded.contains('.jpg'), isFalse);
    });

    test('round-trips a valid draft without sanitizing', () {
      const ImportDraft draft = ImportDraft(
        collection: '旅行',
        renamePattern: '{日期}_{原名}',
        warnings: <String>['扫描提示 1：有文件无法读取或已跳过'],
        pendingPlans: <PendingPlanEntry>[PendingPlanEntry(planRef: 'plan-1')],
        recentOperationRefs: <String>['operation-1'],
      );
      final ImportDraftParseResult parsed = ImportDraft.parse(draft.toJson());
      expect(parsed.invalid, isFalse);
      expect(parsed.sanitized, isFalse);
      expect(parsed.draft.collection, '旅行');
      expect(parsed.draft.renamePattern, '{日期}_{原名}');
      expect(parsed.draft.warnings, draft.warnings);
      expect(parsed.draft.pendingPlans.single.planRef, 'plan-1');
      expect(parsed.draft.recentOperationRefs, <String>['operation-1']);
    });

    test('rejects unknown schema versions and malformed shapes', () {
      final ImportDraftParseResult wrongVersion = ImportDraft.parse(
        <String, Object?>{
          'schemaVersion': 99,
          'collection': '',
          'renamePattern': '',
          'warnings': <Object?>[],
          'pendingPlanRefs': <Object?>[],
          'recentOperationRefs': <Object?>[],
        },
      );
      expect(wrongVersion.invalid, isTrue);

      final ImportDraftParseResult notMap = ImportDraft.parse('raw-draft');
      expect(notMap.invalid, isTrue);

      final ImportDraftParseResult badPending = ImportDraft.parse(
        <String, Object?>{
          'schemaVersion': 1,
          'collection': '',
          'renamePattern': '',
          'warnings': <Object?>[],
          'pendingPlanRefs': <Object?>[
            <String, Object?>{'idempotencyKey': 'k'},
          ],
          'recentOperationRefs': <Object?>[],
        },
      );
      expect(badPending.invalid, isTrue);
    });

    test('replaces raw warning text with bounded sanitized entries', () {
      final List<String> raw = List<String>.generate(
        900,
        (int index) => 'C:\\private\\photo_$index.jpg 无法读取：敏感错误详情',
      );
      final Map<String, Object?> payload = <String, Object?>{
        'schemaVersion': 1,
        'collection': '',
        'renamePattern': '',
        'warnings': raw,
        'pendingPlanRefs': <Object?>[],
        'recentOperationRefs': <Object?>[],
      };
      final ImportDraftParseResult parsed = ImportDraft.parse(payload);
      expect(parsed.invalid, isFalse);
      expect(parsed.sanitized, isTrue);
      expect(parsed.draft.warnings.length, ImportDraft.maxWarnings);
      expect(parsed.draft.warnings.first, '扫描提示 1：有文件无法读取或已跳过');
      final String encoded = jsonEncode(parsed.draft.toJson());
      expect(encoded.contains('private'), isFalse);
      expect(encoded.contains('敏感错误详情'), isFalse);
    });

    test('bounds pending plans and recent operation pointers', () {
      final Map<String, Object?> payload = <String, Object?>{
        'schemaVersion': 1,
        'collection': '',
        'renamePattern': '',
        'warnings': <Object?>[],
        'pendingPlanRefs': <Object?>[
          for (int index = 0; index < 130; index++)
            <String, Object?>{'planRef': 'plan-$index'},
        ],
        'recentOperationRefs': <Object?>[
          for (int index = 0; index < 70; index++) 'operation-$index',
        ],
      };
      final ImportDraftParseResult parsed = ImportDraft.parse(payload);
      expect(parsed.invalid, isFalse);
      expect(parsed.sanitized, isTrue);
      expect(parsed.draft.pendingPlans.length, ImportDraft.maxPendingPlans);
      expect(
        parsed.draft.recentOperationRefs.length,
        ImportDraft.maxRecentOperations,
      );
      expect(parsed.draft.recentOperationRefs.first, 'operation-0');
    });

    test('mergeWarnings keeps only sanitized bounded hints', () {
      final List<String> merged = ImportDraft.mergeWarnings(const <String>[
        'scan /secret/path.jpg failed',
      ], List<String>.generate(30, (int i) => 'raw warning $i'));
      expect(merged.length, 31);
      expect(merged.first, '扫描提示 1：有文件无法读取或已跳过');
      final String encoded = jsonEncode(merged);
      expect(encoded.contains('/secret/path'), isFalse);
      expect(encoded.contains('raw warning'), isFalse);
      expect(
        utf8.encode(encoded).length,
        lessThanOrEqualTo(ImportDraft.maxDraftWarningBytes),
      );
    });
  });

  group('filename helpers', () {
    test('importBasename handles Windows, UNC, POSIX, and folders', () {
      expect(importBasename(r'C:\Users\a\图片\旅行 1.jpg'), '旅行 1.jpg');
      expect(importBasename(r'\\server\share\a.png'), 'a.png');
      expect(importBasename('/home/a/emoji_😀 #%.png'), 'emoji_😀 #%.png');
      expect(importBasename(r'D:\photos\'), 'photos');
      expect(importBasename(''), '');
    });

    test('importStem and importExtension handle edge names', () {
      expect(importStem('a.b.jpg'), 'a.b');
      expect(importExtension('a.b.jpg'), 'jpg');
      expect(importStem('.hidden'), '.hidden');
      expect(importExtension('.hidden'), '');
      expect(importStem('plain'), 'plain');
      expect(importExtension('plain'), '');
      expect(importExtension('trailing.'), '');
      expect(importStem('${'长' * 255}.png'), '长' * 255);
    });
  });

  group('formatters and readable errors', () {
    test('formatImportSize uses stable units and never negative output', () {
      expect(formatImportSize(0), '0 KB');
      expect(formatImportSize(-10), '0 KB');
      expect(formatImportSize(1536), '2 KB');
      expect(formatImportSize(1 << 20), '1.0 MB');
      expect(formatImportSize(3 << 30), '3.0 GB');
    });

    test('failure codes map to actionable explanations, not raw codes', () {
      expect(describeImportFailureCode('UNSUPPORTED'), contains('不受支持'));
      expect(describeImportFailureCode('FILE_LOCKED'), contains('占用'));
      expect(describeImportFailureCode('IO_ERROR'), contains('磁盘'));
      expect(describeImportFailureCode('OUTCOME_UNKNOWN'), contains('未确认'));
      expect(describeImportFailureCode('HASH_MISMATCH'), contains('发生变化'));
      expect(describeImportFailureCode('GRANT_REVOKED'), contains('授权'));
      final String fallback = describeImportFailureCode('SOMETHING_NEW');
      expect(fallback, contains('无法读取'));
      expect(fallback.contains('SOMETHING_NEW'), isFalse);
      expect(describeImportFailureCode(null), contains('无法读取'));
    });

    test('bridge error codes map to readable UI copy by code only', () {
      expect(describeImportErrorCode('PLAN_EXPIRED', 'raw'), contains('重新预检'));
      expect(describeImportErrorCode('PLAN_CHANGED', 'raw'), contains('重新预检'));
      expect(
        describeImportErrorCode('LIBRARY_CHANGED', 'raw'),
        contains('重新预检'),
      );
      expect(describeImportErrorCode('GRANT_REVOKED', 'raw'), contains('授权'));
      expect(
        describeImportErrorCode('LIBRARY_OFFLINE', 'raw'),
        contains('素材总库'),
      );
      expect(describeImportErrorCode('TIMEOUT', 'raw'), contains('不会重复入库'));
      expect(describeImportErrorCode('CANCELLED', 'raw'), '操作已取消。');
      expect(describeImportErrorCode('UNKNOWN_CODE', '后端说明'), '后端说明');
      expect(describeImportErrorCode('UNKNOWN_CODE', '   '), '操作失败，请稍后重试。');
    });
  });

  group('backend JSON decoding', () {
    test('ImportPlan decodes counters and item preview states', () {
      final ImportPlan plan = ImportPlan.fromJson(<String, Object?>{
        'planRef': 'plan-9',
        'sourceRef': null,
        'targetCollection': ' 旅行 ',
        'renamePattern': '{原名}',
        'itemCount': 4,
        'readyCount': 2,
        'limitedCount': 1,
        'unsupportedCount': 1,
        'totalSize': 8192,
        'expiresAtUnixSeconds': 123,
        'items': <Object?>[
          <String, Object?>{
            'itemRef': 'i1',
            'displayName': 'a.jpg',
            'kind': 'image',
            'size': 1024,
            'modifiedAt': 5,
            'previewStatus': 'ready',
            'renamePreview': '旅行_a',
            'excluded': false,
          },
          <String, Object?>{
            'itemRef': 'i2',
            'displayName': 'b.arw',
            'kind': 'image',
            'size': 2048,
            'modifiedAt': 6,
            'previewStatus': 'limited',
            'renamePreview': '旅行_b',
            'excluded': false,
          },
          <String, Object?>{
            'itemRef': 'i3',
            'displayName': 'c.txt',
            'kind': 'image',
            'size': 512,
            'modifiedAt': 7,
            'previewStatus': 'unsupported',
            'previewMessage': '无法生成缩略图',
            'renamePreview': '旅行_c',
            'excluded': false,
          },
          <String, Object?>{
            'itemRef': 'i4',
            'displayName': 'old.jpg',
            'kind': 'image',
            'size': 4096,
            'modifiedAt': 8,
            'previewStatus': 'ready',
            'renamePreview': '旅行_old',
            'excluded': true,
          },
        ],
      });
      expect(plan.planRef, 'plan-9');
      expect(plan.targetCollection, ' 旅行 ');
      expect(plan.items.length, 4);
      expect(
        plan.activeItems.map((ImportPlanItem item) => item.itemRef),
        <String>['i1', 'i2', 'i3'],
      );
      expect(plan.items[1].isSupported, isTrue);
      expect(plan.items[1].isReady, isFalse);
      expect(plan.items[2].isUnsupported, isTrue);
      expect(plan.matchesOptions('旅行', '{原名}'), isTrue);
      expect(plan.matchesOptions('旅行', '{原名}_x'), isFalse);
      expect(
        plan.unsupportedItems.map((ImportPlanItem item) => item.itemRef),
        <String>['i3'],
      );
    });

    test('OperationSnapshot, SubmissionResult and result view decode', () {
      final OperationSnapshot running = OperationSnapshot.fromJson(
        <String, Object?>{
          'operationId': 'operation-1',
          'revision': 2,
          'state': 'running',
          'phase': 'importing',
          'completed': 3,
          'failed': 1,
          'total': 10,
          'canCancel': true,
          'canResume': false,
        },
      );
      expect(running.isRunning, isTrue);
      expect(running.isTerminal, isFalse);
      expect(running.isOutcomeUnknown, isFalse);
      expect(running.total, 10);

      final OperationSnapshot unknown = OperationSnapshot.fromJson(
        <String, Object?>{
          'operationId': 'operation-2',
          'revision': 3,
          'state': 'outcome_unknown',
          'phase': 'importing',
          'completed': 1,
          'failed': 1,
          'canCancel': false,
          'canResume': true,
        },
      );
      expect(unknown.isRunning, isFalse);
      expect(unknown.isTerminal, isTrue);
      expect(unknown.isOutcomeUnknown, isTrue);
      expect(unknown.total, isNull);

      final ImportSubmissionResult submission = ImportSubmissionResult.fromJson(
        <String, Object?>{
          'schemaVersion': 1,
          'operation': <String, Object?>{
            'operationId': 'operation-3',
            'revision': 1,
            'state': 'succeeded',
            'phase': 'done',
            'completed': 2,
            'failed': 0,
            'total': 2,
            'canCancel': false,
            'canResume': false,
          },
          'replayed': true,
        },
      );
      expect(submission.replayed, isTrue);
      expect(submission.operation.operationId, 'operation-3');

      final ImportResultView result = ImportResultView.fromJson(
        <String, Object?>{
          'sourceStepRef': 'step-1',
          'imported': 4,
          'duplicates': 1,
          'duplicateItems': <Object?>[
            <String, Object?>{'itemRef': 'i9', 'displayName': '重复.jpg'},
          ],
          'failed': 2,
          'failures': <Object?>[
            <String, Object?>{
              'itemRef': 'i7',
              'displayName': 'broken.jpg',
              'state': 'failed',
              'errorCode': 'UNSUPPORTED',
            },
            <String, Object?>{
              'itemRef': 'i8',
              'displayName': 'unknown.jpg',
              'state': 'outcome_unknown',
            },
          ],
        },
      );
      expect(result.imported, 4);
      expect(result.duplicates, 1);
      expect(result.duplicateItems.single.displayName, '重复.jpg');
      expect(result.failures.length, 2);
      expect(result.failures.first.errorCode, 'UNSUPPORTED');
      expect(result.failures.last.isOutcomeUnknown, isTrue);
    });
  });
}
