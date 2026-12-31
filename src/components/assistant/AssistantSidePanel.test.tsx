/**
 * 助手右侧栏外壳（四个入口共用的抽屉）。
 *
 * 验收口径：
 * - 4 个选项卡必须是 `role="tablist"` / `role="tab"`，槽序「技能/待审/任务/工作台」，
 *   Testing Library 能按名字点到，`aria-selected` 跟随当前选项卡；
 * - 像素宽只由父级传入的 `width` 决定；「收起」是唯一的图标按钮（aria-label=收起侧栏），
 *   不再有「加宽 / 收窄」文字按钮；
 * - 工作台选项卡也走统一 header（同一组选项卡 + 唯一收起图标），不再自带第二排 header；
 * - 「待审」徽标：`pendingCount>0` 显示数字，0 或缺省不显示。
 */
import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, within } from "@testing-library/react";
import AssistantSidePanel from "@/components/assistant/AssistantSidePanel";

const noop = () => undefined;

describe("AssistantSidePanel", () => {
  it("四个选项卡按名字可点，aria-selected 跟随当前选项卡", () => {
    const onTabChange = vi.fn();
    render(
      <AssistantSidePanel tab="skills" width={380} onTabChange={onTabChange} onClose={noop}>
        <p>面板内容</p>
      </AssistantSidePanel>,
    );

    const tablist = screen.getByRole("tablist", { name: "助手侧栏选项卡" });
    expect(within(tablist).getAllByRole("tab").map((tab) => tab.textContent)).toEqual([
      "技能",
      "待审",
      "任务",
      "工作台",
    ]);
    expect(screen.getByRole("tab", { name: "技能" })).toHaveAttribute("aria-selected", "true");
    expect(screen.getByRole("tab", { name: "待审" })).toHaveAttribute("aria-selected", "false");

    fireEvent.click(screen.getByRole("tab", { name: "待审" }));
    expect(onTabChange).toHaveBeenCalledWith("plans");

    // 内容区是 tabpanel，且选项卡真的指向它（不是只有视觉高亮）
    const content = screen.getByRole("tabpanel", { name: "技能" });
    expect(content).toHaveTextContent("面板内容");
    expect(screen.getByRole("tab", { name: "技能" })).toHaveAttribute("aria-controls", content.id);
  });

  it("像素宽只由 width 决定，收起是唯一图标按钮（无加宽/收窄）", () => {
    const onClose = vi.fn();
    const { rerender } = render(
      <AssistantSidePanel tab="plans" width={380} onTabChange={noop} onClose={onClose}>
        <p>面板内容</p>
      </AssistantSidePanel>,
    );

    expect(screen.getByLabelText("助手侧栏").style.width).toBe("380px");
    // 不再有加宽/收窄文字按钮
    expect(screen.queryByRole("button", { name: "加宽" })).toBeNull();
    expect(screen.queryByRole("button", { name: "收窄" })).toBeNull();

    rerender(
      <AssistantSidePanel tab="plans" width={620} onTabChange={noop} onClose={onClose}>
        <p>面板内容</p>
      </AssistantSidePanel>,
    );
    expect(screen.getByLabelText("助手侧栏").style.width).toBe("620px");

    // 唯一的收起入口是右上角图标按钮
    const collapse = screen.getByRole("button", { name: "收起侧栏" });
    fireEvent.click(collapse);
    expect(onClose).toHaveBeenCalledTimes(1);
  });

  it("工作台选项卡也走统一 header：同一组选项卡 + 唯一收起图标，无第二排 header", () => {
    render(
      <AssistantSidePanel tab="workbench" width={380} onTabChange={noop} onClose={noop}>
        <p>工作台内容</p>
      </AssistantSidePanel>,
    );

    expect(screen.getByRole("tabpanel", { name: "工作台" })).toHaveTextContent("工作台内容");
    // 选项卡仍在：侧栏里可以自己切回别的选项卡
    expect(screen.getByRole("tab", { name: "技能" })).toBeInTheDocument();
    expect(screen.getByRole("tab", { name: "工作台" })).toHaveAttribute("aria-selected", "true");
    // 统一 header 只提供一个图标收起，不再有加宽/收窄或文字「收起」
    expect(screen.getByRole("button", { name: "收起侧栏" })).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: "加宽" })).toBeNull();
    expect(screen.queryByRole("button", { name: "收起" })).toBeNull();
  });

  it("待审徽标：pendingCount>0 显示数字，0 或缺省不显示", () => {
    const { rerender } = render(
      <AssistantSidePanel tab="plans" width={380} pendingCount={3} onTabChange={noop} onClose={noop}>
        <p>面板内容</p>
      </AssistantSidePanel>,
    );
    expect(screen.getByRole("tab", { name: /待审/ })).toHaveTextContent("3");

    rerender(
      <AssistantSidePanel tab="plans" width={380} pendingCount={0} onTabChange={noop} onClose={noop}>
        <p>面板内容</p>
      </AssistantSidePanel>,
    );
    expect(screen.getByRole("tab", { name: "待审" })).not.toHaveTextContent("3");
    expect(screen.getByRole("tab", { name: "待审" }).textContent).toBe("待审");

    // 缺省（不传 pendingCount）
    rerender(
      <AssistantSidePanel tab="plans" width={380} onTabChange={noop} onClose={noop}>
        <p>面板内容</p>
      </AssistantSidePanel>,
    );
    expect(screen.getByRole("tab", { name: "待审" }).textContent).toBe("待审");
  });

  it("选中态使用语义阴影 token，不硬编码 rgb 阴影", () => {
    render(
      <AssistantSidePanel tab="skills" width={380} onTabChange={noop} onClose={noop}>
        <p>面板内容</p>
      </AssistantSidePanel>,
    );
    const selected = screen.getByRole("tab", { name: "技能" });
    expect(selected.className).toContain("shadow-[var(--shadow-tab-raised)]");
    expect(selected.className).not.toContain("rgb(40_39_36");
  });
});
