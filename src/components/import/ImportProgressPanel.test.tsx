/**
 * 入库进度面板的阶段文案与百分比（A6-04 复核发现的状态显示缺陷回归）。
 *
 * 缺陷背景：终态（`partially_succeeded` / `outcome_unknown` 等）可能既拿不到总量，
 * 也没有 `succeeded` 的满进度，于是 `overall == null`。原实现把这当作「还没算出来」，
 * 继续显示「准备中」并渲染不确定进度条——用户看到的是一个已经结束、结果还不明的
 * 任务在无限转圈，无法判断它到底停没停。
 */
import { render, screen, within } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import ImportProgressPanel from "@/components/import/ImportProgressPanel";
import type { TaskItem } from "@/stores/taskStore";
import type { OperationSnapshot } from "@/types/plans";
import type { ImportProgress } from "@/types/import";

function snapshot(state: OperationSnapshot["state"], overrides: Partial<OperationSnapshot> = {}): OperationSnapshot {
  return {
    operationId: "operation_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    planId: "plan_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    capability: "imports.submit",
    state,
    revision: 1,
    completed: 0,
    total: null,
    failed: 0,
    errorCode: null,
    phase: null,
    ...overrides,
  } as OperationSnapshot;
}

function taskItem(overrides: Partial<TaskItem>): TaskItem {
  return {
    id: "operation_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    kind: "import",
    label: "入库",
    overall: null,
    done: true,
    ...overrides,
  };
}

function stateBadge() {
  const section = screen.getByRole("region", { name: "入库进度" });
  return section.querySelector("span")?.textContent ?? "";
}

describe("ImportProgressPanel 的终态不得继续显示「准备中」", () => {
  it("结果未知的已结束任务显示「结果待核对」，不再假装还在准备", () => {
    render(
      <ImportProgressPanel
        task={taskItem({ detail: "结果待核对，请先恢复或核对", operationSnapshot: snapshot("outcome_unknown") })}
        starting={false}
      />,
    );
    expect(stateBadge()).toBe("结果待核对");
    expect(stateBadge()).not.toBe("准备中");
    expect(screen.queryByText("准备中")).toBeNull();
  });

  it("部分完成且没有总量时显示「部分完成」，而不是无限进度", () => {
    render(
      <ImportProgressPanel
        task={taskItem({
          detail: "部分完成 · 成功 3 · 失败 1",
          error: "部分完成 · 成功 3 · 失败 1",
          operationSnapshot: snapshot("partially_succeeded", { completed: 3, failed: 1 }),
        })}
        starting={false}
      />,
    );
    expect(stateBadge()).toBe("部分完成");
  });

  it("失败与取消同样按真实终态显示，不落回「准备中」", () => {
    const { rerender } = render(
      <ImportProgressPanel task={taskItem({ detail: "入库失败", operationSnapshot: snapshot("failed") })} starting={false} />,
    );
    expect(stateBadge()).toBe("失败");
    rerender(
      <ImportProgressPanel task={taskItem({ detail: "已取消", operationSnapshot: snapshot("cancelled") })} starting={false} />,
    );
    expect(stateBadge()).toBe("已取消");
    rerender(
      <ImportProgressPanel task={taskItem({ detail: "应用关闭时中断，可恢复", operationSnapshot: snapshot("interrupted") })} starting={false} />,
    );
    expect(stateBadge()).toBe("已中断，可恢复");
  });

  it("成功结束时显示百分比，不显示终态词", () => {
    render(
      <ImportProgressPanel
        task={taskItem({ overall: 1, detail: "入库完成", operationSnapshot: snapshot("succeeded", { completed: 5, total: 5 }) })}
        starting={false}
      />,
    );
    expect(stateBadge()).toBe("100%");
  });

  it("真的在跑且没有总量时仍然显示「准备中」，不确定进度条保留", () => {
    render(
      <ImportProgressPanel
        task={taskItem({ done: false, detail: "正在入库", operationSnapshot: snapshot("running") })}
        starting={false}
      />,
    );
    expect(stateBadge()).toBe("准备中");
    const section = screen.getByRole("region", { name: "入库进度" });
    expect(section.getAttribute("data-state")).toBe("running");
  });

  it("一次都还没开始时显示「等待入库」，不受终态逻辑影响", () => {
    render(<ImportProgressPanel starting={false} />);
    expect(stateBadge()).toBe("等待入库");
    expect(screen.getByRole("region", { name: "入库进度" }).getAttribute("data-state")).toBe("idle");
  });
});

