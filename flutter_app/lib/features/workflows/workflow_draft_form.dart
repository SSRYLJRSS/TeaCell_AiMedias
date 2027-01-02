import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/widgets.dart';

import 'workflow_models.dart';

@immutable
class _DraftStep {
  const _DraftStep({required this.capability, this.dependsOn});

  final String capability;
  final int? dependsOn;

  _DraftStep copyWith({int? dependsOn, bool clearDependsOn = false}) {
    return _DraftStep(
      capability: capability,
      dependsOn: clearDependsOn ? null : (dependsOn ?? this.dependsOn),
    );
  }
}

@immutable
class _ParamDraft {
  const _ParamDraft({required this.required, required this.description});

  final bool required;
  final String description;
}

/// Workflow edit form: only the closed step catalog + parameter definitions.
///
/// There is deliberately no input for asset ID, real path, approval ref or
/// credential: the save payload is [WorkflowDraftInput] which serializes only
/// name/description/steps/parameters (`deny_unknown_fields` on the Rust side).
class WorkflowDraftForm extends StatefulWidget {
  const WorkflowDraftForm({
    super.key,
    required this.catalog,
    required this.initial,
    required this.submitLabel,
    required this.busy,
    required this.onSubmit,
    required this.onCancel,
    this.excluded = const <WorkflowExcludedStep>[],
    this.notes = const <String>[],
  });

  final List<WorkflowStepCatalogEntry> catalog;
  final WorkflowDraftInput initial;
  final String submitLabel;
  final bool busy;
  final Future<void> Function(WorkflowDraftInput draft) onSubmit;
  final VoidCallback onCancel;
  final List<WorkflowExcludedStep> excluded;
  final List<String> notes;

  @override
  State<WorkflowDraftForm> createState() => _WorkflowDraftFormState();
}

