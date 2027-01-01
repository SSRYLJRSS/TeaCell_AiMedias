import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/library/handoff/handoff.dart';

TeaAppError _error(String code, String message) {
  return TeaAppError(
    code: code,
    message: message,
    requestId: 'req-test',
    durationMs: 0,
  );
}

Matcher _bridgeFailureWithCode(String code) {
  return throwsA(
    isA<BridgeFailure>().having((BridgeFailure e) => e.code, 'code', code),
  );
}

void main() {
  group('handoff 模型解析', () {
    test('SelectionView / SelectionSummary / SelectionPage 严格解析 camelCase',
        () {
      final SelectionView view = SelectionView.fromJson(<String, Object?>{
        'selectionRef': 'sel_1',
        'total': 9000,
        'truncated': true,
      });
      expect(view.selectionRef, 'sel_1');
      expect(view.total, 9000);
      expect(view.truncated, isTrue);

      final SelectionSummary summary = SelectionSummary.fromJson(
        <String, Object?>{
          'selectionRef': 'sel_1',
          'total': 9000,
          'truncated': true,
          'snapshot': 200,
          'available': 197,
          'missing': 3,
          'query': '搜索「猫」的结果',
        },
      );
      expect(summary.snapshot, 200);
      expect(summary.available, 197);
      expect(summary.missing, 3);
      expect(summary.query, '搜索「猫」的结果');

      final SelectionPage page = SelectionPage.fromJson(<String, Object?>{
        'selectionRef': 'sel_1',
        'total': 9000,
        'truncated': true,
        'snapshot': 200,
        'available': 197,
        'missing': 3,
        'query': '搜索「猫」的结果',
        'items': <Object?>[
          <String, Object?>{
            'id': 7,
            'fileName': '猫.jpg',
            'filePath': 'C:/library/猫.jpg',
            'fileExt': 'jpg',
            'mimeType': 'image/jpeg',
            'width': 1920,
            'height': 1080,
            'durationMs': 125000,
            'fileSize': 123456,
          },
        ],
        'nextOffset': 200,
      });
      expect(page.selectionRef, 'sel_1');
      expect(page.snapshot, 200);
      expect(page.available, 197);
      expect(page.missing, 3);
      expect(page.query, '搜索「猫」的结果');
      expect(page.nextOffset, 200);
      expect(page.items, hasLength(1));
      final SelectionAsset asset = page.items.single;
      expect(asset.id, 7);
      expect(asset.fileName, '猫.jpg');
      expect(asset.isVideo, isTrue);
      expect(asset.metaLabel, '1920×1080 · 02:05 · 120.6 KB');
    });

    test('缺失必填字段抛 INVALID_RESPONSE，不猜测默认值', () {
      expect(
        () => SelectionView.fromJson(<String, Object?>{'total': 1}),
        _bridgeFailureWithCode(TeaErrorCodes.invalidResponse),
      );
      expect(
        () => SelectionSummary.fromJson(<String, Object?>{'selectionRef': 'x'}),
        _bridgeFailureWithCode(TeaErrorCodes.invalidResponse),
      );
      expect(
        () => SelectionPage.fromJson(<String, Object?>{
          'selectionRef': 'sel_1',
          'total': 0,
          'truncated': false,
          'snapshot': 0,
          'available': 0,
          'missing': 0,
          'query': '',
          'items': 'not-a-list',
        }),
        _bridgeFailureWithCode(TeaErrorCodes.invalidResponse),
      );
      expect(
        () => SelectionView.fromJson('not-an-object'),
        _bridgeFailureWithCode(TeaErrorCodes.invalidResponse),
      );
    });

    test('SelectionPage 缺失 items 视为空列表', () {
      final SelectionPage page = SelectionPage.fromJson(<String, Object?>{
        'selectionRef': 'sel_1',
        'total': 0,
        'truncated': false,
        'snapshot': 0,
        'available': 0,
        'missing': 0,
        'query': '',
      });
      expect(page.items, isEmpty);
      expect(page.nextOffset, isNull);
    });
  });

  group('handoff 文案与口径', () {
    test('describeHandoffQuery 用当时搜索词命名来源', () {
      expect(describeHandoffQuery(''), '素材库中的选择');
      expect(describeHandoffQuery('   '), '素材库中的选择');
      expect(describeHandoffQuery(' 猫 '), '搜索「猫」的结果');
    });

    test('HandoffResult.toResultTarget 用实际快照项数作标题', () {
      const HandoffResult result = HandoffResult(
        conversationRef: 'conv_1',
        selectionRef: 'sel_1',
        query: '搜索「猫」的结果',
        snapshot: 200,
      );
      final SelectionResultTarget target = result.toResultTarget();
      expect(target.title, '交接的 200 项');
      expect(target.query, '搜索「猫」的结果');
      expect(target.selectionRef, 'sel_1');
      expect(target.conversationRef, 'conv_1');
      expect(
        target,
        const SelectionResultTarget(
          selectionRef: 'sel_1',
          title: '交接的 200 项',
          query: '搜索「猫」的结果',
          conversationRef: 'conv_1',
        ),
      );
    });

    test('handoffErrorText 按 code 判别并保留原始 message', () {
      final TeaAppError conflict = _error(TeaErrorCodes.conflict, 'busy');
      expect(handoffErrorText(conflict), '其他长任务正在执行：busy');

      final TeaAppError maintenance =
          _error(TeaErrorCodes.maintenanceActive, '维护中');
      expect(handoffErrorText(maintenance), contains('总仓维护中'));
      expect(handoffErrorText(maintenance), contains('维护中'));

      final TeaAppError invalid = _error(TeaErrorCodes.invalidResponse, 'bad');
      expect(handoffErrorText(invalid), contains('后端返回了无法解析的快照数据'));

      final TeaAppError other = _error(TeaErrorCodes.internal, '原始错误');
      expect(handoffErrorText(other), '原始错误');
    });

    test('selectionResultErrorText 按 code 判别且保留原 message', () {
      expect(
        selectionResultErrorText(_error(TeaErrorCodes.notFound, '过期')),
        '这份快照已不存在或已失效：过期',
      );
      expect(
        selectionResultErrorText(_error(TeaErrorCodes.invalidResponse, '坏数据')),
        contains('后端返回了无法解析的快照数据'),
      );
      expect(
        selectionResultErrorText(_error(TeaErrorCodes.maintenanceActive, '维护')),
        contains('总仓维护中'),
      );
      expect(
        selectionResultErrorText(_error(TeaErrorCodes.internal, '读取超时')),
        '读取超时',
      );
      expect(
        selectionResultErrorText(_error(TeaErrorCodes.internal, '')),
        '操作失败（INTERNAL）',
      );
    });

    test('SelectionProgress 值相等', () {
      const SelectionProgress a =
          SelectionProgress(loadedPages: 2, scrollTop: 120);
      const SelectionProgress b =
          SelectionProgress(loadedPages: 2, scrollTop: 120);
      const SelectionProgress c =
          SelectionProgress(loadedPages: 3, scrollTop: 120);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
    });
  });
}
