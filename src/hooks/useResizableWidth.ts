/** 可拖拽分栏宽度（单侧原语）。
 *
 * 设计边界（吸收架构/UX 评审）：
 * - 只负责**单侧**宽度：clamp、Pointer Events、键盘、双击复位、本地持久化；
 *   左右联合约束（中间列最小宽）由页面用动态 `min/max` 计算后传入，单侧 hook
 *   不自作主张去读对侧宽度——否则左右各一个 hook 会互相打架。
 * - 拖拽用 Pointer Events + `setPointerCapture`，同时处理 `pointerup / pointercancel /
 *   lostpointercapture`，避免拖到窗口外或组件卸载后指针状态卡死。
 * - 命中区绝对定位覆盖既有 1px 边框（见 `.resize-handle`），不占布局宽、不产生双线。
 * - `side` 表示手柄在面板的哪条边：左侧栏手柄在其右沿传 "right"，右侧栏手柄在其左沿传 "left"。
 * - 颜色只用语义令牌、`prefers-reduced-motion` 关过渡，符合 AGENTS.md 规则 9。
 */
import { useCallback, useEffect, useRef, useState } from "react";
import { readPanelWidth, writePanelWidth } from "@/utils/panelLayout";

export type SplitSide = "left" | "right";

export interface ResizableSeparatorProps {
  role: "separator";
  "aria-orientation": "vertical";
  "aria-label": string;
  "aria-controls"?: string;
  "aria-valuenow": number;
  "aria-valuemin": number;
  "aria-valuemax": number;
  "aria-valuetext": string;
  "aria-keyshortcuts": string;
  tabIndex: number;
  onPointerDown: (event: React.PointerEvent<HTMLElement>) => void;
  onPointerMove: (event: React.PointerEvent<HTMLElement>) => void;
  onPointerUp: (event: React.PointerEvent<HTMLElement>) => void;
  onPointerCancel: (event: React.PointerEvent<HTMLElement>) => void;
  onLostPointerCapture: (event: React.PointerEvent<HTMLElement>) => void;
  onKeyDown: (event: React.KeyboardEvent<HTMLElement>) => void;
  onDoubleClick: () => void;
}

export interface UseResizableWidthOptions {
  /** 设计默认宽（双击/Enter 复位到这里）。 */
  defaultWidth: number;
  /** 动态下界。 */
  min: number;
  /** 动态上界（页面按容器宽和对侧宽度实时计算）。 */
  max: number;
  /** 手柄所在的面板边：左侧栏 "right"、右侧栏 "left"。 */
  side: SplitSide;
  /** 无障碍名称，如「调整对话历史栏宽度」。 */
  label: string;
  /** localStorage 分桶键；提供则持久化。 */
  persistKey?: string;
  /** 键盘步长（px）；Shift 时 ×4。 */
  step?: number;
  /** 被调面板的元素 id（aria-controls）。 */
  controlsId?: string;
  /** 窄窗浮层等场景禁用拖拽（不渲染手柄即可，此处再兜底）。 */
  disabled?: boolean;
}

export interface UseResizableWidthResult {
  width: number;
  setWidth: React.Dispatch<React.SetStateAction<number>>;
  dragging: boolean;
  reset: () => void;
  separatorProps: ResizableSeparatorProps;
}

function clamp(value: number, lo: number, hi: number): number {
  if (hi < lo) return lo;
  return Math.min(Math.max(value, lo), hi);
}

