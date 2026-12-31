import { act, fireEvent, render, screen, waitFor } from "@testing-library/react";
import { beforeEach, afterEach, describe, expect, it, vi } from "vitest";
import Composer from "@/components/assistant/Composer";
import { useAgentSessionStore } from "@/stores/agentSessionStore";
import { useConversationStore } from "@/stores/conversationStore";
import { useComposerInjectStore } from "@/stores/composerInjectStore";
import type { ConversationAttachment } from "@/api/conversations";

const mocks = vi.hoisted(() => ({
  listAiConnections: vi.fn(),
  getAiUsageBindings: vi.fn(),
  setAiUsageBinding: vi.fn(),
  saveConversationDraft: vi.fn(),
}));

vi.mock("@/api/connections", () => ({
  getAiUsageBindings: mocks.getAiUsageBindings,
  listAiConnections: mocks.listAiConnections,
  setAiUsageBinding: mocks.setAiUsageBinding,
}));

vi.mock("@/api/conversations", async (importOriginal) => {
  const actual = await importOriginal<typeof import("@/api/conversations")>();
  return { ...actual, saveConversationDraft: mocks.saveConversationDraft };
});

const refA = "conversation_aaaaaaaaaaaaaaaa";
const refB = "conversation_bbbbbbbbbbbbbbbb";
const other = "conversation_cccccccccccccccc";

function connection() {
  return {
    id: "conn_cloud",
    name: "茶馆云",
    deployment: "cloud" as const,
    protocol: "openai_chat" as const,
    baseUrl: "https://api.example.com/v1",
    model: "tea-large",
    maxConcurrency: 2,
    requestsPerMinute: 30,
    requestsPerHour: 600,
    hasKey: true,
    credentialStatus: "configured" as const,
    enabled: true,
  };
}

function renderComposer(
  conversationRef: string,
  overrides: Partial<{
    attachments: ConversationAttachment[];
    streaming: boolean;
    stopping: boolean;
    disabled: boolean;
    onSend: (text: string) => Promise<void> | void;
    onStop: () => Promise<void> | void;
  }> = {},
) {
  return (
    <Composer
      conversationRef={conversationRef}
      attachments={overrides.attachments ?? []}
      streaming={overrides.streaming ?? false}
      stopping={overrides.stopping ?? false}
      disabled={overrides.disabled ?? false}
      onSend={overrides.onSend ?? vi.fn()}
      onStop={overrides.onStop ?? vi.fn()}
    />
  );
}

beforeEach(() => {
  vi.clearAllMocks();
  useAgentSessionStore.getState().reset();
  useComposerInjectStore.setState({ pending: {} });
  useConversationStore.setState({
    conversations: [],
    activeRef: null,
    active: null,
    draftsByConversation: {},
    loading: false,
    loadingMore: false,
    listParams: { includeArchived: false },
    hasMore: false,
    error: null,
  });
  mocks.listAiConnections.mockResolvedValue([connection()]);
  mocks.getAiUsageBindings.mockResolvedValue({
    super_search: null,
    tagging: null,
    agent: "conn_cloud",
  });
  mocks.saveConversationDraft.mockImplementation(
    async (_ref: string, kind: string, payload: unknown) => ({
      kind,
      payload,
      revision: 1,
      updatedAtUnixSeconds: 1,
    }),
  );
});

afterEach(() => {
  vi.useRealTimers();
});

describe("Composer · A1 会话级权限", () => {
  it("读取当前会话自己的权限档位，切换会话不会沿用别处的宽档", async () => {
    useAgentSessionStore.setState({ permissions: { [refA]: "full" } });
    const { rerender } = render(renderComposer(refA));

    expect(await screen.findByLabelText("会话权限：完全权限")).toBeInTheDocument();

    rerender(renderComposer(refB));
    expect(await screen.findByLabelText("会话权限：可执行改动")).toBeInTheDocument();
  });
});

describe("Composer · A2 发送门", () => {
  it("连续双击 Enter 只调用一次 onSend，未决期间同步挡住第二次提交", async () => {
    let resolveSend!: () => void;
    const onSend = vi.fn(
      () =>
        new Promise<void>((resolve) => {
          resolveSend = resolve;
        }),
    );
    render(renderComposer(refA, { onSend }));
    await waitFor(() => expect(screen.getByLabelText("Agent 服务")).toBeInTheDocument());

    const input = screen.getByLabelText("输入消息");
    fireEvent.change(input, { target: { value: "帮我整理素材" } });
    fireEvent.keyDown(input, { key: "Enter" });
    fireEvent.keyDown(input, { key: "Enter" });

    expect(onSend).toHaveBeenCalledTimes(1);
    expect(onSend).toHaveBeenCalledWith("帮我整理素材");
    expect(screen.getByRole("button", { name: "发送" })).toBeDisabled();

    await act(async () => {
      resolveSend();
      await Promise.resolve();
    });
  });

  it("全 Host 有别的会话在回答时禁用发送并显示原因", async () => {
    useAgentSessionStore.setState({
      runtimes: {
        [other]: {
          messages: [],
          status: "streaming",
          activeRunId: "run_other",
          stoppingRunId: null,
          lastSequence: {},
          openMode: "resume",
          openedOn: null,
          error: null,
        },
      },
    });
    render(renderComposer(refA));
    await waitFor(() => expect(screen.getByLabelText("Agent 服务")).toBeInTheDocument());

    const input = screen.getByLabelText("输入消息");
    fireEvent.change(input, { target: { value: "等会儿再发" } });
    expect(screen.getByRole("button", { name: "发送" })).toBeDisabled();
    expect(screen.getByText(/另一个对话正在回答/)).toBeInTheDocument();
  });
});

describe("Composer · A3 草稿切换", () => {
  it("输入后未到 600ms 立即切会话会先落盘旧会话草稿，切回仍可恢复", async () => {
    vi.useFakeTimers();
    const { rerender } = render(renderComposer(refA));
    await act(async () => {
      await Promise.resolve();
    });

    const input = screen.getByLabelText("输入消息");
    fireEvent.change(input, { target: { value: "还差半句话" } });

    rerender(renderComposer(refB));
    expect(mocks.saveConversationDraft).toHaveBeenCalledWith(refA, "assistant", {
      text: "还差半句话",
    });
    expect(mocks.saveConversationDraft).not.toHaveBeenCalledWith(refB, "assistant", {
      text: "还差半句话",
    });
    await act(async () => {
      await Promise.resolve();
      await Promise.resolve();
    });
    expect(screen.getByLabelText("输入消息")).toHaveValue("");

    rerender(renderComposer(refA));
    await act(async () => {
      await Promise.resolve();
      await Promise.resolve();
    });
    expect(screen.getByLabelText("输入消息")).toHaveValue("还差半句话");
  });
});
