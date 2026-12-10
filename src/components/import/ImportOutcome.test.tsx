/**
 * 本次入库结果卡片（ImportOutcome）行为测试。
 *
 * 用户抱怨主内容区在入库进行中又画一份 spinner/进度，和左栏「入库进度」重复。
 * 新约定：运行中（queued/running）不渲染结果卡片，只有进入终态才展示计数与明细。
 */
import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import ImportOutcome from "@/components/import/ImportOutcome";
import type { OperationSnapshot } from "@/types/plans";

function operation(overrides: Partial<OperationSnapshot> = {}): OperationSnapshot {
  return {
    schemaVersion: 1,
    operationId: "operation_outcome",
    library: { libraryId: "lib", libraryEpoch: "1" },
    revision: 1,
    state: "succeeded",
    phase: "complete",
    completed: 3,
    failed: 0,
    total: 3,
    canCancel: false,
    canResume: false,
    ...overrides,
  } as OperationSnapshot;
}

const noop = () => undefined;

function renderOutcome(overrides: Partial<Parameters<typeof ImportOutcome>[0]> = {}) {
  return render(
    <ImportOutcome
      operation={operation()}
      resultLoading={false}
      collection=""
      libraryRoot="D:/library"
      onRetryResult={noop}
      onOpenLibrary={noop}
      onResume={noop}
      onCancel={noop}
      {...overrides}
    />,
  );
}

describe("ImportOutcome 运行中不重复画进度", () => {
  it("queued / running 时不渲染结果卡片（进度只由左栏承担）", () => {
    const { container, rerender } = renderOutcome({ operation: operation({ state: "queued", completed: 0, total: 3 }) });
    expect(container).toBeEmptyDOMElement();

    rerender(
      <ImportOutcome
        operation={operation({ state: "running", completed: 0, total: 3 })}
        resultLoading={false}
        collection=""
        libraryRoot="D:/library"
        onRetryResult={noop}
        onOpenLibrary={noop}
        onResume={noop}
        onCancel={noop}
      />,
    );
    expect(container).toBeEmptyDOMElement();
  });

  it("终态保留结果计数与明细入口", () => {
    renderOutcome({
      result: {
        sourceStepRef: "step-1",
        imported: 2,
        duplicateItems: [{ itemRef: "dup", displayName: "dup.jpg" }],
        duplicates: 1,
        failed: 0,
        failures: [],
      },
    });
    const card = screen.getByLabelText("本次入库结果");
    expect(card).toBeInTheDocument();
    expect(card.textContent).toContain("已处理 3/3 · 失败 0");
    expect(card.textContent).toContain("新入库 2 · 重复 1 · 失败 0");
    expect(screen.getByTestId("import-duplicates")).toHaveTextContent("查看重复项（1）");
  });
});
