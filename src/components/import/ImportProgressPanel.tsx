/** 入库进度与操作状态文案（A3-07 抽出共用）。
 *
 * 独立入库页（`src/pages/ImportPage.tsx`）和助手右侧工作台
 * （`src/components/assistant/AssistantWorkbench.tsx`）必须用**同一套**状态文案展示
 * 同一个 operation；否则同一任务在两处会显示不同的「正在入库 / 取消中」措辞，
 * 用户无法判断是不是两个任务。因此文案与进度面板集中在这里，两处只负责布局。
 *
 * 布局（用户抱怨「丑、乱跳、卡在正在处理、数字很大、当前阶段看不懂」）：
 * - 进度条置于区块顶部、整行宽；状态文案在其下；当前文件与计数落在底部。
 * - 百分比只来自 operation 快照的 `completed/total`（稳定的条目计数），**不再**用
 *   阶段事件里的 `phaseCurrent/phaseTotal`（处理阶段那是「已复制字节/文件字节」，
 *   逐文件归零，会让进度条忽大忽小、甚至第一个文件就跳到 80%）。快照还没给出
 *   总量时展示**不确定**动画条，不伪造百分比。
 * - 明细区固定两行高（当前文件 + 已处理计数），缺数据时用占位，避免「多一行少一行」
 *   的上下跳动。
 * - 任务已受理但首条进度还没到时（`operationActive`），也立刻显示不确定进度条，
 *   不再先显示「等待入库」让用户以为没反应。
 *
 * 本组件不 invoke，也不持有状态：进度来自 `taskStore` 的 `TaskItem` 投影。
 */
import { useRef } from "react";
import clsx from "clsx";
import ProgressBar from "@/components/common/ProgressBar";
import { importPhaseLabel, type TaskItem } from "@/stores/taskStore";
import type { OperationSnapshot } from "@/types/plans";
import type { ImportProgress } from "@/types/import";

export function operationLabel(operation: OperationSnapshot): string {
  switch (operation.state) {
    case "queued": return "排队中";
    case "running": return operation.phase === "cancelling" ? "取消中" : "正在入库";
    case "succeeded": return "已完成";
    case "partially_succeeded": return "部分完成";
    case "failed": return "失败";
    case "cancelled": return "已取消";
    case "interrupted": return "已中断，可恢复";
    case "outcome_unknown": return "结果待核对";
  }
}

/** 入库进行中但暂时拿不到取消路径时，给用户一句**真实状态**，而不是禁用的「正在处理…」。 */
export function activeOperationText(operation?: OperationSnapshot): string {
  if (!operation) return "正在入库…";
  if (operation.state === "queued") return "排队中…";
  if (operation.phase === "cancelling") return "正在取消…";
  return "正在入库…";
}

/**
 * 已终态但没有可用百分比的任务，不能继续显示「准备中」。
 *
 * `overall` 只在拿到总量或成功结束时才有值；`partially_succeeded` 和
 * `outcome_unknown` 这类终态可能既没有总量也没成功，于是会落进 `percent == null`。
 * 那里如果直接写「准备中」，用户看到的是一个已经结束、结果还不明的任务仍在转圈，
 * 无法判断它到底停没停。所以终态优先给出真实状态，只有真正在跑的才说「准备中」。
 */
function terminalLabel(task: TaskItem): string | null {
  if (!task.done) return null;
  const snapshot = task.operationSnapshot;
  if (!snapshot) return null;
  if (snapshot.state === "succeeded") return null;
  return operationLabel(snapshot);
}

