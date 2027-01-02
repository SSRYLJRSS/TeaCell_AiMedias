import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/prefs/ui_prefs_provider.dart';
import '../../../core/theme/tea_theme.dart';
import '../../../core/widgets/tea_banner.dart';
import '../../../core/widgets/tea_button.dart';
import '../../../core/widgets/tea_dialog.dart';
import '../../../core/widgets/tea_input.dart';
import '../settings_gateway.dart';
import '../settings_models.dart';
import '../settings_widgets.dart';

class _ResetOption {
  const _ResetOption(this.key, this.label, this.description);

  final String key;
  final String label;
  final String description;
}

const List<_ResetOption> _resetOptions = <_ResetOption>[
  _ResetOption('assets', '素材库记录', '删除素材的数据库记录（不删除磁盘原文件）。'),
  _ResetOption('assetFiles', '原始文件', '删除总仓内原始文件，不可恢复；删除失败的记录会保留供重试。'),
  _ResetOption('exportTasks', '导出任务记录', '清除导出任务的历史记录。'),
  _ResetOption(
    'tags',
    '标签与分类',
    '删除标签、分类与别名；并同步删除 ui_prefs.json（其中 5 项界面偏好一并清除）。',
  ),
  _ResetOption('aiTasks', 'AI 打标任务记录', '清除打标批次、建议与审核记录。'),
  _ResetOption('aiConnections', 'AI 服务连接与系统凭据', '删除连接配置、用途绑定与对应的系统凭据项。'),
  _ResetOption(
    'preferences',
    '界面偏好（ui_prefs.json）',
    '清除 ui_prefs.json 中全部 5 项本地偏好：面板宽度、超级搜索条件、超级搜索最近字段、手工入库工作台引用、悬浮助手位置；并同步删除 ui_prefs.json。',
  ),
  _ResetOption(
    'searchState',
    '搜索条件与最近字段',
    '清除超级搜索计划与最近字段；并同步删除 ui_prefs.json（其中 5 项界面偏好一并清除）。',
  ),
  _ResetOption('caches', '缓存文件', '删除缩略图、预览与视频代理等派生缓存。'),
  _ResetOption('logs', '诊断日志', '删除诊断日志文件。'),
];

bool _fieldValue(ResetSelection selection, String key) {
  switch (key) {
    case 'assets':
      return selection.assets;
    case 'assetFiles':
      return selection.assetFiles;
    case 'exportTasks':
      return selection.exportTasks;
    case 'tags':
      return selection.tags;
    case 'aiTasks':
      return selection.aiTasks;
    case 'aiConnections':
      return selection.aiConnections;
    case 'preferences':
      return selection.preferences;
    case 'searchState':
      return selection.searchState;
    case 'caches':
      return selection.caches;
    case 'logs':
      return selection.logs;
  }
  return false;
}

ResetSelection _withField(ResetSelection selection, String key, bool value) {
  switch (key) {
    case 'assets':
      return selection.copyWith(assets: value);
    case 'assetFiles':
      return selection.copyWith(assetFiles: value);
    case 'exportTasks':
      return selection.copyWith(exportTasks: value);
    case 'tags':
      return selection.copyWith(tags: value);
    case 'aiTasks':
      return selection.copyWith(aiTasks: value);
    case 'aiConnections':
      return selection.copyWith(aiConnections: value);
    case 'preferences':
      return selection.copyWith(preferences: value);
    case 'searchState':
      return selection.copyWith(searchState: value);
    case 'caches':
      return selection.copyWith(caches: value);
    case 'logs':
      return selection.copyWith(logs: value);
  }
  return selection;
}

/// 备份与重置（R-72、R-64；ui_prefs.json 经 F5 偏好契约删除）。
///
/// 恢复备份与重置数据都是两段确认；涉及原始文件/全选时还需输入确认短语。
/// 重置成功后才清理本地偏好；若 ui_prefs.json 删除失败会如实报错而不是假成功。
class BackupResetSection extends ConsumerStatefulWidget {
  const BackupResetSection({
    super.key,
    required this.gateway,
    required this.writesLocked,
    required this.onDataChanged,
  });

