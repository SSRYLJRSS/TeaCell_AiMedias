/** 助手右侧栏（技能 / 待审 / 任务 / 工作台共用的抽屉外壳）。
 *
 * 为什么是一个抽屉：头部四个入口都打开同一个侧栏，只是把选项卡切到对应位置，
 * 侧栏内部也能自己切换；不再有「加宽 / 收窄」，宽度只靠左沿拖拽把手。
 *
 * 边界：
 * - 外壳只管宽度、选项卡切换和关闭；内容仍由各自组件渲染（`WorkflowPanel` /
 *   `SkillLibraryPanel` / `PendingPlansPanel` 用 `embedded`，工作台保持原样），
 *   不复制它们的领域状态。
 * - 统一唯一 header：任何选项卡都只有一排、固定 46px 高；tab 条单行永不折行
 *   （横向滚动 + 两端渐隐），右侧只放一个「收起」图标按钮（无文字、不占 tab 宽度）。
 * - 工作台不再自带 header，其「入库 / 标签审核」是统一 header 下方的一条 segmented，
 *   因此这里不需要为工作台让位，所有选项卡共用同一个 header。
 */
import type { ReactNode } from "react";
import clsx from "clsx";

export type AssistantSidePanelTab = "skills" | "plans" | "tasks" | "workbench";

const TABS: ReadonlyArray<{ value: AssistantSidePanelTab; label: string }> = [
  { value: "skills", label: "技能" },
  { value: "plans", label: "待审" },
  { value: "tasks", label: "任务" },
  { value: "workbench", label: "工作台" },
];

const CONTENT_ID = "assistant-side-panel-content";

/** 两端渐隐遮罩：窄窗横向滚动时提示「还有内容」，同时不显示滚动条。
 *  用不透明的语义色（alpha=1）做遮罩，避免硬编码颜色。 */
const TABS_MASK =
  "linear-gradient(90deg, transparent, var(--color-bg) 10px, var(--color-bg) calc(100% - 10px), transparent)";

interface AssistantSidePanelProps {
  tab: AssistantSidePanelTab;
  /** 当前像素宽（由助手页 useResizableWidth 持有；面板是唯一宽度所有者）。 */
  width: number;
  /** 待审计划数量；>0 时在「待审」tab 后显示低调数字徽标。 */
  pendingCount?: number;
  onTabChange: (tab: AssistantSidePanelTab) => void;
  onClose: () => void;
  /** 分栏拖拽手柄（绝对定位覆盖在左沿边框上）。 */
  resizeHandle?: ReactNode;
  children: ReactNode;
}

export default function AssistantSidePanel({
  tab,
  width,
  pendingCount = 0,
  onTabChange,
  onClose,
  resizeHandle,
  children,
}: AssistantSidePanelProps) {
  const current = TABS.find((item) => item.value === tab) ?? TABS[0];

  return (
    <aside
      id="assistant-side-panel"
      aria-label="助手侧栏"
      style={{ width }}
      className={clsx(
        // z-40：窄窗的历史浮层是 absolute z-30，侧栏必须压在它上面，否则点侧栏会先
        // 命中浮层遮罩、把两个都关掉。
        "relative z-40 flex shrink-0 flex-col border-l border-[var(--color-border)] bg-[var(--color-bg)]",
      )}
    >
      <header className="flex h-[46px] shrink-0 items-center gap-1 border-b border-[var(--color-border)] bg-[var(--color-surface)] px-2">
        <div
          role="tablist"
          aria-label="助手侧栏选项卡"
          style={{ maskImage: TABS_MASK, WebkitMaskImage: TABS_MASK }}
          className="flex min-w-0 flex-1 flex-nowrap items-center gap-1 overflow-x-auto [scrollbar-width:none] [&::-webkit-scrollbar]:hidden"
        >
          {TABS.map((item) => (
            <button
              key={item.value}
              type="button"
              role="tab"
              id={`assistant-side-panel-tab-${item.value}`}
              aria-selected={tab === item.value}
              aria-controls={CONTENT_ID}
              onClick={() => onTabChange(item.value)}
              className={clsx(
                "shrink-0 whitespace-nowrap rounded-[var(--radius-item)] px-2 py-1 text-xs transition-colors",
                tab === item.value
                  ? "bg-[var(--color-surface-raised)] font-semibold text-[var(--color-text)] shadow-[0_1px_2px_rgb(40_39_36/8%)]"
                  : "text-[var(--color-text-secondary)] hover:text-[var(--color-text)]",
              )}
            >
              {item.label}
              {item.value === "plans" && pendingCount > 0 && (
                <span className="ml-1 rounded-full bg-[var(--color-surface-hover)] px-1.5 text-[10px] text-[var(--color-text-secondary)]">
                  {pendingCount}
                </span>
              )}
            </button>
          ))}
        </div>
        <button
          type="button"
          aria-label="收起侧栏"
          title="收起侧栏"
          onClick={onClose}
          className="flex size-7 shrink-0 items-center justify-center rounded-[var(--radius-item)] text-[var(--color-text-secondary)] hover:bg-[var(--color-surface-hover)]"
        >
          <svg
            width="16"
            height="16"
            viewBox="0 0 24 24"
            fill="none"
            stroke="currentColor"
            strokeWidth={2}
            strokeLinecap="round"
            strokeLinejoin="round"
            aria-hidden="true"
          >
            <rect x="3" y="4" width="18" height="16" rx="2" />
            <path d="M15 4v16" />
            <path d="M10 9l3 3-3 3" />
          </svg>
        </button>
      </header>

      <div
        id={CONTENT_ID}
        role="tabpanel"
        aria-label={current.label}
        className="flex min-h-0 flex-1 flex-col overflow-hidden"
      >
        {children}
      </div>
      {resizeHandle}
    </aside>
  );
}
