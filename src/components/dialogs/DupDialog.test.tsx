/**
 * 去重弹窗：相似扫描的进度与取消（F06-03 UI 部分）。
 * 后端 `dedup://progress` 只给 loaded/compared（无总数），UI 用不确定进度条 + 实时计数。
 */
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, fireEvent, render, screen, waitFor } from "@testing-library/react";
import DupDialog from "@/components/dialogs/DupDialog";

const mocks = vi.hoisted(() => ({
  scanDuplicates: vi.fn(),
  scanDuplicatesSimilar: vi.fn(),
  deleteAssets: vi.fn(),
  dedupCancelScan: vi.fn(),
  onDedupScanProgress: vi.fn(),
}));

vi.mock("@/api/assets", () => ({
  deleteAssets: mocks.deleteAssets,
  scanDuplicates: mocks.scanDuplicates,
  scanDuplicatesSimilar: mocks.scanDuplicatesSimilar,
  dedupCancelScan: mocks.dedupCancelScan,
  onDedupScanProgress: mocks.onDedupScanProgress,
}));

vi.mock("@/components/library/Thumbnail", () => ({ default: () => null }));

beforeEach(() => {
  vi.clearAllMocks();
  mocks.scanDuplicates.mockResolvedValue([]);
  mocks.onDedupScanProgress.mockResolvedValue(() => {});
  mocks.dedupCancelScan.mockResolvedValue(true);
});

describe("DupDialog 相似扫描", () => {
  it("扫描中显示进度条与取消按钮；收到进度显示计数；取消调用 dedupCancelScan", async () => {
    let emit: ((p: { loaded: number; compared: number }) => void) | undefined;
    mocks.onDedupScanProgress.mockImplementation((handler) => {
      emit = handler;
      return Promise.resolve(() => {});
    });
    // 让相似扫描挂起，模拟「扫描中」状态以供操作。
    mocks.scanDuplicatesSimilar.mockReturnValue(new Promise(() => {}));

    render(<DupDialog open onClose={vi.fn()} />);
    // 切到相似图模式。
    fireEvent.click(screen.getByRole("button", { name: "相似图" }));
    await waitFor(() => expect(mocks.scanDuplicatesSimilar).toHaveBeenCalled());

    expect(await screen.findByRole("progressbar")).toBeInTheDocument();
    const cancelBtn = await screen.findByRole("button", { name: "取消扫描" });

    // 进度事件到达后展示已读/已比较计数。
    act(() => {
      emit?.({ loaded: 120, compared: 34 });
    });
    expect(await screen.findByText("已扫描 120 项 · 已比较 34 对")).toBeInTheDocument();

    fireEvent.click(cancelBtn);
    await waitFor(() => expect(mocks.dedupCancelScan).toHaveBeenCalledTimes(1));
    // 点了取消后按钮进入「正在取消…」并禁用，避免重复请求。
    expect(await screen.findByRole("button", { name: "正在取消…" })).toBeDisabled();
  });

  it("精确模式不显示取消按钮", async () => {
    mocks.scanDuplicates.mockReturnValue(new Promise(() => {}));
    render(<DupDialog open onClose={vi.fn()} />);
    expect(await screen.findByRole("progressbar")).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "取消扫描" })).not.toBeInTheDocument();
  });
});
