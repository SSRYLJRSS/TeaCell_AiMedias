import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tea_theme.dart';
import '../../../core/widgets/tea_banner.dart';
import '../../../core/widgets/tea_button.dart';
import '../../../core/widgets/tea_dialog.dart';
import '../../../core/widgets/tea_input.dart';
import '../settings_gateway.dart';
import '../settings_models.dart';
import '../settings_widgets.dart';

/// 分面管理（设置页标签治理区；D-01 / D-02 / I-10）。
///
/// - 按「AI 自动打标 / 手工填写 / 已停用」分组；
/// - 五个公开内置 AI 分面固定在 AI 组，不可删除、不可改分组、不可转换类型，
///   但可编辑说明与显式规则、停用/恢复；画面摘要只有固定说明行，无管理操作；
/// - `color` / `custom` 等内部兼容分面不显示；
/// - 自定义分面支持创建（名称、key、input_mode、max_items、数值配置）、
///   编辑、排序、停用/恢复、转换类型（dry-run 预览 + danger 确认）与删除
///   （先读影响、两段确认 + 输入名称）。
class FacetManagePanel extends StatefulWidget {
  const FacetManagePanel({
    super.key,
    required this.gateway,
    required this.facets,
    required this.writesLocked,
    required this.onReload,
    required this.onRefreshMaintenance,
  });

  final SettingsGateway gateway;
  final List<TagFacet> facets;
  final bool writesLocked;
  final Future<void> Function() onReload;
  final Future<void> Function() onRefreshMaintenance;

  @override
  State<FacetManagePanel> createState() => _FacetManagePanelState();
}

class _FacetManagePanelState extends State<FacetManagePanel> {
  Object? _actionError;
  String _actionTitle = '分面操作未完成';
  String? _notice;
  bool _busy = false;
  bool _showInactive = false;

  List<TagFacet> get _visibleFacets => <TagFacet>[
    for (final TagFacet facet in widget.facets)
      if (!facet.isInternalFacet &&
          !facet.isSummaryFacet &&
          !facet.isManagedByBackendInternally)
        facet,
  ];

  List<TagFacet> get _activeVisible => <TagFacet>[
    for (final TagFacet facet in _visibleFacets)
      if (facet.isActive) facet,
  ];

  List<TagFacet> get _aiGroup => <TagFacet>[
    for (final TagFacet facet in _activeVisible)
      if (facet.isPublicSystemAiFacet || facet.inputMode == 'ai_and_manual')
        facet,
  ];

  List<TagFacet> get _manualGroup => <TagFacet>[
    for (final TagFacet facet in _activeVisible)
      if (!facet.isPublicSystemAiFacet && facet.inputMode != 'ai_and_manual')
        facet,
  ];

  List<TagFacet> get _inactiveGroup => <TagFacet>[
    for (final TagFacet facet in _visibleFacets)
      if (!facet.isActive) facet,
  ];

  void _clearFeedback() {
    _notice = null;
    _actionError = null;
  }

