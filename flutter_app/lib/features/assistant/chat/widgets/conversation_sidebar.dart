import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import '../assistant_models.dart';
import '../assistant_providers.dart';
import 'right_panel_slot.dart';

/// 左栏对话列表：新建、搜索、显示已归档、置顶/重命名/归档/删除与分组。
///
/// 选择逻辑与旧前端一致：目标会话有在途 run 时只切视图不重开；全 Host 忙时
/// 拒绝切换/新建并给出可读原因；切换成功后若目标未在当前 Host 实例上打开则
/// `open()`，失败展示可读错误。
class AssistantConversationSidebar extends ConsumerStatefulWidget {
  const AssistantConversationSidebar({super.key, required this.enabled});

  /// 平台支持 Agent Host 时为 true；非 Windows 显式禁用新建/切换。
  final bool enabled;

  @override
  ConsumerState<AssistantConversationSidebar> createState() =>
      _AssistantConversationSidebarState();
}

class _AssistantConversationSidebarState
    extends ConsumerState<AssistantConversationSidebar> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  bool _archivedExpanded = false;
  String? _actionError;
  bool _busy = false;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  String _searchQuery() {
    final String trimmed = _searchController.text.trim();
    return trimmed;
  }

  String _errorText(Object error, {bool deleting = false}) {
    if (error is TeaAppError) {
      if (deleting && error.code == 'RESOURCE_CONFLICT') {
        return agentDeleteConflictMessage;
      }
      return readableAssistantError(error);
    }
    return assistantErrorMessage(error);
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      unawaited(_runSearch());
    });
  }

  Future<void> _runSearch() async {
    _searchDebounce?.cancel();
    _searchDebounce = null;
    final String query = _searchQuery();
    await ref
        .read(assistantConversationsProvider.notifier)
        .refresh(
          includeArchived: ref.read(assistantConversationsProvider).listIncludeArchived,
          query: query.isEmpty ? null : query,
        );
  }

  Future<void> _toggleIncludeArchived(bool value) async {
    if (!widget.enabled) return;
    if (!value) {
      setState(() => _archivedExpanded = false);
    }
    try {
      await ref
          .read(assistantConversationsProvider.notifier)
          .refresh(
            includeArchived: value,
            query: _searchQuery().isEmpty ? null : _searchQuery(),
          );
    } catch (_) {
      // refresh 自己把失败写进列表错误状态；这里只同步过滤条件。
    }
  }

  Future<void> _createNew() async {
    if (!widget.enabled || _busy) return;
    final AssistantSessionState sessionState = ref.read(assistantSessionProvider);
    if (sessionState.hostRunBusy) {
      setState(() {
        _actionError = '另一个对话正在回答，请先停止或等待完成后再新建对话。';
      });
      return;
    }
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      final AssistantConversationsNotifier conversations = ref.read(
        assistantConversationsProvider.notifier,
      );
      final AssistantSessionNotifier session = ref.read(
        assistantSessionProvider.notifier,
      );
      final String conversationRef = await conversations.create('新对话');
      await conversations.select(conversationRef);
      await session.open(conversationRef, mode: AgentOpenMode.fresh);
    } catch (error) {
      if (!mounted) return;
      setState(() => _actionError = _errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _choose(String conversationRef) async {
    if (!widget.enabled || _busy) return;
    final AssistantConversationsNotifier conversations = ref.read(
      assistantConversationsProvider.notifier,
    );
    final AssistantSessionNotifier session = ref.read(
      assistantSessionProvider.notifier,
    );
    final AssistantSessionState sessionState = ref.read(
      assistantSessionProvider,
    );
    final ConversationRuntime target = sessionState.runtimeOf(conversationRef);
    final bool targetBusy =
        target.activeRunId != null ||
        target.status == AgentRuntimeStatus.streaming ||
        target.status == AgentRuntimeStatus.unknown;
    setState(() => _actionError = null);
    if (targetBusy) {
      // 有在途/未知 run 的会话只切换视图，不重新 open，避免打断或重放。
      try {
        await conversations.select(conversationRef);
      } catch (error) {
        if (mounted) setState(() => _actionError = _errorText(error));
      }
      return;
    }
    if (sessionState.hostRunBusy) {
      setState(() {
        _actionError = '另一个对话正在回答，请先停止或等待完成后再切换。';
      });
      return;
    }
    setState(() {
      _busy = true;
      _actionError = null;
    });
    try {
      await conversations.select(conversationRef);
      if (target.openedOn == null) {
        await session.open(conversationRef);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _actionError = _errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _togglePin(ConversationSummary item) async {
    if (!widget.enabled) return;
    setState(() => _actionError = null);
    try {
      await ref
          .read(assistantConversationsProvider.notifier)
          .setPinned(item.conversationRef, !item.pinned);
    } catch (error) {
      if (mounted) setState(() => _actionError = _errorText(error));
    }
  }

  Future<void> _toggleArchive(ConversationSummary item) async {
    if (!widget.enabled) return;
    final bool archiving = !item.isArchived;
    final String? activeRef = ref.read(assistantConversationsProvider).activeRef;
    setState(() => _actionError = null);
    try {
      await ref
          .read(assistantConversationsProvider.notifier)
          .setArchived(item.conversationRef, archiving);
      if (archiving && activeRef == item.conversationRef) {
        // 归档当前活动会话时同时关闭 Host 表项（旧前端语义）。
        await ref.read(assistantSessionProvider.notifier).close(
          item.conversationRef,
        );
      }
    } catch (error) {
      if (mounted) setState(() => _actionError = _errorText(error));
    }
  }

  Future<void> _openRename(ConversationSummary item) async {
    if (!widget.enabled) return;
    final String? title = await showTeaDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) =>
          _RenameConversationDialog(initialTitle: item.title),
    );
    if (!mounted) return;
    final String trimmed = title?.trim() ?? '';
    if (trimmed.isEmpty) return;
    setState(() => _actionError = null);
    try {
      await ref
          .read(assistantConversationsProvider.notifier)
          .rename(item.conversationRef, trimmed);
    } catch (error) {
      if (mounted) setState(() => _actionError = _errorText(error));
    }
  }

  Future<void> _confirmDelete(ConversationSummary item) async {
    if (!widget.enabled) return;
    final bool? confirmed = await showTeaDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => TeaDialog(
        title: '删除对话',
        description: '删除后无法恢复。该对话关联的计划与任务记录不会自动删除。',
        actions: <Widget>[
          TeaButton(
            key: const Key('assistant-delete-cancel'),
            label: '取消',
            variant: TeaButtonVariant.secondary,
            size: TeaButtonSize.small,
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          TeaButton(
            key: const Key('assistant-delete-confirm'),
            label: '删除',
            variant: TeaButtonVariant.danger,
            size: TeaButtonSize.small,
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final AssistantConversationsNotifier conversations = ref.read(
      assistantConversationsProvider.notifier,
    );
    final AssistantSessionNotifier session = ref.read(
      assistantSessionProvider.notifier,
    );
    final ConversationRuntime runtime = ref
        .read(assistantSessionProvider)
        .runtimeOf(item.conversationRef);
    setState(() => _actionError = null);
    try {
      if (runtime.activeRunId != null) {
        await session.stop(item.conversationRef);
      }
      await session.close(item.conversationRef);
      await conversations.remove(item.conversationRef);
      session.forget(item.conversationRef);
    } catch (error) {
      if (mounted) {
        setState(() => _actionError = _errorText(error, deleting: true));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final AssistantConversationsState state = ref.watch(
      assistantConversationsProvider,
    );
    final AssistantSessionState sessionState = ref.watch(
      assistantSessionProvider,
    );
    final List<ConversationGroup> groups = groupConversations(
      state.conversations,
      nowUnixMs: DateTime.now().millisecondsSinceEpoch,
      includeArchived: state.listIncludeArchived,
    );
    final bool hostBusy = sessionState.hostRunBusy;
    final bool createDisabled = !widget.enabled || _busy || hostBusy;
    final String? actionError = _actionError;
    return Container(
      key: const Key('assistant-sidebar'),
      width: assistantSidebarWidth,
      height: double.infinity,
      decoration: BoxDecoration(
        color: tea.surface,
        border: Border(right: BorderSide(color: tea.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: TeaButton(
              key: const Key('assistant-new-conversation'),
              label: '新建对话',
              icon: Icons.add,
              variant: TeaButtonVariant.primary,
              size: TeaButtonSize.small,
              expand: true,
              tooltip: !widget.enabled
                  ? agentHostUnsupportedTitle
                  : (createDisabled ? '当前无法新建对话' : '新建对话'),
              semanticLabel: '新建对话',
              onPressed: createDisabled ? null : () => unawaited(_createNew()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: SearchInput(
              key: const Key('assistant-conversation-search'),
              controller: _searchController,
              hintText: '搜索对话',
              semanticLabel: '搜索对话',
              enabled: widget.enabled,
              onChanged: _onSearchChanged,
              onSubmitted: (String value) => unawaited(_runSearch()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 12, 4),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 22,
                  height: 22,
                  child: Checkbox(
                    value: state.listIncludeArchived,
                    onChanged: widget.enabled
                        ? (bool? value) =>
                              unawaited(_toggleIncludeArchived(value ?? false))
                        : null,
                    activeColor: tea.status,
                    checkColor: tea.onAccent,
                    side: BorderSide(color: tea.borderStrong),
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    '显示已归档',
                    style: teaTextStyle(
                      context,
                      fontSize: 11.5,
                      color: tea.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (actionError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
              child: Container(
                key: const Key('assistant-sidebar-error'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: tea.statusSoft,
                  borderRadius: BorderRadius.circular(tea.radiusControl),
                  border: Border.all(color: tea.border),
                ),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    actionError,
                    style: teaTextStyle(
                      context,
                      fontSize: 11.5,
                      color: tea.danger,
                      height: 1.4,
                    ),
                  ),
                ),
              ),
            ),
          if (state.error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
              child: Container(
                key: const Key('assistant-sidebar-list-error'),
                padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
                decoration: BoxDecoration(
                  color: tea.statusSoft,
                  borderRadius: BorderRadius.circular(tea.radiusControl),
                  border: Border.all(color: tea.border),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '对话列表读取失败：${state.error}',
                        style: teaTextStyle(
                          context,
                          fontSize: 11.5,
                          color: tea.danger,
                          height: 1.4,
                        ),
                      ),
                    ),
                    TeaButton(
                      key: const Key('assistant-sidebar-list-retry'),
                      label: '重试',
                      variant: TeaButtonVariant.ghost,
                      size: TeaButtonSize.small,
                      onPressed: () => unawaited(_runSearch()),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: state.loading && state.conversations.isEmpty
                ? Center(
                    key: const Key('assistant-sidebar-loading'),
                    child: Text(
                      '正在加载…',
                      style: teaTextStyle(
                        context,
                        fontSize: 12,
                        color: tea.textSecondary,
                      ),
                    ),
                  )
                : groups.isEmpty
                ? Center(
                    key: const Key('assistant-sidebar-empty'),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        '还没有对话，点击「新建对话」开始。',
                        textAlign: TextAlign.center,
                        style: teaTextStyle(
                          context,
                          fontSize: 12,
                          color: tea.textSecondary,
                          height: 1.5,
                        ),
                      ),
                    ),
                  )
                : ListView(
                    key: const Key('assistant-conversation-list'),
                    padding: const EdgeInsets.fromLTRB(8, 2, 8, 12),
                    children: <Widget>[
                      for (final ConversationGroup group in groups)
                        ..._buildGroup(context, group, state, sessionState),
                    ],
                  ),
          ),
          if (state.hasMore)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: TeaButton(
                key: const Key('assistant-conversation-load-more'),
                label: state.loadingMore ? '正在加载…' : '加载更多',
                variant: TeaButtonVariant.ghost,
                size: TeaButtonSize.small,
                expand: true,
                onPressed: state.loadingMore || !widget.enabled
                    ? null
                    : () => unawaited(
                        ref
                            .read(assistantConversationsProvider.notifier)
                            .loadMore(),
                      ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _buildGroup(
    BuildContext context,
    ConversationGroup group,
    AssistantConversationsState state,
    AssistantSessionState sessionState,
  ) {
    final TeaThemeExtension tea = context.tea;
    final bool isArchivedGroup = group.key == 'archived';
    final bool expanded = !isArchivedGroup || _archivedExpanded;
    final List<Widget> widgets = <Widget>[];
    if (isArchivedGroup) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
          child: Semantics(
            button: true,
            expanded: expanded,
            label: '已归档 (${group.items.length})',
            child: TeaPressable(
              key: const Key('assistant-group-archived-toggle'),
              onActivate: () =>
                  setState(() => _archivedExpanded = !_archivedExpanded),
              builder: (BuildContext context, TeaPressableState pressState) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: pressState.hovered ? tea.surfaceHover : null,
                    borderRadius: BorderRadius.circular(tea.radiusControl),
                    boxShadow: pressState.focused ? teaFocusRing(tea) : null,
                  ),
                  child: Row(
                    children: <Widget>[
                      Text(
                        '已归档 (${group.items.length})',
                        style: teaTextStyle(
                          context,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: tea.textTertiary,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        expanded
                            ? Icons.expand_more
                            : Icons.chevron_right,
                        size: 14,
                        color: tea.textTertiary,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
      if (!expanded) return widgets;
    } else {
      widgets.add(
        Padding(
          key: Key('assistant-group-${group.key}'),
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 3),
          child: Text(
            group.label,
            style: teaTextStyle(
              context,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: tea.textTertiary,
              letterSpacing: 0.4,
            ),
          ),
        ),
      );
    }
    for (final ConversationSummary item in group.items) {
      final ConversationRuntime runtime = sessionState.runtimeOf(
        item.conversationRef,
      );
      final bool streaming =
          runtime.status == AgentRuntimeStatus.streaming ||
          runtime.status == AgentRuntimeStatus.unknown;
      widgets.add(
        _ConversationRow(
          key: Key('assistant-conversation-${item.conversationRef}'),
          item: item,
          selected: state.activeRef == item.conversationRef,
          streaming: streaming,
          enabled: widget.enabled,
          onTap: () => unawaited(_choose(item.conversationRef)),
          onRename: () => unawaited(_openRename(item)),
          onTogglePin: () => unawaited(_togglePin(item)),
          onToggleArchive: () => unawaited(_toggleArchive(item)),
          onDelete: () => unawaited(_confirmDelete(item)),
        ),
      );
    }
    return widgets;
  }
}

class _ConversationRow extends StatelessWidget {
  const _ConversationRow({
    super.key,
    required this.item,
    required this.selected,
    required this.streaming,
    required this.enabled,
    required this.onTap,
    required this.onRename,
    required this.onTogglePin,
    required this.onToggleArchive,
    required this.onDelete,
  });

  final ConversationSummary item;
  final bool selected;
  final bool streaming;
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onTogglePin;
  final VoidCallback onToggleArchive;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final String title = item.title;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: TeaPressable(
        enabled: enabled,
        onActivate: enabled ? onTap : null,
        builder: (BuildContext context, TeaPressableState pressState) {
          return Container(
            decoration: BoxDecoration(
              color: selected
                  ? tea.surfaceRaised
                  : (pressState.hovered ? tea.surfaceHover : null),
              borderRadius: BorderRadius.circular(tea.radiusControl),
              border: selected ? Border.all(color: tea.border) : null,
              boxShadow: pressState.focused ? teaFocusRing(tea) : null,
            ),
            padding: const EdgeInsets.fromLTRB(8, 6, 4, 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                if (item.pinned)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Semantics(
                      label: '已置顶',
                      child: Icon(
                        Icons.push_pin,
                        size: 11,
                        color: tea.status,
                      ),
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        title,
                        key: Key('assistant-conversation-title-${item.conversationRef}'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: teaTextStyle(
                          context,
                          fontSize: 12.5,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: enabled ? tea.text : tea.textTertiary,
                        ),
                      ),
                      if (streaming || item.isArchived)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Row(
                            children: <Widget>[
                              if (streaming)
                                Text(
                                  '回答中',
                                  style: teaTextStyle(
                                    context,
                                    fontSize: 10.5,
                                    color: tea.status,
                                  ),
                                ),
                              if (streaming && item.isArchived)
                                Text(
                                  ' · ',
                                  style: teaTextStyle(
                                    context,
                                    fontSize: 10.5,
                                    color: tea.textTertiary,
                                  ),
                                ),
                              if (item.isArchived)
                                Text(
                                  '已归档',
                                  style: teaTextStyle(
                                    context,
                                    fontSize: 10.5,
                                    color: tea.textTertiary,
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                _SidebarIconButton(
                  tooltip: item.pinned ? '取消置顶 $title' : '置顶 $title',
                  icon: item.pinned
                      ? Icons.push_pin_outlined
                      : Icons.push_pin,
                  color: item.pinned ? tea.status : tea.textTertiary,
                  onPressed: enabled ? onTogglePin : null,
                ),
                _SidebarIconButton(
                  tooltip: '重命名 $title',
                  icon: Icons.drive_file_rename_outline,
                  color: tea.textTertiary,
                  onPressed: enabled ? onRename : null,
                ),
                _SidebarIconButton(
                  tooltip: item.isArchived ? '恢复 $title' : '归档 $title',
                  icon: item.isArchived
                      ? Icons.unarchive_outlined
                      : Icons.archive_outlined,
                  color: tea.textTertiary,
                  onPressed: enabled ? onToggleArchive : null,
                ),
                _SidebarIconButton(
                  tooltip: '删除 $title',
                  icon: Icons.delete_outline,
                  color: enabled ? tea.danger : tea.textTertiary,
                  onPressed: enabled ? onDelete : null,
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SidebarIconButton extends StatelessWidget {
  const _SidebarIconButton({
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 13, color: color),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 24, height: 24),
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        hoverColor: context.tea.surfaceHover,
      ),
    );
  }
}

class _RenameConversationDialog extends StatefulWidget {
  const _RenameConversationDialog({required this.initialTitle});

  final String initialTitle;

  @override
  State<_RenameConversationDialog> createState() =>
      _RenameConversationDialogState();
}

class _RenameConversationDialogState extends State<_RenameConversationDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialTitle);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final String title = _controller.text.trim();
    if (title.isEmpty) {
      setState(() => _error = '标题不能为空。');
      return;
    }
    Navigator.of(context).pop(title);
  }

  @override
  Widget build(BuildContext context) {
    return TeaDialog(
      title: '重命名对话',
      actions: <Widget>[
        TeaButton(
          key: const Key('assistant-rename-cancel'),
          label: '取消',
          variant: TeaButtonVariant.secondary,
          size: TeaButtonSize.small,
          onPressed: () => Navigator.of(context).pop(),
        ),
        TeaButton(
          key: const Key('assistant-rename-save'),
          label: '保存',
          variant: TeaButtonVariant.primary,
          size: TeaButtonSize.small,
          onPressed: _save,
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: TeaInput(
          controller: _controller,
          label: '对话标题',
          semanticLabel: '对话标题',
          maxLength: 80,
          autofocus: true,
          errorText: _error,
          onSubmitted: (String value) => _save(),
        ),
      ),
    );
  }
}
