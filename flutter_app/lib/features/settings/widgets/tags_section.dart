import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tea_theme.dart';
import '../../../core/widgets/tea_button.dart';
import '../../../core/widgets/tea_input.dart';
import '../settings_gateway.dart';
import '../settings_models.dart';
import '../settings_widgets.dart';
import 'facet_manage_panel.dart';

/// 标签治理：分类「给 AI 的分类说明」可见可编辑、词表统计、疑似重复标签扫描
/// 与「保留别名」合并。只使用契约内命令（list_all_tag_facets /
/// list_tag_governance / scan_duplicate_tags / update_tag_facet /
/// merge_tags_preserve_alias），不臆造清理或删除命令。
class TagsSection extends StatefulWidget {
  const TagsSection({
    super.key,
    required this.gateway,
    required this.writesLocked,
    required this.dataEpoch,
    required this.onRefreshMaintenance,
  });

  final SettingsGateway gateway;
  final bool writesLocked;
  final int dataEpoch;
  final Future<void> Function() onRefreshMaintenance;

  @override
  State<TagsSection> createState() => _TagsSectionState();
}

class _TagsSectionState extends State<TagsSection> {
  List<TagFacet> _facets = const <TagFacet>[];
  List<TagGovernanceRow> _governance = const <TagGovernanceRow>[];
  List<DuplicateGroup>? _duplicates;
  bool _loading = true;
  bool _scanning = false;
  Object? _loadError;
  Object? _actionError;
  String _actionTitle = '操作未完成';
  String? _notice;
  String? _editingKey;
  final TextEditingController _descriptionController = TextEditingController();
  bool _savingDescription = false;
  final Map<int, int> _duplicateDst = <int, int>{};
  ({int group, int src, int dst})? _pendingMerge;
  bool _merging = false;

  @override
  void initState() {
    super.initState();
    unawaited(_reload(showLoading: true));
  }

