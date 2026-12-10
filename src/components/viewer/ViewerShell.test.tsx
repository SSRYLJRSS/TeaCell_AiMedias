/** 分栏拖拽（task-4）：ViewerShell 左栏拖拽手柄 + 沉浸态不挂手柄。 */
import { afterEach, describe, expect, it, vi } from "vitest";
import { cleanup, render, screen } from "@testing-library/react";
import ViewerShell from "@/components/viewer/ViewerShell";

// jsdom 未实现 ResizeObserver；useElementSize 依赖它，补齐后再渲染。
class MockResizeObserver {
  cb: ResizeObserverCallback;
  constructor(cb: ResizeObserverCallback) {
    this.cb = cb;
  }
  observe() {
    this.cb([{ contentRect: { width: 900, height: 640 } } as ResizeObserverEntry], this as unknown as ResizeObserver);
  }
  unobserve() {}
  disconnect() {}
}
vi.stubGlobal("ResizeObserver", MockResizeObserver);

afterEach(() => {
  cleanup();
  window.localStorage.clear();
});

describe("ViewerShell 分栏拖拽（task-4）", () => {
  it("非沉浸态：左栏挂出可聚焦的分栏手柄，aria 关联到侧栏面板", () => {
    render(
      <ViewerShell
        immersive={false}
        toolbar={<div>工具条</div>}
        sidebar={<div>属性栏内容</div>}
        stage={<div>媒体舞台</div>}
        filmstrip={<div>胶片条</div>}
      />,
    );

    expect(screen.getByText("属性栏内容")).toBeInTheDocument();
    const handle = screen.getByRole("separator", { name: "调整查看器侧栏宽度" });
    expect(handle).toHaveAttribute("aria-controls", "viewer-side-panel");
    expect(handle).toHaveAttribute("aria-orientation", "vertical");
  });

  it("沉浸态：只渲染媒体舞台，工具栏/侧栏/胶片条全部卸载，绝不挂手柄", () => {
    render(
      <ViewerShell
        immersive
        toolbar={<div>工具条</div>}
        sidebar={<div>属性栏内容</div>}
        stage={<div>媒体舞台</div>}
        filmstrip={<div>胶片条</div>}
      />,
    );

    expect(screen.getByText("媒体舞台")).toBeInTheDocument();
    expect(screen.queryByText("工具条")).not.toBeInTheDocument();
    expect(screen.queryByText("属性栏内容")).not.toBeInTheDocument();
    expect(screen.queryByText("胶片条")).not.toBeInTheDocument();
    expect(screen.queryByRole("separator")).not.toBeInTheDocument();
  });
});
