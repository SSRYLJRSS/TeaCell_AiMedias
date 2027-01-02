import 'package:flutter_test/flutter_test.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_models.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/markdown/markdown_blocks.dart';

import 'assistant_test_support.dart';

void main() {
  group('权限档位', () {
    test('选项顺序从窄到宽且标签/说明齐全', () {
      expect(
        agentPermissionOptions
            .map((AgentPermissionOption o) => o.value)
            .toList(),
        <AgentPermission>[
          AgentPermission.read,
          AgentPermission.standard,
          AgentPermission.full,
        ],
      );
      expect(agentPermissionOptions[0].label, '仅阅读');
      expect(agentPermissionOptions[1].label, '可执行改动');
      expect(agentPermissionOptions[2].label, '完全权限');
      for (final AgentPermissionOption option in agentPermissionOptions) {
        expect(option.summary, isNotEmpty);
      }
      expect(agentPermissionFullConfirmText, contains('完全权限'));
      expect(agentPermissionFullConfirmText, contains('批准'));
    });

    test('默认 standard，未知取值收窄为默认档', () {
      expect(defaultAgentPermission, AgentPermission.standard);
      expect(normalizeAgentPermission(null), AgentPermission.standard);
      expect(normalizeAgentPermission('nope'), AgentPermission.standard);
      expect(normalizeAgentPermission(42), AgentPermission.standard);
      expect(normalizeAgentPermission('read'), AgentPermission.read);
      expect(normalizeAgentPermission('standard'), AgentPermission.standard);
      expect(normalizeAgentPermission('full'), AgentPermission.full);
      expect(normalizeAgentPermission(AgentPermission.full), AgentPermission.full);
      expect(parseAgentPermission('admin'), isNull);
      expect(parseAgentPermission(AgentPermission.read), AgentPermission.read);
    });

    test('标签与协议 wire 值', () {
      expect(agentPermissionLabel(AgentPermission.read), '仅阅读');
      expect(agentPermissionLabel(AgentPermission.standard), '可执行改动');
      expect(agentPermissionLabel(AgentPermission.full), '完全权限');
      expect(agentPermissionWire(AgentPermission.read), 'read');
      expect(agentPermissionWire(AgentPermission.standard), 'standard');
      expect(agentPermissionWire(AgentPermission.full), 'full');
    });
  });

  group('错误文案与分类', () {
    test('协议码表与未知码回落', () {
      expect(
        readableAgentError('PLAN_CHANGED', 'raw'),
        agentErrorMessages['PLAN_CHANGED'],
      );
      expect(readableAgentError('RUN_FAILED', '原始消息'), '原始消息');
      expect(readableAgentError('UNKNOWN_CODE', '原始消息'), '原始消息');
      expect(isAgentErrorCode('PLAN_CHANGED'), isTrue);
      expect(isAgentErrorCode('AGENT_HOST_INTERRUPTED'), isFalse);
      expect(isAgentErrorCode('RUN_FAILED'), isFalse);
    });

    test('Host 生命周期与绑定错误给可行动文案', () {
      final String interrupted = readableHostError(
        'AGENT_HOST_INTERRUPTED',
        'fallback',
      );
      expect(interrupted, contains('恢复 Agent 服务'));
      expect(
        readableHostError('AGENT_SERVICE_UNBOUND', 'fallback'),
        contains('设置 → AI 服务'),
      );
      expect(
        readableHostError('AGENT_MODEL_NETWORK_DISABLED', 'fallback'),
        contains('网络出口'),
      );
      expect(readableHostError('SOME_OTHER', 'fallback'), 'fallback');
    });

    test('RUN_FAILED 且带网关类别时优先网关具体原因，已知协议码不被覆盖', () {
      expect(
        readableRunFailure('RUN_FAILED', 'UPSTREAM_HTTP'),
        gatewayFailureText['UPSTREAM_HTTP'],
      );
      expect(
        readableRunFailure('RUN_FAILED', 'TIMEOUT'),
        gatewayFailureText['TIMEOUT'],
      );
      expect(
        readableRunFailure('RUN_FAILED', 'NOT_A_GATEWAY_CODE'),
        contains('查看诊断'),
      );
      expect(readableRunFailure('RUN_FAILED', null), contains('查看诊断'));
      expect(
        readableRunFailure('PLAN_CHANGED', 'TIMEOUT'),
        agentErrorMessages['PLAN_CHANGED'],
      );
    });

    test('readableAssistantError 先查 Host/绑定表再查协议表再回落原文', () {
      final TeaAppError hostError = assistantError(
        'AGENT_SESSION_NOT_FOUND',
        '原始',
      );
      expect(readableAssistantError(hostError), contains('新会话继续'));
      final TeaAppError agentError = assistantError('PLAN_EXPIRED', '原始');
      expect(readableAssistantError(agentError), agentErrorMessages['PLAN_EXPIRED']);
      final TeaAppError other = assistantError('WEIRD', '后端原文');
      expect(readableAssistantError(other), '后端原文');
    });

    test('isRunGoneError 只认 RUN_MISMATCH 与特定冲突文案', () {
      expect(
        isRunGoneError(assistantError('RUN_MISMATCH', '任意')),
        isTrue,
      );
      expect(
        isRunGoneError(assistantError('CONFLICT', '运行已结束或引用不匹配')),
        isTrue,
      );
      expect(
        isRunGoneError(assistantError('CONFLICT', '运行引用已变化')),
        isTrue,
      );
      expect(
        isRunGoneError(assistantError('CONFLICT', '其他冲突')),
        isFalse,
      );
      expect(isRunGoneError(assistantError('NOT_FOUND', '运行已结束')), isFalse);
    });

    test('assistantGuard 把桥失败包成保留 code 的 TeaAppError', () async {
      const BridgeFailure failure = BridgeFailure(
        code: 'SERVICE_UNAVAILABLE',
        message: '服务不可用',
      );
      await expectLater(
        assistantGuard<void>(() => Future<void>.error(failure)),
        throwsA(
          isA<TeaAppError>()
              .having((TeaAppError e) => e.code, 'code', 'SERVICE_UNAVAILABLE')
              .having((TeaAppError e) => e.message, 'message', '服务不可用'),
        ),
      );
      final TeaAppError existing = assistantError('PLAN_CHANGED', '计划已变');
      expect(assistantErrorFrom(existing), same(existing));
      final TeaAppError converted = assistantErrorFrom(failure);
      expect(converted.code, 'SERVICE_UNAVAILABLE');
      expect(assistantErrorMessage(existing), '计划已变');
      expect(assistantErrorMessage(StateError('boom')), contains('boom'));
    });
  });

  group('JSON 解析助手', () {
    test('map/list/string/int/bool 宽容解析', () {
      expect(assistantJsonMap(<String, Object?>{'a': 1}), <String, Object?>{'a': 1});
      expect(assistantJsonMap(<dynamic, dynamic>{'b': 2}), <String, Object?>{'b': 2});
      expect(assistantJsonMap('nope'), isEmpty);
      expect(assistantJsonList(<Object?>[1, 2]), <Object?>[1, 2]);
      expect(assistantJsonList('nope'), isEmpty);
      expect(assistantJsonString('x'), 'x');
      expect(assistantJsonString(3, fallback: 'f'), 'f');
      expect(assistantJsonOptionalString(''), isNull);
      expect(assistantJsonOptionalString('a'), 'a');
      expect(assistantJsonInt(4.9), 4);
      expect(assistantJsonInt('42'), 42);
      expect(assistantJsonInt('bad', fallback: 7), 7);
      expect(assistantJsonOptionalInt('8'), 8);
      expect(assistantJsonOptionalInt('bad'), isNull);
      expect(assistantJsonBool(true), isTrue);
      expect(assistantJsonBool('true'), isFalse);
      expect(assistantJsonBool('x', fallback: true), isTrue);
    });
  });

  group('Prompt 上限', () {
    test('按 UTF-8 字节计 4096，中文每字 3 字节', () {
      expect(agentPromptUtf8Bytes('中'), 3);
      expect(isAgentPromptTooLong('a' * 4096), isFalse);
      expect(isAgentPromptTooLong('a' * 4097), isTrue);
      expect(isAgentPromptTooLong('中' * 1365), isFalse); // 4095 bytes
      expect(isAgentPromptTooLong('中' * 1366), isTrue); // 4098 bytes
      expect(agentPromptMaxUtf8Bytes, 4096);
      expect(agentDraftSaveDelayMs, 600);
    });
  });

  group('帧解析与 DTO', () {
    test('parseAgentHostFrame 忽略非法帧并解析 delta/settled/error/host.status', () {
      expect(parseAgentHostFrame('not json'), isNull);
      expect(parseAgentHostFrame('[]'), isNull);
      expect(parseAgentHostFrame('{"type":"delta","instance":""}'), isNull);
      expect(parseAgentHostFrame('{"type":"weird","instance":"host-1"}'), isNull);
      expect(
        parseAgentHostFrame(
          '{"type":"delta","instance":"host-1","conversationId":"c1"}',
        ),
        isNull,
      );
      final AgentHostFrame? delta = parseAgentHostFrame(
        '{"protocol":1,"instance":"host-1","sequence":2,"type":"delta",'
        '"conversationId":"c1","runId":"r1","text":"hi"}',
      );
      expect(delta, isNotNull);
      expect(delta!.type, AgentFrameType.delta);
      expect(delta.protocol, 1);
      expect(delta.sequence, 2);
      expect(delta.instance, 'host-1');
      expect(delta.conversationId, 'c1');
      expect(delta.runId, 'r1');
      expect(delta.text, 'hi');
      expect(delta.isProtocol, isTrue);

      final AgentHostFrame? settled = parseAgentHostFrame(
        '{"protocol":1,"instance":"host-1","sequence":3,"type":"settled",'
        '"conversationId":"c1","runId":"r1","aborted":true}',
      );
      expect(settled, isNotNull);
      expect(settled!.type, AgentFrameType.settled);
      expect(settled.aborted, isTrue);

      final AgentHostFrame? error = parseAgentHostFrame(
        '{"protocol":1,"instance":"host-1","sequence":4,"type":"error",'
        '"conversationId":"c1","runId":"r1","code":"RUN_FAILED",'
        '"gatewayError":{"code":"UPSTREAM_HTTP","status":502}}',
      );
      expect(error, isNotNull);
      expect(error!.type, AgentFrameType.error);
      expect(error.code, 'RUN_FAILED');
      expect(error.gatewayError?.code, 'UPSTREAM_HTTP');
      expect(error.gatewayError?.status, 502);

      final AgentHostFrame? hostStatus = parseAgentHostFrame(
        '{"type":"host.status","instance":"host-1","state":"interrupted",'
        '"reason":"pipe closed"}',
      );
      expect(hostStatus, isNotNull);
      expect(hostStatus!.type, AgentFrameType.hostStatus);
      expect(hostStatus.isHostStatus, isTrue);
      expect(hostStatus.hostState, 'interrupted');
      expect(hostStatus.reason, 'pipe closed');
    });

    test('DTOS 解析：Host 状态、会话打开、发送确认与历史', () {
      final AgentHostStatus status = AgentHostStatus.fromJson(<String, Object?>{
        'hostInstanceId': 'host-9',
        'protocolVersion': 1,
        'sdkVersion': 'sdk',
        'recoveredStrandedHost': true,
        'modelNetworkEnabled': true,
      });
      expect(status.hostInstanceId, 'host-9');
      expect(status.recoveredStrandedHost, isTrue);

      final AgentConversationOpenResult opened =
          AgentConversationOpenResult.fromJson(<String, Object?>{
            'hostInstanceId': 'host-9',
            'conversationRef': 'c1',
            'sessionId': 's1',
          });
      expect(opened.sessionId, 's1');

      final AgentRunDispatch accepted = AgentRunDispatch.fromJson(
        <String, Object?>{'runId': 'r1', 'state': 'accepted'},
      );
      expect(accepted.isAccepted, isTrue);
      expect(accepted.isOutcomeUnknown, isFalse);
      final AgentRunDispatch unknown = AgentRunDispatch.fromJson(
        <String, Object?>{'runId': 'r2', 'state': 'outcome_unknown'},
      );
      expect(unknown.isOutcomeUnknown, isTrue);
      final AgentRunDispatch unknown2 = AgentRunDispatch.fromJson(
        <String, Object?>{'runId': 'r3', 'state': 'outcomeUnknown'},
      );
      expect(unknown2.isOutcomeUnknown, isTrue);
      expect(
        () => AgentRunDispatch.fromJson(<String, Object?>{'runId': 'r4'}),
        throwsA(
          isA<TeaAppError>().having(
            (TeaAppError e) => e.code,
            'code',
            TeaErrorCodes.invalidResponse,
          ),
        ),
      );

      final List<AgentHistoryMessage> wrapped = parseAgentHistoryMessages(
        <String, Object?>{
          'messages': <Object?>[
            <String, Object?>{
              'id': 'h1',
              'role': 'user',
              'text': '你好',
            },
            <String, Object?>{'role': 'assistant', 'text': '在的', 'stopReason': 'stop'},
            <String, Object?>{'role': 'system', 'text': '跳过'},
            'bad',
          ],
        },
      );
      expect(wrapped.length, 2);
      expect(wrapped[0].id, 'h1');
      expect(wrapped[1].id, 'history_1');
      expect(wrapped[1].stopReason, 'stop');
      expect(parseAgentHistoryMessages(null), isEmpty);
      expect(parseAgentHistoryMessages(<Object?>[]), isEmpty);
    });

    test('计划/任务 DTO 对齐真实 wire：字符串 epoch/revision 与对象 monetaryLimit 保真', () {
      final Map<String, Object?> planRaw = <String, Object?>{
        'schemaVersion': 1,
        'planId': 'p1',
        'capability': 'exports.prepare',
        'library': <String, Object?>{
          'libraryId': 'lib-1',
          'libraryEpoch': 'epoch_hex_abc',
        },
        'reviewStatus': 'pending',
        'reviewKind': 'ordinary',
        'originKind': 'pi',
        'originLabel': '助手',
        'itemCount': 2,
        'summary': '导出 2 项素材',
        'reviewRef': 'review-1',
        'expiresAtUnixSeconds': 9999999999,
        'scope': <String, Object?>{
          'scopeRef': 'scope-1',
          'sourceRef': 'sel-src',
          'serviceRef': 'svc-1',
          'serviceRevision': 'rev_hex_2',
          'model': 'gpt-x',
        },
        'budget': <String, Object?>{
          'maxRequests': 5,
          'maxTokens': 1000,
          'maxSeconds': 60,
          'maxItems': 10,
          'monetaryLimit': <String, Object?>{
            'currency': 'USD',
            'amountMicrounits': 1000000,
          },
        },
      };
      final Map<String, Object?> operationRaw = <String, Object?>{
        'schemaVersion': 1,
        'operationId': 'op-1',
        'library': <String, Object?>{
          'libraryId': 'lib-1',
          'libraryEpoch': 'epoch_hex_abc',
        },
        'revision': 3,
        'state': 'running',
        'phase': 'executing',
        'completed': 1,
        'failed': 0,
        'total': 2,
        'resultSelectionRef': 'sel-out',
        'errorCode': 'X',
        'canCancel': true,
        'canResume': false,
      };

      final PlanPreview plan = PlanPreview.fromJson(planRaw);
      expect(plan.library.libraryId, 'lib-1');
      expect(plan.library.libraryEpoch, 'epoch_hex_abc');
      expect(plan.scope.sourceRef, 'sel-src');
      expect(plan.scope.serviceRef, 'svc-1');
      expect(plan.scope.serviceRevision, 'rev_hex_2');
      expect(plan.scope.model, 'gpt-x');
      expect(plan.originLabel, '助手');
      expect(plan.budget.maxRequests, 5);
      expect(plan.budget.monetaryLimit, isNotNull);
      expect(plan.budget.monetaryLimit!.currency, 'USD');
      expect(plan.budget.monetaryLimit!.amountMicrounits, 1000000);

      final OperationSnapshot operation = OperationSnapshot.fromJson(
        operationRaw,
      );
      expect(operation.library.libraryId, 'lib-1');
      expect(operation.library.libraryEpoch, 'epoch_hex_abc');
      expect(operation.revision, 3);
      expect(operation.total, 2);
      expect(operation.resultSelectionRef, 'sel-out');
      expect(operation.errorCode, 'X');

      final ConversationWork work = ConversationWork.fromJson(
        <String, Object?>{
          'plans': <Object?>[planRaw],
          'operations': <Object?>[operationRaw],
        },
      );
      expect(work.plans.single.library.libraryEpoch, 'epoch_hex_abc');
      expect(
        work.plans.single.budget.monetaryLimit!.amountMicrounits,
        1000000,
      );
      expect(work.operations.single.library.libraryEpoch, 'epoch_hex_abc');
    });

    test('计划/任务 DTO 错误形状容错：类型不符按缺失降级且不抛错', () {
      final PlanPreview plan = PlanPreview.fromJson(<String, Object?>{
        'planId': 'p-bad',
        'library': <String, Object?>{'libraryId': 'lib', 'libraryEpoch': 42},
        'scope': <String, Object?>{'scopeRef': 's', 'serviceRevision': 7},
        'budget': <String, Object?>{
          'maxRequests': 1,
          'maxTokens': 1,
          'maxSeconds': 1,
          'maxItems': 1,
          'monetaryLimit': 12.5,
        },
      });
      expect(plan.library.libraryEpoch, '');
      expect(plan.scope.serviceRevision, isNull);
      expect(plan.budget.monetaryLimit, isNull);

      final PlanPreview stringLimit = PlanPreview.fromJson(<String, Object?>{
        'planId': 'p-bad-2',
        'library': <String, Object?>{'libraryId': 'lib', 'libraryEpoch': 'e'},
        'scope': <String, Object?>{'scopeRef': 's'},
        'budget': <String, Object?>{
          'maxRequests': 1,
          'maxTokens': 1,
          'maxSeconds': 1,
          'maxItems': 1,
          'monetaryLimit': '100',
        },
      });
      expect(stringLimit.budget.monetaryLimit, isNull);

      final PlanBudget malformed = PlanBudget.fromJson(<String, Object?>{
        'maxRequests': 1,
        'maxTokens': 1,
        'maxSeconds': 1,
        'maxItems': 1,
        'monetaryLimit': <String, Object?>{
          'currency': 5,
          'amountMicrounits': 'many',
        },
      });
      expect(malformed.monetaryLimit, isNotNull);
      expect(malformed.monetaryLimit!.currency, '');
      expect(malformed.monetaryLimit!.amountMicrounits, 0);

      final ConversationWork empty = ConversationWork.fromJson('not a map');
      expect(empty.plans, isEmpty);
      expect(empty.operations, isEmpty);
    });

    test('会话模型：列表、视图、草稿与归档/活动字段', () {
      final List<ConversationSummary> list = parseConversationList(<Object?>[
        <String, Object?>{
          'conversationRef': 'c1',
          'title': '导出计划',
          'status': 'archived',
          'createdAtUnixSeconds': 10,
          'updatedAtUnixSeconds': 20,
          'pinned': true,
        },
      ]);
      expect(list.single.title, '导出计划');
      expect(list.single.isArchived, isTrue);
      expect(list.single.activityUnixSeconds, 20);
      expect(list.single.pinned, isTrue);

      final ConversationView view = ConversationView.fromJson(<String, Object?>{
        'conversationRef': 'c1',
        'title': 't',
        'status': 'active',
        'createdAtUnixSeconds': 1,
        'updatedAtUnixSeconds': 2,
        'drafts': <Object?>[
          <String, Object?>{
            'kind': 'assistant',
            'payload': <String, Object?>{'text': '草稿'},
            'revision': 2,
            'updatedAtUnixSeconds': 3,
          },
        ],
        'attachments': <Object?>[
          <String, Object?>{
            'attachmentRef': 'a1',
            'assetId': 9,
            'displayName': '图',
            'available': false,
          },
        ],
        'links': <Object?>[
          <String, Object?>{'kind': 'plan', 'reference': 'p1'},
        ],
      });
      expect(view.drafts.single.kind, 'assistant');
      expect(draftPayloadText(view.drafts.single.payload), '草稿');
      expect(draftPayloadText(<String, Object?>{'text': 1}), '');
      expect(draftPayloadText(null), '');
      expect(view.attachments.single.available, isFalse);
      expect(view.links.single.reference, 'p1');
    });

    test('计划预览：永久删除、待确认、来源与能力文案', () {
      final PlanPreview plan = planOf(
        'p1',
        reviewKind: 'permanent_trash',
        originKind: 'mcp',
        originLabel: '外部助手 A',
        capability: 'trash.empty.prepare',
      );
      expect(plan.isPermanentTrash, isTrue);
      expect(isPermanentTrashPlan(plan), isTrue);
      expect(plan.isPending, isTrue);
      expect(planOriginLabel(plan), '外部助手 A');

      expect(planOriginLabel(planOf('p2', originKind: 'mcp')), '外部 MCP');
      expect(planOriginLabel(planOf('p3', originKind: 'pi')), '助手');
      expect(planOriginLabel(planOf('p4', originKind: 'gui')), '本机界面');
      expect(
        planOriginLabel(planOf('p5', originKind: 'custom-source', originLabel: '自定义')),
        '自定义',
      );
      expect(planOriginLabel(planOf('p6', originKind: 'custom-source')), 'custom-source');
      expect(planCapabilityLabel('trash.empty.prepare'), '准备清空回收站');
      expect(planCapabilityLabel('unknown.cap'), 'unknown.cap');
      expect(planReviewStatusLabel('pending'), '待确认');
      expect(planReviewStatusLabel('approved'), '已批准');
      expect(planReviewStatusLabel('expired'), '已过期');
      expect(planReviewStatusLabel('invalidated'), '已失效');
      expect(planReviewStatusLabel('consumed'), '已使用');
      expect(planReviewStatusLabel('weird'), 'weird');
      expect(operationStateLabel('outcome_unknown'), '结果待核实');
      expect(operationStateLabel('running'), '执行中');
      expect(operationOf('op1', state: 'outcome_unknown').isOutcomeUnknown, isTrue);
    });
  });

  group('Markdown 分块与缓存', () {
    test('按空行分块，围栏代码块内部不拆，未闭合代码块仍成块', () {
      expect(splitMarkdownBlocks(''), isEmpty);
      expect(
        markdownSources('第一段\n\n第二段\n\n\n第三段'),
        <String>['第一段', '第二段', '第三段'],
      );
      expect(
        markdownSources('前文\n\n```dart\nvoid main() {\n\n  print(1);\n}\n```\n\n尾文'),
        <String>[
          '前文',
          '```dart\nvoid main() {\n\n  print(1);\n}\n```',
          '尾文',
        ],
      );
      expect(
        markdownSources('开头\n\n```dart\n未闭合\n\n还在代码里'),
        <String>['开头', '```dart\n未闭合\n\n还在代码里'],
      );
      expect(splitMarkdownBlocks('   \n\n\t\n'), isEmpty);
      expect(
        markdownSources('~~~\ntext\n~~~'),
        <String>['~~~\ntext\n~~~'],
      );
    });

    test('MarkdownBlockCache 同一文本无变化、追加只改末块、缩短标记 removed', () {
      final MarkdownBlockCache cache = MarkdownBlockCache();
      final MarkdownBlockUpdate first = cache.update('第一段\n\n第二');
      expect(first.blocks, <String>['第一段', '第二']);
      expect(first.changedIndexes, <int>[0, 1]);
      expect(first.removed, isFalse);

      final MarkdownBlockUpdate same = cache.update('第一段\n\n第二');
      expect(same.changedIndexes, isEmpty);
      expect(same.removed, isFalse);

      final MarkdownBlockUpdate appended = cache.update('第一段\n\n第二段');
      expect(appended.changedIndexes, <int>[1]);
      expect(appended.removed, isFalse);
      expect(appended.blocks, <String>['第一段', '第二段']);

      final MarkdownBlockUpdate shorter = cache.update('第一段');
      expect(shorter.changedIndexes, isEmpty);
      expect(shorter.removed, isTrue);
      expect(shorter.blocks, <String>['第一段']);

      final MarkdownBlockUpdate cleared = cache.update('');
      expect(cleared.blocks, isEmpty);
      expect(cleared.removed, isTrue);
      expect(cleared.changedIndexes, isEmpty);

      cache.reset();
      expect(cache.blocks, isEmpty);
    });
  });

  group('会话排序与分组', () {
    test('sortConversations：置顶 > 活动 > 归档，再按活动倒序与 ref 稳定', () {
      final List<ConversationSummary> items = <ConversationSummary>[
        summaryOf('a', updatedAtUnixSeconds: 100),
        summaryOf('b', pinned: true, updatedAtUnixSeconds: 10),
        summaryOf('c', archived: true, updatedAtUnixSeconds: 999),
        summaryOf('d', updatedAtUnixSeconds: 200),
        summaryOf('e', updatedAtUnixSeconds: 100),
      ];
      final List<String> refs = sortConversations(
        items,
      ).map((ConversationSummary s) => s.conversationRef).toList();
      expect(refs, <String>['b', 'd', 'a', 'e', 'c']);
    });

    test('groupConversations：置顶/今天/昨天/最近 7 天/更早/已归档', () {
      final DateTime now = DateTime(2026, 6, 15, 12);
      final int nowMs = now.millisecondsSinceEpoch;
      int atDay(int daysAgo) {
        final DateTime day = DateTime(now.year, now.month, now.day - daysAgo, 12);
        return day.millisecondsSinceEpoch ~/ 1000;
      }

      final List<ConversationSummary> items = <ConversationSummary>[
        summaryOf('pin', pinned: true, updatedAtUnixSeconds: atDay(30)),
        summaryOf('today', updatedAtUnixSeconds: atDay(0)),
        summaryOf('future', updatedAtUnixSeconds: atDay(-2)),
        summaryOf('yesterday', updatedAtUnixSeconds: atDay(1)),
        summaryOf('week', updatedAtUnixSeconds: atDay(3)),
        summaryOf('earlier', updatedAtUnixSeconds: atDay(10)),
        summaryOf('oldest', updatedAtUnixSeconds: atDay(30), archived: true),
        summaryOf('pin-archived', pinned: true, archived: true, updatedAtUnixSeconds: atDay(20)),
      ];

      final List<ConversationGroup> groups = groupConversations(
        items,
        nowUnixMs: nowMs,
        includeArchived: true,
      );
      expect(
        groups.map((ConversationGroup g) => g.key).toList(),
        <String>['pinned', 'today', 'yesterday', 'week', 'earlier', 'archived'],
      );
      expect(
        groups.firstWhere((ConversationGroup g) => g.key == 'pinned').items
            .map((ConversationSummary s) => s.conversationRef)
            .toList(),
        <String>['pin', 'pin-archived'],
      );
      expect(
        groups.firstWhere((ConversationGroup g) => g.key == 'today').items
            .map((ConversationSummary s) => s.conversationRef)
            .toList(),
        <String>['future', 'today'],
      );
      expect(
        groups.firstWhere((ConversationGroup g) => g.key == 'yesterday').items
            .map((ConversationSummary s) => s.conversationRef)
            .toList(),
        <String>['yesterday'],
      );
      expect(
        groups.firstWhere((ConversationGroup g) => g.key == 'week').items
            .map((ConversationSummary s) => s.conversationRef)
            .toList(),
        <String>['week'],
      );
      expect(
        groups.firstWhere((ConversationGroup g) => g.key == 'earlier').items
            .map((ConversationSummary s) => s.conversationRef)
            .toList(),
        <String>['earlier'],
      );
      expect(
        groups.firstWhere((ConversationGroup g) => g.key == 'archived').items
            .map((ConversationSummary s) => s.conversationRef)
            .toList(),
        <String>['oldest'],
      );

      final List<ConversationGroup> withoutArchived = groupConversations(
        <ConversationSummary>[
          summaryOf('active', updatedAtUnixSeconds: atDay(0)),
          summaryOf('old', archived: true, updatedAtUnixSeconds: atDay(0)),
        ],
        nowUnixMs: nowMs,
      );
      expect(
        withoutArchived.expand((ConversationGroup g) => g.items).map(
          (ConversationSummary s) => s.conversationRef,
        ),
        <String>['active'],
      );
      expect(groupConversations(const <ConversationSummary>[], nowUnixMs: nowMs), isEmpty);
    });
  });
}
