/** 助手页三栏布局外壳（A3-07 / A13）。
 *
 * 只负责与布局有关的本机状态：容器实测宽度、窄窗判定、左右栏宽度预算与
 * localStorage 拖拽宽度；不持有会话/任务领域数据。页面通过 render prop
 * 拿到布局结果，保持默认右栏关闭与现有视觉不变。
 */
import { useRef, useState, type ReactNode } from "react";
import { NARROW_ASSISTANT_QUERY, useMediaQuery } from "@/hooks/useMediaQuery";
import { useElementSize } from "@/hooks/hooks";
import { useResizableWidth, type UseResizableWidthResult } from "@/hooks/useResizableWidth";

export const LEFT_DEFAULT = 248;
export const LEFT_MIN = 200;
export const LEFT_MAX = 360;
export const RIGHT_DEFAULT = 380;
export const RIGHT_MIN = 320;
export const RIGHT_MAX = 720;
export const MIDDLE_MIN = 400;

export interface AssistantLayoutBudgetInput {
  layoutWidth: number;
  narrow: boolean;
  rightOpen: boolean;
  leftWidth: number;
  rightWidth: number;
}

export interface AssistantLayoutBudget {
  measured: boolean;
  narrow: boolean;
  leftCollapsed: boolean;
  leftHidden: boolean;
  leftMax: number;
  rightMax: number;
}

/** 先判定左栏是否收起/窄窗，再求右栏上限；左栏隐藏时不扣左栏宽度。 */
export function computeAssistantLayoutBudget({
  layoutWidth,
  narrow,
  rightOpen,
  leftWidth,
  rightWidth,
}: AssistantLayoutBudgetInput): AssistantLayoutBudget {
  const measured = layoutWidth > 0;
  if (!measured) {
    return {
      measured: false,
      narrow,
      leftCollapsed: false,
      leftHidden: narrow,
      leftMax: LEFT_MAX,
      rightMax: RIGHT_MAX,
    };
  }
  const leftCollapsed =
    !narrow && rightOpen && layoutWidth < LEFT_MIN + rightWidth + MIDDLE_MIN;
  const leftHidden = narrow || leftCollapsed;
  const leftMax = narrow
    ? LEFT_MAX
    : Math.max(
        LEFT_MIN,
        Math.min(LEFT_MAX, layoutWidth - (rightOpen ? rightWidth : 0) - MIDDLE_MIN),
      );
  const availableForRight = leftHidden
    ? layoutWidth - MIDDLE_MIN
    : layoutWidth - leftWidth - MIDDLE_MIN;
  const rightMax = Math.max(RIGHT_MIN, Math.min(RIGHT_MAX, availableForRight));
  return { measured, narrow, leftCollapsed, leftHidden, leftMax, rightMax };
}

export interface AssistantWorkspaceLayout {
  narrow: boolean;
  measured: boolean;
  leftCollapsed: boolean;
  historyOpen: boolean;
  setHistoryOpen: React.Dispatch<React.SetStateAction<boolean>>;
  showHistory: boolean;
  leftPanel: UseResizableWidthResult;
  rightPanel: UseResizableWidthResult;
}

export default function AssistantWorkspace({
  rightOpen,
  children,
}: {
  rightOpen: boolean;
  children: (layout: AssistantWorkspaceLayout) => ReactNode;
}) {
  const narrow = useMediaQuery(NARROW_ASSISTANT_QUERY);
  const { ref: layoutRef, width: layoutWidth } = useElementSize<HTMLDivElement>();
  const leftWidthRef = useRef(LEFT_DEFAULT);
  const rightWidthRef = useRef(RIGHT_DEFAULT);
  const budget = computeAssistantLayoutBudget({
    layoutWidth,
    narrow,
    rightOpen,
    leftWidth: leftWidthRef.current,
    rightWidth: rightWidthRef.current,
  });
  const leftPanel = useResizableWidth({
    defaultWidth: LEFT_DEFAULT,
    min: LEFT_MIN,
    max: budget.leftMax,
    side: "right",
    label: "调整对话历史栏宽度",
    persistKey: "assistant.left",
    controlsId: "conversation-sidebar",
  });
  const rightPanel = useResizableWidth({
    defaultWidth: RIGHT_DEFAULT,
    min: RIGHT_MIN,
    max: budget.rightMax,
    side: "left",
    label: "调整助手侧栏宽度",
    persistKey: "assistant.right",
    controlsId: "assistant-side-panel",
  });
  leftWidthRef.current = leftPanel.width;
  rightWidthRef.current = rightPanel.width;
  const [historyOpen, setHistoryOpen] = useState(false);
  const showHistory = narrow ? historyOpen : !budget.leftCollapsed;

  return (
    <div ref={layoutRef} className="relative flex h-full">
      {children({
        narrow,
        measured: budget.measured,
        leftCollapsed: budget.leftCollapsed,
        historyOpen,
        setHistoryOpen,
        showHistory,
        leftPanel,
        rightPanel,
      })}
    </div>
  );
}