describe("ImportProgressPanel 的进度布局与防跳动", () => {
  function importProgress(overrides: Partial<ImportProgress> = {}): ImportProgress {
    return {
      taskId: "task_aaaaaaaaaaaaaaaa",
      phase: "processing",
      phaseCurrent: 0,
      phaseTotal: 5,
      file: "第 1 张.jpg",
      imported: 0,
      duplicates: 0,
      failed: 0,
      ...overrides,
    };
  }

  it("运行中但尚未完成任何项时用不确定进度条，并显示当前阶段与当前文件", () => {
    render(
      <ImportProgressPanel
        task={taskItem({
          id: "op-running-not-started",
          done: false,
          overall: 0,
          detail: "正在入库",
          operationSnapshot: snapshot("running", { completed: 0, total: 5 }),
          importProgress: importProgress({ phase: "processing", phaseCurrent: 0, phaseTotal: 5, file: "第 1 张.jpg" }),
        })}
        starting={false}
      />,
    );
    const section = screen.getByRole("region", { name: "入库进度" });
    // 不确定条不带 aria-valuenow（没有可展示的精确百分比）。
    expect(within(section).getByRole("progressbar")).not.toHaveAttribute("aria-valuenow");
    // 不伪装成 0%，而显示准备中；当前阶段和当前文件都显著可见，避免看起来卡死。
    expect(stateBadge()).toBe("准备中");
    expect(screen.getByText("正在入库")).toBeInTheDocument();
    expect(screen.getByText("第 1 张.jpg")).toBeInTheDocument();
  });

  it("同一任务内百分比只增不减，避免两个进度源切换时乱跳", () => {
    const { rerender } = render(
      <ImportProgressPanel task={taskItem({ id: "op-mono", done: false, overall: 0.5, detail: "正在入库" })} starting={false} />,
    );
    expect(stateBadge()).toBe("50%");
    rerender(
      <ImportProgressPanel task={taskItem({ id: "op-mono", done: false, overall: 0.3, detail: "正在入库" })} starting={false} />,
    );
    expect(stateBadge()).toBe("50%");
    rerender(
      <ImportProgressPanel task={taskItem({ id: "op-mono", done: false, overall: 0.8, detail: "正在入库" })} starting={false} />,
    );
    expect(stateBadge()).toBe("80%");
  });

  it("进度条渲染在状态文案之前（进度优先布局）", () => {
    render(
      <ImportProgressPanel task={taskItem({ id: "op-order", done: false, overall: 0.4, detail: "正在入库" })} starting={false} />,
    );
    const section = screen.getByRole("region", { name: "入库进度" });
    expect(section.firstElementChild).toBe(within(section).getByRole("progressbar"));
  });
});

describe("ImportProgressPanel 的稳定性修复（百分比只信条目计数、已受理即显示进度）", () => {
  it("操作已受理但还没有任务快照时，立刻显示不确定进度条，而不是「等待入库」", () => {
    render(<ImportProgressPanel starting={false} operationActive />);
    const section = screen.getByRole("region", { name: "入库进度" });
    expect(section.getAttribute("data-state")).toBe("running");
    expect(within(section).getByRole("progressbar")).not.toHaveAttribute("aria-valuenow");
    expect(stateBadge()).toBe("准备中");
    expect(stateBadge()).not.toBe("等待入库");
  });

  it("百分比只用快照的 completed/total，不被处理阶段的字节进度带偏，也不显示「当前阶段」大数字", () => {
    render(
      <ImportProgressPanel
        task={taskItem({
          id: "op-bytes",
          done: false,
          detail: "正在入库",
          operationSnapshot: snapshot("running", { completed: 1, total: 4 }),
          // 处理阶段的 phaseCurrent/phaseTotal 是「已复制字节/文件字节」——若误用会让进度冲到 90%。
          importProgress: { phase: "processing", phaseCurrent: 9_000_000, phaseTotal: 10_000_000, file: "_1091484.RW2", imported: 0, duplicates: 0, failed: 0 },
        })}
        starting={false}
      />,
    );
    // 1/4 = 25%，而不是 9/10 = 90%。
    expect(stateBadge()).toBe("25%");
    expect(screen.queryByText(/当前阶段/)).toBeNull();
    expect(screen.getByText("_1091484.RW2")).toBeInTheDocument();
  });
});