export function useResizableWidth(options: UseResizableWidthOptions): UseResizableWidthResult {
  const {
    defaultWidth,
    min,
    max,
    side,
    label,
    persistKey,
    step = 16,
    controlsId,
    disabled = false,
  } = options;

  const [width, setWidth] = useState<number>(() => {
    const stored = persistKey ? readPanelWidth(persistKey) : null;
    return clamp(stored ?? defaultWidth, min, max);
  });
  const [dragging, setDragging] = useState(false);

  // 用 ref 保存最新边界/宽度，避免 pointermove 回调因闭包拿到过期值。
  const minRef = useRef(min);
  const maxRef = useRef(max);
  const sideRef = useRef(side);
  minRef.current = min;
  maxRef.current = max;
  sideRef.current = side;

  const dragState = useRef<{ startX: number; startWidth: number; pointerId: number } | null>(null);

  // 边界变化（窗口缩放等）时把已有宽度夹回合法区间；拖拽过程中不打断用户。
  useEffect(() => {
    if (dragging) return;
    setWidth((current) => {
      const next = clamp(current, min, max);
      return next === current ? current : next;
    });
  }, [min, max, dragging]);

  // 持久化：拖动中高频变化，做 150ms 防抖，只在停手后落盘。
  useEffect(() => {
    if (!persistKey) return;
    const timer = window.setTimeout(() => writePanelWidth(persistKey, width), 150);
    return () => window.clearTimeout(timer);
  }, [persistKey, width]);

  const onPointerDown = useCallback(
    (event: React.PointerEvent<HTMLElement>) => {
      if (disabled || event.button !== 0) return;
      event.preventDefault();
      dragState.current = { startX: event.clientX, startWidth: width, pointerId: event.pointerId };
      setDragging(true);
      event.currentTarget.setPointerCapture?.(event.pointerId);
    },
    [disabled, width],
  );

  const onPointerMove = useCallback((event: React.PointerEvent<HTMLElement>) => {
    const state = dragState.current;
    if (!state) return;
    const delta = event.clientX - state.startX;
    const signed = sideRef.current === "right" ? delta : -delta;
    setWidth(clamp(state.startWidth + signed, minRef.current, maxRef.current));
  }, []);

  const endDrag = useCallback((event: React.PointerEvent<HTMLElement>) => {
    const state = dragState.current;
    if (!state) return;
    dragState.current = null;
    setDragging(false);
    event.currentTarget.releasePointerCapture?.(state.pointerId);
  }, []);

  const reset = useCallback(() => {
    setWidth(clamp(defaultWidth, minRef.current, maxRef.current));
  }, [defaultWidth]);

  const onKeyDown = useCallback(
    (event: React.KeyboardEvent<HTMLElement>) => {
      if (disabled) return;
      const amount = event.shiftKey ? step * 4 : step;
      // 方向语义：ArrowRight 让边界往右移。左侧栏手柄在右沿→变宽；右侧栏手柄在左沿→变窄。
      const growOnRight = sideRef.current === "right";
      let handled = true;
      switch (event.key) {
        case "ArrowLeft":
          setWidth((w) => clamp(w + (growOnRight ? -amount : amount), minRef.current, maxRef.current));
          break;
        case "ArrowRight":
          setWidth((w) => clamp(w + (growOnRight ? amount : -amount), minRef.current, maxRef.current));
          break;
        case "Home":
          setWidth(minRef.current);
          break;
        case "End":
          setWidth(maxRef.current);
          break;
        case "Enter":
          reset();
          break;
        default:
          handled = false;
      }
      if (handled) event.preventDefault();
    },
    [disabled, step, reset],
  );

  const separatorProps: ResizableSeparatorProps = {
    role: "separator",
    "aria-orientation": "vertical",
    "aria-label": label,
    "aria-controls": controlsId,
    "aria-valuenow": Math.round(width),
    "aria-valuemin": Math.round(min),
    "aria-valuemax": Math.round(max),
    "aria-valuetext": `${label} ${Math.round(width)} 像素`,
    "aria-keyshortcuts": "ArrowLeft ArrowRight Home End Enter",
    tabIndex: disabled ? -1 : 0,
    onPointerDown,
    onPointerMove,
    onPointerUp: endDrag,
    onPointerCancel: endDrag,
    onLostPointerCapture: endDrag,
    onKeyDown,
    onDoubleClick: reset,
  };

  return { width, setWidth, dragging, reset, separatorProps };
}