  @override
  void didUpdateWidget(covariant TagsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dataEpoch != widget.dataEpoch) {
      _cancelEditing();
      unawaited(_reload());
      if (_duplicates != null) unawaited(_scanDuplicates(silent: true));
    }
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    super.dispose();
  }

  void _cancelEditing() {
    _editingKey = null;
  }

  /// 内部兼容分类（color/custom）与画面摘要不在分类说明列表中展示。
  List<TagFacet> get _descriptionFacets => <TagFacet>[
    for (final TagFacet facet in _facets)
      if (!facet.isInternalFacet &&
          !facet.isSummaryFacet &&
          !facet.isManagedByBackendInternally)
        facet,
  ];

  void _fail(String title, Object error) {
    if (!mounted) return;
    setState(() {
      _actionError = error;
      _actionTitle = title;
      _notice = null;
    });
    if (isMaintenanceActiveError(error)) {
      unawaited(widget.onRefreshMaintenance());
    }
  }

  Future<void> _reload({bool showLoading = false}) async {
    if (showLoading && mounted) setState(() => _loading = true);
    try {
      final List<TagFacet> facets = await widget.gateway.listAllTagFacets();
      final List<TagGovernanceRow> governance = await widget.gateway
          .listTagGovernance();
      if (!mounted) return;
      setState(() {
        _facets = facets;
        _governance = governance;
        _loading = false;
        _loadError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = error;
      });
    }
  }

  void _startEditing(TagFacet facet) {
    if (widget.writesLocked || _savingDescription) return;
    setState(() {
      _descriptionController.text = facet.description;
      _editingKey = facet.key;
      _actionError = null;
      _notice = null;
    });
  }

  Future<void> _saveDescription(TagFacet facet) async {
    if (widget.writesLocked || _savingDescription) return;
    final String next = _descriptionController.text;
    if (next == facet.description) {
      setState(() {
        _cancelEditing();
        _notice = '分类说明未变化，未写入。';
      });
      return;
    }
    setState(() {
      _savingDescription = true;
      _actionError = null;
      _notice = null;
    });
    try {
      await widget.gateway.updateTagFacetDescription(facet, next);
      if (!mounted) return;
      setState(() {
        _savingDescription = false;
        _cancelEditing();
        _notice = '已保存「${facet.displayName}」给 AI 的分类说明。';
      });
      await _reload();
    } catch (error) {
      if (!mounted) return;
      setState(() => _savingDescription = false);
      _fail('保存分类说明失败', error);
    }
  }

  Future<void> _scanDuplicates({bool silent = false}) async {
    if (_scanning) return;
    setState(() {
      _scanning = true;
      if (!silent) {
        _actionError = null;
        _notice = null;
      }
    });
    try {
      final List<DuplicateGroup> groups = await widget.gateway
          .scanDuplicateTags();
      if (!mounted) return;
      setState(() {
        _scanning = false;
        _duplicates = groups;
        _duplicateDst.clear();
        _pendingMerge = null;
        for (var index = 0; index < groups.length; index++) {
          final List<DuplicateMember> members = groups[index].members;
          if (members.isNotEmpty) {
            _duplicateDst[index] = members.first.tagId;
          }
        }
        if (!silent) {
          _notice = groups.isEmpty
              ? '未发现疑似重复标签。'
              : '发现 ${groups.length} 组疑似重复标签（不会自动合并）。';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _scanning = false);
      _fail('扫描疑似重复失败', error);
    }
  }

  DuplicateMember? _dstMember(int groupIndex, DuplicateGroup group) {
    final int? dstId = _duplicateDst[groupIndex];
    for (final DuplicateMember member in group.members) {
      if (member.tagId == dstId) return member;
    }
    return group.members.isEmpty ? null : group.members.first;
  }

  DuplicateMember? _srcMember(int groupIndex, DuplicateGroup group) {
    final DuplicateMember? dst = _dstMember(groupIndex, group);
    if (dst == null) return null;
    for (final DuplicateMember member in group.members) {
      if (member.tagId != dst.tagId) return member;
    }
    return null;
  }

  Future<void> _mergeGroup(int groupIndex, DuplicateGroup group) async {
    if (widget.writesLocked || _merging) return;
    final DuplicateMember? dst = _dstMember(groupIndex, group);
    final DuplicateMember? src = _srcMember(groupIndex, group);
    if (dst == null || src == null) return;
    final ({int group, int src, int dst}) pair = (
      group: groupIndex,
      src: src.tagId,
      dst: dst.tagId,
    );
    final ({int group, int src, int dst})? pending = _pendingMerge;
    if (pending == null ||
        pending.group != pair.group ||
        pending.src != pair.src ||
        pending.dst != pair.dst) {
      setState(() {
        _pendingMerge = pair;
        _actionError = null;
        _notice = '再次点击确认：将「${src.name}」并入「${dst.name}」，并保留别名。';
      });
      return;
    }
    setState(() {
      _merging = true;
      _actionError = null;
      _notice = null;
    });
    try {
      await widget.gateway.mergeTagsPreserveAlias(
        srcId: src.tagId,
        dstId: dst.tagId,
      );
      if (!mounted) return;
      setState(() {
        _merging = false;
        _pendingMerge = null;
        _notice = '已将「${src.name}」并入「${dst.name}」，并保留「${src.name}」为别名。';
      });
      await _reload();
      if (_duplicates != null) {
        await _scanDuplicates(silent: true);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _merging = false;
        _pendingMerge = null;
      });
      _fail('合并标签失败', error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return SettingsSection(
      key: const ValueKey<String>('settings-tags-section'),
      title: '标签治理',
      description:
          '每个分类的「给 AI 的分类说明」是该分类唯一的业务语义输入，可见、可编辑；'
          '词表统计与疑似重复合并只走契约内命令，不会静默改写标签。',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SettingsNoticeBanner(
                key: const ValueKey<String>('tags-notice'),
                message: _notice!,
              ),
            ),
          if (_actionError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SettingsErrorBanner(
                key: const ValueKey<String>('tags-action-error'),
                error: _actionError!,
                title: _actionTitle,
              ),
            ),
          if (_loadError != null)
            SettingsCard(
              child: SettingsErrorBanner(
                key: const ValueKey<String>('tags-load-error'),
                error: _loadError!,
                title: '读取标签治理数据失败',
                onRetry: _reload,
              ),
            )
          else if (_loading)
            const SettingsCard(
              key: ValueKey<String>('tags-loading'),
              child: SettingsHint('正在读取分类与词表统计…'),
            )
          else ...<Widget>[
            SettingsCard(
              key: const ValueKey<String>('tag-facets-card'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    '分类与「给 AI 的分类说明」',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tea.text,
                      height: 1.3,
                    ),
                  ),
                  if (widget.writesLocked)
                    const SettingsHint(
                      '总仓维护中：分类说明编辑与合并等写操作已暂停；查看仍可用。',
                      tone: SettingsHintTone.status,
                    ),
                  if (_descriptionFacets.isEmpty)
                    const SettingsHint('尚未读取到标签分类。')
                  else
                    for (final TagFacet facet in _descriptionFacets)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: _buildFacet(context, tea, facet),
                      ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            FacetManagePanel(
              key: const ValueKey<String>('facet-manage-panel'),
              gateway: widget.gateway,
              facets: _facets,
              writesLocked: widget.writesLocked,
              onReload: _reload,
              onRefreshMaintenance: widget.onRefreshMaintenance,
            ),
            const SizedBox(height: 12),
            _buildGovernance(context, tea),
            const SizedBox(height: 12),
            _buildDuplicates(context, tea),
          ],
        ],
      ),
    );
  }

  Widget _buildFacet(
    BuildContext context,
    TeaThemeExtension tea,
    TagFacet facet,
  ) {
    final bool editing = _editingKey == facet.key;
    return Container(
      key: ValueKey<String>('tag-facet-${facet.key}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tea.surface,
        borderRadius: BorderRadius.circular(tea.radiusControl),
        border: Border.all(color: tea.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                facet.displayName,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: tea.text,
                  height: 1.3,
                ),
              ),
              _FacetTag(label: facet.key),
              _FacetTag(label: facet.isSystem ? '系统分类' : '自定义分类'),
              _FacetTag(label: facet.isActive ? '启用' : '已停用'),
              _FacetTag(label: facet.selectionMode == 'multiple' ? '多选' : '单选'),
              if (facet.maxItems != null)
                _FacetTag(label: '最多 ${facet.maxItems} 项'),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '给 AI 的分类说明',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: tea.textTertiary,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 4),
          if (editing) ...<Widget>[
            TeaInput(
              key: ValueKey<String>('tag-description-input-${facet.key}'),
              controller: _descriptionController,
              enabled: !widget.writesLocked && !_savingDescription,
              maxLines: 3,
              minLines: 2,
              label: '给 AI 的分类说明',
              helperText: '作为该分类唯一的业务语义输入；只修改说明，不改写标签或协议结构。',
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                TeaButton(
                  key: ValueKey<String>('tag-description-save-${facet.key}'),
                  label: _savingDescription ? '保存中…' : '保存说明',
                  size: TeaButtonSize.small,
                  variant: TeaButtonVariant.primary,
                  onPressed: _savingDescription || widget.writesLocked
                      ? null
                      : () => _saveDescription(facet),
                ),
                TeaButton(
                  key: ValueKey<String>('tag-description-cancel-${facet.key}'),
                  label: '取消',
                  size: TeaButtonSize.small,
                  onPressed: _savingDescription
                      ? null
                      : () => setState(_cancelEditing),
                ),
              ],
            ),
          ] else ...<Widget>[
            Text(
              facet.description.isEmpty ? '（未填写说明）' : facet.description,
              key: ValueKey<String>('tag-description-${facet.key}'),
              style: TextStyle(
                fontSize: 12,
                color: facet.description.isEmpty ? tea.textTertiary : tea.text,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TeaButton(
                key: ValueKey<String>('tag-facet-edit-${facet.key}'),
                label: '编辑分类说明',
                size: TeaButtonSize.small,
                onPressed: widget.writesLocked
                    ? null
                    : () => _startEditing(facet),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildGovernance(BuildContext context, TeaThemeExtension tea) {
    return SettingsCard(
      key: const ValueKey<String>('tag-governance-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '词表统计',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: tea.text,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 6),
          if (_governance.isEmpty)
            const SettingsHint('暂无词表统计。')
          else
            for (final TagGovernanceRow row in _governance)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${row.facetKey}：标签 ${row.tagCount}（有效 ${row.activeTagCount} / '
                  '已停用 ${row.deprecatedTagCount}）· 关联素材 ${row.linkedAssetCount} · '
                  '别名 ${row.aliasCount} · 待确认 AI 建议 ${row.pendingAiItemCount}',
                  key: ValueKey<String>('tag-governance-${row.facetKey}'),
                  style: TextStyle(
                    fontSize: 12,
                    color: tea.textSecondary,
                    height: 1.5,
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildDuplicates(BuildContext context, TeaThemeExtension tea) {
    final List<DuplicateGroup>? groups = _duplicates;
    return SettingsCard(
      key: const ValueKey<String>('tag-duplicates-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: <Widget>[
              Text(
                '疑似重复标签',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: tea.text,
                  height: 1.3,
                ),
              ),
              TeaButton(
                key: const ValueKey<String>('tags-scan-duplicates-button'),
                label: _scanning ? '扫描中…' : '扫描疑似重复标签',
                size: TeaButtonSize.small,
                onPressed: _scanning ? null : () => _scanDuplicates(),
              ),
            ],
          ),
          const SettingsHint(
            '系统按名称相似度列出候选组，不会自动合并；选择要保留的标签后，其余标签将并入其中并保留别名（素材关联随之迁移，不删除素材）。',
          ),
          if (groups != null && groups.isEmpty)
            const SettingsHint('未发现疑似重复组。', tone: SettingsHintTone.success),
          if (groups != null)
            for (var index = 0; index < groups.length; index++)
              _buildDuplicateGroup(context, tea, index, groups[index]),
        ],
      ),
    );
  }

  Widget _buildDuplicateGroup(
    BuildContext context,
    TeaThemeExtension tea,
    int index,
    DuplicateGroup group,
  ) {
    final DuplicateMember? dst = _dstMember(index, group);
    final DuplicateMember? src = _srcMember(index, group);
    final ({int group, int src, int dst})? pending = _pendingMerge;
    final bool confirming =
        pending != null &&
        src != null &&
        dst != null &&
        pending.group == index &&
        pending.src == src.tagId &&
        pending.dst == dst.tagId;
    return Container(
      key: ValueKey<String>('duplicate-group-$index'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: tea.surface,
        borderRadius: BorderRadius.circular(tea.radiusControl),
        border: Border.all(color: tea.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '分类 ${group.facetKey} · 保留其中一个：',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: tea.textTertiary,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              for (final DuplicateMember member in group.members)
                SettingsChoiceChip(
                  key: ValueKey<String>('duplicate-dst-$index-${member.tagId}'),
                  label: '${member.name}（素材 ${member.assetCount}）',
                  selected: dst?.tagId == member.tagId,
                  onTap: () => setState(() {
                    _duplicateDst[index] = member.tagId;
                    _pendingMerge = null;
                  }),
                ),
            ],
          ),
          if (src != null && dst != null) ...<Widget>[
            const SizedBox(height: 6),
            SettingsHint('将「${src.name}」并入「${dst.name}」，并保留「${src.name}」为别名。'),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TeaButton(
                key: ValueKey<String>('duplicate-merge-$index'),
                label: _merging
                    ? '合并中…'
                    : confirming
                    ? '确认合并并保留别名'
                    : '合并到所选',
                size: TeaButtonSize.small,
                variant: confirming
                    ? TeaButtonVariant.danger
                    : TeaButtonVariant.secondary,
                onPressed: widget.writesLocked || _merging
                    ? null
                    : () => _mergeGroup(index, group),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FacetTag extends StatelessWidget {
  const _FacetTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: tea.surfaceRaised,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: tea.border),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10.5, color: tea.textSecondary, height: 1.2),
      ),
    );
  }
}
