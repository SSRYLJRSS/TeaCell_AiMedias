/** 待确认计划交接悬浮 chip（A3-07 交互修复）。
 *
 * 用户抱怨：原「交给助手」是素材区顶部一整块长边框盒子，又高又丑，还把素材区往下压。
 * 这里改成素材/内容区右下角的小悬浮 pill：只显示待确认计划数量 + 一个「交给助手」动作；
 * 多份计划时展开一个小列表逐个交接。行为保持不变：真正交接仍调用页面传入的
 * `onHandoff`（内部走 `workbench.handoffPlan` 再导航），本组件不 invoke、不持有领域状态。
 */
import { useState } from "react";
import Button from "@/components/common/Button";
import type { PreparedImportPlan } from "@/types/import";

export interface PendingPlanEntry {
  planRef: string;
  idempotencyKey?: string;
}

interface PendingHandoffChipProps {
  pendingPlanRefs: PendingPlanEntry[];
  plans: Record<string, PreparedImportPlan>;
  planErrors: Record<string, string>;
  submitting: boolean;
  conversationSwitching: boolean;
  onHandoff: (planRef: string) => void;
  onRetry: (planRef: string) => void;
}

function planSummary(plan: PreparedImportPlan | undefined): string {
  if (!plan) return "待确认计划 · 读取中";
  const parts = [`待确认计划 · ${plan.itemCount} 项`];
  if (plan.targetCollection) parts.push(`分库「${plan.targetCollection}」`);
  if (plan.renamePattern) parts.push(`命名 ${plan.renamePattern}`);
  return parts.join(" · ");
}

export default function PendingHandoffChip({
  pendingPlanRefs,
  plans,
  planErrors,
  submitting,
  conversationSwitching,
  onHandoff,
  onRetry,
}: PendingHandoffChipProps) {
  const [open, setOpen] = useState(false);
  if (pendingPlanRefs.length === 0) return null;

  const count = pendingPlanRefs.length;
  const single = count === 1 ? pendingPlanRefs[0] : null;
  const singlePlan = single ? plans[single.planRef] : undefined;
  // 提交返回前断线：有幂等键但计划还没落地，只能「重试并核对受理」，不能假装能交接。
  const singleUncertain = single ? Boolean(single.idempotencyKey) && !singlePlan : false;
  const singleError = single ? planErrors[single.planRef] : undefined;

  return (
    <div
      className="pointer-events-none absolute right-4 bottom-4 z-20 flex flex-col items-end gap-1"
      data-testid="pending-handoff-chip"
    >
      <div className="pointer-events-auto flex max-w-[22rem] items-center gap-2 rounded-[var(--radius-card)] border border-[var(--color-border)] bg-[var(--color-surface-raised)] px-3 py-2 shadow-lg">
        <span
          className="min-w-0 truncate text-xs text-[var(--color-text-secondary)]"
          title={single ? singleError ?? planSummary(singlePlan) : `${count} 份待确认计划`}
        >
          {single ? singleError ?? planSummary(singlePlan) : `${count} 份待确认计划`}
        </span>
        {single ? (
          singleUncertain ? (
            <Button
              className="shrink-0"
              disabled={submitting || conversationSwitching}
              onClick={() => onRetry(single.planRef)}
            >
              重试并核对受理
            </Button>
          ) : singlePlan ? (
            <Button
              variant="primary"
              className="shrink-0"
              disabled={conversationSwitching}
              onClick={() => onHandoff(single.planRef)}
            >
              交给助手
            </Button>
          ) : null
        ) : (
          <Button
            className="shrink-0"
            disabled={conversationSwitching}
            aria-expanded={open}
            aria-label={`交给助手（${count} 份待确认计划）`}
            onClick={() => setOpen((value) => !value)}
          >
            交给助手
          </Button>
        )}
      </div>

      {open && !single && (
        <ul className="pointer-events-auto max-h-52 w-[22rem] max-w-[calc(100vw-3rem)] space-y-1 overflow-y-auto rounded-[var(--radius-card)] border border-[var(--color-border)] bg-[var(--color-surface-raised)] p-2 shadow-lg">
          {pendingPlanRefs.map(({ planRef, idempotencyKey }) => {
            const plan = plans[planRef];
            const label = planErrors[planRef] ?? planSummary(plan);
            return (
              <li key={planRef} className="flex items-center gap-2">
                <span className="min-w-0 flex-1 truncate text-xs text-[var(--color-text-secondary)]" title={label}>
                  {label}
                </span>
                {idempotencyKey && !plan ? (
                  <Button
                    className="shrink-0"
                    disabled={submitting || conversationSwitching}
                    onClick={() => onRetry(planRef)}
                  >
                    重试并核对受理
                  </Button>
                ) : plan ? (
                  <Button className="shrink-0" disabled={conversationSwitching} onClick={() => onHandoff(planRef)}>
                    交给助手
                  </Button>
                ) : null}
              </li>
            );
          })}
        </ul>
      )}
    </div>
  );
}
