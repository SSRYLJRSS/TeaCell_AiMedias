import { describe, expect, it } from "vitest";
import {
  MIDDLE_MIN,
  RIGHT_MAX,
  computeAssistantLayoutBudget,
} from "@/components/assistant/AssistantWorkspace";

describe("computeAssistantLayoutBudget（A13 三栏宽度预算）", () => {
  it("960px 窄窗左栏隐藏，右栏上限按中栏最小 400 算出 560", () => {
    const budget = computeAssistantLayoutBudget({
      layoutWidth: 960,
      narrow: true,
      rightOpen: true,
      leftWidth: 248,
      rightWidth: 380,
    });
    expect(budget.leftHidden).toBe(true);
    expect(budget.rightMax).toBe(560);
    expect(budget.rightMax).toBe(960 - MIDDLE_MIN);
  });

  it("1099px 窄窗右栏上限为 699，封顶 720 以内", () => {
    const budget = computeAssistantLayoutBudget({
      layoutWidth: 1099,
      narrow: true,
      rightOpen: true,
      leftWidth: 248,
      rightWidth: 380,
    });
    expect(budget.rightMax).toBe(699);
    expect(budget.rightMax).toBeLessThanOrEqual(RIGHT_MAX);
  });

  it("1366px 三栏并存满足 248 + 400 + 380，右栏上限 718", () => {
    const leftWidth = 248;
    const rightWidth = 380;
    const budget = computeAssistantLayoutBudget({
      layoutWidth: 1366,
      narrow: false,
      rightOpen: true,
      leftWidth,
      rightWidth,
    });
    expect(budget.leftCollapsed).toBe(false);
    expect(budget.leftHidden).toBe(false);
    expect(budget.rightMax).toBe(718);
    expect(leftWidth + MIDDLE_MIN + rightWidth).toBeLessThanOrEqual(1366);
    expect(rightWidth).toBeLessThanOrEqual(budget.rightMax);
  });

  it("非窄窗放不下时优先收起左栏，右栏不再扣左栏宽度", () => {
    const budget = computeAssistantLayoutBudget({
      layoutWidth: 1000,
      narrow: false,
      rightOpen: true,
      leftWidth: 248,
      rightWidth: 600,
    });
    expect(budget.leftCollapsed).toBe(true);
    expect(budget.leftHidden).toBe(true);
    expect(budget.rightMax).toBe(600);
    expect(budget.rightMax).toBe(1000 - MIDDLE_MIN);
  });

  it("未测得容器宽度时保持默认边界", () => {
    const budget = computeAssistantLayoutBudget({
      layoutWidth: 0,
      narrow: false,
      rightOpen: false,
      leftWidth: 248,
      rightWidth: 380,
    });
    expect(budget.measured).toBe(false);
    expect(budget.leftCollapsed).toBe(false);
    expect(budget.rightMax).toBe(RIGHT_MAX);
  });
});
