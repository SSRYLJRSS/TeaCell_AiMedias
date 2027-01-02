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

/// AI 连接与代理：连接配置/凭据状态（永不回显明文密钥）、超级搜索/打标/助手
/// 用途绑定（R-50：无绑定只自动选在线可用连接，不回退旧默认或本机；显式绑定
/// 失效失败关闭）、Agent 模型代理。
class AiConnectionsSection extends StatefulWidget {
  const AiConnectionsSection({
    super.key,
    required this.gateway,
    required this.writesLocked,
    required this.agentHostAvailable,
    required this.dataEpoch,
    required this.onRefreshMaintenance,
  });

  final SettingsGateway gateway;
  final bool writesLocked;
  final bool agentHostAvailable;
  final int dataEpoch;
  final Future<void> Function() onRefreshMaintenance;

  @override
  State<AiConnectionsSection> createState() => _AiConnectionsSectionState();
}

class _AiConnectionsSectionState extends State<AiConnectionsSection> {
  final TextEditingController _proxyController = TextEditingController();
  static const List<String> _usages = <String>[
    'super_search',
    'tagging',
    'agent',
  ];
  static const Map<String, String> _usageLabels = <String, String>{
    'super_search': '超级搜索',
    'tagging': '自动打标',
    'agent': '本地助手',
  };

  List<AiConnection> _connections = const <AiConnection>[];
  AiUsageBindings _bindings = const AiUsageBindings();
  SuperSearchServiceResolution? _resolution;
  bool _loading = true;
  Object? _loadError;
  Object? _actionError;
  String _actionTitle = '操作未完成';
  String? _notice;
  bool _savingBinding = false;
  bool _savingProxy = false;
  final Set<String> _testing = <String>{};
  final Map<String, AiConnectionTestResult> _testResults =
      <String, AiConnectionTestResult>{};

  @override
  void initState() {
    super.initState();
    unawaited(_reload(showLoading: true));
  }

