import 'dart:async';

import 'package:flutter/services.dart'
    show KeyDownEvent, LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/state/state.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'handoff_gateway.dart';
import 'handoff_models.dart';
import 'selection_result_controller.dart';

/// 素材库「本次结果视图」（A3-08）。
///
/// 这是只读快照浏览：按 [selectionRef] 一页页读后端固定下来的 id 集合，不是
/// 新的筛选，也不创建分库。因此：
/// - 不改筛选、不改素材库的选中集合（退出后浏览上下文原样保留）；
/// - 原位说明有多少项已不可用，绝不静默缩短；
/// - 数量口径来自后端 `snapshot/available/missing`；
/// - 批量操作仍回素材库正常选择里做。
class SelectionResultView extends ConsumerStatefulWidget {
  const SelectionResultView({
    super.key,
    required this.selectionRef,
    required this.title,
    required this.query,
    required this.onExit,
    this.onPreview,
    this.fromOtherConversation = false,
    this.pageSize = 200,
  });

  /// 后端签发的不可变快照引用。
  final String selectionRef;

  /// 结果视图标题（如「交接的 12 项」）。
  final String title;

  /// 打开时的来源描述；后端分页返回 `query` 后以返回值为准。
  final String query;

  final VoidCallback onExit;

  /// 只读条目预览回调（双击或键盘 Enter/Space）；为空时不触发预览。
  final ValueChanged<SelectionAsset>? onPreview;

  /// 这份结果来自另一个助手会话的交接，不是当前会话的素材集合。
  final bool fromOtherConversation;

  /// 每页条数（默认 200；测试可缩小以验证分页与恢复）。
  final int pageSize;

  @override
  ConsumerState<SelectionResultView> createState() =>
      _SelectionResultViewState();
}

class _SelectionResultViewState extends ConsumerState<SelectionResultView> {
  final ScrollController _scrollController = ScrollController();

  // dispose 时不能再经 ref 取 provider（Riverpod 3.5 禁止已卸载组件用 ref），
  // 因此在 initState 保存 notifier 引用，卸载时仍能把浏览位置写回单槽状态。
  late final SelectionResultNotifier _progressNotifier;

  SelectionProgress? _savedProgress;
  SelectionPage? _page;
  List<SelectionAsset> _items = const <SelectionAsset>[];
  bool _loading = true;
  bool _restoring = false;
  TeaAppError? _error;
  int _revision = 0;
  int _loadedPages = 0;
  double _scrollTop = 0;

  @override
  void initState() {
    super.initState();
    _progressNotifier = ref.read(selectionResultProvider.notifier);
    _savedProgress = ref
        .read(selectionResultProvider)
        .progressBySelection[widget.selectionRef];
    _scrollTop = _savedProgress?.scrollTop ?? 0;
    _scrollController.addListener(_onScroll);
    Future<void>.microtask(() {
      if (!mounted) return;
      unawaited(_reload());
    });
  }

