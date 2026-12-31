/** 助手页左侧历史列表（A3-04 / WF-1 P1 前端 IA）。
 *
 * 约束：
 * - 会话按稳定 conversationRef 分桶，绝不依赖「最近一个」全局 ID；
 * - 搜索、改名、归档/恢复、删除都经 conversationStore（后端命令是唯一事实源）；
 * - 删除前先看活动任务：后端在存在未完成 operation 时返回 RESOURCE_CONFLICT，
 *   界面必须把原因说清楚并指向「任务卡」，而不是假装删除成功；
 * - 置顶（pinned）持久到后端会话索引，跨重启/跨设备保留；时间分组（今天/昨天/
 *   最近 7 天/更早）按最近真实对话活动（last_message_at，回退 updated_at）计算。
 */
import { useEffect, useMemo, useState, type ReactNode } from "react";
import clsx from "clsx";
import { Archive, ArchiveRestore, Pencil, Pin, PinOff, Plus, Trash2 } from "lucide-react";
import Button from "@/components/common/Button";
import SearchInput from "@/components/common/SearchInput";
import Modal from "@/components/common/Modal";
import { AppError } from "@/api/client";
import { useConversationStore } from "@/stores/conversationStore";
import { hostRunBusy, useAgentSessionStore, runtimeOf } from "@/stores/agentSessionStore";
import type { ConversationSummary } from "@/api/conversations";

const SEARCH_DEBOUNCE_MS = 200;

function messageOf(error: unknown): string {
  return error instanceof Error ? error.message : String(error);
}

function startOfDay(ts: number): number {
  const d = new Date(ts);
  d.setHours(0, 0, 0, 0);
  return d.getTime();
}

