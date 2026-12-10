/** 会话索引与持久草稿的前端投影。
 *
 * 关键约束（v2 A1-06）：草稿按稳定 conversationRef 分桶保存，切换/交替编辑两个会话
 * 不会互相串清单；重开或切页时按 ref 重新拉取投影重建，而不是依赖「最近一个」全局 ID。
 * Pi transcript 仍是唯一上下文源，本 store 只投影宿主元数据。
 */
import { create } from "zustand";
import {
  attachConversationAsset,
  createConversation,
  deleteConversation,
  getConversation,
  linkConversation,
  listConversations,
  renameConversation,
  saveConversationDraft,
  setConversationArchived,
  setConversationPinned,
  touchConversationActivity,
  type ConversationAttachment,
  type ConversationDraft,
  type ConversationLinkKind,
  type ConversationSummary,
  type ConversationView,
  type DraftKind,
} from "@/api/conversations";
import { logger } from "@/utils/logger";

export type DraftMap = Partial<Record<DraftKind, unknown>>;

/** 每页会话数（修 HIS-06：历史列表分页懒加载，避免一次性全量拉取渲染）。 */
const PAGE_SIZE = 50;

export interface ListParams {
  includeArchived: boolean;
  query?: string;
}

interface ConversationState {
  conversations: ConversationSummary[];
  activeRef: string | null;
  active: ConversationView | null;
  /** conversationRef → (draftKind → payload)，保证两个会话的草稿互相隔离。 */
  draftsByConversation: Record<string, DraftMap>;
  loading: boolean;
  loadingMore: boolean;
  /** 当前列表的查询参数，归档/刷新时据此保留侧栏当前的过滤条件（修 HIS-05）。 */
  listParams: ListParams;
  /** 是否还有下一页（首屏返回条数达到 PAGE_SIZE 时可能还有）。 */
  hasMore: boolean;
  error: string | null;
  refresh: (includeArchived?: boolean, query?: string) => Promise<void>;
  loadMore: () => Promise<void>;
  create: (title: string) => Promise<string>;
  select: (conversationRef: string) => Promise<void>;
  saveDraft: (
    conversationRef: string,
    kind: DraftKind,
    payload: Record<string, unknown>,
  ) => Promise<ConversationDraft>;
  rename: (conversationRef: string, title: string) => Promise<void>;
  setArchived: (conversationRef: string, archived: boolean) => Promise<void>;
  setPinned: (conversationRef: string, pinned: boolean) => Promise<void>;
  touchActivity: (conversationRef: string) => Promise<void>;
  remove: (conversationRef: string) => Promise<void>;
  attachAsset: (
    conversationRef: string,
    assetId: number,
    displayName: string,
  ) => Promise<ConversationAttachment>;
  link: (
    conversationRef: string,
    kind: ConversationLinkKind,
    reference: string,
  ) => Promise<void>;
  draftFor: (conversationRef: string, kind: DraftKind) => unknown;
}

function messageOf(error: unknown): string {
  return error instanceof Error ? error.message : String(error);
}

let selectionRevision = 0;
const draftWriteRevisions = new Map<string, Map<DraftKind, number>>();
let draftWriteRevision = 0;
/** 列表请求序号：并发/乱序返回时只允许最新一次 refresh 的结果落地，避免旧响应
 *  覆盖新列表（修 HIS-02 的列表面：最近恢复 vs 侧栏挂载交错）。 */
let listRevision = 0;
/** 列表刷新单飞句柄：相同查询参数并发调用共享同一个 Promise（WP1.4）。 */
let listInFlight: { key: string; promise: Promise<void> } | null = null;

