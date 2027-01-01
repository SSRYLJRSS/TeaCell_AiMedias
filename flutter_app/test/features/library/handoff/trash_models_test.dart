import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/library/trash/trash.dart';

import 'support.dart';

TeaAppError _error(String code, String message) {
  return TeaAppError(
    code: code,
    message: message,
    requestId: 'req-trash-test',
    durationMs: 0,
  );
}

Matcher _bridgeFailureWithCode(String code) {
  return throwsA(
    isA<BridgeFailure>().having((BridgeFailure e) => e.code, 'code', code),
  );
}

Map<String, Object?> _restoreItemJson(int id, String state, {String? errorCode}) {
  return <String, Object?>{
    'itemId': 'restore_$id',
    'assetId': id,
    'fileName': '素材$id.jpg',
    'state': state,
    'errorCode': errorCode,
    'detail': errorCode == null ? null : '细节$id',
  };
}

Map<String, Object?> _emptyItemJson(int id, String state, {String? errorCode}) {
  return <String, Object?>{
    'itemId': 'empty_$id',
    'assetId': id,
    'fileName': '素材$id.jpg',
    'state': state,
    'errorCode': errorCode,
    'detail': errorCode == null ? null : '细节$id',
  };
}

void main() {
  group('删除策略与回收站模型解析', () {
    test('DeleteStrategy wireValue 与 fromWireValue 往返，未知值抛 INVALID_RESPONSE',
        () {
      expect(DeleteStrategy.removeFromLibrary.wireValue, 'remove_from_library');
      expect(DeleteStrategy.deleteFile.wireValue, 'delete_file');
      expect(
        DeleteStrategy.fromWireValue('remove_from_library'),
        DeleteStrategy.removeFromLibrary,
      );
      expect(
        DeleteStrategy.fromWireValue('delete_file'),
        DeleteStrategy.deleteFile,
      );
      expect(
        () => DeleteStrategy.fromWireValue('shred'),
        _bridgeFailureWithCode(TeaErrorCodes.invalidResponse),
      );
    });

    test('TrashEntry.fromJson 严格解析 camelCase 字段', () {
      final TrashEntry entry = TrashEntry.fromJson(<String, Object?>{
        'assetId': 7,
        'fileName': '猫.jpg',
        'filePath': 'C:/library/猫.jpg',
        'deletedAt': 1767225600000,
        'expiresAt': 1769817600000,
        'retentionDays': 30,
      });
      expect(entry.assetId, 7);
      expect(entry.fileName, '猫.jpg');
      expect(entry.filePath, 'C:/library/猫.jpg');
      expect(entry.deletedAt, 1767225600000);
      expect(entry.expiresAt, 1769817600000);
      expect(entry.retentionDays, 30);
      const TrashEntry expected = TrashEntry(
        assetId: 7,
        fileName: '猫.jpg',
        filePath: 'C:/library/猫.jpg',
        deletedAt: 1767225600000,
        expiresAt: 1769817600000,
        retentionDays: 30,
      );
      expect(entry, expected);
      expect(entry.hashCode, expected.hashCode);

      expect(
        () => TrashEntry.fromJson(<String, Object?>{'assetId': 1}),
        _bridgeFailureWithCode(TeaErrorCodes.invalidResponse),
      );
      expect(
        () => TrashEntry.fromJson('not-an-object'),
        _bridgeFailureWithCode(TeaErrorCodes.invalidResponse),
      );
    });

    test('RestoreReport.fromJson 解析逐项结果与计数', () {
      final RestoreReport report = RestoreReport.fromJson(<String, Object?>{
        'operationRef': 'op_1',
        'restored': 1,
        'failed': 1,
        'unknown': 1,
        'skipped': 0,
        'cancelled': false,
        'items': <Object?>[
          _restoreItemJson(1, 'succeeded'),
          _restoreItemJson(2, 'failed', errorCode: 'FILE_MISSING'),
          _restoreItemJson(3, 'outcome_unknown'),
        ],
      });
      expect(report.operationRef, 'op_1');
      expect(report.restored, 1);
      expect(report.failed, 1);
      expect(report.unknown, 1);
      expect(report.skipped, 0);
      expect(report.cancelled, isFalse);
      expect(report.items, hasLength(3));
      final RestoreItem item = report.items[1];
      expect(item.itemId, 'restore_2');
      expect(item.assetId, 2);
      expect(item.fileName, '素材2.jpg');
      expect(item.state, 'failed');
      expect(item.failed, isTrue);
      expect(item.succeeded, isFalse);
      expect(item.errorCode, 'FILE_MISSING');
      expect(item.detail, '细节2');
      expect(report.items[2].outcomeUnknown, isTrue);
      expect(report.items[0].succeeded, isTrue);
      expect(report.items[0].errorCode, isNull);
      expect(report.items[0].detail, isNull);

      expect(
        () => RestoreReport.fromJson(<String, Object?>{'operationRef': 'op'}),
        _bridgeFailureWithCode(TeaErrorCodes.invalidResponse),
      );
      expect(
        () => RestoreReport.fromJson(<String, Object?>{
          'operationRef': 'op',
          'restored': 0,
          'failed': 0,
          'unknown': 0,
          'skipped': 0,
          'cancelled': false,
          'items': 'not-a-list',
        }),
        _bridgeFailureWithCode(TeaErrorCodes.invalidResponse),
      );
    });

    test('EmptyReport.fromJson 解析逐项结果与计数', () {
      final EmptyReport report = EmptyReport.fromJson(<String, Object?>{
        'operationRef': 'op_empty',
        'removed': 1,
        'failed': 1,
        'missing': 1,
        'unknown': 0,
        'skipped': 1,
        'cancelled': true,
        'items': <Object?>[
          _emptyItemJson(1, 'succeeded'),
          _emptyItemJson(2, 'failed', errorCode: 'PERMISSION_DENIED'),
          _emptyItemJson(3, 'missing'),
          _emptyItemJson(4, 'skipped'),
        ],
      });
      expect(report.operationRef, 'op_empty');
      expect(report.removed, 1);
      expect(report.failed, 1);
      expect(report.missing, 1);
      expect(report.unknown, 0);
      expect(report.skipped, 1);
      expect(report.cancelled, isTrue);
      expect(report.items, hasLength(4));
      expect(report.items[0].succeeded, isTrue);
      expect(report.items[1].errorCode, 'PERMISSION_DENIED');
      expect(report.items[1].detail, '细节2');
      expect(report.items[1].succeeded, isFalse);

      expect(
        () => EmptyReport.fromJson(<String, Object?>{'operationRef': 'op'}),
        _bridgeFailureWithCode(TeaErrorCodes.invalidResponse),
      );
    });

    test('DeleteResult.fromJson 解析 deleted 与 failedFiles', () {
      final DeleteResult result = DeleteResult.fromJson(<String, Object?>{
        'deleted': 2,
        'failedFiles': <Object?>[5, 9],
      });
      expect(result.deleted, 2);
      expect(result.failedFiles, <int>[5, 9]);

      expect(
        () => DeleteResult.fromJson(<String, Object?>{
          'deleted': 0,
          'failedFiles': <Object?>['x'],
        }),
        _bridgeFailureWithCode(TeaErrorCodes.invalidResponse),
      );
      expect(
        () => DeleteResult.fromJson(<String, Object?>{'deleted': 0}),
        _bridgeFailureWithCode(TeaErrorCodes.invalidResponse),
      );
    });
  });

  group('逐项错误标签与筛选', () {
    test('restoreErrorLabel 已知码翻译、未知码回显、缺失时兜底', () {
      expect(
        restoreErrorLabel(
          restoreItem(1, fileName: 'a.jpg', state: 'failed', errorCode: 'FILE_MISSING'),
        ),
        '文件已不在原位置',
      );
      expect(
        restoreErrorLabel(
          restoreItem(
            1,
            fileName: 'a.jpg',
            state: 'failed',
            errorCode: 'FILE_CHANGED',
            detail: '大小变了',
          ),
        ),
        '原位置已被其他文件替换：大小变了',
      );
      expect(
        restoreErrorLabel(
          restoreItem(1, fileName: 'a.jpg', state: 'failed', errorCode: 'MYSTERY'),
        ),
        'MYSTERY',
      );
      expect(
        restoreErrorLabel(
          restoreItem(
            1,
            fileName: 'a.jpg',
            state: 'failed',
            errorCode: 'OUTSIDE_LIBRARY',
            detail: '别处',
          ),
        ),
        '不在当前总仓内：别处',
      );
      expect(
        restoreErrorLabel(
          restoreItem(1, fileName: 'a.jpg', state: 'failed', detail: '权限不足'),
        ),
        '权限不足',
      );
      expect(
        restoreErrorLabel(restoreItem(1, fileName: 'a.jpg', state: 'failed')),
        '恢复失败',
      );
      // 空 errorCode 也走 detail 兜底。
      expect(
        restoreErrorLabel(
          restoreItem(
            1,
            fileName: 'a.jpg',
            state: 'failed',
            errorCode: '',
            detail: '原因',
          ),
        ),
        '原因',
      );
    });

    test('emptyErrorLabel 已知码翻译、未知码回显、缺失时兜底', () {
      expect(
        emptyErrorLabel(
          emptyItem(1, fileName: 'a.jpg', state: 'failed', errorCode: 'FILE_MISSING'),
        ),
        '文件本来就不在原位置，记录已保留',
      );
      expect(
        emptyErrorLabel(
          emptyItem(
            1,
            fileName: 'a.jpg',
            state: 'failed',
            errorCode: 'FILE_CHANGED',
            detail: '内容不同',
          ),
        ),
        '原位置已不是原来的那个文件，未删除：内容不同',
      );
      expect(
        emptyErrorLabel(
          emptyItem(1, fileName: 'a.jpg', state: 'failed', errorCode: 'WEIRD'),
        ),
        'WEIRD',
      );
      expect(
        emptyErrorLabel(
          emptyItem(1, fileName: 'a.jpg', state: 'failed', detail: '磁盘忙'),
        ),
        '磁盘忙',
      );
      expect(
        emptyErrorLabel(emptyItem(1, fileName: 'a.jpg', state: 'failed')),
        '清空失败',
      );
    });

    test('failedRestores / unknownRestores / failedEmpties 默认与自定义上限', () {
      final RestoreReport restore = restoreReport(
        items: <RestoreItem>[
          for (int id = 1; id <= 7; id += 1)
            restoreItem(id, fileName: 'f$id.jpg', state: 'failed'),
          restoreItem(8, fileName: 'u1.jpg', state: 'outcome_unknown'),
          restoreItem(9, fileName: 'u2.jpg', state: 'outcome_unknown'),
          restoreItem(10, fileName: 'ok.jpg', state: 'succeeded'),
          restoreItem(11, fileName: 's.jpg', state: 'skipped'),
        ],
      );
      expect(
        failedRestores(restore).map((RestoreItem item) => item.assetId),
        <int>[1, 2, 3, 4, 5],
      );
      expect(
        failedRestores(restore, limit: 2).map((RestoreItem item) => item.assetId),
        <int>[1, 2],
      );
      expect(
        unknownRestores(restore).map((RestoreItem item) => item.assetId),
        <int>[8, 9],
      );
      expect(
        unknownRestores(restore, limit: 1).map((RestoreItem item) => item.assetId),
        <int>[8],
      );

      final EmptyReport empty = emptyReport(
        items: <EmptyItem>[
          emptyItem(1, fileName: 'ok.jpg', state: 'succeeded'),
          emptyItem(2, fileName: 'f1.jpg', state: 'failed'),
          emptyItem(3, fileName: 'f2.jpg', state: 'failed'),
          emptyItem(4, fileName: 'm.jpg', state: 'missing'),
          emptyItem(5, fileName: 'u.jpg', state: 'outcome_unknown'),
          emptyItem(6, fileName: 's.jpg', state: 'skipped'),
        ],
      );
      // 未成功项都算「需要用户看到」，不只是 failed。
      expect(
        failedEmpties(empty).map((EmptyItem item) => item.assetId),
        <int>[2, 3, 4, 5, 6],
      );
      expect(
        failedEmpties(empty, limit: 2).map((EmptyItem item) => item.assetId),
        <int>[2, 3],
      );
    });
  });

  group('报告摘要文案', () {
    test('restoreReportSummary 分段展示成功 / 失败 / 结果不明 / 未处理', () {
      expect(
        restoreReportSummary(
          restoreReport(
            items: <RestoreItem>[
              restoreItem(1, fileName: 'a.jpg', state: 'succeeded'),
              restoreItem(2, fileName: 'b.jpg', state: 'succeeded'),
            ],
          ),
        ),
        '已恢复 2 项',
      );

      expect(
        restoreReportSummary(
          restoreReport(
            items: <RestoreItem>[
              restoreItem(1, fileName: 'a.jpg', state: 'succeeded'),
              restoreItem(
                2,
                fileName: 'b.jpg',
                state: 'failed',
                errorCode: 'FILE_MISSING',
              ),
              restoreItem(
                3,
                fileName: 'c.jpg',
                state: 'outcome_unknown',
              ),
              restoreItem(4, fileName: 'd.jpg', state: 'skipped'),
            ],
            cancelled: true,
          ),
        ),
        '已恢复 1 项，1 项失败（仍留在回收站）：b.jpg · 文件已不在原位置'
        '，1 项结果不明（可能已恢复，需核对）：需核对：c.jpg'
        '，1 项未处理（已取消）',
      );

      expect(
        restoreReportSummary(
          restoreReport(
            items: <RestoreItem>[
              restoreItem(4, fileName: 'd.jpg', state: 'skipped'),
            ],
          ),
        ),
        '已恢复 0 项，1 项未处理',
      );

      expect(
        restoreReportSummary(
          restoreReport(
            items: <RestoreItem>[
              restoreItem(
                2,
                fileName: 'b.jpg',
                state: 'failed',
                errorCode: 'FILE_CHANGED',
                detail: '变了',
              ),
            ],
          ),
        ),
        '已恢复 0 项，1 项失败（仍留在回收站）：b.jpg · 原位置已被其他文件替换：变了',
      );
    });

    test('emptyReportSummary 分段展示成功 / 失败 / 本就不在 / 结果不明 / 未处理',
        () {
      expect(
        emptyReportSummary(
          emptyReport(
            items: <EmptyItem>[
              emptyItem(1, fileName: 'a.jpg', state: 'succeeded'),
              emptyItem(2, fileName: 'b.jpg', state: 'succeeded'),
            ],
          ),
        ),
        '已永久删除 2 项',
      );

      expect(
        emptyReportSummary(
          emptyReport(
            removed: 1,
            failed: 1,
            missing: 1,
            unknown: 1,
            skipped: 1,
            cancelled: true,
          ),
        ),
        '已永久删除 1 项，1 项失败（文件仍在），1 项文件本就不在原位置'
        '，1 项结果不明（需人工核对），1 项未处理（已取消）',
      );

      expect(
        emptyReportSummary(
          emptyReport(removed: 1, failed: 0, missing: 0, unknown: 0, skipped: 1),
        ),
        '已永久删除 1 项，1 项未处理',
      );
    });
  });

  group('回收站错误文案与时间格式', () {
    test('teaErrorApprovalRequired 常量与后端口径一致', () {
      expect(teaErrorApprovalRequired, 'APPROVAL_REQUIRED');
    });

    test('trashErrorText 按 code 判别并保留原始 message', () {
      expect(
        trashErrorText(_error(TeaErrorCodes.conflict, '占用中')),
        '其他长任务正在执行：占用中',
      );
      expect(
        trashErrorText(_error(TeaErrorCodes.maintenanceActive, '维护中')),
        '总仓维护中，暂时不能操作回收站：维护中',
      );
      expect(
        trashErrorText(_error(TeaErrorCodes.planChanged, '计划变了')),
        '操作计划已变化，请刷新后重试：计划变了',
      );
      expect(
        trashErrorText(_error(TeaErrorCodes.invalidResponse, '坏数据')),
        '后端返回了无法解析的回收站数据：坏数据',
      );
      expect(
        trashErrorText(_error(teaErrorApprovalRequired, '需要独立审批')),
        '永久清空需要单独确认，未执行删除：需要独立审批',
      );
      expect(
        trashErrorText(_error(teaErrorApprovalRequired, '')),
        '永久清空需要单独确认，未执行删除',
      );
      expect(
        trashErrorText(_error(TeaErrorCodes.notFound, '没了')),
        '目标已不存在或已被处理：没了',
      );
      expect(
        trashErrorText(_error(TeaErrorCodes.invalidArg, '参数错')),
        '参数无效：参数错',
      );
      expect(
        trashErrorText(_error(TeaErrorCodes.cancelled, '被取消')),
        '操作已取消：被取消',
      );
      expect(
        trashErrorText(_error('BOOM', '炸了')),
        '炸了',
      );
      expect(
        trashErrorText(_error('BOOM', '')),
        '操作失败（BOOM）',
      );
    });

    test('formatTrashTimestamp 本地统一格式，非正数显示未知时间', () {
      expect(formatTrashTimestamp(0), '未知时间');
      expect(formatTrashTimestamp(-1), '未知时间');

      final DateTime local = DateTime(2026, 1, 2, 3, 4, 5);
      expect(
        formatTrashTimestamp(local.millisecondsSinceEpoch),
        '2026-01-02 03:04',
      );

      final DateTime late = DateTime(2026, 12, 31, 23, 59, 59);
      expect(
        formatTrashTimestamp(late.millisecondsSinceEpoch),
        '2026-12-31 23:59',
      );
    });
  });
}