export default function ConversationSidebar({
  width,
  resizeHandle,
}: {
  /** 像素宽（由助手页的 useResizableWidth 提供）；缺省回落到设计默认 248px。 */
  width?: number;
  /** 分栏拖拽手柄（绝对定位覆盖在右沿边框上）；浮层/空态不传即无可拖拽。 */
  resizeHandle?: ReactNode;
} = {}) {
  const conversations = useConversationStore((s) => s.conversations);
  const activeRef = useConversationStore((s) => s.activeRef);
  const loading = useConversationStore((s) => s.loading);
  const listError = useConversationStore((s) => s.error);
  const refresh = useConversationStore((s) => s.refresh);
  const create = useConversationStore((s) => s.create);
  const select = useConversationStore((s) => s.select);
  const rename = useConversationStore((s) => s.rename);
  const setArchived = useConversationStore((s) => s.setArchived);
  const setPinned = useConversationStore((s) => s.setPinned);
  const remove = useConversationStore((s) => s.remove);
  const loadMore = useConversationStore((s) => s.loadMore);
  const hasMore = useConversationStore((s) => s.hasMore);
  const loadingMore = useConversationStore((s) => s.loadingMore);
  const runtimes = useAgentSessionStore((s) => s.runtimes);
  const hostSendInFlight = useAgentSessionStore((s) => s.hostSendInFlight);
  const openRuntime = useAgentSessionStore((s) => s.open);
  const closeRuntime = useAgentSessionStore((s) => s.close);
  const hostBusy = hostRunBusy(runtimes, hostSendInFlight);

  const [includeArchived, setIncludeArchived] = useState(false);
  const [queryInput, setQueryInput] = useState("");
  const [query, setQuery] = useState("");
  const [busy, setBusy] = useState(false);
  const [actionError, setActionError] = useState<string | null>(null);
  const [renaming, setRenaming] = useState<{ ref: string; title: string } | null>(null);
  const [deleting, setDeleting] = useState<string | null>(null);
  const [archivedOpen, setArchivedOpen] = useState(false);

  // 搜索防抖：输入变化 200ms 后才触发一次后端查询，避免逐键请求。
  useEffect(() => {
    const timer = window.setTimeout(() => setQuery(queryInput.trim()), SEARCH_DEBOUNCE_MS);
    return () => window.clearTimeout(timer);
  }, [queryInput]);

  useEffect(() => {
    void refresh(includeArchived, query || undefined);
  }, [refresh, includeArchived, query]);

  const togglePin = (conversationRef: string, pinned: boolean) => {
    void setPinned(conversationRef, !pinned).catch((cause) => setActionError(messageOf(cause)));
  };

  const rows = useMemo(
    () => conversations.filter((item) => includeArchived || item.status === "active"),
    [conversations, includeArchived],
  );

  const groups = useMemo(() => {
    const pinned: ConversationSummary[] = [];
    const buckets: { key: string; label: string; items: ConversationSummary[] }[] = [
      { key: "today", label: "今天", items: [] },
      { key: "yesterday", label: "昨天", items: [] },
      { key: "week", label: "最近 7 天", items: [] },
      { key: "earlier", label: "更早", items: [] },
      { key: "archived", label: "已归档", items: [] },
    ];
    const today = startOfDay(Date.now());
    for (const item of rows) {
      if (item.pinned) {
        pinned.push(item);
        continue;
      }
      if (item.status === "archived") {
        buckets[4].items.push(item);
        continue;
      }
      const activity = item.lastMessageAtUnixSeconds ?? item.updatedAtUnixSeconds;
      const days = Math.floor((today - startOfDay(activity * 1000)) / 86_400_000);
      if (days <= 0) buckets[0].items.push(item);
      else if (days === 1) buckets[1].items.push(item);
      else if (days < 7) buckets[2].items.push(item);
      else buckets[3].items.push(item);
    }
    return { pinned, buckets: buckets.filter((b) => b.items.length > 0) };
  }, [rows]);

  const choose = async (conversationRef: string) => {
    setActionError(null);
    const target = runtimeOf(runtimes, conversationRef);
    // 目标会话正在回答：只切换列表投影，不 openRuntime（重开会触发 Host RUN_BUSY
    // 并清空流式消息，修 HIS-02）。
    if (
      target.activeRunId !== null ||
      target.status === "streaming" ||
      target.status === "unknown"
    ) {
      await select(conversationRef);
      return;
    }
    // 全 Host 单飞：只要有发送未决或其它会话在 streaming/unknown，就拒绝切换；
    // 同一会话自身忙的分支已在上面保留为纯投影切换。
    if (hostBusy) {
      setActionError("另一个对话正在回答，请先停止或等待完成后再切换。");
      return;
    }
    setBusy(true);
    try {
      await select(conversationRef);
      // 已在本进程打开过（保留消息）就无需再次 open；否则打开并回读历史。
      if (!target.openedOn) await openRuntime(conversationRef);
    } catch (cause) {
      setActionError(messageOf(cause));
    } finally {
      setBusy(false);
    }
  };

  const createNew = async () => {
    setActionError(null);
    if (hostBusy) {
      setActionError("另一个对话正在回答，请先停止或等待完成后再新建对话。");
      return;
    }
    setBusy(true);
    try {
      const ref = await create("新对话");
      await select(ref);
      // 新会话必须显式 `new`：空白会话不允许继承任何其他会话的消息与附件。
      await openRuntime(ref, "new");
      void useAgentSessionStore.getState().subscribe();
    } catch (cause) {
      setActionError(messageOf(cause));
    } finally {
      setBusy(false);
    }
  };

  const submitRename = async () => {
    if (!renaming) return;
    const title = renaming.title.trim();
    if (!title) return;
    try {
      await rename(renaming.ref, title);
      setRenaming(null);
    } catch (cause) {
      setActionError(messageOf(cause));
    }
  };

  const toggleArchived = async (conversationRef: string, archived: boolean) => {
    try {
      await setArchived(conversationRef, archived);
      if (archived && activeRef === conversationRef) await closeRuntime(conversationRef);
    } catch (cause) {
      setActionError(messageOf(cause));
    }
  };

  const confirmDelete = async () => {
    if (!deleting) return;
    const target = deleting;
    setDeleting(null);
    try {
      // 后端在存在未完成 operation 时会拒绝；这里也先停掉本地流，避免残留回答。
      const runtime = runtimeOf(runtimes, target);
      if (runtime.activeRunId) await useAgentSessionStore.getState().stop(target);
      await closeRuntime(target);
      // 先 close（保留消息）→ remove 成功后才 forget：若后端因未完成任务返回
      // RESOURCE_CONFLICT，本地投影仍在，用户处理任务后可重新打开该会话。
      await remove(target);
      useAgentSessionStore.getState().forget(target);
    } catch (cause) {
      if (cause instanceof AppError && cause.code === "RESOURCE_CONFLICT") {
        setActionError("该对话还有未完成的任务，请先在任务卡中处理或取消后再删除。");
      } else {
        setActionError(messageOf(cause));
      }
    }
  };

  const renderRow = (item: ConversationSummary) => {
    const runtime = runtimeOf(runtimes, item.conversationRef);
    const active = item.conversationRef === activeRef;
    const pinned = Boolean(item.pinned);
    return (
      <li key={item.conversationRef}>
        <div
          className={clsx(
            "group flex items-center gap-1 rounded-[var(--radius-item)] px-2 py-1.5",
            active ? "bg-[var(--color-surface-raised)]" : "hover:bg-[var(--color-surface-hover)]",
          )}
        >
          <button
            type="button"
            onClick={() => void choose(item.conversationRef)}
            className="min-w-0 flex-1 text-left"
            title={item.title}
          >
            <span className="flex items-center gap-1.5">
              {pinned && <Pin size={10} aria-hidden="true" className="shrink-0 text-[var(--color-status)]" />}
              <span
                className={clsx(
                  "truncate text-sm",
                  active ? "font-medium text-[var(--color-text)]" : "text-[var(--color-text)]",
                )}
              >
                {item.title}
              </span>
              {runtime.status === "streaming" && (
                <span className="shrink-0 text-[10px] text-[var(--color-status)]">回答中</span>
              )}
              {item.status === "archived" && (
                <span className="shrink-0 text-[10px] text-[var(--color-text-secondary)]">已归档</span>
              )}
            </span>
          </button>
          <div className="flex shrink-0 items-center gap-0.5 opacity-0 transition-opacity group-focus-within:opacity-100 group-hover:opacity-100">
            <IconAction label={pinned ? `取消置顶 ${item.title}` : `置顶 ${item.title}`} onClick={() => togglePin(item.conversationRef, pinned)}>
              {pinned ? <PinOff size={12} aria-hidden="true" /> : <Pin size={12} aria-hidden="true" />}
            </IconAction>
            <IconAction
              label={`重命名 ${item.title}`}
              onClick={() => setRenaming({ ref: item.conversationRef, title: item.title })}
            >
              <Pencil size={12} aria-hidden="true" />
            </IconAction>
            <IconAction
              label={`${item.status === "archived" ? "恢复" : "归档"} ${item.title}`}
              onClick={() => void toggleArchived(item.conversationRef, item.status !== "archived")}
            >
              {item.status === "archived" ? (
                <ArchiveRestore size={12} aria-hidden="true" />
              ) : (
                <Archive size={12} aria-hidden="true" />
              )}
            </IconAction>
            <IconAction label={`删除 ${item.title}`} onClick={() => setDeleting(item.conversationRef)}>
              <Trash2 size={12} aria-hidden="true" />
            </IconAction>
          </div>
        </div>
      </li>
    );
  };

  const renderGroup = (label: string, items: ConversationSummary[], collapsible = false) => {
    if (items.length === 0) return null;
    const open = !collapsible || archivedOpen;
    return (
      <section key={label} className="mb-1">
        {collapsible ? (
          <button
            type="button"
            className="flex w-full items-center gap-1 px-2 py-1 text-[10px] font-semibold tracking-[0.08em] text-[var(--color-text-secondary)] uppercase hover:text-[var(--color-text)]"
            aria-expanded={archivedOpen}
            onClick={() => setArchivedOpen((v) => !v)}
          >
            {label} ({items.length})
          </button>
        ) : (
          <p className="px-2 py-1 text-[10px] font-semibold tracking-[0.08em] text-[var(--color-text-secondary)] uppercase">
            {label}
          </p>
        )}
        {open && <ul className="flex flex-col">{items.map(renderRow)}</ul>}
      </section>
    );
  };

  return (
    <aside
      id="conversation-sidebar"
      aria-label="对话历史"
      style={{ width: width ?? 248 }}
      className="relative flex shrink-0 flex-col border-r border-[var(--color-border)] bg-[var(--color-surface)]"
    >
      <div className="flex flex-col gap-2 p-3">
        <Button variant="primary" className="gap-1.5" disabled={busy || hostBusy} onClick={() => void createNew()}>
          <Plus size={14} aria-hidden="true" />
          新建对话
        </Button>
        <SearchInput className="w-full" placeholder="搜索对话" onSearch={setQueryInput} />
        <label className="flex items-center gap-1.5 text-[11px] text-[var(--color-text-secondary)]">
          <input
            type="checkbox"
            checked={includeArchived}
            onChange={(event) => setIncludeArchived(event.currentTarget.checked)}
          />
          显示已归档
        </label>
        {actionError && (
          <p role="alert" className="rounded-[var(--radius-item)] bg-[var(--color-status-soft)] px-2 py-1 text-[11px] text-[var(--color-status)]">
            {actionError}
          </p>
        )}
        {listError && (
          <div
            role="alert"
            className="flex items-center gap-2 rounded-[var(--radius-item)] bg-[var(--color-status-soft)] px-2 py-1 text-[11px] text-[var(--color-status)]"
          >
            <span className="min-w-0 flex-1 break-words">对话列表读取失败：{listError}</span>
            <button
              type="button"
              className="shrink-0 underline underline-offset-2"
              onClick={() => {
                setActionError(null);
                void refresh(includeArchived, query || undefined);
              }}
            >
              重试
            </button>
          </div>
        )}
      </div>

      <div className="min-h-0 flex-1 overflow-y-auto px-2 pb-3">
        {loading && rows.length === 0 && (
          <p className="px-2 py-3 text-xs text-[var(--color-text-secondary)]">正在加载…</p>
        )}
        {!loading && !listError && rows.length === 0 && (
          <p className="px-2 py-3 text-xs text-[var(--color-text-secondary)]">还没有对话，点击「新建对话」开始。</p>
        )}
        {groups.pinned.length > 0 && renderGroup("置顶", groups.pinned)}
        {groups.buckets.map((bucket) => renderGroup(bucket.label, bucket.items, bucket.key === "archived"))}
        {hasMore && (
          <div className="px-2 pt-1 pb-2">
            <Button
              variant="ghost"
              className="w-full text-xs"
              disabled={loadingMore}
              onClick={() => void loadMore()}
            >
              {loadingMore ? "正在加载…" : "加载更多"}
            </Button>
          </div>
        )}
      </div>

      <Modal
        open={renaming !== null}
        title="重命名对话"
        onClose={() => setRenaming(null)}
        footer={
          <>
            <Button onClick={() => setRenaming(null)}>取消</Button>
            <Button variant="primary" onClick={() => void submitRename()}>
              保存
            </Button>
          </>
        }
      >
        <input
          aria-label="对话标题"
          className="ui-control w-full px-2 py-1.5 text-sm"
          maxLength={80}
          value={renaming?.title ?? ""}
          onChange={(event) =>
            setRenaming((current) => (current ? { ...current, title: event.currentTarget.value } : current))
          }
        />
      </Modal>

      <Modal
        open={deleting !== null}
        title="删除对话"
        onClose={() => setDeleting(null)}
        footer={
          <>
            <Button onClick={() => setDeleting(null)}>取消</Button>
            <Button variant="danger" onClick={() => void confirmDelete()}>
              删除
            </Button>
          </>
        }
      >
        <p className="text-sm text-[var(--color-text-secondary)]">
          删除后该对话不再出现在列表中。已完成的任务记录与素材不受影响；若仍有未完成任务，需要先处理或取消。
        </p>
      </Modal>
      {resizeHandle}
    </aside>
  );
}

function IconAction({
  label,
  onClick,
  children,
}: {
  label: string;
  onClick: () => void;
  children: ReactNode;
}) {
  return (
    <button
      type="button"
      aria-label={label}
      title={label}
      onClick={onClick}
      className="grid size-6 place-items-center rounded-[var(--radius-item)] text-[var(--color-text-secondary)] hover:bg-[var(--color-surface-hover)] hover:text-[var(--color-text)]"
    >
      {children}
    </button>
  );
}
