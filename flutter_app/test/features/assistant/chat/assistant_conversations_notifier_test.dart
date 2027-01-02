import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';

import 'assistant_test_support.dart';

void main() {
  group('refresh', () {
    test('同参数并发刷新单飞复用同一 Future，仅发一次网关调用', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.add(summaryOf('c1'));
      final Completer<void> gate = h.gateway.holdNext('listConversations');
      final Future<void> first = h.conversations.refresh();
      final Future<void> second = h.conversations.refresh();
      expect(identical(first, second), isTrue);
      expect(h.gateway.callsOf('listConversations').length, 1);
      expect(h.conversationsState.loading, isTrue);
      gate.complete();
      await first;
      await second;
      expect(h.gateway.callsOf('listConversations').length, 1);
      expect(h.conversationsState.loading, isFalse);
      expect(h.conversationsState.initialized, isTrue);
      expect(h.conversationsState.conversations.length, 1);
      expect(h.conversationsState.conversations.single.conversationRef, 'c1');
    });

    test('不同参数触发新请求，旧请求的迟到响应被丢弃', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.addAll(<ConversationSummary>[
        summaryOf('c1', title: '导出计划'),
        summaryOf('c2', title: '打标任务'),
      ]);
      final Completer<void> gateOld = h.gateway.holdNext('listConversations');
      final Completer<void> gateNew = h.gateway.holdNext('listConversations');
      final Future<void> oldRequest = h.conversations.refresh();
      final Future<void> newRequest = h.conversations.refresh(query: '导出');
      expect(h.gateway.callsOf('listConversations').length, 2);
      expect(h.conversationsState.listQuery, '导出');

      gateNew.complete();
      await newRequest;
      expect(h.conversationsState.conversations.length, 1);
      expect(h.conversationsState.conversations.single.conversationRef, 'c1');
      expect(h.conversationsState.listQuery, '导出');

      gateOld.complete();
      await oldRequest;
      // 旧响应 (无 query，返回全部) 不能覆盖新查询结果。
      expect(h.conversationsState.conversations.length, 1);
      expect(h.conversationsState.conversations.single.conversationRef, 'c1');
      expect(h.conversationsState.loading, isFalse);
    });

    test('失败写入 error，重试成功清除 error 并记录过滤条件', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.add(summaryOf('c1', title: '导出'));
      h.gateway.failNext(
        'listConversations',
        const BridgeFailure(code: 'INTERNAL', message: '列表炸了'),
      );
      await h.conversations.refresh();
      expect(h.conversationsState.error, '列表炸了');
      expect(h.conversationsState.loading, isFalse);
      expect(h.conversationsState.initialized, isTrue);
      expect(h.conversationsState.conversations, isEmpty);

      await h.conversations.refresh(includeArchived: true, query: '导出');
      expect(h.conversationsState.error, isNull);
      expect(h.conversationsState.listIncludeArchived, isTrue);
      expect(h.conversationsState.listQuery, '导出');
      expect(h.conversationsState.conversations.single.conversationRef, 'c1');
      expect(
        h.gateway.lastCallOf('listConversations')!.args,
        <String, Object?>{
          'includeArchived': true,
          'query': '导出',
          'limit': 50,
          'offset': 0,
        },
      );
    });

    test('第一页恰好 50 条才 hasMore，否则 false', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.addAll(<ConversationSummary>[
        for (int i = 0; i < 49; i++)
          summaryOf('c-${i.toString().padLeft(2, '0')}', updatedAtUnixSeconds: 100),
      ]);
      await h.conversations.refresh();
      expect(h.conversationsState.hasMore, isFalse);
      h.gateway.conversations.add(
        summaryOf('c-49', updatedAtUnixSeconds: 100),
      );
      await h.conversations.refresh();
      expect(h.conversationsState.hasMore, isTrue);
      expect(h.conversationsState.conversations.length, 50);
    });
  });

  group('loadMore', () {
    test('沿用最近过滤条件与 offset，按 ref 去重，末页 hasMore=false', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.addAll(<ConversationSummary>[
        for (int i = 0; i < 50; i++)
          summaryOf(
            'c-${i.toString().padLeft(2, '0')}',
            title: '导出 $i',
            updatedAtUnixSeconds: 100,
          ),
      ]);
      await h.conversations.refresh(includeArchived: true, query: '导出');
      expect(h.conversationsState.hasMore, isTrue);
      h.gateway.listHandler = ({
        required bool includeArchived,
        required String? query,
        required int limit,
        required int offset,
      }) async {
        if (offset != 50) return const <ConversationSummary>[];
        return <ConversationSummary>[
          summaryOf('c-49', updatedAtUnixSeconds: 100),
          summaryOf('c-50', updatedAtUnixSeconds: 100),
          summaryOf('c-51', updatedAtUnixSeconds: 100),
        ];
      };
      await h.conversations.loadMore();
      final AssistantCall listCall = h.gateway.lastCallOf('listConversations')!;
      expect(listCall.args['includeArchived'], isTrue);
      expect(listCall.args['query'], '导出');
      expect(listCall.args['offset'], 50);
      expect(listCall.args['limit'], 50);
      expect(h.conversationsState.conversations.length, 52);
      expect(h.conversationsState.loadingMore, isFalse);
      expect(h.conversationsState.hasMore, isFalse);
      expect(h.conversationsState.error, isNull);
    });

    test('没有 hasMore 时 loadMore 不发请求', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.add(summaryOf('c1'));
      await h.conversations.refresh();
      expect(h.conversationsState.hasMore, isFalse);
      await h.conversations.loadMore();
      expect(h.gateway.callsOf('listConversations').length, 1);
    });

    test('加载更多失败只置 error 并保留已有列表', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.addAll(<ConversationSummary>[
        for (int i = 0; i < 50; i++)
          summaryOf('c-${i.toString().padLeft(2, '0')}', updatedAtUnixSeconds: 100),
      ]);
      await h.conversations.refresh();
      h.gateway.failNext(
        'listConversations',
        const BridgeFailure(code: 'INTERNAL', message: '翻页失败'),
      );
      final Future<void> more = h.conversations.loadMore();
      expect(h.conversationsState.loadingMore, isTrue);
      await more;
      expect(h.conversationsState.loadingMore, isFalse);
      expect(h.conversationsState.error, '翻页失败');
      expect(h.conversationsState.conversations.length, 50);
      expect(h.conversationsState.hasMore, isTrue);
    });

    test('loadMore 在途遇 refresh：迟到成功响应被丢弃，loadingMore 复位且按钮可用', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.addAll(<ConversationSummary>[
        for (int i = 0; i < 50; i++)
          summaryOf(
            'c-${i.toString().padLeft(2, '0')}',
            updatedAtUnixSeconds: 100,
          ),
      ]);
      await h.conversations.refresh();
      expect(h.conversationsState.hasMore, isTrue);

      final Completer<void> gateOldMore = h.gateway.holdNext(
        'listConversations',
      );
      final Future<void> more = h.conversations.loadMore();
      expect(h.conversationsState.loadingMore, isTrue);
      expect(
        h.gateway.lastCallOf('listConversations')!.args,
        <String, Object?>{
          'includeArchived': false,
          'query': null,
          'limit': 50,
          'offset': 50,
        },
      );

      h.gateway.listHandler = ({
        required bool includeArchived,
        required String? query,
        required int limit,
        required int offset,
      }) async {
        if (query == '导出') {
          if (offset == 0) {
            return <ConversationSummary>[
              for (int i = 0; i < 50; i++)
                summaryOf(
                  'n-${i.toString().padLeft(2, '0')}',
                  title: '导出 $i',
                  updatedAtUnixSeconds: 200,
                ),
            ];
          }
          if (offset == 50) {
            return <ConversationSummary>[
              summaryOf(
                'n-50',
                title: '导出 50',
                updatedAtUnixSeconds: 200,
              ),
            ];
          }
          return const <ConversationSummary>[];
        }
        return <ConversationSummary>[
          summaryOf('old-extra', title: '旧翻页', updatedAtUnixSeconds: 100),
        ];
      };

      final Future<void> refreshing = h.conversations.refresh(query: '导出');
      expect(h.conversationsState.loading, isTrue);
      expect(h.conversationsState.loadingMore, isFalse);
      await refreshing;
      expect(h.conversationsState.conversations.length, 50);
      expect(
        h.conversationsState.conversations.first.conversationRef,
        'n-00',
      );
      expect(h.conversationsState.hasMore, isTrue);

      gateOldMore.complete();
      await more;
      expect(h.conversationsState.loading, isFalse);
      expect(h.conversationsState.loadingMore, isFalse);
      expect(h.conversationsState.error, isNull);
      expect(h.conversationsState.hasMore, isTrue);
      expect(h.conversationsState.conversations.length, 50);
      expect(
        h.conversationsState.conversations.map(
          (ConversationSummary item) => item.conversationRef,
        ),
        everyElement(startsWith('n-')),
      );
      expect(
        h.conversationsState.conversations.any(
          (ConversationSummary item) => item.conversationRef == 'old-extra',
        ),
        isFalse,
      );

      await h.conversations.loadMore();
      final AssistantCall last = h.gateway.lastCallOf('listConversations')!;
      expect(last.args['query'], '导出');
      expect(last.args['offset'], 50);
      expect(last.args['includeArchived'], isFalse);
      expect(h.conversationsState.loadingMore, isFalse);
      expect(h.conversationsState.conversations.length, 51);
      expect(
        h.conversationsState.conversations.any(
          (ConversationSummary item) => item.conversationRef == 'n-50',
        ),
        isTrue,
      );
      expect(h.conversationsState.hasMore, isFalse);
    });

    test('loadMore 在途遇 refresh：迟到失败不写 error、不覆盖新查询结果', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.addAll(<ConversationSummary>[
        for (int i = 0; i < 50; i++)
          summaryOf(
            'c-${i.toString().padLeft(2, '0')}',
            updatedAtUnixSeconds: 100,
          ),
      ]);
      await h.conversations.refresh();

      final Completer<void> gateOldMore = h.gateway.holdNext(
        'listConversations',
      );
      final Future<void> more = h.conversations.loadMore();
      expect(h.conversationsState.loadingMore, isTrue);

      h.gateway.listHandler = ({
        required bool includeArchived,
        required String? query,
        required int limit,
        required int offset,
      }) async {
        if (query == '导出') {
          if (offset == 0) {
            return <ConversationSummary>[
              for (int i = 0; i < 50; i++)
                summaryOf(
                  'n-${i.toString().padLeft(2, '0')}',
                  title: '导出 $i',
                  updatedAtUnixSeconds: 200,
                ),
            ];
          }
          return const <ConversationSummary>[];
        }
        throw const BridgeFailure(code: 'INTERNAL', message: '旧翻页失败');
      };

      final Future<void> refreshing = h.conversations.refresh(query: '导出');
      expect(h.conversationsState.loadingMore, isFalse);
      await refreshing;
      gateOldMore.complete();
      await more;
      expect(h.conversationsState.loading, isFalse);
      expect(h.conversationsState.loadingMore, isFalse);
      expect(h.conversationsState.error, isNull);
      expect(h.conversationsState.hasMore, isTrue);
      expect(h.conversationsState.conversations.length, 50);
      expect(
        h.conversationsState.conversations.first.conversationRef,
        'n-00',
      );

      await h.conversations.loadMore();
      final AssistantCall last = h.gateway.lastCallOf('listConversations')!;
      expect(last.args['query'], '导出');
      expect(last.args['offset'], 50);
      expect(h.conversationsState.loadingMore, isFalse);
      expect(h.conversationsState.hasMore, isFalse);
    });
  });

  group('create / select / drafts', () {
    test('create 本地插入列表并初始化空草稿', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.add(
        summaryOf('old', updatedAtUnixSeconds: 100),
      );
      await h.conversations.refresh();
      h.gateway.nextCreatedRef = 'conv-new';
      final String ref = await h.conversations.create('新对话');
      expect(ref, 'conv-new');
      expect(
        h.gateway.callsOf('createConversation').single.args['title'],
        '新对话',
      );
      expect(
        h.conversationsState.conversations.map(
          (ConversationSummary s) => s.conversationRef,
        ),
        contains('conv-new'),
      );
      expect(
        h.conversationsState.conversations
            .firstWhere((ConversationSummary s) => s.conversationRef == 'conv-new')
            .title,
        '新对话',
      );
      expect(h.conversationsState.draftsByConversation['conv-new'], isEmpty);
      expect(h.conversationsState.assistantDraftText('conv-new'), '');
    });

    test('create 失败抛出可读错误且不改列表', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.failNext(
        'createConversation',
        const BridgeFailure(code: 'INVALID_INPUT', message: '标题不合法'),
      );
      await expectLater(
        h.conversations.create('新对话'),
        throwsA(
          isA<TeaAppError>()
              .having((TeaAppError e) => e.code, 'code', 'INVALID_INPUT')
              .having((TeaAppError e) => e.message, 'message', '标题不合法'),
        ),
      );
      expect(h.conversationsState.conversations, isEmpty);
    });

    test('select 载入视图与草稿；旧选择响应被丢弃', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.addAll(<ConversationSummary>[
        summaryOf('c1', title: '会话一'),
        summaryOf('c2', title: '会话二'),
      ]);
      h.gateway.views['c1'] = viewOf(
        'c1',
        title: '会话一',
        drafts: <ConversationDraft>[assistantDraftOf('旧草稿')],
      );
      await h.conversations.select('c1');
      expect(h.conversationsState.activeRef, 'c1');
      expect(h.conversationsState.active?.title, '会话一');
      expect(h.conversationsState.assistantDraftText('c1'), '旧草稿');

      final Completer<void> gate1 = h.gateway.holdNext('getConversation');
      final Completer<void> gate2 = h.gateway.holdNext('getConversation');
      final Future<void> select1 = h.conversations.select('c1');
      final Future<void> select2 = h.conversations.select('c2');
      gate2.complete();
      await select2;
      expect(h.conversationsState.activeRef, 'c2');
      gate1.complete();
      await select1;
      expect(h.conversationsState.activeRef, 'c2');
      expect(h.conversationsState.active?.title, '会话二');
      expect(h.conversationsState.active?.conversationRef, 'c2');
    });

    test('select 在途时保存的新草稿不被旧快照覆盖', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.add(summaryOf('c1'));
      h.gateway.views['c1'] = viewOf(
        'c1',
        drafts: <ConversationDraft>[assistantDraftOf('旧草稿')],
      );
      final Completer<void> gate = h.gateway.holdNext('getConversation');
      final Future<void> selecting = h.conversations.select('c1');
      await flushAssistantEvents(2);
      await h.conversations.saveAssistantDraft('c1', '新草稿');
      expect(h.conversationsState.assistantDraftText('c1'), '新草稿');
      gate.complete();
      await selecting;
      expect(h.conversationsState.activeRef, 'c1');
      expect(h.conversationsState.assistantDraftText('c1'), '新草稿');
      expect(
        h.gateway.callsOf('saveConversationDraft').single.args,
        <String, Object?>{
          'conversationRef': 'c1',
          'kind': 'assistant',
          'payload': <String, Object?>{'text': '新草稿'},
        },
      );
    });

    test('saveAssistantDraft 成功后更新本地草稿；失败抛出且不写本地', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      await h.conversations.saveAssistantDraft('c1', '草稿一');
      expect(h.conversationsState.assistantDraftText('c1'), '草稿一');
      h.gateway.failNext(
        'saveConversationDraft',
        const BridgeFailure(code: 'CONFLICT', message: '保存冲突'),
      );
      await expectLater(
        h.conversations.saveAssistantDraft('c1', '草稿二'),
        throwsA(isA<TeaAppError>()),
      );
      expect(h.conversationsState.assistantDraftText('c1'), '草稿一');
    });
  });

  group('rename / pin / archive / remove / touch', () {
    test('rename 更新列表与活动视图标题', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.add(summaryOf('c1', title: '旧标题'));
      h.gateway.views['c1'] = viewOf('c1', title: '旧标题');
      await h.conversations.refresh();
      await h.conversations.select('c1');
      await h.conversations.rename('c1', '新标题');
      expect(
        h.gateway.callsOf('renameConversation').single.args,
        <String, Object?>{'conversationRef': 'c1', 'title': '新标题'},
      );
      expect(h.conversationsState.conversations.single.title, '新标题');
      expect(h.conversationsState.active?.title, '新标题');
    });

    test('setPinned 用返回摘要替换并重排到置顶组', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.addAll(<ConversationSummary>[
        summaryOf('a', updatedAtUnixSeconds: 100),
        summaryOf('b', updatedAtUnixSeconds: 100),
      ]);
      await h.conversations.refresh();
      expect(
        h.conversationsState.conversations
            .map((ConversationSummary s) => s.conversationRef)
            .toList(),
        <String>['a', 'b'],
      );
      await h.conversations.setPinned('b', true);
      expect(
        h.gateway.callsOf('setConversationPinned').single.args,
        <String, Object?>{'conversationRef': 'b', 'pinned': true},
      );
      expect(h.conversationsState.conversations.first.conversationRef, 'b');
      expect(h.conversationsState.conversations.first.pinned, isTrue);
    });

    test('setArchived 清活动会话并按原过滤条件刷新', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.addAll(<ConversationSummary>[
        summaryOf('c1', title: '导出计划'),
        summaryOf('c2', title: '打标任务'),
      ]);
      h.gateway.views['c1'] = viewOf('c1', title: '导出计划');
      await h.conversations.refresh(includeArchived: true, query: '导出');
      await h.conversations.select('c1');
      await h.conversations.setArchived('c1', true);
      expect(
        h.gateway.callsOf('setConversationArchived').single.args,
        <String, Object?>{'conversationRef': 'c1', 'archived': true},
      );
      expect(h.conversationsState.activeRef, isNull);
      expect(h.conversationsState.active, isNull);
      final AssistantCall listCall = h.gateway.lastCallOf('listConversations')!;
      expect(listCall.args['includeArchived'], isTrue);
      expect(listCall.args['query'], '导出');
      expect(h.conversationsState.listIncludeArchived, isTrue);
      expect(h.conversationsState.listQuery, '导出');
      expect(h.conversationsState.conversations.single.isArchived, isTrue);
    });

    test('remove 成功清理列表、草稿与活动会话；RESOURCE_CONFLICT 保留行', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      h.gateway.conversations.addAll(<ConversationSummary>[
        summaryOf('c1'),
        summaryOf('c2'),
      ]);
      h.gateway.views['c1'] = viewOf('c1');
      await h.conversations.refresh();
      await h.conversations.select('c1');
      await h.conversations.saveAssistantDraft('c1', '待发');
      await h.conversations.remove('c1');
      expect(
        h.gateway.callsOf('deleteConversation').single.args['conversationRef'],
        'c1',
      );
      expect(
        h.conversationsState.conversations
            .map((ConversationSummary s) => s.conversationRef)
            .toList(),
        <String>['c2'],
      );
      expect(h.conversationsState.activeRef, isNull);
      expect(h.conversationsState.active, isNull);
      expect(h.conversationsState.draftsByConversation.containsKey('c1'), isFalse);

      h.gateway.failNext(
        'deleteConversation',
        const BridgeFailure(code: 'RESOURCE_CONFLICT', message: '还有未完成任务'),
      );
      await expectLater(
        h.conversations.remove('c2'),
        throwsA(
          isA<TeaAppError>().having(
            (TeaAppError e) => e.code,
            'code',
            'RESOURCE_CONFLICT',
          ),
        ),
      );
      expect(
        h.conversationsState.conversations
            .map((ConversationSummary s) => s.conversationRef)
            .toList(),
        <String>['c2'],
      );
    });

    test('touchActivity 调用网关并吞掉失败', () async {
      final AssistantHarness h = await createAssistantHarness();
      h.listen();
      await h.conversations.touchActivity('c1');
      expect(
        h.gateway
            .callsOf('touchConversationActivity')
            .single
            .args['conversationRef'],
        'c1',
      );
      h.gateway.failNext(
        'touchConversationActivity',
        const BridgeFailure(code: 'INTERNAL', message: '写活动时间失败'),
      );
      await h.conversations.touchActivity('c1'); // 不应抛出
      expect(h.gateway.callsOf('touchConversationActivity').length, 2);
    });
  });
}
