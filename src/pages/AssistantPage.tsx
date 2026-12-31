/** 助手页（v2 A3-04）：左侧历史 + 中间对话 + 右侧抽屉（流程/技能/计划/任务/工作台）。
 *
 * 设计边界（plans/v2/execution/A3.md A3-04、架构 §9.15）：
 * - 会话索引/标题/草稿/附件/链接全部走 conversationStore（A1-06 已交付）；
 * - 消息只来自当前进程的 Host 事件流，重启后为空；恢复会话时只加载
 *   「记录 + 真实快照」，未完成业务效果先显示恢复摘要，用户明确继续才续跑；
 * - 计划卡一律回读 PlanPreview，绝不把模型文本当收据；
 * - 中间列只保留「待审计划」：历史任务卡放右栏「任务」选项卡，交接的素材
 *   集合以缩略图条（MaterialStrip）常驻输入框上方——素材管理垂类里用户
 *   最关心的是这批素材本身，而不是占半屏的任务流水；
 * - 「停止回答」（取消 run）与「取消任务」（取消 operation）是两个独立动作；
 * - 新建会话必须是空白，不继承任何其他会话的消息或附件。
 */
import { useCallback, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import clsx from "clsx";
import { BookOpen, ClipboardCheck, ListTodo, PanelLeft, PanelRight } from "lucide-react";
import Button from "@/components/common/Button";
import PageErrorBoundary from "@/components/common/PageErrorBoundary";
import AnomalyNotice from "@/components/assistant/AnomalyNotice";
import AssistantWorkbench, { type AssistantWorkbenchTab } from "@/components/assistant/AssistantWorkbench";
import AssistantSidePanel, { type AssistantSidePanelTab } from "@/components/assistant/AssistantSidePanel";
import AssistantWorkspace, {
  type AssistantWorkspaceLayout,
} from "@/components/assistant/AssistantWorkspace";
import PendingPlansPanel from "@/components/plans/PendingPlansPanel";
import WorkflowPanel from "@/components/workflows/WorkflowPanel";
import SkillLibraryPanel from "@/components/skills/SkillLibraryPanel";
import SkillDistillPipeline from "@/components/skills/SkillDistillPipeline";
import { injectionText } from "@/data/skills/schema";
import type { SkillDefinition } from "@/data/skills/types";
import Composer from "@/components/assistant/Composer";
import ConversationSidebar from "@/components/assistant/ConversationSidebar";
import AssistantSkeleton from "@/components/assistant/AssistantSkeleton";
import MessageList from "@/components/assistant/MessageList";
import MaterialStrip from "@/components/assistant/MaterialStrip";
import { OperationCard, PlanCard } from "@/components/assistant/AgentCards";
import { listOperationRecovery, type RecoverySummary } from "@/api/operations";
import { useAgentSessionStore, runtimeOf } from "@/stores/agentSessionStore";
import { useAssistantFocusStore } from "@/stores/assistantFocusStore";
import { useConversationStore } from "@/stores/conversationStore";
import { markStartup } from "@/utils/startupMarks";
import { useWorkflowPanelStore } from "@/stores/workflowPanelStore";
import { usePendingPlansStore } from "@/stores/pendingPlansStore";
import { useComposerInjectStore } from "@/stores/composerInjectStore";
import ResizeHandle from "@/components/common/ResizeHandle";
import type { OperationSnapshot } from "@/types/plans";
import { logger } from "@/utils/logger";

const EMPTY_HINT = "描述要处理的素材和目标。助手会先给出计划，你确认后才会执行。";

/** 会话头部的小图标动作：文字提示走 title/aria-label，给对话内容留出宽度。 */
function HeaderAction({
  label,
  active,
  expanded,
  badge,
  badgeTestId,
  onClick,
  children,
}: {
  label: string;
  active?: boolean;
  /** 用于控制抽屉类面板的开合状态；普通动作不传。 */
  expanded?: boolean;
  badge?: ReactNode;
  badgeTestId?: string;
  onClick: () => void;
  children: ReactNode;
}) {
  return (
    <button
      type="button"
      aria-label={label}
      title={label}
      aria-expanded={expanded}
      aria-pressed={expanded == null ? active : undefined}
      onClick={onClick}
      className={clsx(
        "relative flex size-8 shrink-0 items-center justify-center rounded-[var(--radius-item)] transition-colors",
        active
          ? "bg-[var(--color-surface)] text-[var(--color-text)]"
          : "text-[var(--color-text-tertiary)] hover:bg-[var(--color-surface)] hover:text-[var(--color-text)]",
      )}
    >
      {children}
      {badge !== undefined && (
        <span
          data-testid={badgeTestId}
          className="absolute -right-0.5 -top-0.5 min-w-[14px] rounded-full bg-[var(--color-status)] px-1 text-[9px] leading-[14px] text-[var(--color-accent-text)]"
        >
          {badge}
        </span>
      )}
    </button>
  );
}

/** A5：恢复项按「本会话 / 其他任务」分组展示，任何一项都不因归属未知被隐藏。 */
function RecoveryGroup({
  testId,
  title,
  items,
  busyRecovery,
  onResume,
}: {
  testId: string;
  title: string;
  items: RecoverySummary[];
  busyRecovery: string | null;
  onResume: (operationRef: string) => void;
}) {
  if (items.length === 0) return null;
  return (
    <div data-testid={testId} className="mt-1">
      <p className="text-[11px] font-medium text-[var(--color-text-tertiary)]">{title}</p>
      <ul className="mt-0.5 flex flex-col gap-1">
        {items.map((item) => (
          <li
            key={item.operationRef}
            data-operation-ref={item.operationRef}
            className="flex items-center gap-2 text-[11px]"
          >
            <span className="text-[var(--color-text-secondary)]">
              待执行 {item.pendingSteps} · 执行中 {item.runningSteps} · 待核对 {item.unknownItems}
            </span>
            {item.requiresResume && (
              <Button
                className="min-h-0 px-2 py-0.5 text-[11px]"
                disabled={busyRecovery !== null}
                onClick={() => onResume(item.operationRef)}
              >
                {busyRecovery === item.operationRef ? "正在继续…" : "继续任务"}
              </Button>
            )}
          </li>
        ))}
      </ul>
    </div>
  );
}

function RecoveryBanner({
  mine,
  others,
  busyRecovery,
  error,
  onResume,
}: {
  mine: RecoverySummary[];
  others: RecoverySummary[];
  busyRecovery: string | null;
  error: string | null;
  onResume: (operationRef: string) => void;
}) {
  const total = mine.length + others.length;
  if (total === 0 && !error) return null;
  return (
    <div className="border-b border-[var(--color-border)] bg-[var(--color-surface)] px-4 py-2">
      {total > 0 && (
        <p className="text-[11px] text-[var(--color-text-secondary)]">
          有 {total} 个任务需要恢复确认。继续前请确认目录授权仍然有效。
        </p>
      )}
      <RecoveryGroup
        testId="recovery-mine"
        title="本会话"
        items={mine}
        busyRecovery={busyRecovery}
        onResume={onResume}
      />
      <RecoveryGroup
        testId="recovery-others"
        title="其他任务"
        items={others}
        busyRecovery={busyRecovery}
        onResume={onResume}
      />
      {error && (
        <p role="alert" className="mt-1 text-[11px] text-[var(--color-danger)]">
          {error}
        </p>
      )}
    </div>
  );
}

function PendingPlansErrorAlert({ error, onRetry }: { error: string; onRetry: () => void }) {
  return (
    <div
      role="alert"
      className="flex items-center gap-2 border-b border-[var(--color-border)] bg-[var(--color-surface)] px-4 py-2 text-xs text-[var(--color-danger)]"
    >
      <span className="min-w-0 flex-1">待审计划读取失败：{error}</span>
      <Button className="min-h-0 px-2 py-0.5 text-[11px]" onClick={onRetry}>
        重试读取待审计划
      </Button>
    </div>
  );
}

export default function AssistantPage() {
  const activeRef = useConversationStore((s) => s.activeRef);
  const active = useConversationStore((s) => s.active);
  const createConversation = useConversationStore((s) => s.create);
  const selectConversation = useConversationStore((s) => s.select);
  const conversationsLoading = useConversationStore((s) => s.loading);
  const runtimes = useAgentSessionStore((s) => s.runtimes);
  const host = useAgentSessionStore((s) => s.host);
  const plans = useAgentSessionStore((s) => s.plans);
  const operations = useAgentSessionStore((s) => s.operations);
  const linkedPlans = useAgentSessionStore((s) => s.linkedPlans);
  const linkedOperations = useAgentSessionStore((s) => s.linkedOperations);
  const linkedSelections = useAgentSessionStore((s) => s.linkedSelections);
  const subscribe = useAgentSessionStore((s) => s.subscribe);
  const ensureHost = useAgentSessionStore((s) => s.ensureHost);
  const recoverHost = useAgentSessionStore((s) => s.recoverHost);
  const send = useAgentSessionStore((s) => s.send);
  const stop = useAgentSessionStore((s) => s.stop);
  const openConversation = useAgentSessionStore((s) => s.open);
  const hydrate = useAgentSessionStore((s) => s.hydrate);
  const resumeOperationCard = useAgentSessionStore((s) => s.resumeOperationCard);
  const workflowPanelRequested = useWorkflowPanelStore((s) => s.open);
  const closeWorkflowPanel = useWorkflowPanelStore((s) => s.closePanel);
  const pendingPlansRequested = usePendingPlansStore((s) => s.open);
  const closePendingPlans = usePendingPlansStore((s) => s.closePanel);
  const globalPendingPlans = usePendingPlansStore((s) => s.plans);
  const pendingPlansLoading = usePendingPlansStore((s) => s.loading);
  const pendingPlansError = usePendingPlansStore((s) => s.error);
  const reloadPendingPlans = usePendingPlansStore((s) => s.reload);

  const [recovery, setRecovery] = useState<RecoverySummary[]>([]);
  const [busyRecovery, setBusyRecovery] = useState<string | null>(null);
  const [recoveryError, setRecoveryError] = useState<string | null>(null);
  const [hostError, setHostError] = useState<string | null>(null);
  const [restoreNeedsRetry, setRestoreNeedsRetry] = useState(false);
  /** 首帧到 Host 就绪之间为 true：空态改为骨架，避免先闪一帧「选择左侧对话」文案。 */
  const [hostStarting, setHostStarting] = useState(true);
  const [panelTab, setPanelTab] = useState<AssistantSidePanelTab | null>(null);
  /** 技能选项卡内部三态：浏览内置库 / 沉淀向导 / 我的（原常用流程）。切走或收起时复位回浏览。 */
  const [skillView, setSkillView] = useState<"library" | "distill" | "mine">("library");
  const [workbenchTab, setWorkbenchTab] = useState<AssistantWorkbenchTab>("import");
  /** 外部入口（任务卡「保存为常用流程」、其他页面的待审计划）每次请求都让内嵌面板
   *  重新挂载：选项卡已经在它上面时不会重新读 store 里的新草稿/新列表，
   *  重挂载才会按最新状态进入。 */
  const [panelRequestKey, setPanelRequestKey] = useState(0);
  /** 「最近恢复」只跑一次；用 ref 而不是 activeRef 做取消条件，见下方注释。 */
  const restoredRef = useRef(false);

  const runtime = activeRef ? runtimeOf(runtimes, activeRef) : null;

  /** 最后一条用户消息：只用于把原问题放回输入框供用户确认（不自动重发）。 */
  const lastUserText = useMemo(() => {
    if (!runtime) return "";
    for (let i = runtime.messages.length - 1; i >= 0; i -= 1) {
      if (runtime.messages[i].role === "user") return runtime.messages[i].text;
    }
    return "";
  }, [runtime]);

  // WF-1 P0-5：区分「宿主中断」与「用户主动停止」。
  // host.status 帧会把流式消息置为 aborted 并写 runtime.error；用户点停止只置 aborted、无 error。
  // 因此：有 error 且有 aborted 助手消息 = 被中断，给「继续」；最后一条 failed = 「重试」。
  const interrupted =
    Boolean(runtime?.error) &&
    Boolean(runtime?.messages.some((m) => m.role === "assistant" && m.status === "aborted"));

  /** 重试/继续不直接重发：把文本注入输入框，让用户在发送前有机会改目标或补充上下文。 */
  const retryLastTurn = () => {
    if (!activeRef) return;
    useComposerInjectStore.getState().inject(activeRef, lastUserText);
  };
  const continueLastTurn = () => {
    if (!activeRef) return;
    useComposerInjectStore.getState().inject(activeRef, "请继续未完成的部分。");
  };

  /** 收起整个抽屉，并复位两个面板 store：外部入口会把 store.open 置真，
   *  只改本地 panelTab 的话，下次进页面（或切到别的页面）会再弹一次同一份内容。 */
  const closeSidePanel = () => {
    setPanelTab(null);
    setSkillView("library");
    closeWorkflowPanel();
    closePendingPlans();
  };

  /** 头部图标：点当前选项卡就收起，点别的就换选项卡——同一个抽屉，不换容器。 */
  const toggleSidePanel = (next: AssistantSidePanelTab) => {
    if (panelTab === next) {
      closeSidePanel();
      return;
    }
    // 每次都从技能库首页进入，避免上次停在沉淀向导里。
    setSkillView("library");
    setPanelTab(next);
  };

  /** 技能库「在对话中使用」：把技能正文作为本次操作参考注入当前会话输入框，并收起抽屉。
   *  只注入参考资料，不生成计划、不写批准/收据语义。 */
  const useSkill = (skill: SkillDefinition) => {
    if (!activeRef) return;
    useComposerInjectStore.getState().inject(activeRef, injectionText(skill));
    closeSidePanel();
  };

  // 外部入口（任务卡上的「保存为常用流程」、设置页/MCP 面板里的待审计划）在助手页
  // 要落到同一个抽屉的对应选项卡上；App 层在助手页不再渲染这两个模态框。
  useEffect(() => {
    if (!workflowPanelRequested) return;
    // 「常用流程」并入技能：外部入口落到「技能」选项卡的「我的」子视图。
    setPanelTab("skills");
    setSkillView("mine");
    setPanelRequestKey((key) => key + 1);
  }, [workflowPanelRequested]);

  useEffect(() => {
    if (!pendingPlansRequested) return;
    setPanelTab("plans");
    setPanelRequestKey((key) => key + 1);
  }, [pendingPlansRequested]);

  // A6：页面级加载全局待审列表。Panel 是否挂载不影响徽标计数；
  // 首挂与 activeRef 变化都重新读，审批/拒绝成功后由 PlanCard 刷新。
  useEffect(() => {
    void reloadPendingPlans();
  }, [activeRef, reloadPendingPlans]);

  useEffect(() => {
    // 事件订阅失败不阻断页面；store 里的 subscription 为空时会自动重试。
    void subscribe().catch((error: unknown) => {
      logger.warn("助手事件订阅失败，稍后重试", {
        error: error instanceof Error ? error.message : String(error),
      });
    });
    return () => {
      // 不在这里 unsubscribe：多个页面/浮层共享同一订阅（A3-09）。
    };
  }, [subscribe]);

  // WP1.4：Host 启动放到后台，首帧立即渲染骨架/外壳，不再让启动结果 gate 首屏。
  // 启动期间空态改为骨架（见下方四态），避免先闪一帧误导性的「选择左侧对话」文案。
  useEffect(() => {
    let cancelled = false;
    setHostStarting(true);
    void (async () => {
      try {
        await ensureHost();
        if (cancelled) return;
        setHostError(null);
      } catch (error) {
        if (cancelled) return;
        setHostError(error instanceof Error ? error.message : String(error));
      } finally {
        if (!cancelled) setHostStarting(false);
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [ensureHost]);

  // WP3-B：助手页启动细粒度埋点（生产构建默认不打印，仅记录到数组，供 before/after 对比）。
  // 只在首次达成时打一次，避免 Host/列表状态抖动重复打点。
  const listReadyRef = useRef(false);
  const sawListLoadingRef = useRef(false);
  const canInputRef = useRef(false);
  useEffect(() => {
    markStartup("assistant_skeleton_visible");
  }, []);
  useEffect(() => {
    if (host.state === "ready") markStartup("assistant_host_ready");
  }, [host.state]);
  useEffect(() => {
    if (listReadyRef.current) return;
    if (conversationsLoading) {
      sawListLoadingRef.current = true;
      return;
    }
    // 必须观测到「真正加载过一次」再置就绪，避免初始 loading=false 就打点。
    if (!sawListLoadingRef.current) return;
    listReadyRef.current = true;
    markStartup("assistant_list_ready");
  }, [conversationsLoading]);
  useEffect(() => {
    if (canInputRef.current) return;
    if (activeRef && runtimeOf(runtimes, activeRef).status === "ready") {
      canInputRef.current = true;
      markStartup("assistant_can_input");
    }
  }, [activeRef, runtimes]);

  useEffect(() => {
    if (!activeRef) return;
    void hydrate(activeRef);
  }, [activeRef, hydrate]);

  // A3-04「最近恢复」：进入助手页时若没有活动会话，就恢复到最近一个活动会话。
  // 失败后由 retryRestore 重置标志并强制重新 select/open，而不是只重试 ensureHost。
  const restoreRecent = useCallback(
    async (forceSelect = false) => {
      try {
        const store = useConversationStore.getState();
        if (store.conversations.length === 0) await store.refresh();
        const now = useConversationStore.getState();
        const target =
          now.activeRef ??
          now.conversations.find((item) => item.status === "active")?.conversationRef;
        if (!target) {
          setRestoreNeedsRetry(false);
          return;
        }
        // 列表加载与进入会话拆开：select（读会话视图）与 open（起 Host / 开会话）并行，
        // 不再串成 refresh→select→open 一条阻塞链；open 内部对 ensureHost 去重。
        const selecting =
          forceSelect || now.activeRef !== target ? now.select(target) : Promise.resolve();
        await Promise.all([selecting, openConversation(target)]);
        setRestoreNeedsRetry(false);
        setHostError(null);
      } catch (error) {
        setRestoreNeedsRetry(true);
        setHostError(error instanceof Error ? error.message : String(error));
      }
    },
    [openConversation],
  );

  useEffect(() => {
    if (activeRef || restoredRef.current) return;
    restoredRef.current = true;
    void restoreRecent(false);
  }, [activeRef, restoreRecent]);

  useEffect(() => {
    // 恢复摘要只读真实后端口径，不猜测哪个任务「大概能续跑」。
    // 依赖 operations：任务卡取消/开始/审批会改快照，必须重读恢复列表，避免残留过期恢复项。
    void (async () => {
      try {
        setRecovery(await listOperationRecovery());
      } catch (error) {
        logger.warn("读取恢复摘要失败", {
          error: error instanceof Error ? error.message : String(error),
        });
        setRecovery([]);
      }
    })();
  }, [activeRef, operations]);

  const visiblePlans = useMemo(() => {
    if (!activeRef) return [];
    return (linkedPlans[activeRef] ?? []).map((ref) => plans[ref]).filter((plan) => plan !== undefined);
  }, [activeRef, linkedPlans, plans]);

  const visibleOperations = useMemo(() => {
    if (!activeRef) return [];
    return (linkedOperations[activeRef] ?? [])
      .map((ref) => operations[ref])
      .filter((snapshot) => snapshot !== undefined);
  }, [activeRef, linkedOperations, operations]);

  /** A3-08：交接给这份会话的素材集合快照（只读，重开会话仍在）。 */
  const visibleSelections = useMemo(() => {
    if (!activeRef) return [];
    return linkedSelections[activeRef] ?? [];
  }, [activeRef, linkedSelections]);

  /** 中间列只挂待审计划；已入队/已结束的任务退到右栏「任务」选项卡。 */
  const conversationPendingPlans = useMemo(
    () => visiblePlans.filter((plan) => plan.reviewStatus === "pending"),
    [visiblePlans],
  );

  /** 右栏任务列表：执行中的排前面，已结束的沉底（用户先看正在跑的）。 */
  const conversationTasks = useMemo(() => {
    const running = (snapshot: OperationSnapshot) => snapshot.state === "queued" || snapshot.state === "running";
    return [...visibleOperations].sort((a, b) => Number(running(b)) - Number(running(a)));
  }, [visibleOperations]);

  // A3-09：浮层里的「查看并确认」要定位到**同一张计划卡**。目标由浮层写入，
  // 这里读取后滚到那张卡并高亮；读取即消费（避免下次进页面又凭空高亮），
  // 高亮本身单独保留几秒，否则清掉目标后这一帧就消失了。
  const focusPlanId = useAssistantFocusStore((s) => s.planId);
  const clearFocusPlan = useAssistantFocusStore((s) => s.clear);
  const planListRef = useRef<HTMLDivElement>(null);
  const [highlightedPlanId, setHighlightedPlanId] = useState<string | null>(null);

  // 抄 DSH：ResizeObserver 实测对话列宽，换算内容列宽 clamp(680, 列宽*0.64, 920) 写入 CSS 变量
  // 聊天列容器只在「有活动会话」时渲染（下方 if (!activeRef || !runtime) 早退分支不渲染它），
  // 故依赖 chatColumnReady：空态→选中/新建会话、host 启动完成后容器挂载才重跑写入；流式更新不反复重跑。
  const chatColumnReady = activeRef !== null && runtime !== null;
  const chatColumnRef = useRef<HTMLDivElement | null>(null);
  useEffect(() => {
    const el = chatColumnRef.current;
    if (!el) return;
    const apply = () => {
      const w = el.clientWidth;
      const content = Math.max(680, Math.min(Math.round(w * 0.64), 920));
      el.style.setProperty("--chat-content-width", `${content}px`);
    };
    apply();
    if (typeof ResizeObserver === "undefined") return;
    const ro = new ResizeObserver(apply);
    ro.observe(el);
    return () => ro.disconnect();
  }, [chatColumnReady]);

  useEffect(() => {
    if (!focusPlanId) return;
    const node = planListRef.current?.querySelector<HTMLElement>(`[data-plan-id="${focusPlanId}"]`);
    if (!node) return;
    node.scrollIntoView?.({ block: "nearest" });
    setHighlightedPlanId(focusPlanId);
    clearFocusPlan();
  }, [focusPlanId, clearFocusPlan, visiblePlans]);

  // 计划卡可能还没渲染（归属/计划仍在回读）：用显式定时器重试，约 3 次后
  // 仍未出现才放弃并只记一条警告日志，避免目标永久挂着、之后突然误亮。
  useEffect(() => {
    if (!focusPlanId) return;
    let attempts = 0;
    let timer = 0;
    const check = () => {
      const node = planListRef.current?.querySelector<HTMLElement>(
        `[data-plan-id="${focusPlanId}"]`,
      );
      if (node) {
        node.scrollIntoView?.({ block: "nearest" });
        setHighlightedPlanId(focusPlanId);
        clearFocusPlan();
        return;
      }
      attempts += 1;
      if (attempts >= 3) {
        logger.warn("定位待审计划超时，已清除目标", { planId: focusPlanId });
        clearFocusPlan();
        return;
      }
      timer = window.setTimeout(check, 150);
    };
    timer = window.setTimeout(check, 150);
    return () => window.clearTimeout(timer);
  }, [focusPlanId, clearFocusPlan]);

  useEffect(() => {
    if (!highlightedPlanId) return;
    const timer = setTimeout(() => setHighlightedPlanId(null), 4000);
    return () => clearTimeout(timer);
  }, [highlightedPlanId]);

  const resume = async (operationRef: string) => {
    setBusyRecovery(operationRef);
    setRecoveryError(null);
    try {
      // resumeOperationCard 同时把后端返回的真实快照写回 operations。
      await resumeOperationCard(operationRef);
      const ownerRef =
        Object.entries(linkedOperations).find(([, refs]) => refs.includes(operationRef))?.[0] ??
        null;
      // 只有已知归属就是当前会话才 hydrate 当前会话；其他/无归属项不传空 ref。
      if (activeRef && ownerRef === activeRef) await hydrate(activeRef);
      setRecovery(await listOperationRecovery());
    } catch (error) {
      setRecoveryError(error instanceof Error ? error.message : String(error));
    } finally {
      setBusyRecovery(null);
    }
  };

  const retryHostStart = async () => {
    setHostError(null);
    try {
      await ensureHost(false);
    } catch (error) {
      setHostError(error instanceof Error ? error.message : String(error));
    }
  };

  const retryRestore = async () => {
    // 重置「最近恢复只跑一次」标志，强制重新 select + open。
    restoredRef.current = false;
    restoredRef.current = true;
    setHostError(null);
    await restoreRecent(true);
  };

  /** 空态主 CTA：建一个空白会话并进入（与侧栏「新建对话」同语义，显式按 new 打开）。 */
  const createNewSession = async () => {
    setHostError(null);
    try {
      const ref = await createConversation("新对话");
      await selectConversation(ref);
      await openConversation(ref, "new");
    } catch (error) {
      setHostError(error instanceof Error ? error.message : String(error));
    }
  };

  /** WP5-3：Host 上次被强杀后的唯一恢复入口（recover=true 是 Rust 侧的显式确认）。 */
  const recover = async () => {
    setHostError(null);
    try {
      await recoverHost();
      if (restoreNeedsRetry) await restoreRecent(true);
    } catch (error) {
      setHostError(error instanceof Error ? error.message : String(error));
    }
  };

  /** Host 不在 ready 时发送必然失败；这里区分「正在起来」和「起不来」。 */
  const hostBlocked =
    host.state === "starting" ||
    host.state === "error" ||
    host.state === "interrupted" ||
    host.state === "unavailable";

  // 启动中：Host 仍在起来（含首帧），空态先给骨架，不落入误导性的默认文案。
  const isStarting = hostStarting || host.state === "starting";

  const globalPendingCount = globalPendingPlans.length;
  const pendingBadge = pendingPlansError
    ? "!"
    : pendingPlansLoading && globalPendingCount === 0
      ? "…"
      : globalPendingCount;
  const activeLinkedOperations = activeRef ? linkedOperations[activeRef] ?? [] : [];
  const mineRecovery = recovery.filter((item) =>
    activeLinkedOperations.includes(item.operationRef),
  );
  const otherRecovery = recovery.filter(
    (item) => !activeLinkedOperations.includes(item.operationRef),
  );

  /** 重试按钮的统一分派：最近恢复失败优先重走 select/open，否则只重试 Host 启动。 */
  const retryEmpty = () => {
    if (restoreNeedsRetry) void retryRestore();
    else void retryHostStart();
  };

  const renderSidePanel = (rightPanel: AssistantWorkspaceLayout["rightPanel"]) =>
    panelTab ? (
      <AssistantSidePanel
        tab={panelTab}
        width={rightPanel.width}
      pendingCount={globalPendingCount}
      onTabChange={setPanelTab}
      onClose={closeSidePanel}
      resizeHandle={
        <ResizeHandle side="left" dragging={rightPanel.dragging} separatorProps={rightPanel.separatorProps} />
      }
    >
      {panelTab === "skills" &&
        (skillView === "distill" ? (
          <SkillDistillPipeline
            key={`skills-distill-${panelRequestKey}`}
            onBack={() => setSkillView("library")}
            // 沉淀只生成本地草稿；入库审阅是后续动作，这里先回到技能库。
            onPublish={() => setSkillView("library")}
          />
        ) : (
          <div className="flex min-h-0 flex-1 flex-col">
            {/* 「常用流程」并入技能：技能选项卡顶部用「内置 / 我的」两组承载。 */}
            <div role="tablist" aria-label="技能视图" className="seg-sm m-2 self-start">
              <button
                type="button"
                role="tab"
                aria-selected={skillView !== "mine"}
                onClick={() => setSkillView("library")}
              >
                内置
              </button>
              <button
                type="button"
                role="tab"
                aria-selected={skillView === "mine"}
                onClick={() => setSkillView("mine")}
              >
                我的
              </button>
            </div>
            {skillView === "mine" ? (
              <div className="flex min-h-0 flex-1 flex-col">
                <p className="px-3 pb-1 pt-1 text-[11px] text-[var(--color-text-secondary)]">
                  我的技能 · 常用流程（可沉淀为标准技能）
                </p>
                <WorkflowPanel
                  embedded
                  key={`skills-mine-${panelRequestKey}`}
                  onClose={closeSidePanel}
                />
              </div>
            ) : (
              <SkillLibraryPanel
                embedded
                key={`skills-${panelRequestKey}`}
                onUse={useSkill}
                onOpenDistill={() => setSkillView("distill")}
              />
            )}
          </div>
        ))}
      {panelTab === "plans" && <PendingPlansPanel embedded key={`plans-${panelRequestKey}`} />}
      {panelTab === "tasks" && (
        // 任务选项卡：本会话链接的全部 operation 卡（执行中在前）。历史任务
        // 不再出现在对话中间列，这里才是它们的家。
        <div className="flex-1 overflow-y-auto px-3 py-3">
          {conversationTasks.length === 0 ? (
            <p className="text-xs leading-6 text-[var(--color-text-secondary)]">
              本会话还没有产生任务。导入、打标、导出等执行记录会出现在这里。
            </p>
          ) : (
            <div className="flex flex-col gap-2">
              {conversationTasks.map((snapshot) => (
                <OperationCard key={snapshot.operationId} snapshot={snapshot} />
              ))}
            </div>
          )}
        </div>
      )}
      {panelTab === "workbench" && (
        // 工作台内层 <aside> 已退为满宽：像素宽度只由外层 AssistantSidePanel 唯一持有，
        // 这层只负责把它的高度撑满，避免嵌套双 aside 同宽错位。
        <div className="flex min-h-0 flex-1">
          {activeRef ? (
            <AssistantWorkbench
              conversationRef={activeRef}
              tab={workbenchTab}
              selections={visibleSelections}
              onTabChange={setWorkbenchTab}
            />
          ) : (
            <p className="px-3 py-3 text-xs leading-6 text-[var(--color-text-secondary)]">
              选择或新建对话后可使用工作台。
            </p>
          )}
        </div>
      )}
      </AssistantSidePanel>
    ) : null;

  return (
    <AssistantWorkspace rightOpen={panelTab !== null}>
      {(layout) => {
        const { narrow, showHistory, historyOpen, setHistoryOpen, leftPanel } = layout;
        const sidePanel = renderSidePanel(layout.rightPanel);

        if (!activeRef || !runtime) {
          return (
            <>
              <ConversationSidebar
                width={leftPanel.width}
                resizeHandle={
                  // 窄窗历史是浮层，不挂拖拽手柄（避免在浮层上叠一条可聚焦分隔条）。
                  narrow ? undefined : (
                    <ResizeHandle
                      side="right"
                      dragging={leftPanel.dragging}
                      separatorProps={leftPanel.separatorProps}
                    />
                  )
                }
              />
              <div className="flex min-w-0 flex-1 flex-col">
                <div className="flex items-center justify-end border-b border-[var(--color-border)] px-3 py-2">
                  <button
                    type="button"
                    data-testid="empty-pending-plans"
                    aria-label="待审计划"
                    aria-expanded={panelTab === "plans"}
                    onClick={() => toggleSidePanel("plans")}
                    className="relative flex items-center gap-1.5 rounded-[var(--radius-item)] px-2 py-1 text-[11px] text-[var(--color-text-secondary)] transition-colors hover:bg-[var(--color-surface)] hover:text-[var(--color-text)]"
                  >
                    <ClipboardCheck size={14} aria-hidden="true" />
                    <span>待审计划</span>
                    <span
                      data-testid="pending-plans-count"
                      className="min-w-[16px] rounded-full bg-[var(--color-status)] px-1 text-center text-[10px] leading-4 text-[var(--color-accent-text)]"
                    >
                      {pendingBadge}
                    </span>
                  </button>
                </div>
                {pendingPlansError && (
                  <PendingPlansErrorAlert
                    error={pendingPlansError}
                    onRetry={() => void reloadPendingPlans()}
                  />
                )}
                <RecoveryBanner
                  mine={mineRecovery}
                  others={otherRecovery}
                  busyRecovery={busyRecovery}
                  error={recoveryError}
                  onResume={(operationRef) => void resume(operationRef)}
                />
                {isStarting ? (
                  <AssistantSkeleton compact label="Agent 服务正在启动…" />
                ) : (
                  <div className="flex flex-1 flex-col items-center justify-center gap-3 px-6 text-center">
                    <p className="max-w-[420px] text-sm leading-6 text-[var(--color-text-secondary)]">
                      {host.state === "interrupted"
                        ? "Agent 服务上次异常中断。核对会话与任务后，点「恢复 Agent 服务」继续。"
                        : host.state === "unavailable"
                          ? "这个平台或安装包不提供 Agent 能力；其余功能不受影响。"
                          : host.state === "error"
                            ? "Agent 服务启动失败。可以重试；仍失败请查看诊断日志。"
                            : "选择左侧对话，或新建一个对话开始。"}
                    </p>
                    {hostError && (
                      <p role="alert" className="max-w-[480px] text-xs text-[var(--color-danger)]">
                        {hostError}
                      </p>
                    )}
                    {host.state === "interrupted" ? (
                      <Button variant="primary" onClick={() => void recover()}>
                        恢复 Agent 服务
                      </Button>
                    ) : host.state === "error" || hostError ? (
                      <Button variant="primary" onClick={retryEmpty}>
                        重试
                      </Button>
                    ) : host.state === "unavailable" ? null : (
                      <Button
                        variant="primary"
                        data-testid="empty-new-conversation"
                        onClick={() => void createNewSession()}
                      >
                        新建对话
                      </Button>
                    )}
                  </div>
                )}
              </div>
              {sidePanel}
            </>
          );
        }

        return (
          <>
            {showHistory &&
              (narrow ? (
                // 窄窗：历史做成浮层，选中会话或点遮罩即收起，聊天区与工作台始终可用。
                <>
                  <button
                    type="button"
                    aria-label="关闭对话历史"
                    className="absolute inset-0 z-20 bg-[var(--color-scrim-history)]"
                    onClick={() => setHistoryOpen(false)}
                  />
                  <div className="absolute inset-y-0 left-0 z-30 flex shadow-lg" onClick={() => setHistoryOpen(false)}>
                    <ConversationSidebar />
                  </div>
                </>
              ) : (
                <ConversationSidebar
                  width={leftPanel.width}
                  resizeHandle={
                    <ResizeHandle
                      side="right"
                      dragging={leftPanel.dragging}
                      separatorProps={leftPanel.separatorProps}
                    />
                  }
                />
              ))}
            <PageErrorBoundary
              onReset={() => void openConversation(activeRef)}
              onBack={() => void openConversation(activeRef)}
            >
              <div ref={chatColumnRef} className="flex min-w-0 flex-1 flex-col">
                <header className="flex items-center gap-2 border-b border-[var(--color-border)] px-3 py-2">
                  {narrow && (
                    <HeaderAction
                      label={historyOpen ? "收起对话历史" : "打开对话历史"}
                      expanded={historyOpen}
                      onClick={() => setHistoryOpen((open) => !open)}
                    >
                      <PanelLeft size={15} aria-hidden="true" />
                    </HeaderAction>
                  )}
                  <div className="min-w-0 flex-1">
                    <h2 className="truncate text-sm font-medium text-[var(--color-text)]">
                      {active?.title ?? "对话"}
                    </h2>
                    <p className="truncate text-[11px] text-[var(--color-text-tertiary)]">
                      {runtime.status === "streaming"
                        ? "正在回答"
                        : runtime.status === "unknown"
                          ? "上一轮发送结果未知，请核对后再决定"
                          : "就绪"}
                    </p>
                  </div>
                  {/* WP5-3：状态要能直接指出下一步动作，而不是一律「未就绪」。 */}
                  {host.state === "interrupted" ? (
                    <span className="flex shrink-0 items-center gap-1.5">
                      <span
                        className="rounded-full border border-[var(--color-danger)] px-2 py-0.5 text-[10px] text-[var(--color-danger)]"
                        title={host.error ?? "Agent 服务上次被异常结束"}
                      >
                        Agent 已中断
                      </span>
                      <Button onClick={() => void recover()}>恢复服务</Button>
                    </span>
                  ) : host.state === "unavailable" ? (
                    <span
                      className="shrink-0 rounded-full border border-[var(--color-danger)] px-2 py-0.5 text-[10px] text-[var(--color-danger)]"
                      title={host.error ?? "Agent 服务在此平台不可用"}
                    >
                      Agent 不可用
                    </span>
                  ) : host.state === "error" ? (
                    <span className="flex shrink-0 items-center gap-1.5">
                      <span
                        className="rounded-full border border-[var(--color-danger)] px-2 py-0.5 text-[10px] text-[var(--color-danger)]"
                        title={host.error ?? "Agent 服务启动失败"}
                      >
                        Agent 启动失败
                      </span>
                      <Button onClick={retryEmpty}>重试</Button>
                    </span>
                  ) : host.state === "starting" ? (
                    <span className="shrink-0 rounded-full border border-[var(--color-status)] px-2 py-0.5 text-[10px] text-[var(--color-status)]">
                      正在启动…
                    </span>
                  ) : host.state !== "ready" ? (
                    <span
                      className="shrink-0 rounded-full border border-[var(--color-status)] px-2 py-0.5 text-[10px] text-[var(--color-status)]"
                      title="Agent Host 未启动"
                    >
                      Agent 未启动
                    </span>
                  ) : null}
                  <div className="flex shrink-0 items-center gap-0.5">
                    {/* 四个图标打开的是同一个右侧栏，只是切到不同选项卡；再点同一个就收起。 */}
                    {/* 技能库：内置/我的技能手册的浏览、管理、以及「插入到本会话」。 */}
                    <HeaderAction
                      label="技能库"
                      active={panelTab === "skills"}
                      onClick={() => toggleSidePanel("skills")}
                    >
                      <BookOpen size={15} aria-hidden="true" />
                    </HeaderAction>
                    {/* A5-02：外部客户端准备的计划不属于任何会话，必须有一个不依赖会话的入口。 */}
                    <HeaderAction
                      label="待审计划"
                      active={panelTab === "plans"}
                      badge={pendingBadge}
                      badgeTestId="pending-plans-count"
                      onClick={() => toggleSidePanel("plans")}
                    >
                      <ClipboardCheck size={15} aria-hidden="true" />
                    </HeaderAction>
                    {/* 本会话的任务流水统一收进右栏：对话里只留待审计划，不再被历史任务卡挤占。 */}
                    <HeaderAction
                      label="任务"
                      active={panelTab === "tasks"}
                      onClick={() => toggleSidePanel("tasks")}
                    >
                      <ListTodo size={15} aria-hidden="true" />
                    </HeaderAction>
                    <HeaderAction
                      label="工作台"
                      active={panelTab === "workbench"}
                      onClick={() => toggleSidePanel("workbench")}
                    >
                      <PanelRight size={15} aria-hidden="true" />
                    </HeaderAction>
                  </div>
                </header>

                <AnomalyNotice conversationRef={activeRef} />

                {pendingPlansError && (
                  <PendingPlansErrorAlert
                    error={pendingPlansError}
                    onRetry={() => void reloadPendingPlans()}
                  />
                )}

                {runtime.hydrateError && (
                  <div
                    role="alert"
                    className="flex items-center gap-2 border-b border-[var(--color-border)] bg-[var(--color-surface)] px-4 py-2 text-xs text-[var(--color-danger)]"
                  >
                    <span className="min-w-0 flex-1">读取会话数据失败：{runtime.hydrateError}</span>
                    <Button
                      className="min-h-0 px-2 py-0.5 text-[11px]"
                      onClick={() => void hydrate(activeRef)}
                    >
                      重试读取会话
                    </Button>
                  </div>
                )}

                {hostError && (
                  <div
                    role="alert"
                    className="flex items-center gap-2 border-b border-[var(--color-border)] bg-[var(--color-surface)] px-4 py-2 text-xs text-[var(--color-danger)]"
                  >
                    <span className="min-w-0 flex-1">{hostError}</span>
                    <Button className="min-h-0 px-2 py-0.5 text-[11px]" onClick={retryEmpty}>
                      重试
                    </Button>
                  </div>
                )}

                <RecoveryBanner
                  mine={mineRecovery}
                  others={otherRecovery}
                  busyRecovery={busyRecovery}
                  error={recoveryError}
                  onResume={(operationRef) => void resume(operationRef)}
                />

                {runtime.error && runtime.messages.length > 0 && (
                  <p
                    role="alert"
                    className="flex items-center gap-2 border-b border-[var(--color-border)] bg-[var(--color-status-soft)] px-4 py-2 text-xs text-[var(--color-status)]"
                  >
                    <span className="min-w-0 flex-1">上一轮提示：{runtime.error}</span>
                    <button type="button" className="shrink-0 underline" onClick={retryLastTurn}>
                      重试
                    </button>
                  </p>
                )}

                <MessageList
                  key={activeRef}
                  conversationRef={activeRef}
                  messages={runtime.messages}
                  interrupted={interrupted}
                  onRetry={retryLastTurn}
                  onContinue={continueLastTurn}
                  emptyHint={
                    runtime.error ? `${EMPTY_HINT}\n\n上一轮提示：${runtime.error}` : EMPTY_HINT
                  }
                />

                {conversationPendingPlans.length > 0 && (
                  <div
                    className="max-h-[45%] overflow-y-auto border-t border-[var(--color-border)] px-4 py-3"
                    ref={planListRef}
                  >
                    <div className="chat-column flex flex-col gap-2">
                      {conversationPendingPlans.map((plan) => (
                        <PlanCard
                          key={plan.planId}
                          plan={plan}
                          highlight={plan.planId === highlightedPlanId}
                        />
                      ))}
                    </div>
                  </div>
                )}

                {/* 交给助手后的素材本体：缩略图条常驻输入框上方，可横滑、右下角显示数量。 */}
                <MaterialStrip
                  conversationRef={activeRef}
                  selectionRefs={visibleSelections}
                  operations={visibleOperations}
                />

                <Composer
                  conversationRef={activeRef}
                  attachments={active?.attachments ?? []}
                  streaming={runtime.status === "streaming"}
                  stoppable={runtime.status === "streaming" || runtime.status === "unknown"}
                  stopping={runtime.stoppingRunId !== null}
                  disabled={hostBlocked}
                  onSend={async (text) => {
                    await send(activeRef, text);
                    // 记录一次真实对话活动，推进「最近活动」排序（修 HIS-03）。
                    void useConversationStore.getState().touchActivity(activeRef);
                  }}
                  onStop={() => stop(activeRef)}
                />
              </div>
            </PageErrorBoundary>
            {sidePanel}
          </>
        );
      }}
    </AssistantWorkspace>
  );
}
