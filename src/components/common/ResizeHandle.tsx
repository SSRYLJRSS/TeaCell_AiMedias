/** 分栏拖拽手柄：一条覆盖在面板边框上的可聚焦分隔条。
 *
 * 视觉与命中区都在 `.resize-handle`（src/styles/index.css）里，用语义令牌上色；
 * 这里只负责把 `useResizableWidth` 产出的无障碍/事件属性铺到元素上。
 * 手柄应作为面板（`position: relative`）的最后一个子节点渲染，`side` 决定贴左沿还是右沿。
 */
import clsx from "clsx";
import type { ResizableSeparatorProps, SplitSide } from "@/hooks/useResizableWidth";

interface ResizeHandleProps {
  side: SplitSide;
  dragging?: boolean;
  separatorProps: ResizableSeparatorProps;
  className?: string;
}

export default function ResizeHandle({ side, dragging, separatorProps, className }: ResizeHandleProps) {
  return (
    <div
      {...separatorProps}
      data-resize-handle={side}
      className={clsx("resize-handle", dragging && "resize-handle--active", className)}
    />
  );
}