class _WorkflowDraftFormState extends State<WorkflowDraftForm> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  late List<_DraftStep> _steps;
  final Map<String, _ParamDraft> _params = <String, _ParamDraft>{};
  String? _addCapability;
  String? _formError;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initial.name);
    _description = TextEditingController(text: widget.initial.description);
    _steps = <_DraftStep>[
      for (final WorkflowStepInput step in widget.initial.steps)
        _DraftStep(capability: step.capability, dependsOn: step.dependsOn),
    ];
    for (final WorkflowParameterInput parameter in widget.initial.parameters) {
      _params[parameter.key] = _ParamDraft(
        required: parameter.required,
        description: parameter.description,
      );
    }
    _addCapability = _firstUnusedCapability();
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  WorkflowStepCatalogEntry? _entryFor(String capability) {
    for (final WorkflowStepCatalogEntry entry in widget.catalog) {
      if (entry.capability == capability) return entry;
    }
    return null;
  }

  String _labelFor(String capability) {
    return _entryFor(capability)?.label ?? capability;
  }

  String? _firstUnusedCapability() {
    final Set<String> used = <String>{
      for (final _DraftStep step in _steps) step.capability,
    };
    for (final WorkflowStepCatalogEntry entry in widget.catalog) {
      if (!used.contains(entry.capability)) return entry.capability;
    }
    return null;
  }

  List<WorkflowStepCatalogEntry> _availableCatalog() {
    final Set<String> used = <String>{
      for (final _DraftStep step in _steps) step.capability,
    };
    return <WorkflowStepCatalogEntry>[
      for (final WorkflowStepCatalogEntry entry in widget.catalog)
        if (!used.contains(entry.capability)) entry,
    ];
  }

  void _addStep() {
    final String? capability = _addCapability;
    if (capability == null || capability.isEmpty) return;
    setState(() {
      _steps = <_DraftStep>[
        ..._steps,
        _DraftStep(capability: capability),
      ];
      _addCapability = _firstUnusedCapability();
      _formError = null;
    });
  }

  void _removeStep(int index) {
    setState(() {
      final List<_DraftStep> next = <_DraftStep>[..._steps];
      next.removeAt(index);
      _steps = <_DraftStep>[
        for (int i = 0; i < next.length; i++)
          _DraftStep(
            capability: next[i].capability,
            dependsOn: _remapDependencyAfterRemove(
              next[i].dependsOn,
              removed: index,
              newIndex: i,
            ),
          ),
      ];
      _addCapability ??= _firstUnusedCapability();
    });
  }

  int? _remapDependencyAfterRemove(
    int? dependsOn, {
    required int removed,
    required int newIndex,
  }) {
    if (dependsOn == null) return null;
    if (dependsOn == removed) return null;
    final int shifted = dependsOn > removed ? dependsOn - 1 : dependsOn;
    return shifted >= newIndex ? null : shifted;
  }

  void _moveStep(int index, int delta) {
    final int target = index + delta;
    if (target < 0 || target >= _steps.length) return;
    setState(() {
      final List<_DraftStep> next = <_DraftStep>[..._steps];
      final _DraftStep moving = next.removeAt(index);
      next.insert(target, moving);
      _steps = <_DraftStep>[
        for (int i = 0; i < next.length; i++)
          _DraftStep(
            capability: next[i].capability,
            dependsOn: _remapDependencyAfterMove(
              next[i].dependsOn,
              index: i,
              from: index,
              to: target,
            ),
          ),
      ];
    });
  }

  int? _remapDependencyAfterMove(
    int? dependsOn, {
    required int index,
    required int from,
    required int to,
  }) {
    if (dependsOn == null) return null;
    int next = dependsOn;
    if (next == from) {
      next = to;
    } else if (next == to) {
      next = from;
    }
    // A dependency must point to an earlier step; clear it rather than submit
    // a forward dependency the backend would reject.
    if (next >= index) return null;
    return next;
  }

  void _setDependsOn(int index, int? value) {
    setState(() {
      _steps = <_DraftStep>[
        for (int i = 0; i < _steps.length; i++)
          if (i == index)
            _DraftStep(capability: _steps[i].capability, dependsOn: value)
          else
            _steps[i],
      ];
    });
  }

  Future<void> _submit() async {
    final String name = _name.text.trim();
    final String description = _description.text.trim();
    if (name.isEmpty) {
      setState(() {
        _formError = '请填写流程名称。';
      });
      return;
    }
    if (_steps.isEmpty) {
      setState(() {
        _formError = '至少添加一个步骤。';
      });
      return;
    }
    final List<WorkflowParameterDefinition> available = parametersForSteps(
      widget.catalog,
      _steps.map((_DraftStep step) => step.capability),
    );
    final WorkflowDraftInput draft = WorkflowDraftInput(
      name: name,
      description: description,
      steps: <WorkflowStepInput>[
        for (final _DraftStep step in _steps)
          WorkflowStepInput(
            capability: step.capability,
            dependsOn: step.dependsOn,
          ),
      ],
      parameters: <WorkflowParameterInput>[
        for (final WorkflowParameterDefinition parameter in available)
          WorkflowParameterInput(
            key: parameter.key,
            required: _params[parameter.key]?.required ?? parameter.required,
            description:
                _params[parameter.key]?.description ?? parameter.description,
          ),
      ],
    );
    setState(() {
      _formError = null;
    });
    await widget.onSubmit(draft);
  }

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final List<String> capabilities = <String>[
      for (final _DraftStep step in _steps) step.capability,
    ];
    final List<WorkflowParameterDefinition> available = parametersForSteps(
      widget.catalog,
      capabilities,
    );
    final String? taggingWarning = workflowTaggingWarningForCapabilities(
      capabilities,
    );
    final String? excludedText = widget.excluded.isEmpty
        ? null
        : '以下步骤无法保存为常用流程：'
              '${widget.excluded.map((WorkflowExcludedStep e) => e.capability).join('、')}。'
              '${widget.excluded.first.reason}';
    final List<WorkflowStepCatalogEntry> availableCatalog = _availableCatalog();
    if (availableCatalog.isNotEmpty &&
        !availableCatalog.any(
          (WorkflowStepCatalogEntry entry) => entry.capability == _addCapability,
        )) {
      _addCapability = availableCatalog.first.capability;
    }
    final bool canSubmit =
        _name.text.trim().isNotEmpty && _steps.isNotEmpty && !widget.busy;

    return Column(
      key: const Key('workflow-form'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '常用流程只保存「允许的步骤 + 参数定义」，不保存这次的素材、目录授权、'
          '批准或密钥；表单里也没有素材 ID、真实路径、批准引用或凭据输入框。',
          style: teaTextStyle(
            context,
            fontSize: 11,
            color: tea.textTertiary,
            height: 1.4,
          ),
        ),
        if (excludedText != null) ...<Widget>[
          const SizedBox(height: 6),
          Container(
            key: const Key('workflow-form-excluded'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: tea.statusSoft,
              borderRadius: BorderRadius.circular(tea.radiusControl),
              border: Border.all(color: tea.status),
            ),
            child: Text(
              excludedText,
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.textSecondary,
                height: 1.4,
              ),
            ),
          ),
        ],
        if (widget.notes.isNotEmpty) ...<Widget>[
          const SizedBox(height: 6),
          for (final String note in widget.notes)
            Text(
              '· $note',
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.textSecondary,
                height: 1.4,
              ),
            ),
        ],
        const SizedBox(height: 8),
        TeaInput(
          key: const Key('workflow-form-name'),
          controller: _name,
          label: '流程名称',
          enabled: !widget.busy,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        TeaInput(
          key: const Key('workflow-form-description'),
          controller: _description,
          label: '说明（可选）',
          maxLines: 2,
          enabled: !widget.busy,
        ),
        const SizedBox(height: 10),
        Text(
          '步骤（只能从受控目录选择）',
          style: teaTextStyle(
            context,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: tea.textSecondary,
            height: 1.35,
          ),
        ),
        if (_steps.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '还没有步骤：请从受控目录添加。',
              key: const Key('workflow-form-steps-empty'),
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.textTertiary,
                height: 1.4,
              ),
            ),
          )
        else
          for (int index = 0; index < _steps.length; index++) ...<Widget>[
            const SizedBox(height: 6),
            Container(
              key: Key('workflow-form-step-$index'),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: tea.surface,
                borderRadius: BorderRadius.circular(tea.radiusControl),
                border: Border.all(color: tea.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '第 ${index + 1} 步 · ${_labelFor(_steps[index].capability)}',
                          style: teaTextStyle(
                            context,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: tea.text,
                            height: 1.35,
                          ),
                        ),
                      ),
                      TeaButton(
                        key: Key('workflow-form-step-up-$index'),
                        label: '上移',
                        variant: TeaButtonVariant.ghost,
                        size: TeaButtonSize.small,
                        onPressed: widget.busy || index == 0
                            ? null
                            : () => _moveStep(index, -1),
                      ),
                      TeaButton(
                        key: Key('workflow-form-step-down-$index'),
                        label: '下移',
                        variant: TeaButtonVariant.ghost,
                        size: TeaButtonSize.small,
                        onPressed:
                            widget.busy || index == _steps.length - 1
                            ? null
                            : () => _moveStep(index, 1),
                      ),
                      TeaButton(
                        key: Key('workflow-form-step-remove-$index'),
                        label: '移除',
                        variant: TeaButtonVariant.ghost,
                        size: TeaButtonSize.small,
                        onPressed: widget.busy
                            ? null
                            : () => _removeStep(index),
                      ),
                    ],
                  ),
                  if (index > 0) ...<Widget>[
                    const SizedBox(height: 4),
                    Row(
                      children: <Widget>[
                        Text(
                          '依赖',
                          style: teaTextStyle(
                            context,
                            fontSize: 11,
                            color: tea.textSecondary,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<int?>(
                              key: Key('workflow-form-step-depends-$index'),
                              value: _steps[index].dependsOn,
                              isExpanded: true,
                              dropdownColor: tea.surfaceRaised,
                              style: teaTextStyle(
                                context,
                                fontSize: 11,
                                color: tea.text,
                                height: 1.35,
                              ),
                              items: <DropdownMenuItem<int?>>[
                                const DropdownMenuItem<int?>(
                                  value: null,
                                  child: Text('无依赖'),
                                ),
                                for (int i = 0; i < index; i++)
                                  DropdownMenuItem<int?>(
                                    value: i,
                                    child: Text('依赖第 ${i + 1} 步'),
                                  ),
                              ],
                              onChanged: widget.busy
                                  ? null
                                  : (int? value) => _setDependsOn(index, value),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (_entryFor(_steps[index].capability)?.warning != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      _entryFor(_steps[index].capability)!.warning!,
                      style: teaTextStyle(
                        context,
                        fontSize: 11,
                        color: tea.status,
                        height: 1.4,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            Expanded(
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  key: const Key('workflow-form-add-step-select'),
                  value: availableCatalog.isEmpty ? null : _addCapability,
                  isExpanded: true,
                  dropdownColor: tea.surfaceRaised,
                  style: teaTextStyle(
                    context,
                    fontSize: 12,
                    color: tea.text,
                    height: 1.35,
                  ),
                  hint: Text(
                    '从受控目录选择步骤',
                    style: teaTextStyle(
                      context,
                      fontSize: 12,
                      color: tea.textTertiary,
                      height: 1.35,
                    ),
                  ),
                  items: <DropdownMenuItem<String>>[
                    for (final WorkflowStepCatalogEntry entry
                        in availableCatalog)
                      DropdownMenuItem<String>(
                        value: entry.capability,
                        child: Text(entry.label),
                      ),
                  ],
                  onChanged: widget.busy
                      ? null
                      : (String? value) {
                          setState(() {
                            _addCapability = value;
                          });
                        },
                ),
              ),
            ),
            const SizedBox(width: 8),
            TeaButton(
              key: const Key('workflow-form-add-step'),
              label: '添加步骤',
              variant: TeaButtonVariant.secondary,
              size: TeaButtonSize.small,
              onPressed:
                  widget.busy || availableCatalog.isEmpty ? null : _addStep,
            ),
          ],
        ),
        if (taggingWarning != null) ...<Widget>[
          const SizedBox(height: 8),
          Container(
            key: const Key('workflow-form-tagging-warning'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: tea.statusSoft,
              borderRadius: BorderRadius.circular(tea.radiusControl),
              border: Border.all(color: tea.status),
            ),
            child: Text(
              taggingWarning,
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.textSecondary,
                height: 1.4,
              ),
            ),
          ),
        ],
        const SizedBox(height: 10),
        Text(
          '参数定义（模板只保存「要填什么」，不保存本次的具体值）',
          style: teaTextStyle(
            context,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: tea.textSecondary,
            height: 1.35,
          ),
        ),
        if (available.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '当前步骤不需要额外参数；复用时仍会在新的审批里重新解析素材与目录。',
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.textSecondary,
                height: 1.4,
              ),
            ),
          )
        else
          for (final WorkflowParameterDefinition parameter in available)
            Padding(
              key: Key('workflow-form-param-${parameter.key}'),
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          parameter.label,
                          style: teaTextStyle(
                            context,
                            fontSize: 12,
                            color: tea.text,
                            height: 1.35,
                          ),
                        ),
                      ),
                      Text(
                        '必填',
                        style: teaTextStyle(
                          context,
                          fontSize: 11,
                          color: tea.textSecondary,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(width: 6),
                      TeaSwitch(
                        key: Key('workflow-form-param-required-${parameter.key}'),
                        value:
                            _params[parameter.key]?.required ??
                            parameter.required,
                        enabled: !widget.busy,
                        semanticLabel: '${parameter.label} 必填',
                        onChanged: (bool value) {
                          setState(() {
                            _params[parameter.key] = _ParamDraft(
                              required: value,
                              description:
                                  _params[parameter.key]?.description ??
                                  parameter.description,
                            );
                          });
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  TeaInput(
                    key: Key('workflow-form-param-desc-${parameter.key}'),
                    initialValue:
                        _params[parameter.key]?.description ??
                        parameter.description,
                    label: '${parameter.label} 说明',
                    maxLines: 2,
                    maxLength: 256,
                    enabled: !widget.busy,
                    onChanged: (String value) {
                      _params[parameter.key] = _ParamDraft(
                        required:
                            _params[parameter.key]?.required ??
                            parameter.required,
                        description: value,
                      );
                    },
                  ),
                ],
              ),
            ),
        const SizedBox(height: 8),
        if (_formError != null)
          Semantics(
            liveRegion: true,
            child: Text(
              _formError!,
              key: const Key('workflow-form-error'),
              style: teaTextStyle(
                context,
                fontSize: 11,
                color: tea.danger,
                height: 1.4,
              ),
            ),
          ),
        if (!canSubmit && _steps.isEmpty)
          Text(
            '至少添加一个步骤后才能保存。',
            key: const Key('workflow-form-needs-step'),
            style: teaTextStyle(
              context,
              fontSize: 11,
              color: tea.textTertiary,
              height: 1.4,
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.end,
          children: <Widget>[
            TeaButton(
              key: const Key('workflow-form-cancel'),
              label: '取消',
              variant: TeaButtonVariant.secondary,
              size: TeaButtonSize.small,
              onPressed: widget.busy ? null : widget.onCancel,
            ),
            TeaButton(
              key: const Key('workflow-form-submit'),
              label: widget.busy ? '正在保存…' : widget.submitLabel,
              variant: TeaButtonVariant.primary,
              size: TeaButtonSize.small,
              onPressed: canSubmit ? _submit : null,
            ),
          ],
        ),
      ],
    );
  }
}
