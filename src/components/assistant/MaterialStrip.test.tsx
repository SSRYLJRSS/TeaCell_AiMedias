/**
 * 素材缩略图条（MaterialStrip）。
 *
 * 验收口径：
 * - 没有任何素材来源（selection / 导入产物）时整条不渲染，不占输入框上方空间；
 * - selection 快照与导入产物的素材按 assetId 去重合并，右下角徽标给出去重后的数量；
 * - 非导入任务探测产物失败（打标/导出等没有结果视图）必须静默跳过，不影响 selection 来源。
 */
import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import MaterialStrip from "@/components/assistant/MaterialStrip";
import type { OperationSnapshot } from "@/types/plans";
import type { Asset } from "@/types/asset";

const { openResult } = vi.hoisted(() => ({ openResult: vi.fn() }));

vi.mock("@/api/selections", () => ({
  pageSelection: vi.fn(),
}));
vi.mock("@/api/import", () => ({
  getImportResultAssets: vi.fn(),
}));
vi.mock("@/api/thumbnail", () => ({
  getThumbnailUrl: vi.fn().mockResolvedValue("blob:thumb"),
}));
vi.mock("@/stores/selectionResultStore", () => ({
  useSelectionResultStore: (selector: (store: { open: () => void }) => unknown) =>
    selector({ open: openResult }),
}));

import { getImportResultAssets } from "@/api/import";
import { pageSelection } from "@/api/selections";

const asset = (id: number): Asset => ({ id }) as unknown as Asset;

/** SelectionPage 继承 SelectionSummary（selectionRef/total 等必填），mock 也要给全。 */
const page = (items: Asset[], nextOffset?: number) => ({
  selectionRef: "sel:1",
  total: items.length,
  query: "测试快照",
  snapshot: items.length,
  available: items.length,
  missing: 0,
  truncated: false,
  items,
  ...(nextOffset === undefined ? {} : { nextOffset }),
});

const succeededOperation = (operationId: string): OperationSnapshot =>
  ({
    schemaVersion: 1,
    operationId,
    state: "succeeded",
    phase: "complete",
    library: { libraryId: "lib:1", libraryEpoch: "1" },
    revision: 1,
    completed: 1,
    failed: 0,
    canCancel: false,
    canResume: false,
  }) as OperationSnapshot;

describe("MaterialStrip", () => {
  it("没有任何素材来源时整条不渲染", () => {
    const { container } = render(<MaterialStrip selectionRefs={[]} operations={[]} />);
    expect(container.firstChild).toBeNull();
  });

  it("合并 selection 与导入产物并按 assetId 去重", async () => {
    vi.mocked(pageSelection).mockResolvedValue(page([asset(1), asset(2)]));
    vi.mocked(getImportResultAssets).mockResolvedValue({
      sourceStepRef: "step:1",
      items: [
        { itemId: "item-a", assetId: 2, displayName: "重复项" },
        { itemId: "item-b", assetId: 3, displayName: "新项" },
      ],
    });

    render(
      <MaterialStrip
        conversationRef="conv:1"
        selectionRefs={["sel:1"]}
        operations={[succeededOperation("op:1")]}
      />,
    );

    // 1、2、3 三项（assetId 2 重复只算一次），徽标数量同步。
    expect(await screen.findByText("共 3 项素材")).toBeInTheDocument();
    // 缩略图 URL 是异步解析的，等 img 全部出现再断言数量。
    await screen.findAllByRole("img");
    expect(screen.getAllByRole("img")).toHaveLength(3);
    expect(vi.mocked(pageSelection)).toHaveBeenCalledWith("sel:1", 0);
    expect(vi.mocked(getImportResultAssets)).toHaveBeenCalledWith("op:1");
  });

  it("非导入任务探测失败被静默跳过，selection 来源照常展示", async () => {
    vi.mocked(pageSelection).mockResolvedValue(page([asset(5)]));
    vi.mocked(getImportResultAssets).mockRejectedValue(new Error("not an import operation"));

    render(<MaterialStrip selectionRefs={["sel:1"]} operations={[succeededOperation("op:tagging")]} />);

    expect(await screen.findByText("共 1 项素材")).toBeInTheDocument();
  });

  it("点击 selection 来源缩略图打开结果视图并切到素材库", async () => {
    vi.mocked(pageSelection).mockResolvedValue(page([asset(7)]));

    render(<MaterialStrip conversationRef="conv:1" selectionRefs={["sel:1"]} operations={[]} />);

    fireEvent.click(await screen.findByTitle("打开本次结果视图"));
    expect(openResult).toHaveBeenCalledWith({
      selectionRef: "sel:1",
      title: "助手交接的素材",
      query: "助手会话",
      conversationRef: "conv:1",
    });
  });
});