export default function ImportProgressPanel({
  task,
  starting,
  preparingProgress,
  operationActive = false,
}: {
  task?: TaskItem;
  starting: boolean;
  preparingProgress?: ImportProgress | null;
  /** 操作已受理（已在跑或排队）但首条进度尚未到达。 */
  operationActive?: boolean;
}) {
  const progress = task?.importProgress ?? preparingProgress;
  // 只要「正在准备」或「操作已受理」都算活动态：立刻显示进度条，避免点击后长时间
  // 只看到「等待入库」却没有任何进度反馈。
  const active = starting || operationActive;
  const idle = !task && !active;

  const preparingTotal = preparingProgress?.phaseTotal ?? null;
  const preparingOverall = starting && preparingTotal && preparingTotal > 0
    ? preparingProgress!.phaseCurrent / preparingTotal
    : null;

  const snapshot = task?.operationSnapshot;
  const snapshotTotal = snapshot?.total ?? 0;
  // 有快照时只信快照的 completed/total（条目计数，稳定单调）；快照给了对象但暂缺总量时
  // 返回 null 走不确定条，绝不退回用阶段事件的字节比，避免「第一个文件冲到 80%」。
  const snapshotOverall = snapshot
    ? (snapshotTotal > 0 ? Math.min(1, (snapshot!.completed ?? 0) / snapshotTotal) : null)
    : null;
  const overall = snapshot ? snapshotOverall : (task?.overall ?? preparingOverall);

  // 任务已排队/正在跑，但一个条目都还没完成：此刻的精确百分比没有意义，用不确定条。
  const operationNotStarted = Boolean(snapshot) &&
    (snapshot!.state === "queued" || snapshot!.state === "running") &&
    (snapshot!.completed ?? 0) === 0;
  const indeterminate = task
    ? (!task.done && (overall == null || operationNotStarted))
    : (active && overall == null);

  // 单调百分比：同一任务内绝不回退，避免进度源切换造成「乱跳」。
  const taskKey = task?.id ?? (starting ? "preparing" : operationActive ? "active" : "idle");
  const lastPercent = useRef<{ key: string; value: number }>({ key: taskKey, value: 0 });
  const rawPercent = overall == null ? null : Math.round(overall * 100);
  // 只在**确定态**下记录，避免不确定阶段（字节比等中间值）污染单调基线。
  if (rawPercent != null && !indeterminate) {
    if (lastPercent.current.key !== taskKey) lastPercent.current = { key: taskKey, value: rawPercent };
    else lastPercent.current.value = Math.max(lastPercent.current.value, rawPercent);
  }
  const percent = (rawPercent == null || indeterminate) ? null : lastPercent.current.value;

  const stateText = snapshot ? task?.detail : undefined;
  const livePhase = progress ? importPhaseLabel(progress.phase) : undefined;
  const phase = preparingProgress?.message ?? livePhase ?? stateText ?? "正在检查文件";
  const phaseText = task?.detail?.startsWith("取消中") ? task.detail : phase;
  const hasErrors = Boolean(progress && progress.failed > 0) || Boolean(snapshot?.failed);
  const taskError = task?.error && !hasErrors ? task.error : null;
  const finished = task ? terminalLabel(task) : null;
  // 空闲时不能画一条 0% 的进度条：它看起来像「已经开始了但卡在 0」。
  // 只有真正有任务（或正在扫描/已受理）时才渲染进度条。
  const showBar = active || Boolean(task && (!task.done || overall != null));
  const badge = idle ? "等待入库" : finished ?? (indeterminate || percent == null ? "准备中" : `${percent}%`);

  return (
    <section aria-label="入库进度" className="flex min-w-0 flex-col" data-state={idle ? "idle" : task?.done ? "done" : "running"}>
      {/* 进度条优先：整行宽、置顶。 */}
      {showBar && <ProgressBar value={percent == null ? 0 : percent / 100} indeterminate={indeterminate} className="mb-2" />}
      <div className="flex items-center justify-between gap-2">
        <h3 className="text-xs font-medium text-[var(--color-text)]">入库进度</h3>
        <span className={clsx("shrink-0 text-[11px]", hasErrors ? "text-[var(--color-status)]" : "text-[var(--color-text-secondary)]")}>
          {badge}
        </span>
      </div>
      {!idle && (
        <p
          className={clsx("mt-2 truncate text-xs", hasErrors ? "text-[var(--color-status)]" : "text-[var(--color-text)]")}
          aria-live="polite"
          title={phaseText}
        >
          {phaseText}
        </p>
      )}
      {/* 当前文件与计数集中在底部；两行固定高度，数据缺失时占位，杜绝行数增减造成的跳动。 */}
      <div className="mt-auto">
        <p className="mt-1 h-4 truncate text-[11px] text-[var(--color-text-secondary)]" title={progress?.file ?? undefined}>
          {progress?.file ?? "\u00A0"}
        </p>
        {snapshot ? (
          <p className="mt-1 h-4 text-[11px] text-[var(--color-text-secondary)]">
            已处理 {snapshot.completed}/{snapshot.total ?? "?"} · 失败 {snapshot.failed}
          </p>
        ) : (
          <p className="mt-1 h-4 text-[11px] text-[var(--color-text-tertiary)]">
            {starting ? "正在准备入库" : "\u00A0"}
          </p>
        )}
        {taskError && <p className="mt-1 text-[11px] text-[var(--color-status)]">{taskError}</p>}
      </div>
    </section>
  );
}