  final SettingsGateway gateway;
  final bool writesLocked;
  final Future<void> Function() onDataChanged;

  @override
  ConsumerState<BackupResetSection> createState() => _BackupResetSectionState();
}

class _BackupResetSectionState extends ConsumerState<BackupResetSection> {
  ResetSelection _selection = const ResetSelection();
  ResetReport? _resetReport;
  String? _prefsClearError;
  Object? _actionError;
  String _actionTitle = '操作未完成';
  String? _notice;
  bool _backupBusy = false;
  bool _restoreBusy = false;
  bool _resetBusy = false;
  bool _openingDir = false;

  bool get _busy => _backupBusy || _restoreBusy || _resetBusy || _openingDir;

  void _fail(String title, Object error) {
    if (!mounted) return;
    setState(() {
      _actionError = error;
      _actionTitle = title;
      _notice = null;
    });
  }

  void _clearFeedback() {
    _actionError = null;
    _notice = null;
    _prefsClearError = null;
    _resetReport = null;
  }

  String _backupFileName() {
    final DateTime now = DateTime.now();
    String two(int value) => value.toString().padLeft(2, '0');
    return 'library-backup-${now.year}${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}.db';
  }

  Future<void> _backup() async {
    if (widget.writesLocked || _busy) return;
    setState(() {
      _backupBusy = true;
      _clearFeedback();
    });
    try {
      final String? target = await widget.gateway.saveFile(
        title: '备份数据库',
        defaultPath: _backupFileName(),
        extensions: const <String>['db'],
      );
      if (!mounted) return;
      if (target == null || target.isEmpty) {
        setState(() {
          _backupBusy = false;
          _notice = '已取消备份。';
        });
        return;
      }
      await widget.gateway.backupDb(target);
      if (!mounted) return;
      setState(() {
        _backupBusy = false;
        _notice = '已备份数据库到 $target。';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _backupBusy = false);
      _fail('备份失败', error);
    }
  }

  Future<void> _restore() async {
    if (widget.writesLocked || _busy) return;
    setState(() {
      _restoreBusy = true;
      _clearFeedback();
    });
    try {
      final List<String> picked = await widget.gateway.pickFiles(
        title: '选择数据库备份',
        extensions: const <String>['db'],
      );
      if (!mounted) return;
      if (picked.isEmpty) {
        setState(() {
          _restoreBusy = false;
          _notice = '已取消选择备份文件。';
        });
        return;
      }
      final String source = picked.first;
      final bool? confirmed = await showTeaDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) =>
            _RestoreConfirmDialog(source: source),
      );
      if (confirmed != true || !mounted) {
        if (mounted) {
          setState(() {
            _restoreBusy = false;
            _notice = '已取消恢复备份。';
          });
        }
        return;
      }
      await widget.gateway.restoreDb(source);
      if (!mounted) return;
      setState(() {
        _restoreBusy = false;
        _notice = '已开始恢复：应用即将重启。恢复后请重新核验总仓；恢复前的目录授权与未完成计划已失效。';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _restoreBusy = false);
      _fail('恢复备份失败', error);
    }
  }

  Future<void> _openDataDir() async {
    if (_openingDir) return;
    setState(() {
      _openingDir = true;
      _clearFeedback();
    });
    try {
      await widget.gateway.openDataDir();
      if (!mounted) return;
      setState(() => _openingDir = false);
    } catch (error) {
      if (!mounted) return;
      setState(() => _openingDir = false);
      _fail('打开数据目录失败', error);
    }
  }