export const useConversationStore = create<ConversationState>((set, get) => ({
  conversations: [],
  activeRef: null,
  active: null,
  draftsByConversation: {},
  loading: false,
  loadingMore: false,
  listParams: { includeArchived: false },
  hasMore: false,
  error: null,

  refresh: async (includeArchived = false, query) => {
    // 记录本次查询参数，供归档/置顶/加载更多复用，避免退回默认视图（修 HIS-05）。
    set({ listParams: { includeArchived, query } });
    // 单飞：同一组查询参数正在加载时复用同一 Promise，避免重复请求。
    // 注意不能用 `if (get().loading) return`：那会让「最近恢复」的 `await refresh()`
    // 在列表仍为空时提前返回 → 恢复被跳过（A3-04/R10 回归）。
    const key = `${includeArchived ? 1 : 0}|${query ?? ""}`;
    if (listInFlight && listInFlight.key === key) return listInFlight.promise;
    const requestId = ++listRevision;
    const promise = (async () => {
      set({ loading: true, error: null });
      try {
        const conversations = await listConversations(
          includeArchived,
          query,
          PAGE_SIZE,
          0,
        );
        // 旧响应：已被更新的 refresh 取代，直接丢弃，不得覆盖（修 HIS-02）。
        if (requestId !== listRevision) return;
        set({
          conversations,
          loading: false,
          hasMore: conversations.length === PAGE_SIZE,
        });
      } catch (error) {
        if (requestId !== listRevision) return;
        logger.error("加载会话列表失败", { error: messageOf(error) });
        set({ loading: false, error: messageOf(error) });
      }
    })();
    listInFlight = { key, promise };
    try {
      return await promise;
    } finally {
      if (listInFlight && listInFlight.promise === promise) listInFlight = null;
    }
  },

  loadMore: async () => {
    const { listParams, conversations, loading, loadingMore, hasMore } = get();
    if (loading || loadingMore || !hasMore) return;
    const requestId = listRevision;
    set({ loadingMore: true, error: null });
    try {
      const next = await listConversations(
        listParams.includeArchived,
        listParams.query,
        PAGE_SIZE,
        conversations.length,
      );
      // 期间列表已整体刷新（requestId 变化），丢弃本页结果。
      if (requestId !== listRevision) return;
      const seen = new Set(get().conversations.map((item) => item.conversationRef));
      const merged = [...get().conversations];
      for (const item of next) {
        if (!seen.has(item.conversationRef)) {
          seen.add(item.conversationRef);
          merged.push(item);
        }
      }
      set({
        conversations: merged,
        loadingMore: false,
        hasMore: next.length === PAGE_SIZE,
      });
    } catch (error) {
      if (requestId !== listRevision) return;
      logger.error("加载更多会话失败", { error: messageOf(error) });
      set({ loadingMore: false, error: messageOf(error) });
    }
  },

  create: async (title) => {
    const summary = await createConversation(title);
    set((s) => ({
      conversations: [summary, ...s.conversations],
      draftsByConversation: {
        ...s.draftsByConversation,
        [summary.conversationRef]: {},
      },
    }));
    return summary.conversationRef;
  },

  select: async (conversationRef) => {
    const revision = ++selectionRevision;
    const writesAtStart = new Map(draftWriteRevisions.get(conversationRef));
    set({ error: null });
    const view = await getConversation(conversationRef);
    if (revision !== selectionRevision) return;
    const drafts: DraftMap = {};
    for (const draft of view.drafts) drafts[draft.kind] = draft.payload;
    set((s) => {
      for (const [kind, writeRevision] of draftWriteRevisions.get(conversationRef) ?? []) {
        if (writesAtStart.get(kind) !== writeRevision) {
          drafts[kind] = s.draftsByConversation[conversationRef]?.[kind];
        }
      }
      return {
        activeRef: conversationRef,
        active: view,
        draftsByConversation: { ...s.draftsByConversation, [conversationRef]: drafts },
      };
    });
  },

  saveDraft: async (conversationRef, kind, payload) => {
    const saved = await saveConversationDraft(conversationRef, kind, payload);
    const writes = draftWriteRevisions.get(conversationRef) ?? new Map<DraftKind, number>();
    writes.set(kind, ++draftWriteRevision);
    draftWriteRevisions.set(conversationRef, writes);
    set((s) => ({
      draftsByConversation: {
        ...s.draftsByConversation,
        [conversationRef]: {
          ...(s.draftsByConversation[conversationRef] ?? {}),
          [kind]: payload,
        },
      },
    }));
    return saved;
  },

  rename: async (conversationRef, title) => {
    const updated = await renameConversation(conversationRef, title);
    set((s) => ({
      conversations: s.conversations.map((item) =>
        item.conversationRef === conversationRef ? updated : item,
      ),
      active:
        s.active && s.active.conversationRef === conversationRef
          ? { ...s.active, title: updated.title }
          : s.active,
    }));
  },

  setArchived: async (conversationRef, archived) => {
    await setConversationArchived(conversationRef, archived);
    // 保留侧栏当前过滤条件，不再退回默认视图（修 HIS-05）。
    const { includeArchived, query } = get().listParams;
    await get().refresh(includeArchived, query);
  },

  setPinned: async (conversationRef, pinned) => {
    const updated = await setConversationPinned(conversationRef, pinned);
    set((s) => {
      const next = s.conversations.map((item) =>
        item.conversationRef === conversationRef ? updated : item,
      );
      // 本地稳定重排：置顶项移到前部；同一分组内保持服务端原顺序。
      next.sort((a, b) => Number(Boolean(b.pinned)) - Number(Boolean(a.pinned)));
      return { conversations: next };
    });
  },

  touchActivity: async (conversationRef) => {
    try {
      await touchConversationActivity(conversationRef);
    } catch (error) {
      // 活动时间只影响排序，失败不打断发送链路（修 HIS-03 的容错）。
      logger.warn("更新会话活动时间失败", { error: messageOf(error) });
    }
  },

  remove: async (conversationRef) => {
    await deleteConversation(conversationRef);
    draftWriteRevisions.delete(conversationRef);
    set((s) => {
      const draftsByConversation = { ...s.draftsByConversation };
      delete draftsByConversation[conversationRef];
      return {
        conversations: s.conversations.filter(
          (item) => item.conversationRef !== conversationRef,
        ),
        draftsByConversation,
        activeRef: s.activeRef === conversationRef ? null : s.activeRef,
        active: s.active?.conversationRef === conversationRef ? null : s.active,
      };
    });
  },

  attachAsset: async (conversationRef, assetId, displayName) => {
    const attachment = await attachConversationAsset(
      conversationRef,
      assetId,
      displayName,
    );
    set((s) =>
      s.active && s.active.conversationRef === conversationRef
        ? {
            active: {
              ...s.active,
              attachments: [...s.active.attachments, attachment],
            },
          }
        : {},
    );
    return attachment;
  },

  link: async (conversationRef, kind, reference) => {
    await linkConversation(conversationRef, kind, reference);
    set((s) =>
      s.active && s.active.conversationRef === conversationRef
        ? {
            active: {
              ...s.active,
              links: [...s.active.links, { kind, reference }],
            },
          }
        : {},
    );
  },

  draftFor: (conversationRef, kind) =>
    get().draftsByConversation[conversationRef]?.[kind],
}));