  @override
  void didUpdateWidget(covariant SelectionResultView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectionRef != widget.selectionRef) {
      _scheduleProgressPersist(oldWidget.selectionRef);
      _savedProgress = ref
          .read(selectionResultProvider)
          .progressBySelection[widget.selectionRef];
      _scrollTop = _savedProgress?.scrollTop ?? 0;
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
      unawaited(_reload());
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    // Riverpod 禁止在组件生命周期（含 dispose）内同步改 provider，因此把写回
    // 延后到微任务；微任务捕获当下浏览位置，卸载后仍能保存。
    _scheduleProgressPersist(widget.selectionRef);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_restoring || !_scrollController.hasClients) return;
    _scrollTop = _scrollController.offset;
    _scheduleProgressPersist(widget.selectionRef);
  }

  void _scheduleProgressPersist(String selectionRef) {
    final int pages = _loadedPages < 1 ? 1 : _loadedPages;
    final double scrollTop = _scrollTop;
    Future<void>.microtask(() {
      _progressNotifier.rememberProgress(
        selectionRef,
        SelectionProgress(loadedPages: pages, scrollTop: scrollTop),
      );
    });
  }

  Future<void> _reload() async {
    _revision += 1;
    final int at = _revision;
    _restoring = true;
    _loading = true;
    _error = null;
    _page = null;
    _items = const <SelectionAsset>[];
    _loadedPages = 0;
    if (mounted) {
      setState(() {});
    }
    final SelectionProgress? saved = _savedProgress;
    final int targetPages = saved == null || saved.loadedPages < 1
        ? 1
        : saved.loadedPages;
    int offset = 0;
    for (int index = 0; index < targetPages; index += 1) {
      final SelectionPage? next = await _load(
        offset,
        replace: index == 0,
        at: at,
      );
      if (next == null) {
        if (at == _revision) _restoring = false;
        return;
      }
      final int? nextOffset = next.nextOffset;
      if (nextOffset == null) break;
      offset = nextOffset;
    }
    if (!mounted || at != _revision) return;
    _restoring = false;
    _scheduleProgressPersist(widget.selectionRef);
    _scheduleScrollRestore();
  }

  Future<void> _loadMore() async {
    final SelectionPage? current = _page;
    final int? nextOffset = current?.nextOffset;
    if (_loading || nextOffset == null) return;
    final SelectionPage? next = await _load(
      nextOffset,
      replace: false,
      at: _revision,
    );
    if (next != null && mounted) {
      _scheduleProgressPersist(widget.selectionRef);
    }
  }

  Future<SelectionPage?> _load(
    int offset, {
    required bool replace,
    required int at,
  }) async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final SelectionPage next = await ref
          .read(handoffGatewayProvider)
          .pageSelection(
            selectionRef: widget.selectionRef,
            offset: offset,
            limit: widget.pageSize,
          );
      if (!mounted || at != _revision) return null;
      setState(() {
        _page = next;
        _items = replace
            ? next.items
            : <SelectionAsset>[..._items, ...next.items];
        _loadedPages = replace ? 1 : _loadedPages + 1;
        _loading = false;
      });
      return next;
    } catch (error, stackTrace) {
      if (!mounted || at != _revision) return null;
      final TeaAppError appError = error is TeaAppError
          ? error
          : TeaAppError.from(
              error,
              requestId: RequestId.next('selection-page'),
              durationMs: 0,
              stackTrace: stackTrace,
            );
      setState(() {
        _loading = false;
        _error = appError;
      });
      return null;
    }
  }

  void _scheduleScrollRestore() {
    if (_scrollTop <= 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final double max = _scrollController.position.maxScrollExtent;
      final double target = _scrollTop.clamp(0.0, max);
      _scrollController.jumpTo(target);
      _scrollTop = _scrollController.offset;
    });
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final SelectionPage? page = _page;
    final String sourceQuery = page?.query ?? widget.query;
    final int missing = page?.missing ?? 0;
    final bool truncated = page?.truncated ?? false;
    final TeaAppError? error = _error;
    final int? nextOffset = page?.nextOffset;

    return Container(
      key: const ValueKey<String>('selection-result-view'),
      color: tea.bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: tea.border, width: 1)),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '${widget.title} · 来自$sourceQuery的固定快照',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: teaTextStyle(
                      context,
                      fontSize: 12,
                      color: tea.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                TeaButton(
                  key: const ValueKey<String>('selection-result-exit'),
                  label: '退出结果视图',
                  size: TeaButtonSize.small,
                  onPressed: widget.onExit,
                ),
              ],
            ),
          ),
          Container(
            key: const ValueKey<String>('selection-result-counters'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: tea.border, width: 1)),
            ),
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                if (page != null) ...<Widget>[
                  Text(
                    '共 ${page.snapshot} 项',
                    style: teaTextStyle(
                      context,
                      fontSize: 11,
                      color: tea.textTertiary,
                    ),
                  ),
                  Text(
                    '可用 ${page.available} 项',
                    style: teaTextStyle(
                      context,
                      fontSize: 11,
                      color: tea.textTertiary,
                    ),
                  ),
                  if (missing > 0)
                    Text(
                      '$missing 项已不可用（被删除或已移出总库），不会显示',
                      key: const ValueKey<String>('selection-result-missing'),
                      style: teaTextStyle(
                        context,
                        fontSize: 11,
                        color: tea.status,
                      ),
                    ),
                  if (truncated)
                    Text(
                      '交接时即已截断：只包含当时加载到的项',
                      key: const ValueKey<String>(
                        'selection-result-truncated',
                      ),
                      style: teaTextStyle(
                        context,
                        fontSize: 11,
                        color: tea.status,
                      ),
                    ),
                ],
                Text(
                  '这里只读；批量操作请回素材库正常选择',
                  style: teaTextStyle(
                    context,
                    fontSize: 11,
                    color: tea.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          if (widget.fromOtherConversation)
            const Padding(
              padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: TeaBanner(
                key: ValueKey<String>('selection-result-cross-session'),
                tone: TeaBannerTone.status,
                icon: Icons.info_outline,
                message: '这份结果来自另一个助手会话的交接，不是当前会话的素材集合。',
              ),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: TeaBanner(
                key: const ValueKey<String>('selection-result-error'),
                tone: TeaBannerTone.danger,
                message:
                    '结果读取失败：${selectionResultErrorText(error)}',
                actionLabel: '重试',
                onAction: () => unawaited(_reload()),
              ),
            ),
          Expanded(
            child: _items.isEmpty
                ? _buildEmptyState(context, tea, error: error)
                : CustomScrollView(
                    controller: _scrollController,
                    slivers: <Widget>[
                      SliverPadding(
                        padding: const EdgeInsets.all(8),
                        sliver: SliverGrid(
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 240,
                                mainAxisExtent: 118,
                                crossAxisSpacing: 8,
                                mainAxisSpacing: 8,
                              ),
                          delegate: SliverChildBuilderDelegate(
                            (BuildContext context, int index) {
                              final SelectionAsset asset = _items[index];
                              return _SelectionResultTile(
                                key: ValueKey<String>(
                                  'selection-result-tile-${asset.id}',
                                ),
                                asset: asset,
                                onPreview: widget.onPreview,
                              );
                            },
                            childCount: _items.length,
                          ),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Center(
                            child: nextOffset != null
                                ? TeaButton(
                                    key: const ValueKey<String>(
                                      'selection-result-load-more',
                                    ),
                                    label: _loading ? '加载中…' : '加载更多',
                                    size: TeaButtonSize.small,
                                    onPressed: _loading
                                        ? null
                                        : () => unawaited(_loadMore()),
                                  )
                                : Text(
                                    '已显示全部 ${_items.length} 项',
                                    key: const ValueKey<String>(
                                      'selection-result-all-shown',
                                    ),
                                    style: teaTextStyle(
                                      context,
                                      fontSize: 11,
                                      color: tea.textTertiary,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(
    BuildContext context,
    TeaThemeExtension tea, {
    required TeaAppError? error,
  }) {
    final String message;
    final Key? key;
    if (_loading) {
      message = '加载中…';
      key = const ValueKey<String>('selection-result-loading');
    } else if (error != null) {
      // 读取失败不等于「快照里什么都没有」：不能拿空态冒充结论。
      message = '这份快照暂时读不出来，请重试。';
      key = const ValueKey<String>('selection-result-unavailable');
    } else {
      message = '这份快照里的素材都已不可用。';
      key = const ValueKey<String>('selection-result-empty');
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          message,
          key: key,
          textAlign: TextAlign.center,
          style: teaTextStyle(
            context,
            fontSize: 13,
            color: tea.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// 只读条目：单击不改共享选择，双击或键盘 Enter/Space 触发预览。
class _SelectionResultTile extends StatefulWidget {
  const _SelectionResultTile({
    super.key,
    required this.asset,
    required this.onPreview,
  });

  final SelectionAsset asset;
  final ValueChanged<SelectionAsset>? onPreview;

  @override
  State<_SelectionResultTile> createState() => _SelectionResultTileState();
}

class _SelectionResultTileState extends State<_SelectionResultTile> {
  final FocusNode _focusNode = FocusNode();
  bool _focused = false;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (!mounted) return;
    final bool focused = _focusNode.hasFocus;
    if (focused != _focused) {
      setState(() {
        _focused = focused;
      });
    }
  }

  void _preview() {
    widget.onPreview?.call(widget.asset);
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final SelectionAsset asset = widget.asset;
    final bool previewable = widget.onPreview != null;
    return Focus(
      focusNode: _focusNode,
      onKeyEvent: (FocusNode node, KeyEvent event) {
        if (!previewable || event is! KeyDownEvent) {
          return KeyEventResult.ignored;
        }
        final LogicalKeyboardKey key = event.logicalKey;
        if (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter ||
            key == LogicalKeyboardKey.space) {
          _preview();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: MouseRegion(
        cursor: previewable ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) {
          if (!_hovered) {
            setState(() {
              _hovered = true;
            });
          }
        },
        onExit: (_) {
          if (_hovered) {
            setState(() {
              _hovered = false;
            });
          }
        },
        child: GestureDetector(
          key: ValueKey<String>('selection-result-item-${asset.id}'),
          behavior: HitTestBehavior.opaque,
          onDoubleTap: previewable ? _preview : null,
          child: Semantics(
            container: true,
            label: previewable
                ? '${asset.fileName}，双击预览'
                : asset.fileName,
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _hovered || _focused ? tea.surfaceHover : tea.surface,
                borderRadius: BorderRadius.circular(tea.radiusCard),
                border: Border.all(color: tea.border, width: 1),
                boxShadow: _focused
                    ? teaFocusRing(tea, spread: 1.5)
                    : null,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    asset.isVideo
                        ? Icons.videocam_outlined
                        : Icons.image_outlined,
                    size: 20,
                    color: tea.textTertiary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          asset.fileName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: teaTextStyle(
                            context,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: tea.text,
                            height: 1.3,
                          ),
                        ),
                        if (asset.metaLabel.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              asset.metaLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: teaTextStyle(
                                context,
                                fontSize: 11,
                                color: tea.textTertiary,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
