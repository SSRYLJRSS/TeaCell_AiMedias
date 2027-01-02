import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tea_theme.dart';
import '../../../core/widgets/tea_button.dart';
import '../../../core/widgets/tea_input.dart';
import '../settings_events.dart';
import '../settings_gateway.dart';
import '../settings_models.dart';
import '../settings_widgets.dart';

/// Ollama 托管（仅 Windows x64；调用方按 `PlatformCapabilities.managedOllama`
/// 决定是否挂载）。非托管平台即使误挂载也不订阅事件、不发任何管理命令。
class OllamaSection extends ConsumerStatefulWidget {
  const OllamaSection({
    super.key,
    required this.gateway,
    required this.managedOllama,
    required this.dataEpoch,
  });

  final SettingsGateway gateway;
  final bool managedOllama;
  final int dataEpoch;

  @override
  ConsumerState<OllamaSection> createState() => _OllamaSectionState();
}

class _OllamaSectionState extends ConsumerState<OllamaSection> {
  static const String _baseUrl = 'http://localhost:11434';

  final TextEditingController _modelController = TextEditingController();
  StreamSubscription<Map<String, Object?>>? _pullSubscription;
  StreamSubscription<Map<String, Object?>>? _installProgressSubscription;
  StreamSubscription<Map<String, Object?>>? _installLogSubscription;

  OllamaInstallStatus? _installStatus;
  OllamaRuntimeStatus? _runtimeStatus;
  List<OllamaDownloadSource> _sources = const <OllamaDownloadSource>[];
  List<OllamaLocalModel> _models = const <OllamaLocalModel>[];
  Object? _modelsError;
  bool _loading = true;
  Object? _loadError;

  String _sourceId = 'auto';
  bool _installing = false;
  bool _cancellingInstall = false;
  OllamaInstallProgress? _installProgress;
  final List<OllamaInstallLogLine> _installLogs = <OllamaInstallLogLine>[];
  Object? _installError;
  bool _serviceBusy = false;
  bool _pullBusy = false;
  String? _pullValidation;
  final Set<String> _pulling = <String>{};
  final Map<String, OllamaPullProgress> _pullProgress =
      <String, OllamaPullProgress>{};
  final Map<String, String> _pullErrors = <String, String>{};
  String? _confirmDeleteModel;
  Object? _actionError;
  String _actionTitle = '操作未完成';
  String? _notice;

  @override
  void initState() {
    super.initState();
    if (!widget.managedOllama) return;
    _subscribeEvents();
    unawaited(_load(showLoading: true));
  }

  @override
  void didUpdateWidget(covariant OllamaSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dataEpoch != widget.dataEpoch && widget.managedOllama) {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    unawaited(_pullSubscription?.cancel());
    unawaited(_installProgressSubscription?.cancel());
    unawaited(_installLogSubscription?.cancel());
    _pullSubscription = null;
    _installProgressSubscription = null;
    _installLogSubscription = null;
    _modelController.dispose();
    super.dispose();
  }

  void _subscribeEvents() {
    final SettingsEventSource? events = ref.read(settingsEventsProvider);
    if (events == null) return;
    _pullSubscription = events.ollamaPullProgress.listen(_onPullProgress);
    _installProgressSubscription = events.ollamaInstallProgress.listen(
      _onInstallProgress,
    );
    _installLogSubscription = events.ollamaInstallLog.listen(_onInstallLog);
  }

  void _onPullProgress(Map<String, Object?> json) {
    final OllamaPullProgress progress = OllamaPullProgress.fromJson(json);
    if (progress.model.isEmpty && progress.status.isEmpty) return;
    if (!mounted) return;
    setState(() {
      final String model = progress.model;
      if (model.isEmpty) return;
      _pullProgress[model] = progress;
      if (progress.error != null && progress.error!.isNotEmpty) {
        _pullErrors[model] = progress.error!;
        _pulling.remove(model);
      } else if (progress.done) {
        _pulling.remove(model);
        _notice = '模型 $model 拉取完成。';
      } else {
        _pulling.add(model);
      }
    });
    if (progress.done ||
        (progress.error != null && progress.error!.isNotEmpty)) {
      unawaited(_reloadModels());
    }
  }

