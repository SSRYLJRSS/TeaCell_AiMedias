import { act, fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";
import ConversationSidebar from "@/components/assistant/ConversationSidebar";
import { useConversationStore } from "@/stores/conversationStore";
import { useAgentSessionStore, type ConversationRuntime } from "@/stores/agentSessionStore";
import { AppError } from "@/api/client";
import type { ConversationSummary, ConversationView } from "@/api/conversations";

const mocks = vi.hoisted(() => ({
  listConversations: vi.fn(),
  deleteConversation: vi.fn(),
  getConversation: vi.fn(),
  openAgentConversation: vi.fn(),
  closeAgentConversation: vi.fn(),
  startAgentHost: vi.fn(),
  sendAgentMessage: vi.fn(),
  cancelAgentRun: vi.fn(),
}));

vi.mock("@/api/conversations", async (importOriginal) => {
  const actual = await importOriginal<typeof import("@/api/conversations")>();
  return {
    ...actual,
    listConversations: mocks.listConversations,
    deleteConversation: mocks.deleteConversation,
    getConversation: mocks.getConversation,
  };
});

vi.mock("@/api/agent", async (importOriginal) => {
  const actual = await importOriginal<typeof import("@/api/agent")>();
  return {
    ...actual,
    openAgentConversation: mocks.openAgentConversation,
    closeAgentConversation: mocks.closeAgentConversation,
    startAgentHost: mocks.startAgentHost,
    sendAgentMessage: mocks.sendAgentMessage,
    cancelAgentRun: mocks.cancelAgentRun,
  };
});

const refA = "conversation_aaaaaaaaaaaaaaaa";
const refB = "conversation_bbbbbbbbbbbbbbbb";

function summary(ref: string, title: string): ConversationSummary {
  return {
    conversationRef: ref,
    title,
    status: "active",
    createdAtUnixSeconds: 1,
    updatedAtUnixSeconds: 2,
  };
}

function view(ref: string, title: string): ConversationView {
  return {
    conversationRef: ref,
    title,
    status: "active",
    createdAtUnixSeconds: 1,
    updatedAtUnixSeconds: 2,
    drafts: [],
    attachments: [],
    links: [],
  };
}

function readyRuntime(overrides: Partial<ConversationRuntime> = {}): ConversationRuntime {
  return {
    messages: [],
    status: "ready",
    activeRunId: null,
    stoppingRunId: null,
    lastSequence: {},
    openMode: "resume",
    openedOn: "instance_aaaaaaaaaaaaaaaa",
    openedPermission: "standard",
    error: null,
    ...overrides,
  };
}

beforeEach(() => {
  vi.clearAllMocks();
  useAgentSessionStore.getState().reset();
  useConversationStore.setState({
    conversations: [summary(refA, "甲"), summary(refB, "乙")],
    activeRef: refA,
    active: view(refA, "甲"),
    draftsByConversation: {},
    loading: false,
    loadingMore: false,
    listParams: { includeArchived: false },
    hasMore: false,
    error: null,
  });
  mocks.listConversations.mockResolvedValue([summary(refA, "甲"), summary(refB, "乙")]);
  mocks.getConversation.mockImplementation(async (ref: string) =>
    ref === refA ? view(refA, "甲") : view(refB, "乙"),
  );
  mocks.deleteConversation.mockResolvedValue(undefined);
  mocks.closeAgentConversation.mockResolvedValue(undefined);
  mocks.openAgentConversation.mockResolvedValue({
    hostInstanceId: "instance_aaaaaaaaaaaaaaaa",
    conversationRef: refA,
    sessionId: "session_aaaaaaaaaaaaaaaa",
  });
});

describe("ConversationSidebar · A2 全 Host 单飞", () => {
  it("发送门占用期间拒绝切到另一个会话，不发起 open", async () => {
    useAgentSessionStore.setState({
      hostSendInFlight: { conversationRef: refA },
      runtimes: { [refA]: readyRuntime(), [refB]: readyRuntime() },
    });
    render(<ConversationSidebar />);
    const rowB = await screen.findByTitle("乙");

    fireEvent.click(rowB);

    expect(await screen.findByRole("alert")).toHaveTextContent(/另一个对话正在回答/);
    expect(useConversationStore.getState().activeRef).toBe(refA);
    expect(mocks.openAgentConversation).not.toHaveBeenCalled();
  });

  it("另一个会话处于 unknown 时也拒绝切到目标会话", async () => {
    useAgentSessionStore.setState({
      runtimes: {
        [refA]: readyRuntime({ status: "unknown", activeRunId: "run_unknown" }),
        [refB]: readyRuntime(),
      },
    });
    render(<ConversationSidebar />);
    const rowB = await screen.findByTitle("乙");

    fireEvent.click(rowB);

    expect(await screen.findByRole("alert")).toHaveTextContent(/另一个对话正在回答/);
    expect(useConversationStore.getState().activeRef).toBe(refA);
  });

  it("目标会话自身在 streaming/unknown 时仍允许切到它的消息投影", async () => {
    useAgentSessionStore.setState({
      runtimes: {
        [refA]: readyRuntime(),
        [refB]: readyRuntime({ status: "streaming", activeRunId: "run_b" }),
      },
    });
    render(<ConversationSidebar />);
    const rowB = await screen.findByTitle("乙");

    await act(async () => {
      fireEvent.click(rowB);
      await Promise.resolve();
    });

    await waitFor(() => expect(useConversationStore.getState().activeRef).toBe(refB));
    expect(mocks.openAgentConversation).not.toHaveBeenCalled();
  });
});

describe("ConversationSidebar · A9 删除顺序", () => {
  it("删除冲突时保留本地 runtime 与消息，并显示可行动错误", async () => {
    mocks.deleteConversation.mockRejectedValueOnce(
      new AppError("RESOURCE_CONFLICT", "该对话还有未完成任务"),
    );
    useAgentSessionStore.setState({
      runtimes: {
        [refA]: readyRuntime({
          messages: [
            { id: "m1", runId: "run_a", role: "assistant", text: "保留的消息", status: "complete" },
          ],
        }),
      },
    });
    render(<ConversationSidebar />);

    fireEvent.click(await screen.findByRole("button", { name: "删除 甲" }));
    const dialog = await screen.findByRole("dialog", { name: "删除对话" });
    fireEvent.click(within(dialog).getByRole("button", { name: "删除" }));

    expect(await screen.findByRole("alert")).toHaveTextContent(/未完成的任务/);
    const runtime = useAgentSessionStore.getState().runtimes[refA];
    expect(runtime).toBeDefined();
    expect(runtime.messages.map((item) => item.text)).toEqual(["保留的消息"]);
    expect(useConversationStore.getState().conversations.some((item) => item.conversationRef === refA)).toBe(
      true,
    );
  });

  it("删除成功后最后才丢弃本地 runtime", async () => {
    useAgentSessionStore.setState({
      runtimes: {
        [refA]: readyRuntime({
          messages: [
            { id: "m1", runId: "run_a", role: "assistant", text: "将被删除", status: "complete" },
          ],
        }),
      },
    });
    render(<ConversationSidebar />);

    fireEvent.click(await screen.findByRole("button", { name: "删除 甲" }));
    const dialog = await screen.findByRole("dialog", { name: "删除对话" });
    fireEvent.click(within(dialog).getByRole("button", { name: "删除" }));

    await waitFor(() => expect(mocks.deleteConversation).toHaveBeenCalledWith(refA));
    await waitFor(() => expect(useAgentSessionStore.getState().runtimes[refA]).toBeUndefined());
  });
});

describe("ConversationSidebar · A12 列表错误", () => {
  it("刷新失败显示原因和重试而不是空列表，重试成功后恢复并清错", async () => {
    useConversationStore.setState({ conversations: [], activeRef: null, active: null });
    mocks.listConversations
      .mockRejectedValueOnce(new Error("列表服务离线"))
      .mockResolvedValue([summary(refA, "甲"), summary(refB, "乙")]);
    render(<ConversationSidebar />);

    const alert = await screen.findByRole("alert");
    expect(alert).toHaveTextContent("列表服务离线");
    expect(screen.queryByText(/还没有对话/)).toBeNull();

    fireEvent.click(within(alert).getByRole("button", { name: "重试" }));
    await waitFor(() => expect(mocks.listConversations).toHaveBeenCalledTimes(2));
    expect(await screen.findByTitle("甲")).toBeInTheDocument();
    expect(screen.queryByRole("alert")).toBeNull();
  });
});
