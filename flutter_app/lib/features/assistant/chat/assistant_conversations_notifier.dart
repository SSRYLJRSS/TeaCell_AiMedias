import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

import 'assistant_gateway.dart';
import 'assistant_models.dart';

const int assistantConversationPageSize = 50;

const Object _unset = Object();

@immutable
class AssistantConversationsState {
  const AssistantConversationsState({
    this.conversations = const <ConversationSummary>[],
    this.activeRef,
    this.active,
    this.draftsByConversation = const <String, Map<String, Map<String, Object?>>>{},
    this.loading = false,
    this.loadingMore = false,
    this.hasMore = false,
    this.error,
    this.listIncludeArchived = false,
    this.listQuery,
    this.initialized = false,
  });

  final List<ConversationSummary> conversations;
  final String? activeRef;
  final ConversationView? active;

  /// conversationRef → kind → payload。助手草稿只写入 `assistant` kind。
  final Map<String, Map<String, Map<String, Object?>>> draftsByConversation;
  final bool loading;
  final bool loadingMore;
  final bool hasMore;
  final String? error;

  /// 侧栏最近一次刷新使用的过滤条件；归档/置顶/加载更多必须沿用它。
  final bool listIncludeArchived;
  final String? listQuery;
  final bool initialized;

  String assistantDraftText(String conversationRef) {
    return draftPayloadText(
      draftsByConversation[conversationRef]?[assistantDraftKind],
    );
  }

  AssistantConversationsState copyWith({
    List<ConversationSummary>? conversations,
    Object? activeRef = _unset,
    Object? active = _unset,
    Map<String, Map<String, Map<String, Object?>>>? draftsByConversation,
    bool? loading,
    bool? loadingMore,
    bool? hasMore,
    Object? error = _unset,
    bool? listIncludeArchived,
    Object? listQuery = _unset,
    bool? initialized,
  }) {
    return AssistantConversationsState(
      conversations: conversations ?? this.conversations,
      activeRef: identical(activeRef, _unset)
          ? this.activeRef
          : activeRef as String?,
      active: identical(active, _unset) ? this.active : active as ConversationView?,
      draftsByConversation: draftsByConversation ?? this.draftsByConversation,
      loading: loading ?? this.loading,
      loadingMore: loadingMore ?? this.loadingMore,
      hasMore: hasMore ?? this.hasMore,
      error: identical(error, _unset) ? this.error : error as String?,
      listIncludeArchived: listIncludeArchived ?? this.listIncludeArchived,
      listQuery: identical(listQuery, _unset)
          ? this.listQuery
          : listQuery as String?,
      initialized: initialized ?? this.initialized,
    );
  }
}

final NotifierProvider<AssistantConversationsNotifier, AssistantConversationsState>
assistantConversationsProvider =
    NotifierProvider<AssistantConversationsNotifier, AssistantConversationsState>(
      AssistantConversationsNotifier.new,
    );