  void _succeed(String message) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _actionError = null;
      _notice = message;
    });
  }

  void _fail(String title, Object error) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _actionError = error;
      _actionTitle = title;
      _notice = null;
    });
    if (isMaintenanceActiveError(error)) {
      unawaited(widget.onRefreshMaintenance());
    }
  }

  Future<void> _deactivate(TagFacet facet) async {
    if (widget.writesLocked || _busy) return;
    setState(() {
      _busy = true;
      _clearFeedback();
    });
    try {
      await widget.gateway.deactivateTagFacet(facet.key);
      _succeed('已停用「${facet.displayName}」；历史素材关联已保留。');
      await widget.onReload();
    } catch (error) {
      _fail('停用分面失败', error);
    }
  }

  Future<void> _restore(TagFacet facet) async {
    if (widget.writesLocked || _busy) return;
    setState(() {
      _busy = true;
      _clearFeedback();
    });
    try {
      await widget.gateway.restoreTagFacet(facet.key);
      _succeed('已恢复「${facet.displayName}」。');
      await widget.onReload();
    } catch (error) {
      _fail('恢复分面失败', error);
    }
  }

  Future<void> _moveInGroup(List<TagFacet> group, int index, int delta) async {
    if (widget.writesLocked || _busy) return;
    final int target = index + delta;
    if (target < 0 || target >= group.length) return;
    final List<String> groupKeys = <String>[
      for (final TagFacet facet in group) facet.key,
    ];
    final String moved = groupKeys.removeAt(index);
    groupKeys.insert(target, moved);
    final Set<String> groupSet = groupKeys.toSet();
    final List<String> fullOrder = <String>[
      for (final TagFacet facet in widget.facets) facet.key,
    ];
    final List<String> merged = <String>[];
    var cursor = 0;
    for (final String key in fullOrder) {
      if (groupSet.contains(key)) {
        merged.add(groupKeys[cursor++]);
      } else {
        merged.add(key);
      }
    }
    setState(() {
      _busy = true;
      _clearFeedback();
    });
    try {
      await widget.gateway.reorderTagFacets(merged);
      _succeed('已调整分面顺序。');
      await widget.onReload();
    } catch (error) {
      _fail('调整分面顺序失败', error);
    }
  }

  Future<void> _openEditor({
    TagFacet? facet,
    String initialGroup = 'ai',
  }) async {
    if (widget.writesLocked || _busy) return;
    final _FacetDialogResult? result = await showTeaDialog<_FacetDialogResult>(
      context: context,
      builder: (BuildContext dialogContext) => _FacetEditorDialog(
        gateway: widget.gateway,
        facet: facet,
        initialGroup: initialGroup,
        onRefreshMaintenance: widget.onRefreshMaintenance,
      ),
    );
    if (!mounted || result == null) return;
    _succeed(result.notice);
    await widget.onReload();
  }

  Future<void> _openDelete(TagFacet facet) async {
    if (widget.writesLocked || _busy || facet.isSystem) return;
    final _FacetDialogResult? result = await showTeaDialog<_FacetDialogResult>(
      context: context,
      builder: (BuildContext dialogContext) => _FacetDeleteDialog(
        gateway: widget.gateway,
        facet: facet,
        onRefreshMaintenance: widget.onRefreshMaintenance,
      ),
    );
    if (!mounted || result == null) return;
    _succeed(result.notice);
    await widget.onReload();
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final List<TagFacet> ai = _aiGroup;
    final List<TagFacet> manual = _manualGroup;
    final List<TagFacet> inactive = _inactiveGroup;
    return SettingsCard(
      key: const ValueKey<String>('facet-manage-card'),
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
                '分面管理',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: tea.text,
                  height: 1.3,
                ),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  TeaButton(
                    key: const ValueKey<String>('facet-create-ai'),
                    label: '+ 新增 AI 分面',
                    size: TeaButtonSize.small,
                    onPressed: widget.writesLocked || _busy
                        ? null
                        : () => _openEditor(initialGroup: 'ai'),
                  ),
                  TeaButton(
                    key: const ValueKey<String>('facet-create-manual'),
                    label: '+ 新增手工分面',
                    size: TeaButtonSize.small,
                    onPressed: widget.writesLocked || _busy
                        ? null
                        : () => _openEditor(initialGroup: 'manual'),
                  ),
                ],
              ),
            ],
          ),
          const SettingsHint(
            '五个公开内置 AI 分面固定在 AI 组，不可删除、不可改分组或转换类型；'
            '其说明与显式规则可编辑，并可停用/恢复。自定义分面可切换分组、排序或删除。',
          ),
          if (widget.writesLocked)
            const SettingsHint(
              '总仓维护中：分面新建、编辑、停用/恢复、排序、转换与删除等写操作已暂停；查看仍可用。',
              key: ValueKey<String>('facet-manage-locked'),
              tone: SettingsHintTone.status,
            ),
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SettingsNoticeBanner(
                key: const ValueKey<String>('facet-manage-notice'),
                message: _notice!,
              ),
            ),
          if (_actionError != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SettingsErrorBanner(
                key: const ValueKey<String>('facet-manage-error'),
                error: _actionError!,
                title: _actionTitle,
              ),
            ),
          const SizedBox(height: 10),
          _buildGroup(
            context,
            tea,
            key: const ValueKey<String>('facet-group-ai'),
            title: 'AI 自动打标分面',
            hint: '内置 AI 分面固定保留在本组；用户自建分面可切换分组、排序或删除。',
            facets: ai,
            group: 'ai',
            emptyHint: '暂无 AI 自动打标分面，可使用上方「新增 AI 分面」添加。',
          ),
          const SizedBox(height: 8),
          _buildSummaryRow(tea),
          const SizedBox(height: 12),
          _buildGroup(
            context,
            tea,
            key: const ValueKey<String>('facet-group-manual'),
            title: '手工填写分面',
            hint: '不由 AI 判断，需手动填写；填写后可用于搜索和筛选。',
            facets: manual,
            group: 'manual',
            emptyHint: '暂无手工填写分面，可使用上方「新增手工分面」添加。',
          ),
          if (inactive.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: TeaButton(
                key: const ValueKey<String>('facet-inactive-toggle'),
                label: _showInactive
                    ? '收起已停用的分面（${inactive.length}）'
                    : '已停用的分面（${inactive.length}）',
                size: TeaButtonSize.small,
                variant: TeaButtonVariant.ghost,
                onPressed: () => setState(() => _showInactive = !_showInactive),
              ),
            ),
            if (_showInactive) ...<Widget>[
              const SizedBox(height: 6),
              _buildGroup(
                context,
                tea,
                key: const ValueKey<String>('facet-group-inactive'),
                title: '已停用的分面',
                hint: '停用会保留历史素材关联与配置；恢复后重新可用。自建分面仍可删除。',
                facets: inactive,
                group: 'inactive',
                emptyHint: '暂无已停用分面。',
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildGroup(
    BuildContext context,
    TeaThemeExtension tea, {
    required Key key,
    required String title,
    required String hint,
    required List<TagFacet> facets,
    required String group,
    required String emptyHint,
  }) {
    return Container(
      key: key,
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
            title,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: tea.textSecondary,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            hint,
            style: TextStyle(
              fontSize: 11,
              color: tea.textTertiary,
              height: 1.4,
            ),
          ),
          if (facets.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                emptyHint,
                style: TextStyle(
                  fontSize: 11.5,
                  color: tea.textTertiary,
                  height: 1.4,
                ),
              ),
            )
          else
            for (var index = 0; index < facets.length; index++)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: _buildRow(
                  context,
                  tea,
                  facet: facets[index],
                  group: group,
                  groupFacets: facets,
                  index: index,
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildSummaryRow(TeaThemeExtension tea) {
    return Container(
      key: const ValueKey<String>('facet-summary-row-description'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: tea.surface,
        borderRadius: BorderRadius.circular(tea.radiusControl),
        border: Border.all(color: tea.border),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          Text(
            '画面摘要（一句话描述）',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: tea.text,
              height: 1.3,
            ),
          ),
          const _PanelTag(label: 'description'),
          const _PanelTag(label: '固定生成 · 不属于分类筛选'),
          Text(
            '由 AI 自动生成，没有管理操作。',
            style: TextStyle(
              fontSize: 11,
              color: tea.textTertiary,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRow(
    BuildContext context,
    TeaThemeExtension tea, {
    required TagFacet facet,
    required String group,
    required List<TagFacet> groupFacets,
    required int index,
  }) {
    final bool locked = widget.writesLocked || _busy;
    final bool canMove = group != 'inactive' && groupFacets.length > 1;
    final bool canDelete = !facet.isSystem;
    return Container(
      key: ValueKey<String>('facet-manage-row-${facet.key}'),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(
        color: tea.surfaceRaised,
        borderRadius: BorderRadius.circular(tea.radiusControl),
        border: Border.all(color: tea.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                facet.displayName,
                key: ValueKey<String>('facet-manage-name-${facet.key}'),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: tea.text,
                  height: 1.3,
                ),
              ),
              _PanelTag(label: facet.key),
              if (facet.isPublicSystemAiFacet)
                const _PanelTag(label: '内置 AI · 固定')
              else
                const _PanelTag(label: '自定义'),
              _PanelTag(label: _ruleSummary(facet)),
              if (!facet.isActive) const _PanelTag(label: '已停用'),
            ],
          ),
          if (facet.description.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                facet.description,
                key: ValueKey<String>('facet-manage-description-${facet.key}'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: tea.textSecondary,
                  height: 1.4,
                ),
              ),
            ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              TeaButton(
                key: ValueKey<String>('facet-edit-${facet.key}'),
                label: '编辑',
                size: TeaButtonSize.small,
                onPressed: locked ? null : () => _openEditor(facet: facet),
              ),
              if (canMove) ...<Widget>[
                TeaButton(
                  key: ValueKey<String>('facet-move-up-${facet.key}'),
                  label: '上移',
                  size: TeaButtonSize.small,
                  onPressed: locked || index == 0
                      ? null
                      : () => _moveInGroup(groupFacets, index, -1),
                ),
                TeaButton(
                  key: ValueKey<String>('facet-move-down-${facet.key}'),
                  label: '下移',
                  size: TeaButtonSize.small,
                  onPressed: locked || index == groupFacets.length - 1
                      ? null
                      : () => _moveInGroup(groupFacets, index, 1),
                ),
              ],
              if (facet.isActive)
                TeaButton(
                  key: ValueKey<String>('facet-deactivate-${facet.key}'),
                  label: '停用',
                  size: TeaButtonSize.small,
                  onPressed: locked ? null : () => _deactivate(facet),
                )
              else
                TeaButton(
                  key: ValueKey<String>('facet-restore-${facet.key}'),
                  label: '恢复',
                  size: TeaButtonSize.small,
                  onPressed: locked ? null : () => _restore(facet),
                ),
              if (canDelete)
                TeaButton(
                  key: ValueKey<String>('facet-delete-${facet.key}'),
                  label: '删除',
                  size: TeaButtonSize.small,
                  variant: TeaButtonVariant.danger,
                  onPressed: locked ? null : () => _openDelete(facet),
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _ruleSummary(TagFacet facet) {
    if (facet.isNumberFacet) {
      final bool hasRange = facet.numMin != null || facet.numMax != null;
      final String range = hasRange
          ? ' ${_formatNumber(facet.numMin) ?? '-∞'}–${_formatNumber(facet.numMax) ?? '∞'}'
          : '';
      final String unit = facet.numUnit.isNotEmpty
          ? ' · 单位 ${facet.numUnit}'
          : '';
      return '数值型$range$unit';
    }
    final String mode = facet.selectionMode == 'single'
        ? '单选'
        : facet.maxItems != null
        ? '多选 ≤${facet.maxItems}'
        : '多选不限';
    final String applies = switch (facet.appliesTo) {
      'image' => ' · 只图片',
      'video' => ' · 只视频',
      _ => '',
    };
    final String group =
        facet.isPublicSystemAiFacet || facet.inputMode == 'ai_and_manual'
        ? 'AI 自动打标'
        : '手工填写';
    return '$group · $mode$applies';
  }
}

class _PanelTag extends StatelessWidget {
  const _PanelTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: tea.surface,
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

class _FacetDialogResult {
  const _FacetDialogResult(this.notice);

  final String notice;
}

String? _formatNumber(double? value) {
  if (value == null) return null;
  if (value == value.truncateToDouble()) return value.toInt().toString();
  return value.toString();
}

String _slugifyFacetKey(String raw) {
  String out = raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9_]+'), '_')
      .replaceFirst(RegExp(r'^[0-9]+'), '')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  if (out.length > 64) out = out.substring(0, 64);
  return out;
}

bool _isValidFacetKey(String key) =>
    RegExp(r'^[a-z][a-z0-9_]{1,63}$').hasMatch(key);

({int? value, String? error}) _parseOptionalPositiveInt(
  String raw,
  String label,
) {
  final String text = raw.trim();
  if (text.isEmpty) return (value: null, error: null);
  final int? parsed = int.tryParse(text);
  if (parsed == null) {
    return (value: null, error: '$label必须是正整数，或留空表示不限（不能为 0、负数或小数）。');
  }
  if (parsed <= 0) {
    return (value: null, error: '$label必须是正整数（0 或负数无效），或留空表示不限。');
  }
  return (value: parsed, error: null);
}

({double? value, String? error}) _parseOptionalFiniteNumber(
  String raw,
  String label,
) {
  final String text = raw.trim();
  if (text.isEmpty) return (value: null, error: null);
  final double? parsed = double.tryParse(text);
  if (parsed == null || !parsed.isFinite) {
    return (value: null, error: '$label必须是有限数字，或留空。');
  }
  return (value: parsed, error: null);
}

class _FacetEditorDialog extends StatefulWidget {
  const _FacetEditorDialog({
    required this.gateway,
    required this.facet,
    required this.initialGroup,
    required this.onRefreshMaintenance,
  });

  final SettingsGateway gateway;
  final TagFacet? facet;
  final String initialGroup;
  final Future<void> Function() onRefreshMaintenance;

  @override
  State<_FacetEditorDialog> createState() => _FacetEditorDialogState();
}

class _FacetEditorDialogState extends State<_FacetEditorDialog> {
  late final TextEditingController _displayName;
  late final TextEditingController _description;
  late final TextEditingController _key;
  late final TextEditingController _maxItems;
  late final TextEditingController _numMin;
  late final TextEditingController _numMax;
  late final TextEditingController _numUnit;
  late final TextEditingController _numDecimals;
  late final TextEditingController _numStep;
  late final String _fallbackKey;
  late String _inputMode;
  late String _selectionMode;
  late String _appliesTo;
  late String _facetKind;
  bool _keyTouched = false;
  bool _saving = false;
  String? _validation;
  Object? _error;

  bool get _isCreate => widget.facet == null;
  bool get _fixedAiGroup => widget.facet?.isPublicSystemAiFacet ?? false;
  bool get _isCustom => widget.facet != null && !widget.facet!.isSystem;
  bool get _isNumberKind => _facetKind == 'number';

  @override
  void initState() {
    super.initState();
    final TagFacet? facet = widget.facet;
    _displayName = TextEditingController(text: facet?.displayName ?? '');
    _description = TextEditingController(text: facet?.description ?? '');
    _fallbackKey =
        'facet_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    _key = TextEditingController();
    _keyTouched = facet != null;
    _inputMode = _fixedAiGroup
        ? 'ai_and_manual'
        : facet?.inputMode ??
              (widget.initialGroup == 'manual'
                  ? 'manual_only'
                  : 'ai_and_manual');
    if (_inputMode != 'ai_and_manual' && _inputMode != 'manual_only') {
      _inputMode = 'manual_only';
    }
    _selectionMode = facet?.selectionMode == 'single' ? 'single' : 'multi';
    _maxItems = TextEditingController(
      text: facet == null || facet.selectionMode == 'single'
          ? ''
          : facet.maxItems?.toString() ?? '',
    );
    _appliesTo = facet?.appliesTo ?? 'all';
    if (_appliesTo != 'all' && _appliesTo != 'image' && _appliesTo != 'video') {
      _appliesTo = 'all';
    }
    _facetKind = facet?.facetKind ?? 'tag';
    _numMin = TextEditingController(text: _formatNumber(facet?.numMin) ?? '');
    _numMax = TextEditingController(text: _formatNumber(facet?.numMax) ?? '');
    _numUnit = TextEditingController(text: facet?.numUnit ?? '');
    _numDecimals = TextEditingController(
      text: (facet?.numDecimals ?? 0).toString(),
    );
    _numStep = TextEditingController(
      text: _formatNumber(facet?.numStep ?? 1) ?? '1',
    );
    if (_isCreate) {
      _key.text = _autoKey();
    }
  }

  @override
  void dispose() {
    _displayName.dispose();
    _description.dispose();
    _key.dispose();
    _maxItems.dispose();
    _numMin.dispose();
    _numMax.dispose();
    _numUnit.dispose();
    _numDecimals.dispose();
    _numStep.dispose();
    super.dispose();
  }

  String _autoKey() {
    final String slug = _slugifyFacetKey(_displayName.text);
    return slug.isNotEmpty ? slug : _fallbackKey;
  }

  String get _effectiveKey {
    if (!_isCreate) return widget.facet!.key;
    return _key.text.trim();
  }

  void _clearErrors() {
    _validation = null;
    _error = null;
  }

  Future<void> _submit() async {
    if (_saving) return;
    final String name = _displayName.text.trim();
    final String description = _description.text;
    final String key = _effectiveKey;
    String? validation;
    if (name.isEmpty) {
      validation = '请填写分类名称。';
    } else if (_isCreate) {
      if (_keyTouched && key.isEmpty) {
        validation = '英文标识不能为空。';
      } else if (!_isValidFacetKey(key)) {
        validation = '英文标识需为小写 snake_case，长度 2–64，仅字母/数字/下划线，且以字母开头。';
      } else if (isReservedTagFacetKey(key)) {
        validation = '该英文标识由系统保留，不能用于新建分面。';
      }
    }
    if (validation == null &&
        _isCreate &&
        _inputMode == 'ai_and_manual' &&
        description.trim().isEmpty) {
      validation = '参与 AI 自动打标的分面必须填写分类说明，否则会阻止新打标批次启动。';
    }
    int? maxItems;
    if (!_isNumberKind) {
      if (_selectionMode == 'single') {
        maxItems = 1;
      } else {
        final ({int? value, String? error}) parsed = _parseOptionalPositiveInt(
          _maxItems.text,
          '多选上限',
        );
        if (validation == null && parsed.error != null) {
          validation = parsed.error;
        }
        maxItems = parsed.value;
      }
    } else if (widget.facet != null) {
      maxItems = _selectionMode == 'single' ? 1 : widget.facet!.maxItems;
    }
    double? numMin;
    double? numMax;
    String numUnit = '';
    int numDecimals = 0;
    double numStep = 1;
    if (_isNumberKind) {
      final ({double? value, String? error}) minParsed =
          _parseOptionalFiniteNumber(_numMin.text, '数值下限');
      final ({double? value, String? error}) maxParsed =
          _parseOptionalFiniteNumber(_numMax.text, '数值上限');
      final ({double? value, String? error}) stepParsed =
          _parseOptionalFiniteNumber(_numStep.text, '数值步进');
      final String decimalsText = _numDecimals.text.trim();
      final int? decimals = int.tryParse(decimalsText);
      if (validation == null && minParsed.error != null) {
        validation = minParsed.error;
      }
      if (validation == null && maxParsed.error != null) {
        validation = maxParsed.error;
      }
      if (validation == null &&
          minParsed.value != null &&
          maxParsed.value != null &&
          minParsed.value! > maxParsed.value!) {
        validation = '数值下限不能大于上限。';
      }
      if (validation == null && stepParsed.error != null) {
        validation = stepParsed.error;
      }
      if (validation == null &&
          !(stepParsed.value != null &&
              stepParsed.value!.isFinite &&
              stepParsed.value! > 0)) {
        validation = '数值步进必须是大于 0 的有限数字。';
      }
      if (validation == null &&
          (decimals == null || decimals < 0 || decimals > 10)) {
        validation = '小数位必须是 0 到 10 的整数。';
      }
      numMin = minParsed.value;
      numMax = maxParsed.value;
      numUnit = _numUnit.text.trim();
      numDecimals = decimals ?? 0;
      numStep = stepParsed.value ?? 1;
    }
    if (validation != null) {
      setState(() {
        _validation = validation;
        _error = null;
      });
      return;
    }
    final FacetSaveRequest request = FacetSaveRequest(
      key: key,
      displayName: name,
      description: description,
      inputMode: _fixedAiGroup ? 'ai_and_manual' : _inputMode,
      selectionMode: _selectionMode,
      maxItems: maxItems,
      appliesTo: _appliesTo,
      facetKind: _isNumberKind ? 'number' : 'tag',
      numMin: numMin,
      numMax: numMax,
      numUnit: numUnit,
      numDecimals: numDecimals,
      numStep: numStep,
    );
    setState(() {
      _saving = true;
      _clearErrors();
    });
    try {
      final TagFacet saved = await widget.gateway.saveTagFacet(request);
      if (!mounted) return;
      Navigator.of(context).pop(
        _FacetDialogResult(
          _isCreate
              ? '已创建「${saved.displayName}」。'
              : '已保存「${saved.displayName}」。',
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error;
      });
      if (isMaintenanceActiveError(error)) {
        unawaited(widget.onRefreshMaintenance());
      }
    }
  }

  Future<void> _openConvert() async {
    final TagFacet? facet = widget.facet;
    if (facet == null || facet.isSystem || _isNumberKind) return;
    final bool? converted = await showTeaDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => _FacetConvertDialog(
        gateway: widget.gateway,
        facet: facet,
        onRefreshMaintenance: widget.onRefreshMaintenance,
      ),
    );
    if (!mounted || converted != true) return;
    Navigator.of(context).pop(const _FacetDialogResult('已转换为数值型。'));
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final TagFacet? facet = widget.facet;
    final bool editing = facet != null;
    final String title = _isCreate
        ? '新增分面（${_inputMode == 'manual_only' ? '手工填写' : 'AI 自动打标'}）'
        : '编辑分面：${facet?.displayName ?? ''}';
    final String description = _fixedAiGroup
        ? '内置 AI 分面固定保留在 AI 自动打标分组，可编辑名称、说明与显式数量规则，并可停用/恢复；不可删除、不可改分组或转换类型。'
        : _isCreate
        ? '新建自定义分面；英文标识创建后不可修改，全部字段一次提交。'
        : '英文标识创建后不可修改；保存会一次性提交全部字段。';
    return TeaDialog(
      key: const ValueKey<String>('facet-editor-dialog'),
      title: title,
      description: description,
      maxWidth: 560,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (editing)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '英文标识（创建后不可修改）：${facet.key}',
                key: const ValueKey<String>('facet-editor-key'),
                style: TextStyle(
                  fontSize: 11.5,
                  color: tea.textSecondary,
                  height: 1.4,
                ),
              ),
            ),
          TeaInput(
            key: const ValueKey<String>('facet-editor-name'),
            controller: _displayName,
            label: '分类名称',
            hintText: '例如 人物服装颜色',
            onChanged: (_) {
              setState(() {
                _clearErrors();
                if (_isCreate && !_keyTouched) {
                  _key.text = _autoKey();
                }
              });
            },
          ),
          const SizedBox(height: 8),
          TeaInput(
            key: const ValueKey<String>('facet-editor-description'),
            controller: _description,
            label: '分类说明（发给 AI 的业务语义）',
            hintText: '例如 人物服装的主色调；说明会原样发送给 AI',
            maxLines: 3,
            minLines: 2,
            onChanged: (_) {
              if (_validation != null || _error != null) {
                setState(_clearErrors);
              } else {
                setState(() {});
              }
            },
          ),
          if (!_fixedAiGroup &&
              (_inputMode == 'ai_and_manual' ||
                  (!_isCreate && facet?.inputMode == 'ai_and_manual')) &&
              _description.text.trim().isEmpty) ...<Widget>[
            const SizedBox(height: 4),
            const SettingsHint(
              '此分面参与 AI 打标，但说明为空。请补充说明，或切换为「只手工填写」；空说明分面会阻止新打标批次启动。',
              tone: SettingsHintTone.status,
            ),
          ],
          if (_isCreate) ...<Widget>[
            const SizedBox(height: 8),
            TeaInput(
              key: const ValueKey<String>('facet-editor-key-input'),
              controller: _key,
              label: '英文标识（创建后不可修改）',
              hintText: '例如 clothing_color',
              onChanged: (String value) {
                setState(() {
                  _keyTouched = true;
                  _clearErrors();
                  _key.text = _slugifyFacetKey(value);
                });
              },
            ),
            SettingsHint(
              _keyTouched
                  ? '⚠ 创建后不可修改；需为小写 snake_case，2–64 位且以字母开头。'
                  : '根据名称自动生成，可修改；仅小写字母、数字、下划线，2–64 位且以字母开头。',
            ),
          ],
          const SizedBox(height: 10),
          Text(
            '打标方式 / 分组',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: tea.textSecondary,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              SettingsChoiceChip(
                key: const ValueKey<String>('facet-editor-mode-ai'),
                label: 'AI 自动打标（也可手工填写）',
                selected: _inputMode == 'ai_and_manual',
                enabled: !_fixedAiGroup,
                onTap: _fixedAiGroup
                    ? null
                    : () => setState(() {
                        _inputMode = 'ai_and_manual';
                        _clearErrors();
                      }),
              ),
              SettingsChoiceChip(
                key: const ValueKey<String>('facet-editor-mode-manual'),
                label: '只手工填写',
                selected: _inputMode == 'manual_only',
                enabled: !_fixedAiGroup,
                onTap: _fixedAiGroup
                    ? null
                    : () => setState(() {
                        _inputMode = 'manual_only';
                        _clearErrors();
                      }),
              ),
            ],
          ),
          if (_fixedAiGroup)
            const SettingsHint(
              '内置 AI 分类固定参与 AI 自动打标，不能移出 AI 分组；说明及显式数量规则仍可编辑。',
            ),
          const SizedBox(height: 10),
          if (_isCreate) ...<Widget>[
            Text(
              '类型（创建时确定）',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: tea.textSecondary,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                SettingsChoiceChip(
                  key: const ValueKey<String>('facet-editor-kind-tag'),
                  label: '标签（从词表选词）',
                  selected: _facetKind == 'tag',
                  onTap: () => setState(() {
                    _facetKind = 'tag';
                    _selectionMode = 'multi';
                    _clearErrors();
                  }),
                ),
                SettingsChoiceChip(
                  key: const ValueKey<String>('facet-editor-kind-number'),
                  label: '数值（如人数）',
                  selected: _facetKind == 'number',
                  onTap: () => setState(() {
                    _facetKind = 'number';
                    _clearErrors();
                  }),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          if (!_isCreate && (facet?.isSystem ?? false) && !_isNumberKind)
            const SettingsHint('内置分面固定为标签型，不可转换为数值型；说明与显式数量规则仍可编辑。')
          else if (!_isCreate && (facet?.isNumberFacet ?? false))
            const SettingsHint('数值分面不能改回标签型（连续值无法无损转成离散标签）；可调整下方数值配置。'),
          if (!_isNumberKind) ...<Widget>[
            Text(
              '显式规则：可选数量',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: tea.textSecondary,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                SettingsChoiceChip(
                  key: const ValueKey<String>('facet-editor-selection-single'),
                  label: '单选',
                  selected: _selectionMode == 'single',
                  onTap: () => setState(() {
                    _selectionMode = 'single';
                    _clearErrors();
                  }),
                ),
                SettingsChoiceChip(
                  key: const ValueKey<String>('facet-editor-selection-multi'),
                  label: '多选',
                  selected: _selectionMode == 'multi',
                  onTap: () => setState(() {
                    _selectionMode = 'multi';
                    _clearErrors();
                  }),
                ),
              ],
            ),
            if (_selectionMode == 'multi') ...<Widget>[
              const SizedBox(height: 6),
              TeaInput(
                key: const ValueKey<String>('facet-editor-max-items'),
                controller: _maxItems,
                label: '多选上限（可选）',
                hintText: '留空表示不限；必须是正整数',
                keyboardType: TextInputType.number,
                helperText: '留空表示不限；填写时必须是大于 0 的整数（0 或负数无效）。',
              ),
            ],
          ] else ...<Widget>[
            Text(
              '数值设置',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: tea.textSecondary,
                height: 1.3,
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                SizedBox(
                  width: 150,
                  child: TeaInput(
                    key: const ValueKey<String>('facet-editor-num-min'),
                    controller: _numMin,
                    label: '数值下限',
                    hintText: '不限',
                    keyboardType: const TextInputType.numberWithOptions(
                      signed: true,
                      decimal: true,
                    ),
                  ),
                ),
                SizedBox(
                  width: 150,
                  child: TeaInput(
                    key: const ValueKey<String>('facet-editor-num-max'),
                    controller: _numMax,
                    label: '数值上限',
                    hintText: '不限',
                    keyboardType: const TextInputType.numberWithOptions(
                      signed: true,
                      decimal: true,
                    ),
                  ),
                ),
                SizedBox(
                  width: 150,
                  child: TeaInput(
                    key: const ValueKey<String>('facet-editor-num-unit'),
                    controller: _numUnit,
                    label: '数值单位',
                    hintText: '例如 人',
                  ),
                ),
                SizedBox(
                  width: 150,
                  child: TeaInput(
                    key: const ValueKey<String>('facet-editor-num-step'),
                    controller: _numStep,
                    label: '数值步进',
                    hintText: '必须大于 0',
                    keyboardType: const TextInputType.numberWithOptions(
                      signed: true,
                      decimal: true,
                    ),
                  ),
                ),
                SizedBox(
                  width: 150,
                  child: TeaInput(
                    key: const ValueKey<String>('facet-editor-num-decimals'),
                    controller: _numDecimals,
                    label: '小数位',
                    hintText: '0–10',
                    keyboardType: TextInputType.number,
                  ),
                ),
              ],
            ),
            const SettingsHint(
              'AI 和手动填写的数值都会限制在此范围内；下限/上限留空表示不限，下限不能大于上限，步进必须大于 0，小数位为 0–10 的整数。',
            ),
          ],
          const SizedBox(height: 8),
          Text(
            '适用于',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: tea.textSecondary,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              SettingsChoiceChip(
                key: const ValueKey<String>('facet-editor-applies-all'),
                label: '全部素材',
                selected: _appliesTo == 'all',
                onTap: () => setState(() {
                  _appliesTo = 'all';
                  _clearErrors();
                }),
              ),
              SettingsChoiceChip(
                key: const ValueKey<String>('facet-editor-applies-image'),
                label: '只图片',
                selected: _appliesTo == 'image',
                onTap: () => setState(() {
                  _appliesTo = 'image';
                  _clearErrors();
                }),
              ),
              SettingsChoiceChip(
                key: const ValueKey<String>('facet-editor-applies-video'),
                label: '只视频',
                selected: _appliesTo == 'video',
                onTap: () => setState(() {
                  _appliesTo = 'video';
                  _clearErrors();
                }),
              ),
            ],
          ),
          if (_isCustom && !_isNumberKind) ...<Widget>[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: TeaButton(
                key: const ValueKey<String>('facet-editor-convert-button'),
                label: '转换为数值型…',
                size: TeaButtonSize.small,
                onPressed: _openConvert,
              ),
            ),
            const SettingsHint('从标签名称中识别数值，例如「5人」→ 5。此操作不可撤销，请先确认预览结果。'),
          ],
          if (_validation != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SettingsHint(
                _validation!,
                key: const ValueKey<String>('facet-editor-validation'),
                tone: SettingsHintTone.danger,
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SettingsErrorBanner(
                key: const ValueKey<String>('facet-editor-error'),
                error: _error!,
                title: _isCreate ? '创建分面失败' : '保存分面失败',
              ),
            ),
        ],
      ),
      actions: <Widget>[
        TeaButton(
          key: const ValueKey<String>('facet-editor-cancel'),
          label: '取消',
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
        ),
        TeaButton(
          key: const ValueKey<String>('facet-editor-submit'),
          label: _saving
              ? '保存中…'
              : _isCreate
              ? '创建'
              : '保存',
          variant: TeaButtonVariant.primary,
          onPressed: _saving ? null : _submit,
        ),
      ],
    );
  }
}

class _FacetDeleteDialog extends StatefulWidget {
  const _FacetDeleteDialog({
    required this.gateway,
    required this.facet,
    required this.onRefreshMaintenance,
  });

  final SettingsGateway gateway;
  final TagFacet facet;
  final Future<void> Function() onRefreshMaintenance;

  @override
  State<_FacetDeleteDialog> createState() => _FacetDeleteDialogState();
}

class _FacetDeleteDialogState extends State<_FacetDeleteDialog> {
  final TextEditingController _phrase = TextEditingController();
  FacetImpact? _impact;
  Object? _impactError;
  bool _loadingImpact = true;
  bool _deleting = false;
  Object? _deleteError;
  int _stage = 1;

  @override
  void initState() {
    super.initState();
    unawaited(_loadImpact());
  }

  @override
  void dispose() {
    _phrase.dispose();
    super.dispose();
  }

  Future<void> _loadImpact() async {
    setState(() {
      _loadingImpact = true;
      _impactError = null;
    });
    try {
      final FacetImpact impact = await widget.gateway.getTagFacetImpact(
        widget.facet.key,
      );
      if (!mounted) return;
      setState(() {
        _impact = impact;
        _loadingImpact = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _impact = null;
        _impactError = error;
        _loadingImpact = false;
      });
      if (isMaintenanceActiveError(error)) {
        unawaited(widget.onRefreshMaintenance());
      }
    }
  }

  bool get _phraseMatches => _phrase.text.trim() == widget.facet.displayName;

  Future<void> _confirmDelete() async {
    if (_deleting || !_phraseMatches || _impact == null) return;
    setState(() {
      _deleting = true;
      _deleteError = null;
    });
    try {
      final FacetDeleteReport report = await widget.gateway.deleteTagFacet(
        widget.facet.key,
      );
      if (!mounted) return;
      Navigator.of(context).pop(
        _FacetDialogResult(
          '已删除「${widget.facet.displayName}」：${report.summary}。',
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _deleteError = error;
      });
      if (isMaintenanceActiveError(error)) {
        unawaited(widget.onRefreshMaintenance());
      }
    }
  }

  Widget _impactBlock(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final FacetImpact? impact = _impact;
    if (_loadingImpact) {
      return const SettingsHint('正在读取删除影响范围…');
    }
    if (_impactError != null) {
      return SettingsErrorBanner(
        key: const ValueKey<String>('facet-delete-impact-error'),
        error: _impactError!,
        title: '读取删除影响失败',
        onRetry: _loadImpact,
        retryLabel: '重试读取影响',
      );
    }
    if (impact == null) {
      return const SettingsHint(
        '未读取到删除影响范围，无法继续。',
        tone: SettingsHintTone.danger,
      );
    }
    final List<String> lines = <String>[
      '将删除 ${impact.tagCount} 个标签',
      '解除 ${impact.assetCount} 个素材的关联',
      '清除 ${impact.aiSuggestionItemCount} 条 AI 候选记录、${impact.tagOpCount} 条操作流水',
      if (impact.aliasCount > 0) '删除 ${impact.aliasCount} 条别名',
      if (impact.numberCount > 0) '删除 ${impact.numberCount} 条数值（级联，不可恢复）',
    ];
    return Container(
      key: const ValueKey<String>('facet-delete-impact'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: tea.surface,
        borderRadius: BorderRadius.circular(tea.radiusControl),
        border: Border.all(color: tea.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          for (final String line in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                '· $line',
                style: TextStyle(
                  fontSize: 12,
                  color: tea.textSecondary,
                  height: 1.45,
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String name = widget.facet.displayName;
    if (_stage == 1) {
      final bool canContinue =
          _impact != null && !_loadingImpact && _impactError == null;
      return TeaDialog(
        key: const ValueKey<String>('facet-delete-dialog'),
        title: '删除分面「$name」',
        description:
            '此操作不可恢复。删除会级联清除该分面的标签、别名、素材关联、AI 候选记录与数值记录；'
            '素材文件本身不会被删除。请先核对影响范围：',
        maxWidth: 520,
        child: _impactBlock(context),
        actions: <Widget>[
          TeaButton(
            key: const ValueKey<String>('facet-delete-cancel'),
            label: '取消',
            onPressed: _deleting ? null : () => Navigator.of(context).pop(),
          ),
          TeaButton(
            key: const ValueKey<String>('facet-delete-continue'),
            label: '继续删除',
            variant: TeaButtonVariant.danger,
            onPressed: canContinue && !_deleting
                ? () => setState(() {
                    _stage = 2;
                    _deleteError = null;
                    _phrase.clear();
                  })
                : null,
          ),
        ],
      );
    }
    return TeaDialog(
      key: const ValueKey<String>('facet-delete-dialog'),
      title: '最终确认删除分面「$name」',
      description:
          '最后确认：此操作不可恢复，分面的标签、别名、素材关联、AI 候选与数值记录将被级联删除；'
          '素材文件本身不会被删除。',
      maxWidth: 520,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (_impact != null) _impactBlock(context),
          const SizedBox(height: 8),
          TeaInput(
            key: const ValueKey<String>('facet-delete-phrase-input'),
            controller: _phrase,
            label: '输入分面名称「$name」以确认删除',
            helperText: '仅当输入与分面名称完全一致时才能确认。',
            onChanged: (_) => setState(() {}),
          ),
          if (_deleteError != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: SettingsErrorBanner(
                key: const ValueKey<String>('facet-delete-error'),
                error: _deleteError!,
                title: '删除分面失败',
              ),
            ),
        ],
      ),
      actions: <Widget>[
        TeaButton(
          key: const ValueKey<String>('facet-delete-back'),
          label: '返回',
          onPressed: _deleting ? null : () => setState(() => _stage = 1),
        ),
        TeaButton(
          key: const ValueKey<String>('facet-delete-confirm'),
          label: _deleting ? '删除中…' : '确认删除',
          variant: TeaButtonVariant.danger,
          onPressed: _phraseMatches && !_deleting ? _confirmDelete : null,
        ),
      ],
    );
  }
}

class _FacetConvertDialog extends StatefulWidget {
  const _FacetConvertDialog({
    required this.gateway,
    required this.facet,
    required this.onRefreshMaintenance,
  });

  final SettingsGateway gateway;
  final TagFacet facet;
  final Future<void> Function() onRefreshMaintenance;

  @override
  State<_FacetConvertDialog> createState() => _FacetConvertDialogState();
}

class _FacetConvertDialogState extends State<_FacetConvertDialog> {
  FacetConversionReport? _report;
  Object? _error;
  bool _loading = true;
  bool _executing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final FacetConversionReport report = await widget.gateway
          .convertFacetKind(widget.facet.key, dryRun: true);
      if (!mounted) return;
      setState(() {
        _report = report;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _report = null;
        _error = error;
        _loading = false;
      });
      if (isMaintenanceActiveError(error)) {
        unawaited(widget.onRefreshMaintenance());
      }
    }
  }

  Future<void> _execute() async {
    final FacetConversionReport? report = _report;
    if (_executing || _loading || report == null || report.blocked) return;
    setState(() {
      _executing = true;
      _error = null;
    });
    try {
      await widget.gateway.convertFacetKind(widget.facet.key, dryRun: false);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _executing = false;
        _error = error;
      });
      if (isMaintenanceActiveError(error)) {
        unawaited(widget.onRefreshMaintenance());
      }
    }
  }

  Widget _reportBody(BuildContext context, FacetConversionReport report) {
    final TeaThemeExtension tea = context.tea;
    return Column(
      key: const ValueKey<String>('facet-convert-report'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '可解析 ${report.parsed.length} 条 · 歧义 ${report.ambiguous.length} 条 · '
          '不可解析 ${report.unparseable.length} 条 · 冲突 ${report.conflicts.length} 处',
          style: TextStyle(fontSize: 12, color: tea.text, height: 1.45),
        ),
        if (report.parsed.isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            '将写入的数值：${report.parsed.take(6).map((FacetConvertedValue value) => '「${value.name}」→ ${_formatNumber(value.value)}').join('、')}',
            style: TextStyle(
              fontSize: 11.5,
              color: tea.textSecondary,
              height: 1.45,
            ),
          ),
        ],
        if (report.ambiguous.isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            '含义不明确（需先重命名或手动填写数值）：${report.ambiguous.take(6).map((FacetAmbiguousEntry entry) => '「${entry.name}」：${entry.reason}').join('；')}',
            style: TextStyle(fontSize: 11.5, color: tea.status, height: 1.45),
          ),
        ],
        if (report.unparseable.isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            '无法识别数值（转换后将停用，不会删除）：${report.unparseable.take(6).map((FacetUnparseableEntry entry) => '「${entry.name}」（${entry.assetCount} 张素材）').join('、')}',
            style: TextStyle(
              fontSize: 11.5,
              color: tea.textSecondary,
              height: 1.45,
            ),
          ),
        ],
        if (report.conflicts.isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            '同一素材存在多个数值（需先合并或重命名）：${report.conflicts.take(4).map((FacetConflictEntry entry) => '素材 #${entry.assetId}：${entry.candidates.map((FacetConflictCandidate candidate) => '${_formatNumber(candidate.value)}（${candidate.reviewState}）').join(' / ')}').join('；')}',
            style: TextStyle(fontSize: 11.5, color: tea.danger, height: 1.45),
          ),
        ],
        const SizedBox(height: 6),
        Text(
          '层级丢失 ${report.hierarchyLoss} 条 · 别名丢弃 ${report.aliasLoss} 条 · '
          '待确认的 AI 建议将拒绝 ${report.pendingRejected} 条。'
          '原标签会保留为已停用状态，不会直接删除数据。',
          style: TextStyle(fontSize: 11, color: tea.textTertiary, height: 1.45),
        ),
        if (report.blocked) ...<Widget>[
          const SizedBox(height: 8),
          const SettingsHint(
            '存在冲突或歧义时后端会拒绝执行；请先处理以上条目，再重新预览转换。',
            tone: SettingsHintTone.danger,
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final FacetConversionReport? report = _report;
    final bool blocked = report?.blocked ?? true;
    final String executeLabel = _executing
        ? '转换中…'
        : report == null
        ? '确认转换'
        : blocked
        ? '存在冲突/歧义，先处理'
        : '确认转换（不可撤销）';
    return TeaDialog(
      key: const ValueKey<String>('facet-convert-dialog'),
      title: '转换为数值型 · 预览报告',
      description: '先预览标签数值识别结果；确认转换后才写库，此操作不可撤销。',
      maxWidth: 600,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (_loading)
            const SettingsHint('正在识别标签中的数值…')
          else if (_error != null)
            SettingsErrorBanner(
              key: const ValueKey<String>('facet-convert-error'),
              error: _error!,
              title: '转换分面类型失败',
              onRetry: _load,
              retryLabel: '重新预览',
            )
          else if (report != null) ...<Widget>[
            _reportBody(context, report),
            const SizedBox(height: 8),
            TeaBanner(
              tone: TeaBannerTone.danger,
              title: '不可撤销的类型转换',
              message: blocked
                  ? '当前存在冲突或歧义，不能执行转换；请先处理后再试。'
                  : '确认后该分面将转换为数值型，原标签保留为已停用状态，不会删除素材。',
            ),
          ],
          if (_error != null && _loading) const SizedBox.shrink(),
        ],
      ),
      actions: <Widget>[
        TeaButton(
          key: const ValueKey<String>('facet-convert-cancel'),
          label: '取消',
          onPressed: _executing ? null : () => Navigator.of(context).pop(false),
        ),
        TeaButton(
          key: const ValueKey<String>('facet-convert-execute'),
          label: executeLabel,
          variant: TeaButtonVariant.danger,
          onPressed: _loading || _executing || report == null || blocked
              ? null
              : _execute,
        ),
      ],
    );
  }
}