  @override
  void didUpdateWidget(covariant AiConnectionsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dataEpoch != widget.dataEpoch) {
      unawaited(_reload());
    }
  }

  @override
  void dispose() {
    _proxyController.dispose();
    super.dispose();
  }

  Future<void> _reload({bool showLoading = false}) async {
    if (showLoading && mounted) {
      setState(() => _loading = true);
    }
    try {
      final List<AiConnection> connections = await widget.gateway
          .listAiConnections();
      final AiUsageBindings bindings = await widget.gateway
          .getAiUsageBindings();
      final SuperSearchServiceResolution resolution = await widget.gateway
          .getSuperSearchServiceResolution();
      final AgentModelProxy proxy = await widget.gateway.getAgentModelProxy();
      if (!mounted) return;
      setState(() {
        _connections = connections;
        _bindings = bindings;
        _resolution = resolution;
        _proxyController.text = proxy.proxy;
        _loading = false;
        _loadError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = error;
        if (isMaintenanceActiveError(error)) {
          _actionError = error;
          _actionTitle = '读取 AI 设置失败';
        }
      });
    }
  }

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

  Future<void> _openEditor(AiConnection? existing) async {
    final AiConnectionDraft? draft = await showTeaDialog<AiConnectionDraft>(
      context: context,
      builder: (BuildContext dialogContext) =>
          _AiConnectionEditorDialog(initial: existing),
    );
    if (draft == null || !mounted) return;
    setState(() {
      _actionError = null;
      _notice = null;
    });
    try {
      final AiConnection saved = await widget.gateway.saveAiConnection(draft);
      await _reload();
      if (!mounted) return;
      setState(() {
        _notice = existing == null
            ? '已新增连接「${saved.name}」。密钥只保存在系统凭据中，不会回显。'
            : '已保存连接「${saved.name}」。留空密钥时保留原有密钥。';
      });
    } catch (error) {
      _fail('保存连接失败', error);
    }
  }

  Future<void> _deleteConnection(AiConnection connection) async {
    final bool? confirmed = await showTeaDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => TeaDialog(
        title: '删除 AI 连接',
        description:
            '删除「${connection.name}」会同时删除其系统凭据与用途绑定。'
            '绑定该连接的用途若未重新绑定将失效，并按失败关闭处理（不会自动切换到其他服务）。',
        actions: <Widget>[
          TeaButton(
            key: const ValueKey<String>('ai-delete-cancel-button'),
            label: '取消',
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          TeaButton(
            key: const ValueKey<String>('ai-delete-confirm-button'),
            label: '删除连接',
            variant: TeaButtonVariant.danger,
            onPressed: () => Navigator.of(dialogContext).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _actionError = null;
      _notice = null;
    });
    try {
      await widget.gateway.deleteAiConnection(connection.id);
      await _reload();
      if (!mounted) return;
      setState(() => _notice = '已删除连接「${connection.name}」。');
    } catch (error) {
      _fail('删除连接失败', error);
    }
  }

  Future<void> _testConnection(AiConnection connection) async {
    if (_testing.contains(connection.id)) return;
    setState(() {
      _testing.add(connection.id);
      _actionError = null;
      _notice = null;
    });
    try {
      final AiConnectionTestResult result = await widget.gateway
          .testAiConnection(connection.id);
      if (!mounted) return;
      setState(() => _testResults[connection.id] = result);
    } catch (error) {
      _fail('连接测试失败', error);
    } finally {
      if (mounted) setState(() => _testing.remove(connection.id));
    }
  }

  Future<void> _setBinding(String usage, String? connectionId) async {
    if (_savingBinding || widget.writesLocked) return;
    if (_bindings.forUsage(usage) == connectionId) return;
    setState(() {
      _savingBinding = true;
      _actionError = null;
      _notice = null;
    });
    try {
      await widget.gateway.setAiUsageBinding(
        usage: usage,
        connectionId: connectionId,
      );
      final AiUsageBindings bindings = await widget.gateway
          .getAiUsageBindings();
      final SuperSearchServiceResolution resolution = await widget.gateway
          .getSuperSearchServiceResolution();
      if (!mounted) return;
      setState(() {
        _bindings = bindings;
        _resolution = resolution;
        _savingBinding = false;
        final String label = _usageLabels[usage] ?? usage;
        _notice = connectionId == null ? '已解除「$label」绑定。' : '已更新「$label」绑定。';
        if (usage == 'super_search' && !resolution.ready) {
          _notice = '已更新「超级搜索」绑定；当前显式绑定的服务不可用，超级搜索已失败关闭，不会自动切换其他服务。';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _savingBinding = false;
        _actionError = error;
        _actionTitle = '更新用途绑定失败';
        _notice = null;
      });
      if (isMaintenanceActiveError(error)) {
        unawaited(widget.onRefreshMaintenance());
      }
    }
  }

  Future<void> _saveProxy() async {
    if (_savingProxy || widget.writesLocked) return;
    setState(() {
      _savingProxy = true;
      _actionError = null;
      _notice = null;
    });
    try {
      final AgentModelProxy result = await widget.gateway.setAgentModelProxy(
        _proxyController.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _savingProxy = false;
        _proxyController.text = result.proxy;
        _notice = result.proxy.isEmpty ? '已清空代理，助手将直连模型服务。' : '已保存助手模型代理。';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _savingProxy = false);
      _fail('保存代理失败', error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return SettingsSection(
      key: const ValueKey<String>('settings-ai-section'),
      title: 'AI 连接与代理',
      description:
          '配置在线或本地兼容 AI 服务。密钥写入系统凭据，设置中只显示配置状态，永不回显明文；'
          '超级搜索、打标与本地助手各自显式绑定用途。',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SettingsNoticeBanner(
                key: const ValueKey<String>('ai-notice'),
                message: _notice!,
              ),
            ),
          if (_actionError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SettingsErrorBanner(
                key: const ValueKey<String>('ai-action-error'),
                error: _actionError!,
                title: _actionTitle,
              ),
            ),
          if (_loadError != null)
            SettingsCard(
              child: SettingsErrorBanner(
                key: const ValueKey<String>('ai-load-error'),
                error: _loadError!,
                title: '读取 AI 设置失败',
                onRetry: _reload,
              ),
            )
          else if (_loading)
            const SettingsCard(
              key: ValueKey<String>('ai-loading'),
              child: SettingsHint('正在读取 AI 连接与用途绑定…'),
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
                        '服务配置（${_connections.length}）',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: tea.text,
                          height: 1.3,
                        ),
                      ),
                      TeaButton(
                        key: const ValueKey<String>('ai-add-button'),
                        label: '新增连接',
                        size: TeaButtonSize.small,
                        variant: TeaButtonVariant.primary,
                        onPressed: widget.writesLocked
                            ? null
                            : () => _openEditor(null),
                      ),
                    ],
                  ),
                  if (widget.writesLocked)
                    const SettingsHint(
                      '总仓维护中：新增、编辑、删除连接与修改用途绑定已暂停；连接测试等读取操作仍可使用。',
                      tone: SettingsHintTone.status,
                    ),
                  if (_connections.isEmpty) ...<Widget>[
                    const SizedBox(height: 8),
                    const SettingsHint('尚未配置 AI 连接。可新增在线服务或本机兼容服务。'),
                  ],
                  for (final AiConnection connection in _connections)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: _buildConnectionCard(context, tea, connection),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _buildBindingsCard(context, tea),
            const SizedBox(height: 12),
            _buildProxyCard(context, tea),
          ],
        ],
      ),
    );
  }

  Widget _buildConnectionCard(
    BuildContext context,
    TeaThemeExtension tea,
    AiConnection connection,
  ) {
    final String id = connection.id;
    final bool testing = _testing.contains(id);
    final AiConnectionTestResult? testResult = _testResults[id];
    final bool credOk = connection.credentialStatus == 'configured';
    return Container(
      key: ValueKey<String>('ai-connection-$id'),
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
                connection.name,
                key: ValueKey<String>('ai-connection-name-$id'),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: tea.text,
                  height: 1.3,
                ),
              ),
              _Tag(label: connection.deploymentLabel),
              _Tag(label: connection.protocolLabel),
              if (!connection.enabled) const _Tag(label: '已停用（不可用于新绑定）'),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${connection.baseUrl} · ${connection.model.isEmpty ? '未指定模型' : connection.model}',
            style: TextStyle(
              fontSize: 11.5,
              color: tea.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '密钥状态：${connection.credentialLabel}',
            key: ValueKey<String>('ai-credential-$id'),
            style: TextStyle(
              fontSize: 11.5,
              color: credOk
                  ? tea.success
                  : connection.credentialStatus == 'unavailable'
                  ? tea.danger
                  : tea.status,
              height: 1.4,
            ),
          ),
          if (connection.credentialMessage != null &&
              connection.credentialMessage!.isNotEmpty)
            SettingsHint(
              connection.credentialMessage!,
              tone: connection.credentialStatus == 'unavailable'
                  ? SettingsHintTone.danger
                  : SettingsHintTone.status,
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              TeaButton(
                key: ValueKey<String>('ai-test-$id'),
                label: testing ? '测试中…' : '测试连接',
                size: TeaButtonSize.small,
                onPressed: testing ? null : () => _testConnection(connection),
              ),
              TeaButton(
                key: ValueKey<String>('ai-edit-$id'),
                label: '编辑',
                size: TeaButtonSize.small,
                onPressed: widget.writesLocked
                    ? null
                    : () => _openEditor(connection),
              ),
              TeaButton(
                key: ValueKey<String>('ai-delete-$id'),
                label: '删除',
                size: TeaButtonSize.small,
                variant: TeaButtonVariant.ghost,
                onPressed: widget.writesLocked
                    ? null
                    : () => _deleteConnection(connection),
              ),
            ],
          ),
          if (testResult != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                testResult.summary,
                key: ValueKey<String>('ai-test-result-$id'),
                style: TextStyle(
                  fontSize: 11.5,
                  color: testResult.ok ? tea.success : tea.danger,
                  height: 1.4,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBindingsCard(BuildContext context, TeaThemeExtension tea) {
    final SuperSearchServiceResolution? resolution = _resolution;
    return SettingsCard(
      key: const ValueKey<String>('ai-bindings-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '用途绑定',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: tea.text,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '超级搜索未单独绑定时，只自动选择已启用且配置可用的在线连接；不回退旧默认档案或本机模型。'
            '显式绑定失效时失败关闭并提示，不静默切换其他服务。',
            style: TextStyle(
              fontSize: 11.5,
              color: tea.textSecondary,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 10),
          for (final String usage in _usages) ...<Widget>[
            _buildUsageRow(context, tea, usage),
            const SizedBox(height: 10),
          ],
          if (resolution != null)
            resolution.ready
                ? Container(
                    key: const ValueKey<String>('super-search-resolution'),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: tea.surface,
                      borderRadius: BorderRadius.circular(tea.radiusControl),
                      border: Border.all(color: tea.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '当前超级搜索服务：${resolution.effectiveLabel}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: tea.text,
                            height: 1.4,
                          ),
                        ),
                        SettingsHint(
                          resolution.isExplicitBinding
                              ? '来源：显式绑定。所选服务失效时超级搜索会失败关闭并提示，不会切换其他服务。'
                              : '来源：自动选择在线连接（不回退旧默认档案或本机模型）。',
                        ),
                      ],
                    ),
                  )
                : TeaBanner(
                    key: const ValueKey<String>(
                      'super-search-resolution-unavailable',
                    ),
                    tone: TeaBannerTone.danger,
                    title: '超级搜索当前不可用',
                    message:
                        '${resolution.message ?? '没有可用的在线连接。'}'
                        '${resolution.isExplicitBinding ? '显式绑定的服务已失效，超级搜索已失败关闭：不会静默切换其他服务或回退本机模型。' : '未显式绑定时只自动选择已启用且可用的在线连接，不回退旧默认档案或本机模型。'}',
                  ),
        ],
      ),
    );
  }

  Widget _buildUsageRow(
    BuildContext context,
    TeaThemeExtension tea,
    String usage,
  ) {
    final String? current = _bindings.forUsage(usage);
    final bool enabled = !widget.writesLocked && !_savingBinding;
    final String label = _usageLabels[usage] ?? usage;
    return Column(
      key: ValueKey<String>('binding-row-$usage'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: tea.text,
            height: 1.3,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            SettingsChoiceChip(
              key: ValueKey<String>('binding-$usage-auto'),
              label: usage == 'super_search' ? '自动选择可用在线连接' : '未绑定',
              selected: current == null,
              enabled: enabled,
              onTap: () => _setBinding(usage, null),
            ),
            for (final AiConnection connection in _connections)
              SettingsChoiceChip(
                key: ValueKey<String>('binding-$usage-conn-${connection.id}'),
                label: connection.isUsableForBinding
                    ? connection.name
                    : '${connection.name}（${connection.credentialLabel}）',
                selected: current == connection.id,
                enabled: enabled && connection.enabled,
                onTap: () => _setBinding(usage, connection.id),
              ),
          ],
        ),
        if (usage == 'tagging')
          const SettingsHint('未绑定或所选服务失效时，打标不会回退旧默认档案或本机模型；批次开始前需显式选择可用服务。'),
        if (usage == 'agent')
          SettingsHint(
            widget.agentHostAvailable
                ? '本地助手只使用显式绑定的服务；未绑定时无法对话，不会悄悄回退到其他用途。'
                : '当前平台或安装包不包含 Agent 运行资源，本机助手的绑定设置不会生效。',
          ),
      ],
    );
  }

  Widget _buildProxyCard(BuildContext context, TeaThemeExtension tea) {
    return SettingsCard(
      key: const ValueKey<String>('agent-proxy-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '助手模型代理',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: tea.text,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '只支持 http:// 或 https://主机:端口；留空表示直连。不填写时不会读取系统代理。',
            style: TextStyle(
              fontSize: 11.5,
              color: tea.textSecondary,
              height: 1.5,
            ),
          ),
          if (!widget.agentHostAvailable)
            const SettingsHint('当前平台或安装包不包含 Agent 运行资源，代理设置不会生效。'),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: TeaInput(
              key: const ValueKey<String>('agent-proxy-input'),
              controller: _proxyController,
              enabled: !widget.writesLocked && !_savingProxy,
              label: '代理地址',
              hintText: '例如 http://127.0.0.1:7890；留空表示直连',
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TeaButton(
              key: const ValueKey<String>('agent-proxy-save-button'),
              label: _savingProxy ? '保存中…' : '保存代理',
              size: TeaButtonSize.small,
              variant: TeaButtonVariant.secondary,
              onPressed: widget.writesLocked || _savingProxy
                  ? null
                  : _saveProxy,
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label});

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

class _AiConnectionEditorDialog extends StatefulWidget {
  const _AiConnectionEditorDialog({this.initial});

  final AiConnection? initial;

  @override
  State<_AiConnectionEditorDialog> createState() =>
      _AiConnectionEditorDialogState();
}

class _AiConnectionEditorDialogState extends State<_AiConnectionEditorDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.initial?.name ?? '',
  );
  late final TextEditingController _baseUrl = TextEditingController(
    text: widget.initial?.baseUrl ?? '',
  );
  late final TextEditingController _model = TextEditingController(
    text: widget.initial?.model ?? '',
  );
  final TextEditingController _apiKey = TextEditingController();
  late final TextEditingController _maxConcurrency = TextEditingController(
    text: _positiveLimit(widget.initial?.maxConcurrency),
  );
  late final TextEditingController _requestsPerMinute = TextEditingController(
    text: _positiveLimit(widget.initial?.requestsPerMinute),
  );
  late final TextEditingController _requestsPerHour = TextEditingController(
    text: _positiveLimit(widget.initial?.requestsPerHour),
  );
  late String _deployment = widget.initial?.deployment ?? 'cloud';
  late String _protocol = widget.initial?.protocol ?? 'openai_chat';
  bool _advancedOpen = false;
  String? _validation;

  static String _positiveLimit(int? value) {
    if (value == null || value <= 0) return '';
    return '$value';
  }

  @override
  void dispose() {
    _name.dispose();
    _baseUrl.dispose();
    _model.dispose();
    _apiKey.dispose();
    _maxConcurrency.dispose();
    _requestsPerMinute.dispose();
    _requestsPerHour.dispose();
    super.dispose();
  }

  String _newConnectionId() =>
      'conn_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';

  /// R-49：留空或 0 表示不限；拒绝负数与非整数。
  ({int? value, String? error}) _parseLimit(
    TextEditingController controller,
    String label,
  ) {
    final String text = controller.text.trim();
    if (text.isEmpty) return (value: null, error: null);
    final int? parsed = int.tryParse(text);
    if (parsed == null) {
      return (value: null, error: '$label必须是非负整数（留空或 0 表示不限，不能为负数或小数）。');
    }
    if (parsed < 0) {
      return (value: null, error: '$label不能为负数（留空或 0 表示不限）。');
    }
    if (parsed == 0) return (value: null, error: null);
    return (value: parsed, error: null);
  }

  void _submit() {
    final String name = _name.text.trim();
    final String baseUrl = _baseUrl.text.trim();
    if (name.isEmpty || baseUrl.isEmpty) {
      setState(() => _validation = '服务名称与服务地址为必填项。');
      return;
    }
    final ({int? value, String? error}) maxConcurrency = _parseLimit(
      _maxConcurrency,
      '最大并发',
    );
    final ({int? value, String? error}) requestsPerMinute = _parseLimit(
      _requestsPerMinute,
      '每分钟请求数',
    );
    final ({int? value, String? error}) requestsPerHour = _parseLimit(
      _requestsPerHour,
      '每小时请求数',
    );
    final String? limitError =
        maxConcurrency.error ??
        requestsPerMinute.error ??
        requestsPerHour.error;
    if (limitError != null) {
      setState(() => _validation = limitError);
      return;
    }
    final String rawKey = _apiKey.text;
    final AiConnectionDraft draft = AiConnectionDraft(
      id: widget.initial?.id ?? _newConnectionId(),
      name: name,
      deployment: _deployment,
      protocol: _protocol,
      baseUrl: baseUrl,
      model: _model.text.trim(),
      apiKey: rawKey.trim().isEmpty ? null : rawKey,
      maxConcurrency: maxConcurrency.value,
      requestsPerMinute: requestsPerMinute.value,
      requestsPerHour: requestsPerHour.value,
    );
    Navigator.of(context).pop(draft);
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final bool editing = widget.initial != null;
    return TeaDialog(
      title: editing ? '编辑 AI 连接' : '新增 AI 连接',
      description: editing
          ? '已保存的密钥不会回显；留空密钥保留原有密钥。填写新密钥会替换系统凭据。'
          : '密钥写入系统凭据，不会以明文写入设置或回显。',
      maxWidth: 560,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TeaInput(
            key: const ValueKey<String>('ai-name-input'),
            controller: _name,
            label: '服务名称',
            hintText: '例如 我的在线模型',
            onChanged: (_) {
              if (_validation != null) setState(() => _validation = null);
            },
          ),
          const SizedBox(height: 10),
          Text(
            'API 格式',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: tea.textTertiary,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              SettingsChoiceChip(
                key: const ValueKey<String>('ai-protocol-openai'),
                label: 'OpenAI 兼容',
                selected: _protocol == 'openai_chat',
                onTap: () => setState(() => _protocol = 'openai_chat'),
              ),
              SettingsChoiceChip(
                key: const ValueKey<String>('ai-protocol-anthropic'),
                label: 'Anthropic Messages',
                selected: _protocol == 'anthropic_messages',
                onTap: () => setState(() => _protocol = 'anthropic_messages'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '服务位置',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: tea.textTertiary,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: <Widget>[
              SettingsChoiceChip(
                key: const ValueKey<String>('ai-deployment-cloud'),
                label: '在线服务',
                selected: _deployment == 'cloud',
                onTap: () => setState(() => _deployment = 'cloud'),
              ),
              SettingsChoiceChip(
                key: const ValueKey<String>('ai-deployment-local'),
                label: '本机服务',
                selected: _deployment == 'local',
                onTap: () => setState(() => _deployment = 'local'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TeaInput(
            key: const ValueKey<String>('ai-base-url-input'),
            controller: _baseUrl,
            label: '服务地址',
            hintText: 'https://… 或 http://localhost:11434/v1',
            onChanged: (_) {
              if (_validation != null) setState(() => _validation = null);
            },
          ),
          const SizedBox(height: 10),
          TeaInput(
            key: const ValueKey<String>('ai-api-key-input'),
            controller: _apiKey,
            label: '密钥',
            hintText: editing ? '留空保留现有密钥' : '粘贴 API Key（保存到系统凭据）',
            helperText: '密钥输入框遮蔽显示；界面永不回显已保存的明文密钥。',
            obscureText: true,
            enabled: _deployment != 'local',
          ),
          const SizedBox(height: 10),
          TeaInput(
            key: const ValueKey<String>('ai-model-input'),
            controller: _model,
            label: '模型',
            hintText: '例如 gpt-4o-mini / qwen2.5vl:7b',
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TeaButton(
              key: const ValueKey<String>('ai-advanced-toggle'),
              label: _advancedOpen ? '收起高级设置' : '高级设置',
              size: TeaButtonSize.small,
              variant: TeaButtonVariant.ghost,
              icon: _advancedOpen ? Icons.expand_less : Icons.expand_more,
              onPressed: () => setState(() => _advancedOpen = !_advancedOpen),
            ),
          ),
          if (_advancedOpen) ...<Widget>[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                SizedBox(
                  width: 150,
                  child: TeaInput(
                    key: const ValueKey<String>('ai-max-concurrency-input'),
                    controller: _maxConcurrency,
                    label: '最大并发',
                    hintText: '留空/0=不限',
                    keyboardType: TextInputType.number,
                  ),
                ),
                SizedBox(
                  width: 150,
                  child: TeaInput(
                    key: const ValueKey<String>('ai-rpm-input'),
                    controller: _requestsPerMinute,
                    label: '每分钟请求数',
                    hintText: '留空/0=不限',
                    keyboardType: TextInputType.number,
                  ),
                ),
                SizedBox(
                  width: 150,
                  child: TeaInput(
                    key: const ValueKey<String>('ai-rph-input'),
                    controller: _requestsPerHour,
                    label: '每小时请求数',
                    hintText: '留空/0=不限',
                    keyboardType: TextInputType.number,
                  ),
                ),
              ],
            ),
            const SettingsHint(
              '限流（R-49）：最大并发、每分钟与每小时请求数留空或 0 表示不限，不能为负数或小数。',
              key: ValueKey<String>('ai-limits-hint'),
            ),
          ],
          if (_validation != null)
            SettingsHint(_validation!, tone: SettingsHintTone.danger),
        ],
      ),
      actions: <Widget>[
        TeaButton(
          key: const ValueKey<String>('ai-editor-cancel'),
          label: '取消',
          onPressed: () => Navigator.of(context).pop(),
        ),
        TeaButton(
          key: const ValueKey<String>('ai-editor-save'),
          label: editing ? '保存连接' : '创建连接',
          variant: TeaButtonVariant.primary,
          onPressed: _submit,
        ),
      ],
    );
  }
}