  void _onInstallProgress(Map<String, Object?> json) {
    if (!mounted) return;
    final OllamaInstallProgress progress = OllamaInstallProgress.fromJson(json);
    setState(() => _installProgress = progress);
  }

  void _onInstallLog(Map<String, Object?> json) {
    if (!mounted) return;
    final OllamaInstallLogLine line = OllamaInstallLogLine.fromJson(json);
    if (line.msg.isEmpty) return;
    setState(() {
      _installLogs.add(line);
      if (_installLogs.length > 80) {
        _installLogs.removeRange(0, _installLogs.length - 80);
      }
    });
  }

  Future<void> _load({bool showLoading = false}) async {
    if (!widget.managedOllama) return;
    if (showLoading && mounted) setState(() => _loading = true);
    try {
      final OllamaInstallStatus install = await widget.gateway
          .ollamaInstallStatus();
      final OllamaRuntimeStatus runtime = await widget.gateway
          .ollamaRuntimeStatus();
      final List<OllamaDownloadSource> sources = await widget.gateway
          .ollamaListSources();
      List<OllamaLocalModel> models = const <OllamaLocalModel>[];
      Object? modelsError;
      if (install.installed) {
        try {
          models = await widget.gateway.ollamaListLocalModels(_baseUrl);
        } catch (error) {
          modelsError = error;
        }
      }
      if (!mounted) return;
      setState(() {
        _installStatus = install;
        _runtimeStatus = runtime;
        _sources = sources;
        _models = models;
        _modelsError = modelsError;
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

  Future<void> _reloadModels() async {
    if (!widget.managedOllama) return;
    try {
      final List<OllamaLocalModel> models = await widget.gateway
          .ollamaListLocalModels(_baseUrl);
      if (!mounted) return;
      setState(() {
        _models = models;
        _modelsError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _modelsError = error);
    }
  }

  void _fail(String title, Object error) {
    if (!mounted) return;
    setState(() {
      _actionError = error;
      _actionTitle = title;
      _notice = null;
    });
  }

  Future<void> _install() async {
    if (_installing) return;
    setState(() {
      _installing = true;
      _installError = null;
      _installProgress = null;
      _installLogs.clear();
      _actionError = null;
      _notice = null;
    });
    try {
      await widget.gateway.ollamaDownloadInstall(preferredSourceId: _sourceId);
      if (!mounted) return;
      setState(() {
        _installing = false;
        _notice = 'Ollama 安装完成，服务已就绪。';
      });
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _installing = false;
        if (settingsErrorCode(error) == 'CANCELLED') {
          _notice = '已取消安装。';
        } else {
          _installError = error;
        }
      });
    }
  }

  Future<void> _cancelInstall() async {
    if (_cancellingInstall) return;
    setState(() => _cancellingInstall = true);
    try {
      final bool cancelled = await widget.gateway.ollamaCancelInstall();
      if (!mounted) return;
      setState(() {
        _cancellingInstall = false;
        _notice = cancelled ? '已请求取消安装下载。' : '当前没有正在进行的安装。';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _cancellingInstall = false);
      setState(() => _installError = error);
    }
  }

  Future<void> _startOrStop({required bool start}) async {
    if (_serviceBusy) return;
    setState(() {
      _serviceBusy = true;
      _actionError = null;
      _notice = null;
    });
    try {
      if (start) {
        await widget.gateway.ollamaStartService();
      } else {
        await widget.gateway.ollamaStopService();
      }
      if (!mounted) return;
      setState(() {
        _serviceBusy = false;
        _notice = start ? 'Ollama 服务已就绪。' : 'Ollama 服务已停止（模型已释放）。';
      });
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() => _serviceBusy = false);
      _fail(start ? '启动服务失败' : '停止服务失败', error);
    }
  }

  Future<void> _pull() async {
    if (_pullBusy) return;
    final String model = _modelController.text.trim();
    if (model.isEmpty) {
      setState(() => _pullValidation = '请先填写要拉取的模型名称。');
      return;
    }
    setState(() {
      _pullBusy = true;
      _pullValidation = null;
      _pullErrors.remove(model);
      _pullProgress.remove(model);
      _pulling.add(model);
      _actionError = null;
      _notice = null;
    });
    try {
      await widget.gateway.ollamaPull(baseUrl: _baseUrl, model: model);
      if (!mounted) return;
      setState(() => _pullBusy = false);
      await _reloadModels();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _pullBusy = false;
        _pulling.remove(model);
        _pullErrors[model] = describeSettingsError(error);
      });
      if (isUnsupportedError(error)) {
        _fail('拉取模型失败', error);
      }
    }
  }

  Future<void> _deleteModel(String model) async {
    setState(() {
      _actionError = null;
      _notice = null;
    });
    try {
      await widget.gateway.ollamaDeleteModel(baseUrl: _baseUrl, model: model);
      if (!mounted) return;
      setState(() {
        _confirmDeleteModel = null;
        _notice = '已删除模型 $model。';
      });
      await _reloadModels();
    } catch (error) {
      if (!mounted) return;
      setState(() => _confirmDeleteModel = null);
      _fail('删除模型失败', error);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 非托管平台绝不渲染任何托管入口（X-06 第二重保护）。
    if (!widget.managedOllama) return const SizedBox.shrink();
    final TeaThemeExtension tea = context.tea;
    final OllamaInstallStatus? install = _installStatus;
    final OllamaRuntimeStatus? runtime = _runtimeStatus;
    final bool installed = install?.installed ?? false;
    final bool appOwnedRunning =
        runtime?.ownership == 'appOwned' && (runtime?.pid != null);
    final bool externalRunning = runtime?.ownership == 'external';
    return SettingsSection(
      key: const ValueKey<String>('settings-ollama-section'),
      title: 'Ollama 托管',
      description:
          '仅 Windows x64 提供应用内安装、启动与本地模型管理；macOS/Linux 不显示托管入口，'
          '可改用下方「AI 连接与代理」配置外部兼容服务。',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SettingsNoticeBanner(
                key: const ValueKey<String>('ollama-notice'),
                message: _notice!,
              ),
            ),
          if (_actionError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SettingsErrorBanner(
                key: const ValueKey<String>('ollama-action-error'),
                error: _actionError!,
                title: _actionTitle,
              ),
            ),
          if (_loadError != null)
            SettingsCard(
              child: SettingsErrorBanner(
                key: const ValueKey<String>('ollama-load-error'),
                error: _loadError!,
                title: '读取 Ollama 状态失败',
                onRetry: _load,
              ),
            )
          else if (_loading)
            const SettingsCard(
              key: ValueKey<String>('ollama-loading'),
              child: SettingsHint('正在检测本机 Ollama 环境…'),
            )
          else ...<Widget>[
            SettingsCard(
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
                        '托管引擎与运行状态',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: tea.text,
                          height: 1.3,
                        ),
                      ),
                      TeaButton(
                        key: const ValueKey<String>('ollama-refresh-button'),
                        label: '刷新状态',
                        size: TeaButtonSize.small,
                        onPressed: _load,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SettingsHint(
                    installed
                        ? '托管引擎：已安装${install?.version == null ? '' : '（${install!.version}）'}'
                        : '托管引擎：未检测到 Ollama 本地引擎',
                  ),
                  SettingsHint(
                    _runtimeLabel(runtime),
                    tone: appOwnedRunning || externalRunning
                        ? SettingsHintTone.success
                        : SettingsHintTone.muted,
                  ),
                  if (install?.exePath != null)
                    SettingsHint('可执行文件：${install!.exePath}'),
                  const SizedBox(height: 10),
                  if (!installed)
                    _buildInstallArea(context, tea)
                  else
                    _buildServiceArea(
                      context,
                      tea,
                      appOwnedRunning: appOwnedRunning,
                      externalRunning: externalRunning,
                    ),
                ],
              ),
            ),
            if (installed) ...<Widget>[
              const SizedBox(height: 12),
              _buildModelsCard(context, tea),
            ],
          ],
        ],
      ),
    );
  }

  String _runtimeLabel(OllamaRuntimeStatus? runtime) {
    switch (runtime?.ownership) {
      case 'appOwned':
        return '服务运行：应用已启动${runtime?.pid == null ? '' : '（PID ${runtime!.pid}）'}';
      case 'external':
        return '服务运行：检测到外部启动的 Ollama 服务（应用不会停止它）';
      case 'none':
      default:
        return '服务运行：未运行';
    }
  }

  Widget _buildInstallArea(BuildContext context, TeaThemeExtension tea) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '下载源',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: tea.textTertiary,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            SettingsChoiceChip(
              key: const ValueKey<String>('ollama-source-auto'),
              label: '自动选择最快源',
              selected: _sourceId == 'auto',
              enabled: !_installing,
              onTap: () => setState(() {
                _sourceId = 'auto';
                _actionError = null;
              }),
            ),
            for (final OllamaDownloadSource source in _sources)
              SettingsChoiceChip(
                key: ValueKey<String>('ollama-source-${source.id}'),
                label: source.label.isEmpty ? source.id : source.label,
                selected: _sourceId == source.id,
                enabled: !_installing,
                onTap: () => setState(() {
                  _sourceId = source.id;
                  _actionError = null;
                }),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            TeaButton(
              key: const ValueKey<String>('ollama-install-button'),
              label: _installing ? '正在下载安装…' : '下载并安装 Ollama',
              variant: TeaButtonVariant.primary,
              onPressed: _installing ? null : _install,
            ),
            if (_installing)
              TeaButton(
                key: const ValueKey<String>('ollama-cancel-install-button'),
                label: _cancellingInstall ? '取消中…' : '取消安装',
                variant: TeaButtonVariant.secondary,
                onPressed: _cancellingInstall ? null : _cancelInstall,
              ),
          ],
        ),
        if (_installing) ...<Widget>[
          const SizedBox(height: 10),
          _buildInstallProgress(context, tea),
        ],
        if (_installError != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SettingsErrorBanner(
              key: const ValueKey<String>('ollama-install-error'),
              error: _installError!,
              title: 'Ollama 安装失败',
            ),
          ),
        const SettingsHint(
          '下载、静默安装与启动状态均来自后端事件流（install-progress / install-log）；取消安装不会留下半截安装包。',
        ),
      ],
    );
  }

  Widget _buildInstallProgress(BuildContext context, TeaThemeExtension tea) {
    final OllamaInstallProgress? progress = _installProgress;
    return Container(
      key: const ValueKey<String>('ollama-install-progress'),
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
            progress == null
                ? '正在准备安装源…'
                : '${progress.phaseLabel} · ${formatBytes(progress.downloaded)} / '
                      '${formatBytes(progress.total)} · ${formatPercent(progress.fraction)}'
                      '${progress.speedBps > 0 ? ' · ${formatBytes(progress.speedBps)}/s' : ''}'
                      '${progress.sourceId.isEmpty ? '' : ' · 源 ${progress.sourceId}'}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: tea.text,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 6),
          SettingsProgressBar(fraction: progress?.fraction),
          const SizedBox(height: 8),
          Text(
            '安装日志',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: tea.textTertiary,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 4),
          Container(
            key: const ValueKey<String>('ollama-install-log'),
            constraints: const BoxConstraints(maxHeight: 140),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: tea.surfaceRaised,
              borderRadius: BorderRadius.circular(tea.radiusControl),
              border: Border.all(color: tea.border),
            ),
            child: _installLogs.isEmpty
                ? const SettingsHint('等待安装日志…')
                : SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        for (final OllamaInstallLogLine line
                            in _installLogs.reversed.take(20).toList().reversed)
                          Text(
                            '[${line.level}] ${line.msg}',
                            style: TextStyle(
                              fontSize: 11,
                              color: line.level == 'error'
                                  ? tea.danger
                                  : tea.textSecondary,
                              height: 1.45,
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

  Widget _buildServiceArea(
    BuildContext context,
    TeaThemeExtension tea, {
    required bool appOwnedRunning,
    required bool externalRunning,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            if (externalRunning)
              const SettingsHint(
                '检测到外部启动的 Ollama 服务：应用不会停止它，也不会重复启动。',
                tone: SettingsHintTone.status,
              )
            else if (appOwnedRunning)
              TeaButton(
                key: const ValueKey<String>('ollama-stop-button'),
                label: _serviceBusy ? '停止中…' : '停止服务',
                variant: TeaButtonVariant.secondary,
                onPressed: _serviceBusy
                    ? null
                    : () => _startOrStop(start: false),
              )
            else
              TeaButton(
                key: const ValueKey<String>('ollama-start-button'),
                label: _serviceBusy ? '启动中…' : '启动服务',
                variant: TeaButtonVariant.primary,
                onPressed: _serviceBusy
                    ? null
                    : () => _startOrStop(start: true),
              ),
          ],
        ),
        const SettingsHint('停止服务只在服务由应用启动时提供；外部启动的服务不会被应用停止。'),
        if (_installError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SettingsErrorBanner(
              key: const ValueKey<String>('ollama-install-error'),
              error: _installError!,
              title: 'Ollama 安装失败',
            ),
          ),
      ],
    );
  }

  Widget _buildModelsCard(BuildContext context, TeaThemeExtension tea) {
    final List<String> activeModels = <String>{
      ..._pulling,
      ..._pullProgress.keys,
      ..._pullErrors.keys,
    }.toList(growable: false);
    return SettingsCard(
      key: const ValueKey<String>('ollama-models-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '本地模型',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: tea.text,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: <Widget>[
              SizedBox(
                width: 300,
                child: TeaInput(
                  key: const ValueKey<String>('ollama-model-input'),
                  controller: _modelController,
                  label: '模型名称',
                  hintText: '例如 qwen2.5vl:7b',
                  onChanged: (_) {
                    if (_pullValidation != null) {
                      setState(() => _pullValidation = null);
                    }
                  },
                ),
              ),
              TeaButton(
                key: const ValueKey<String>('ollama-pull-button'),
                label: _pullBusy ? '请求拉取中…' : '拉取模型',
                size: TeaButtonSize.medium,
                variant: TeaButtonVariant.primary,
                onPressed: _pullBusy ? null : _pull,
              ),
            ],
          ),
          if (_pullValidation != null)
            SettingsHint(_pullValidation!, tone: SettingsHintTone.danger),
          for (final String model in activeModels)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _buildPullProgress(context, tea, model),
            ),
          const SizedBox(height: 12),
          const SettingsDivider(),
          const SizedBox(height: 10),
          Text(
            '已安装模型（${_models.length}）',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: tea.text,
              height: 1.3,
            ),
          ),
          if (_modelsError != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: SettingsErrorBanner(
                error: _modelsError!,
                title: '读取本地模型列表失败',
                onRetry: _reloadModels,
                retryLabel: '刷新列表',
              ),
            ),
          if (_models.isEmpty)
            const SettingsHint('尚未拉取本地模型。')
          else
            for (final OllamaLocalModel model in _models)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      '${model.name} · ${formatBytes(model.size)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: tea.text,
                        height: 1.4,
                      ),
                    ),
                    TeaButton(
                      key: ValueKey<String>(
                        'ollama-delete-model-${model.name}',
                      ),
                      label: _confirmDeleteModel == model.name
                          ? '确认删除模型'
                          : '删除',
                      size: TeaButtonSize.small,
                      variant: TeaButtonVariant.ghost,
                      onPressed: () {
                        if (_confirmDeleteModel == model.name) {
                          unawaited(_deleteModel(model.name));
                        } else {
                          setState(() => _confirmDeleteModel = model.name);
                        }
                      },
                    ),
                  ],
                ),
              ),
          const SettingsHint('删除模型会移除本机模型文件，不可恢复；不影响在线 AI 连接。'),
        ],
      ),
    );
  }

  Widget _buildPullProgress(
    BuildContext context,
    TeaThemeExtension tea,
    String model,
  ) {
    final OllamaPullProgress? progress = _pullProgress[model];
    final String? error = _pullErrors[model];
    return Container(
      key: ValueKey<String>('ollama-pull-progress-$model'),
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
            progress == null
                ? '$model · 正在请求拉取…'
                : '$model · ${progress.status.isEmpty ? '拉取中' : progress.status} · '
                      '${formatPercent(progress.fraction)}'
                      '${progress.total > 0 ? '（${formatBytes(progress.completed)} / ${formatBytes(progress.total)}）' : ''}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: error != null ? tea.danger : tea.text,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 6),
          SettingsProgressBar(
            fraction: progress?.done == true ? 1 : progress?.fraction,
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                error,
                key: ValueKey<String>('ollama-pull-error-$model'),
                style: TextStyle(
                  fontSize: 11.5,
                  color: tea.danger,
                  height: 1.4,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