class AssistantConversationsNotifier
    extends Notifier<AssistantConversationsState> {
  late AssistantGateway _gateway;
  bool _disposed = false;
  int _listRevision = 0;
  String? _listInFlightKey;
  Future<void>? _listInFlight;
  int _selectionRevision = 0;
  final Map<String, Map<String, int>> _draftWriteRevisions =
      <String, Map<String, int>>{};
  int _draftWriteCounter = 0;

  @override
  AssistantConversationsState build() {
    _gateway = ref.watch(assistantGatewayProvider);
    _disposed = false;
    _listRevision += 1;
    _selectionRevision += 1;
    _listInFlight = null;
    _listInFlightKey = null;
    _draftWriteRevisions.clear();
    ref.onDispose(() {
      _disposed = true;
    });
    return const AssistantConversationsState();
  }

  void _update(AssistantConversationsState Function(AssistantConversationsState current) fn) {
    if (_disposed) return;
    state = fn(state);
  }

  /// 读取会话列表；同一组查询参数并发刷新单飞复用同一请求，旧响应按序号丢弃。
  Future<void> refresh({bool includeArchived = false, String? query}) {
    final String normalizedQuery = (query == null || query.isEmpty) ? '' : query;
    final String key = '${includeArchived ? 1 : 0}|$normalizedQuery';
    _update(
      (AssistantConversationsState current) => current.copyWith(
        listIncludeArchived: includeArchived,
        listQuery: normalizedQuery.isEmpty ? null : normalizedQuery,
      ),
    );
    final Future<void>? existing = _listInFlight;
    if (existing != null && _listInFlightKey == key) return existing;
    final int requestId = ++_listRevision;
    late final Future<void> promise;
    promise = _performRefresh(
      requestId,
      includeArchived: includeArchived,
      query: normalizedQuery.isEmpty ? null : normalizedQuery,
    ).whenComplete(() {
      if (identical(_listInFlight, promise)) {
        _listInFlight = null;
        _listInFlightKey = null;
      }
    });
    _listInFlight = promise;
    _listInFlightKey = key;
    return promise;
  }

  Future<void> _performRefresh(
    int requestId, {
    required bool includeArchived,
    required String? query,
  }) async {
    // 新刷新取代任何在途 loadMore：先复位 loadingMore，迟到的翻页响应会因
    // requestId != _listRevision 被丢弃，既不污染新结果也不遗留永久忙态。
    _update(
      (AssistantConversationsState current) => current.copyWith(
        loading: true,
        loadingMore: false,
        error: null,
      ),
    );
    try {
      final List<ConversationSummary> conversations = await assistantGuard(
        () => _gateway.listConversations(
          includeArchived: includeArchived,
          query: query,
          limit: assistantConversationPageSize,
          offset: 0,
        ),
        operation: 'conversation-list',
      );
      if (requestId != _listRevision) return;
      _update(
        (AssistantConversationsState current) => current.copyWith(
          conversations: sortConversations(conversations),
          loading: false,
          hasMore: conversations.length == assistantConversationPageSize,
          initialized: true,
        ),
      );
    } catch (error) {
      if (requestId != _listRevision) return;
      _update(
        (AssistantConversationsState current) => current.copyWith(
          loading: false,
          error: assistantErrorMessage(error),
          initialized: true,
        ),
      );
    }
  }

  Future<void> loadMore() async {
    if (state.loading || state.loadingMore || !state.hasMore) return;
    final int requestId = _listRevision;
    final bool includeArchived = state.listIncludeArchived;
    final String? query = state.listQuery;
    final int offset = state.conversations.length;
    _update(
      (AssistantConversationsState current) =>
          current.copyWith(loadingMore: true, error: null),
    );
    try {
      final List<ConversationSummary> next = await assistantGuard(
        () => _gateway.listConversations(
          includeArchived: includeArchived,
          query: query,
          limit: assistantConversationPageSize,
          offset: offset,
        ),
        operation: 'conversation-list-more',
      );
      if (requestId != _listRevision) return;
      _update((AssistantConversationsState current) {
        final Set<String> seen = <String>{
          for (final ConversationSummary item in current.conversations)
            item.conversationRef,
        };
        final List<ConversationSummary> merged = <ConversationSummary>[
          ...current.conversations,
        ];
        for (final ConversationSummary item in next) {
          if (seen.add(item.conversationRef)) merged.add(item);
        }
        return current.copyWith(
          conversations: sortConversations(merged),
          loadingMore: false,
          hasMore: next.length == assistantConversationPageSize,
        );
      });
    } catch (error) {
      if (requestId != _listRevision) return;
      _update(
        (AssistantConversationsState current) => current.copyWith(
          loadingMore: false,
          error: assistantErrorMessage(error),
        ),
      );
    }
  }

  Future<String> create(String title) async {
    final ConversationSummary summary = await assistantGuard(
      () => _gateway.createConversation(title),
      operation: 'conversation-create',
    );
    final String ref = summary.conversationRef;
    _update(
      (AssistantConversationsState current) => current.copyWith(
        conversations: sortConversations(<ConversationSummary>[
          summary,
          ...current.conversations,
        ]),
        draftsByConversation: <String, Map<String, Map<String, Object?>>>{
          ...current.draftsByConversation,
          ref: const <String, Map<String, Object?>>{},
        },
      ),
    );
    return ref;
  }

  /// 读取会话视图与草稿；选择序号防止旧响应覆盖新选择。
  Future<void> select(String conversationRef) async {
    final int revision = ++_selectionRevision;
    final Map<String, int> writesAtStart = <String, int>{
      ...?_draftWriteRevisions[conversationRef],
    };
    _update(
      (AssistantConversationsState current) => current.copyWith(error: null),
    );
    final ConversationView view = await assistantGuard(
      () => _gateway.getConversation(conversationRef),
      operation: 'conversation-get',
    );
    if (revision != _selectionRevision) return;
    final Map<String, Map<String, Object?>> drafts =
        <String, Map<String, Object?>>{};
    for (final ConversationDraft draft in view.drafts) {
      drafts[draft.kind] = draft.payload;
    }
    // 选择响应在途期间已保存的新草稿不能被旧快照覆盖。
    final Map<String, int> writes =
        _draftWriteRevisions[conversationRef] ?? const <String, int>{};
    for (final MapEntry<String, int> entry in writes.entries) {
      if (writesAtStart[entry.key] != entry.value) {
        final Map<String, Object?>? local =
            state.draftsByConversation[conversationRef]?[entry.key];
        if (local != null) drafts[entry.key] = local;
      }
    }
    _update(
      (AssistantConversationsState current) => current.copyWith(
        activeRef: conversationRef,
        active: view,
        draftsByConversation:
            <String, Map<String, Map<String, Object?>>>{
              ...current.draftsByConversation,
              conversationRef: drafts,
            },
      ),
    );
  }

  Future<void> saveAssistantDraft(String conversationRef, String text) async {
    await assistantGuard(
      () => _gateway.saveConversationDraft(
        conversationRef,
        assistantDraftKind,
        <String, Object?>{'text': text},
      ),
      operation: 'conversation-draft',
    );
    _draftWriteCounter += 1;
    final Map<String, int> writes = _draftWriteRevisions.putIfAbsent(
      conversationRef,
      () => <String, int>{},
    );
    writes[assistantDraftKind] = _draftWriteCounter;
    _update((AssistantConversationsState current) {
      final Map<String, Map<String, Object?>> existing =
          current.draftsByConversation[conversationRef] ??
          const <String, Map<String, Object?>>{};
      return current.copyWith(
        draftsByConversation: <String, Map<String, Map<String, Object?>>>{
          ...current.draftsByConversation,
          conversationRef: <String, Map<String, Object?>>{
            ...existing,
            assistantDraftKind: <String, Object?>{'text': text},
          },
        },
      );
    });
  }

  Future<void> rename(String conversationRef, String title) async {
    final ConversationSummary updated = await assistantGuard(
      () => _gateway.renameConversation(conversationRef, title),
      operation: 'conversation-rename',
    );
    _update((AssistantConversationsState current) {
      final ConversationView? active = current.active;
      return current.copyWith(
        conversations: <ConversationSummary>[
          for (final ConversationSummary item in current.conversations)
            if (item.conversationRef == conversationRef) updated else item,
        ],
        active: active != null && active.conversationRef == conversationRef
            ? ConversationView(
                conversationRef: active.conversationRef,
                title: updated.title,
                status: active.status,
                createdAtUnixSeconds: active.createdAtUnixSeconds,
                updatedAtUnixSeconds: active.updatedAtUnixSeconds,
                drafts: active.drafts,
                attachments: active.attachments,
                links: active.links,
              )
            : active,
      );
    });
  }

  /// 置顶后本地稳定重排：置顶项移到前部，同组保持最近活动顺序。
  Future<void> setPinned(String conversationRef, bool pinned) async {
    final ConversationSummary updated = await assistantGuard(
      () => _gateway.setConversationPinned(conversationRef, pinned),
      operation: 'conversation-pin',
    );
    _update((AssistantConversationsState current) {
      final List<ConversationSummary> next = <ConversationSummary>[
        for (final ConversationSummary item in current.conversations)
          if (item.conversationRef == conversationRef) updated else item,
      ];
      return current.copyWith(conversations: sortConversations(next));
    });
  }

  /// 归档/恢复后保持侧栏当前过滤条件，不退回默认视图。
  Future<void> setArchived(String conversationRef, bool archived) async {
    await assistantGuard(
      () => _gateway.setConversationArchived(conversationRef, archived),
      operation: 'conversation-archive',
    );
    _update((AssistantConversationsState current) {
      if (archived && current.activeRef == conversationRef) {
        return current.copyWith(activeRef: null, active: null);
      }
      return current;
    });
    await refresh(
      includeArchived: state.listIncludeArchived,
      query: state.listQuery,
    );
  }

  /// 删除会话；后端因未完成任务拒绝（RESOURCE_CONFLICT）时抛出并保留行。
  Future<void> remove(String conversationRef) async {
    await assistantGuard(
      () => _gateway.deleteConversation(conversationRef),
      operation: 'conversation-delete',
    );
    _draftWriteRevisions.remove(conversationRef);
    _update((AssistantConversationsState current) {
      final Map<String, Map<String, Map<String, Object?>>> drafts =
          <String, Map<String, Map<String, Object?>>>{
            ...current.draftsByConversation,
          }..remove(conversationRef);
      return current.copyWith(
        conversations: <ConversationSummary>[
          for (final ConversationSummary item in current.conversations)
            if (item.conversationRef != conversationRef) item,
        ],
        draftsByConversation: drafts,
        activeRef: current.activeRef == conversationRef
            ? null
            : current.activeRef,
        active: current.active?.conversationRef == conversationRef
            ? null
            : current.active,
      );
    });
  }

  /// 活动时间只影响排序，失败不打断发送链路。
  Future<void> touchActivity(String conversationRef) async {
    try {
      await assistantGuard(
        () => _gateway.touchConversationActivity(conversationRef),
        operation: 'conversation-touch',
      );
    } catch (_) {
      // 活动时间写入失败只影响排序，不影响消息发送；刻意吞掉。
    }
  }
}

/// 删除失败时的用户可见文案：只按错误码判别 RESOURCE_CONFLICT。
String conversationActionErrorText(Object error) {
  if (error is TeaAppError && error.code == 'RESOURCE_CONFLICT') {
    return agentDeleteConflictMessage;
  }
  return assistantErrorMessage(error);
}
