import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';

import '../assistant_models.dart';
import '../markdown/streaming_markdown.dart';

/// 对话消息列表：用户气泡、助手流式 Markdown、消息状态小字与自动滚到底部。
class AssistantChatMessageList extends StatefulWidget {
  const AssistantChatMessageList({
    super.key,
    required this.messages,
    required this.runtimeStatus,
  });

  final List<AgentMessage> messages;
  final AgentRuntimeStatus runtimeStatus;

  @override
  State<AssistantChatMessageList> createState() =>
      _AssistantChatMessageListState();
}

class _AssistantChatMessageListState extends State<AssistantChatMessageList> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollToBottom();
  }

  @override
  void didUpdateWidget(covariant AssistantChatMessageList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.messages != widget.messages ||
        oldWidget.runtimeStatus != widget.runtimeStatus) {
      _scrollToBottom();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final ScrollPosition position = _scrollController.position;
      if (position.maxScrollExtent > 0) {
        _scrollController.jumpTo(position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    if (widget.messages.isEmpty) {
      return Center(
        key: const Key('assistant-chat-empty'),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: tea.statusSoft,
                  borderRadius: BorderRadius.circular(tea.radiusCard),
                  border: Border.all(color: tea.border),
                ),
                child: Icon(
                  Icons.auto_awesome_outlined,
                  size: 20,
                  color: tea.status,
                ),
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Text(
                  agentEmptyStateText,
                  textAlign: TextAlign.center,
                  style: teaTextStyle(
                    context,
                    fontSize: 12.5,
                    color: tea.textSecondary,
                    height: 1.55,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return ListView.builder(
      key: const Key('assistant-message-list'),
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      itemCount: widget.messages.length,
      itemBuilder: (BuildContext context, int index) {
        return _AssistantMessageRow(message: widget.messages[index]);
      },
    );
  }
}

class _AssistantMessageRow extends StatelessWidget {
  const _AssistantMessageRow({required this.message});

  final AgentMessage message;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    if (message.isUser) {
      return Padding(
        key: Key('assistant-message-${message.id}'),
        padding: const EdgeInsets.only(bottom: 12),
        child: Align(
          alignment: Alignment.centerRight,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Semantics(
              label: '你的消息',
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: tea.surfaceRaised,
                  borderRadius: BorderRadius.circular(tea.radiusControl),
                  border: Border.all(color: tea.border),
                ),
                child: Text(
                  message.text,
                  style: teaTextStyle(
                    context,
                    fontSize: 13,
                    color: tea.text,
                    height: 1.5,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    final String? statusLabel = switch (message.status) {
      AgentMessageStatus.streaming => '正在回答…',
      AgentMessageStatus.aborted => '已停止回答',
      AgentMessageStatus.failed => '本轮未能完成',
      AgentMessageStatus.complete => null,
    };
    final bool hasText = message.text.isNotEmpty;
    return Padding(
      key: Key('assistant-message-${message.id}'),
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: tea.statusSoft,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.auto_awesome, size: 12, color: tea.status),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              label: '助手消息',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (hasText)
                    StreamingMarkdown(text: message.text)
                  else
                    const SizedBox.shrink(),
                  if (statusLabel != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        statusLabel,
                        key: Key('assistant-message-status-${message.id}'),
                        style: teaTextStyle(
                          context,
                          fontSize: 11.5,
                          color: message.status == AgentMessageStatus.failed
                              ? tea.danger
                              : tea.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