  Future<void> _reset() async {
    if (widget.writesLocked || _busy || !_selection.any) return;
    final ResetSelection selection = _selection;
    final bool? confirmed = await showTeaDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) =>
          _ResetConfirmDialog(selection: selection),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _resetBusy = true;
      _clearFeedback();
    });
    try {
      final ResetReport report = await widget.gateway.resetAppData(selection);
      if (!mounted) return;
      String? prefsError;
      if (selection.clearsUiPrefs) {
        try {
          // Ensure the F5 preferences notifier has loaded so clearPreferences
          // can delete `<dataDir>/ui_prefs.json` and reset memory to defaults.
          await ref.read(uiPrefsProvider.future);
          await ref.read(uiPrefsProvider.notifier).clearPreferences();
        } catch (error) {
          prefsError = describeSettingsError(error);
        }
      }
      if (!mounted) return;
      setState(() {
        _resetBusy = false;
        if (prefsError != null) {
          _resetReport = null;
          _notice = null;
          _prefsClearError = prefsError;
        } else {
          _prefsClearError = null;
          _resetReport = report;
          _notice = '重置完成。';
        }
      });
      await widget.onDataChanged();
    } catch (error) {
      if (!mounted) return;
      setState(() => _resetBusy = false);
      _fail('重置数据失败', error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final int selectedCount = _resetOptions
        .where((option) => _fieldValue(_selection, option.key))
        .length;
    return SettingsSection(
      key: const ValueKey<String>('settings-backup-section'),
      title: '备份与重置',
      description:
          '备份数据库到指定文件；从备份恢复会校验并保留旧库副本，完成后应用重启。'
          '重置按分类清除数据，原始文件与界面偏好（ui_prefs.json）都有明确处理；危险操作需要两段确认。',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (_actionError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SettingsErrorBanner(
                key: const ValueKey<String>('backup-action-error'),
                error: _actionError!,
                title: _actionTitle,
              ),
            ),
          if (_prefsClearError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SettingsNoticeBanner(
                key: const ValueKey<String>('reset-prefs-clear-error'),
                tone: TeaBannerTone.danger,
                title: '本地偏好清理失败',
                message:
                    '已执行重置，但删除 ui_prefs.json 失败：$_prefsClearError。'
                    '请重启应用后重试，或手动检查数据目录中的 ui_prefs.json。',
              ),
            ),
          if (_resetReport != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SettingsSuccessBanner(
                key: const ValueKey<String>('reset-report'),
                title: '重置完成',
                message: _resetReport!.summary,
              ),
            ),
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SettingsNoticeBanner(
                key: const ValueKey<String>('backup-notice'),
                message: _notice!,
              ),
            ),
          SettingsCard(
            key: const ValueKey<String>('backup-card'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  '数据库备份与恢复',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tea.text,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '备份只包含数据库，不包含原始素材文件。恢复前会校验备份并保留旧库副本；'
                  '恢复后应用重启，恢复前的目录授权与未完成计划全部失效，需要重新核验总仓。',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tea.textSecondary,
                    height: 1.5,
                  ),
                ),
                if (widget.writesLocked)
                  const SettingsHint(
                    '总仓维护中：备份与恢复已暂停，避免捕获到半迁移数据库状态。',
                    tone: SettingsHintTone.status,
                  ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    TeaButton(
                      key: const ValueKey<String>('backup-button'),
                      label: _backupBusy ? '备份中…' : '备份数据库…',
                      size: TeaButtonSize.small,
                      onPressed: widget.writesLocked || _busy ? null : _backup,
                    ),
                    TeaButton(
                      key: const ValueKey<String>('restore-pick-button'),
                      label: _restoreBusy ? '恢复中…' : '从备份恢复…',
                      size: TeaButtonSize.small,
                      variant: TeaButtonVariant.secondary,
                      onPressed: widget.writesLocked || _busy ? null : _restore,
                    ),
                    TeaButton(
                      key: const ValueKey<String>('open-data-dir-button'),
                      label: _openingDir ? '打开中…' : '打开数据目录',
                      size: TeaButtonSize.small,
                      variant: TeaButtonVariant.ghost,
                      onPressed: _openingDir ? null : _openDataDir,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SettingsCard(
            key: const ValueKey<String>('reset-card'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  '重置数据',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tea.text,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '勾选要清除的分类。重置不可恢复；涉及原始文件或全选时需要输入确认短语。'
                  '勾选「界面偏好」「标签与分类」或「搜索条件与最近字段」时，会经 F5 偏好契约同步删除 ui_prefs.json，'
                  '并清除其中 5 项本地偏好（面板宽度、超级搜索条件与最近字段、手工入库工作台引用、悬浮助手位置）；'
                  '只勾选其他分类不会删除该文件。',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tea.textSecondary,
                    height: 1.5,
                  ),
                ),
                if (widget.writesLocked)
                  const SettingsHint(
                    '总仓维护中：重置数据已暂停；只读查看仍可用。',
                    tone: SettingsHintTone.status,
                  ),
                const SizedBox(height: 8),
                SettingsCheckOption(
                  key: const ValueKey<String>('reset-select-all'),
                  label: '全选（恢复出厂设置）',
                  description: '勾选全部 10 类数据；需要输入「恢复出厂设置」确认。',
                  value: _selection.allSelected,
                  enabled: !widget.writesLocked && !_busy,
                  onChanged: (bool next) => setState(() {
                    _selection = next
                        ? ResetSelection.all()
                        : const ResetSelection();
                    _clearFeedback();
                  }),
                ),
                const SizedBox(height: 6),
                LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    final double width = constraints.maxWidth >= 560
                        ? (constraints.maxWidth - 12) / 2
                        : constraints.maxWidth;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 2,
                      children: <Widget>[
                        for (final _ResetOption option in _resetOptions)
                          SizedBox(
                            width: width,
                            child: SettingsCheckOption(
                              key: ValueKey<String>(
                                'reset-option-${option.key}',
                              ),
                              label: option.label,
                              description: option.description,
                              value: _fieldValue(_selection, option.key),
                              enabled: !widget.writesLocked && !_busy,
                              onChanged: (bool next) => setState(() {
                                _selection = _withField(
                                  _selection,
                                  option.key,
                                  next,
                                );
                                _clearFeedback();
                              }),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                if (_selection.destructive)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TeaBanner(
                      key: const ValueKey<String>('reset-destructive-warning'),
                      tone: TeaBannerTone.danger,
                      title: '高风险：将删除原始文件',
                      message: _selection.allSelected
                          ? '已全选：原始文件会被永久删除，无法恢复。最终确认需输入「恢复出厂设置」。'
                          : '已勾选「原始文件」：将永久删除总仓内原始文件，无法恢复。最终确认需输入「删除原文件」。',
                    ),
                  ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    TeaButton(
                      key: const ValueKey<String>('reset-run-button'),
                      label: _resetBusy ? '重置中…' : '重置所选数据…',
                      variant: TeaButtonVariant.danger,
                      onPressed: widget.writesLocked || _busy || !_selection.any
                          ? null
                          : _reset,
                    ),
                    SettingsHint(
                      _selection.any ? '已选 $selectedCount 类数据' : '请至少勾选一类数据',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RestoreConfirmDialog extends StatefulWidget {
  const _RestoreConfirmDialog({required this.source});

  final String source;

  @override
  State<_RestoreConfirmDialog> createState() => _RestoreConfirmDialogState();
}

class _RestoreConfirmDialogState extends State<_RestoreConfirmDialog> {
  int _stage = 1;

  @override
  Widget build(BuildContext context) {
    if (_stage == 1) {
      return TeaDialog(
        title: '恢复数据库备份',
        description:
            '将用以下备份覆盖当前数据库：\n${widget.source}\n\n'
            '恢复前会保留旧库副本；恢复完成后应用会重启。恢复前的目录授权与未完成计划将失效，'
            '需要重新核验总仓。',
        actions: <Widget>[
          TeaButton(
            key: const ValueKey<String>('restore-cancel-button'),
            label: '取消',
            onPressed: () => Navigator.of(context).pop(false),
          ),
          TeaButton(
            key: const ValueKey<String>('restore-confirm-1'),
            label: '我已知晓，继续',
            variant: TeaButtonVariant.primary,
            onPressed: () => setState(() => _stage = 2),
          ),
        ],
      );
    }
    return TeaDialog(
      title: '最终确认恢复',
      description: '恢复会替换当前数据库并重启应用；未保存的计划与当前会话将结束。请再次确认继续。',
      actions: <Widget>[
        TeaButton(
          key: const ValueKey<String>('restore-back-button'),
          label: '返回',
          onPressed: () => setState(() => _stage = 1),
        ),
        TeaButton(
          key: const ValueKey<String>('restore-confirm-2'),
          label: '开始恢复并重启',
          variant: TeaButtonVariant.danger,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

class _ResetConfirmDialog extends StatefulWidget {
  const _ResetConfirmDialog({required this.selection});

  final ResetSelection selection;

  @override
  State<_ResetConfirmDialog> createState() => _ResetConfirmDialogState();
}

class _ResetConfirmDialogState extends State<_ResetConfirmDialog> {
  final TextEditingController _phraseController = TextEditingController();
  int _stage = 1;

  @override
  void dispose() {
    _phraseController.dispose();
    super.dispose();
  }

  bool get _phraseMatches {
    final String? required = widget.selection.requiredPhrase;
    if (required == null) return true;
    return _phraseController.text.trim() == required;
  }

  @override
  Widget build(BuildContext context) {
    final List<String> labels = <String>[
      for (final _ResetOption option in _resetOptions)
        if (_fieldValue(widget.selection, option.key)) option.label,
    ];
    final String? phrase = widget.selection.requiredPhrase;
    if (_stage == 1) {
      return TeaDialog(
        title: '重置应用数据',
        description:
            '即将清除以下数据（共 ${labels.length} 类）：\n${labels.map((String item) => '· $item').join('\n')}\n\n'
            '${widget.selection.clearsUiPrefs ? '同时会删除 ui_prefs.json，并清除其中全部 5 项本地偏好（面板宽度、超级搜索条件与最近字段、手工入库工作台引用、悬浮助手位置）。\n\n' : ''}'
            '此操作不可恢复。${widget.selection.destructive ? '其中包含删除原始文件，无法找回。' : ''}',
        actions: <Widget>[
          TeaButton(
            key: const ValueKey<String>('reset-confirm-cancel'),
            label: '取消',
            onPressed: () => Navigator.of(context).pop(false),
          ),
          TeaButton(
            key: const ValueKey<String>('reset-confirm-1'),
            label: '继续',
            variant: TeaButtonVariant.danger,
            onPressed: () => setState(() => _stage = 2),
          ),
        ],
      );
    }
    return TeaDialog(
      title: '最终确认重置',
      description: widget.selection.destructive
          ? '最后确认：原始文件一旦删除无法恢复。请输入确认短语以继续。'
                '${widget.selection.clearsUiPrefs ? '\n\nui_prefs.json 也会被删除（包含面板宽度、超级搜索条件与最近字段、手工入库工作台引用、悬浮助手位置 5 项）。' : ''}'
          : '最后确认：所选数据将被清除，此操作不可恢复。'
                '${widget.selection.clearsUiPrefs ? '\n\nui_prefs.json 也会被删除（包含面板宽度、超级搜索条件与最近字段、手工入库工作台引用、悬浮助手位置 5 项）。' : ''}',
      actions: <Widget>[
        TeaButton(
          key: const ValueKey<String>('reset-confirm-back'),
          label: '返回',
          onPressed: () => setState(() => _stage = 1),
        ),
        TeaButton(
          key: const ValueKey<String>('reset-confirm-2'),
          label: '确认重置',
          variant: TeaButtonVariant.danger,
          onPressed: _phraseMatches
              ? () => Navigator.of(context).pop(true)
              : null,
        ),
      ],
      child: phrase == null
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                TeaInput(
                  key: const ValueKey<String>('reset-phrase-input'),
                  controller: _phraseController,
                  label: '请输入「$phrase」以确认',
                  helperText: '仅当输入完全一致时才能确认。',
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
    );
  }
}
