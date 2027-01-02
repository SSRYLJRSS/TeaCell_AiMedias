import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tea_theme.dart';
import '../../../core/widgets/tea_banner.dart';
import '../../../core/widgets/tea_button.dart';
import '../../../core/widgets/tea_dialog.dart';
import '../../../core/widgets/tea_input.dart';
import '../../../core/widgets/tea_switch.dart';
import '../settings_gateway.dart';
import '../settings_models.dart';
import '../settings_widgets.dart';

/// 本机外部接入（MCP；A5-01）。默认关闭；新建配对默认只勾查询类；
/// plans.approve / operations.resume / trash.empty.* 永不发布；撤销立即生效
/// （PAIRING_REVOKED），已入队任务不回滚不重放，重新启用需新建配对。
///
/// 平台支持取自后端 `mcpBridgeStatus.platformSupported`（以及 UNSUPPORTED
/// 错误码）——`PlatformCapabilities` 目前没有 MCP 字段，不在前端探测 OS。
class McpSection extends StatefulWidget {
  const McpSection({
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
  State<McpSection> createState() => _McpSectionState();
}

class _McpSectionState extends State<McpSection> {
  final TextEditingController _labelController = TextEditingController();
  McpBridgeStatus? _status;
  bool _loading = true;
  Object? _loadError;
  bool _unsupported = false;
  bool _selectionInitialized = false;
  Set<String> _selectedCapabilities = <String>{};
  bool _toggling = false;
  bool _creating = false;
  String? _createValidation;
  Object? _actionError;
  String _actionTitle = '操作未完成';
  String? _notice;

  @override
  void initState() {
    super.initState();
    unawaited(_reload(showLoading: true));
  }

  @override
  void didUpdateWidget(covariant McpSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dataEpoch != widget.dataEpoch) {
      unawaited(_reload());
    }
  }

  @override
  void dispose() {
    _labelController.dispose();
    super.dispose();
  }

  void _fail(String title, Object error) {
    if (!mounted) return;
    if (isUnsupportedError(error)) {
      setState(() {
        _unsupported = true;
        _actionError = null;
        _notice = null;
      });
      return;
    }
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
      final McpBridgeStatus status = await widget.gateway.mcpBridgeStatus();
      if (!mounted) return;
      setState(() {
        _status = status;
        _loading = false;
        _loadError = null;
        if (!status.platformSupported) _unsupported = true;
        if (!_selectionInitialized) {
          _selectedCapabilities = status.defaultSelection.toSet();
          _selectionInitialized = true;
        }
      });
    } catch (error) {
      if (!mounted) return;
      if (isUnsupportedError(error)) {
        setState(() {
          _unsupported = true;
          _loading = false;
          _loadError = null;
          _status = null;
        });
        return;
      }
      setState(() {
        _loading = false;
        _loadError = error;
      });
    }
  }

  Future<void> _toggle(bool enabled) async {
    if (_toggling || widget.writesLocked) return;
    setState(() {
      _toggling = true;
      _actionError = null;
      _notice = null;
    });
    try {
      await widget.gateway.setMcpBridgeEnabled(enabled);
      if (!mounted) return;
      setState(() {
        _toggling = false;
        _notice = enabled
            ? '已启用本机 MCP 接入：宿主会创建端点文件并开始监听管道。'
            : '已关闭本机 MCP 接入：端点文件已删除，所有外部会话已断开。';
      });
      await _reload();
    } catch (error) {
      if (!mounted) return;
      setState(() => _toggling = false);
      _fail('切换本机接入失败', error);
    }
  }

  Future<void> _createPairing(
    List<McpCapability> publishable,
    McpBridgeStatus status,
  ) async {
    if (_creating || widget.writesLocked || _unsupported) return;
    final String label = _labelController.text.trim();
    if (label.isEmpty) {
      setState(() => _createValidation = '请填写连接名称。');
      return;
    }
    final Set<String> selectable = <String>{
      for (final McpCapability item in publishable) item.capability,
    };
    final List<String> capabilities = status.orderCapabilities(
      _selectedCapabilities.where(selectable.contains),
    );
    if (capabilities.isEmpty) {
      setState(() => _createValidation = '请至少勾选一个可发布能力。');
      return;
    }
    setState(() {
      _creating = true;
      _createValidation = null;
      _actionError = null;
      _notice = null;
    });
    try {
      final McpPairing created = await widget.gateway.createMcpPairing(
        label: label,
        capabilities: capabilities,
      );
      if (!mounted) return;
      setState(() {
        _creating = false;
        _labelController.clear();
        _selectedCapabilities = status.defaultSelection.toSet();
        _notice =
            '已创建连接「${created.label}」，connectionId：${created.connectionId}。'
            '请把这个 connectionId 填进 MCP 客户端配置；令牌由桥接进程从端点文件读取，不要写进配置或分享。';
      });
      await _reload();
    } catch (error) {
      if (!mounted) return;
      setState(() => _creating = false);
      _fail('创建连接失败', error);
    }
  }

  Future<void> _editPairing(
    McpPairing pairing,
    List<McpCapability> publishable,
    McpBridgeStatus status,
  ) async {
    final ({String label, List<String> capabilities})? result =
        await showTeaDialog<({String label, List<String> capabilities})>(
          context: context,
          builder: (BuildContext dialogContext) =>
              _McpPairingEditDialog(pairing: pairing, publishable: publishable),
        );
    if (result == null || !mounted) return;
    setState(() {
      _actionError = null;
      _notice = null;
    });
    try {
      final McpPairing updated = await widget.gateway.updateMcpPairing(
        connectionId: pairing.connectionId,
        label: result.label,
        capabilities: status.orderCapabilities(result.capabilities),
      );
      if (!mounted) return;
      setState(() => _notice = '已保存「${updated.label}」的名称与权限范围。');
      await _reload();
    } catch (error) {
      _fail('保存连接失败', error);
    }
  }

  Future<void> _revokePairing(McpPairing pairing) async {
    final bool? confirmed = await showTeaDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => TeaDialog(
        title: '撤销本机接入连接',
        description:
            '撤销「${pairing.label}」立即生效（PAIRING_REVOKED）：下一次握手会被拒绝，'
            '已建立的会话也会在下一帧被拒绝。已经进入队列的写任务不会因此回滚或重放；'
            '重新启用需要新建配对。',
        actions: <Widget>[
          TeaButton(
            key: const ValueKey<String>('mcp-revoke-cancel-button'),
            label: '取消',
            onPressed: () => Navigator.of(dialogContext).pop(false),
          ),
          TeaButton(
            key: const ValueKey<String>('mcp-revoke-confirm-button'),
            label: '确认撤销',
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
      await widget.gateway.revokeMcpPairing(pairing.connectionId);
      if (!mounted) return;
      setState(() {
        _notice =
            '已撤销连接「${pairing.label}」。撤销立即生效（PAIRING_REVOKED）：下一次握手会被拒绝，'
            '已建立的会话会在下一帧被拒绝；已进入队列的任务不会回滚也不重放。重新启用需要新建配对。';
      });
      await _reload();
    } catch (error) {
      _fail('撤销连接失败', error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final McpBridgeStatus? status = _status;
    final bool unsupported =
        _unsupported || (status != null && !status.platformSupported);
    final bool controlsEnabled =
        !widget.writesLocked && !unsupported && !_toggling;
    final List<McpCapability> publishable = status == null
        ? const <McpCapability>[]
        : effectiveMcpPublishable(status);
    return SettingsSection(
      key: const ValueKey<String>('settings-mcp-section'),
      title: 'MCP 配对',
      description:
          '外部 MCP 客户端经 mcp-bridge 进程连接正在运行的茶馆宿主。桥接进程没有数据库连接、'
          '无文件写权限、不能联网；写库永远由宿主自己完成。默认关闭，关闭即删除端点文件并断开全部会话。',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SettingsNoticeBanner(
                key: const ValueKey<String>('mcp-notice'),
                message: _notice!,
              ),
            ),
          if (_actionError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SettingsErrorBanner(
                key: const ValueKey<String>('mcp-action-error'),
                error: _actionError!,
                title: _actionTitle,
              ),
            ),
          if (unsupported)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: SettingsNoticeBanner(
                key: ValueKey<String>('mcp-unsupported-banner'),
                tone: TeaBannerTone.status,
                title: '当前平台不支持本机外部接入',
                message:
                    '本机外部接入（MCP）目前只在 Windows x64 提供（命名管道）。'
                    '当前平台不会创建端点或启动监听；外部兼容 AI 服务仍可在「AI 连接与代理」中配置。',
              ),
            ),
          if (_loadError != null)
            SettingsCard(
              child: SettingsErrorBanner(
                key: const ValueKey<String>('mcp-load-error'),
                error: _loadError!,
                title: '读取本机接入状态失败',
                onRetry: _reload,
              ),
            )
          else if (_loading && status == null)
            const SettingsCard(
              key: ValueKey<String>('mcp-loading'),
              child: SettingsHint('正在读取本机接入状态…'),
            )
          else ...<Widget>[
            _buildStatusCard(
              context,
              tea,
              status,
              unsupported,
              controlsEnabled,
            ),
            const SizedBox(height: 12),
            _buildCreateCard(context, tea, status, publishable, unsupported),
            const SizedBox(height: 12),
            _buildConnectionsCard(
              context,
              tea,
              status,
              publishable,
              unsupported,
            ),
            const SizedBox(height: 10),
            const SettingsHint(
              '外部工具表永远不会出现 plans.approve、operations.resume、trash.empty.*；'
              '外部调用 assets.trash.submit 永远返回 APPROVAL_REQUIRED（本协议没有批准帧），永久清空只能在本界面完成。'
              '撤销（PAIRING_REVOKED）立即生效：已入队任务不回滚、不重放；重新启用需新建配对。',
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatusCard(
    BuildContext context,
    TeaThemeExtension tea,
    McpBridgeStatus? status,
    bool unsupported,
    bool controlsEnabled,
  ) {
    final bool enabled = status?.enabled ?? false;
    final bool running = status?.running ?? false;
    final String stateText = !enabled
        ? '未启用：不会创建端点文件，也不会监听管道'
        : running
        ? '已启用，正在监听'
        : '已启用，但当前没有在监听（重启应用后重试）';
    return SettingsCard(
      key: const ValueKey<String>('mcp-status-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '启用本机外部接入（MCP）',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: tea.text,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(width: 10),
                  TeaSwitch(
                    key: const ValueKey<String>('mcp-enabled-switch'),
                    value: enabled,
                    semanticLabel: '启用本机外部接入',
                    onChanged: controlsEnabled && !_creating ? _toggle : null,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            stateText,
            key: const ValueKey<String>('mcp-bridge-state-text'),
            style: TextStyle(
              fontSize: 12,
              color: enabled ? tea.success : tea.textSecondary,
              height: 1.4,
            ),
          ),
          if (enabled) ...<Widget>[
            const SizedBox(height: 8),
            SettingsHint(
              '实例 ${status?.instance ?? '-'} · 管道 ${status?.pipeName ?? '-'} · '
              '会话 ${status?.sessionCount ?? 0}/${status?.maxSessions ?? 0}',
            ),
            if ((status?.endpointPath ?? '').isNotEmpty)
              SettingsHint('端点文件：${status!.endpointPath}'),
          ],
          if ((status?.lastError ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TeaBanner(
                key: const ValueKey<String>('mcp-last-error'),
                tone: TeaBannerTone.danger,
                title: '本机接入最近错误',
                message: status!.lastError!,
              ),
            ),
          if (widget.writesLocked)
            const SettingsHint(
              '总仓维护中：启用/关闭、创建/修改/撤销配对等写操作已暂停；状态查看仍可用。',
              tone: SettingsHintTone.status,
            ),
          if (enabled && !running && (status?.lastError ?? '').isEmpty)
            const SettingsHint(
              '已启用但没有在监听：可能是启动时监听失败，请重启应用后重试。',
              tone: SettingsHintTone.status,
            ),
        ],
      ),
    );
  }

  Widget _buildCreateCard(
    BuildContext context,
    TeaThemeExtension tea,
    McpBridgeStatus? status,
    List<McpCapability> publishable,
    bool unsupported,
  ) {
    final bool disabled =
        unsupported || widget.writesLocked || status == null || _creating;
    return SettingsCard(
      key: const ValueKey<String>('mcp-create-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '新建配对连接',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: tea.text,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: TeaInput(
              key: const ValueKey<String>('mcp-pairing-label-input'),
              controller: _labelController,
              enabled: !disabled,
              label: '连接名称（客户端标签）',
              hintText: '例如 Claude Desktop',
              helperText: '客户端自报的名称只作标签，不参与授权。',
              onChanged: (_) {
                if (_createValidation != null) {
                  setState(() => _createValidation = null);
                }
              },
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '权限范围',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: tea.textTertiary,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 4),
          const SettingsHint(
            '默认只勾选查询类（assets.search、operations.get）；写入类必须显式勾选。',
          ),
          for (final McpCapability capability in publishable)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: SettingsCheckOption(
                key: ValueKey<String>(
                  'mcp-capability-${capability.capability}',
                ),
                label: '${capability.capability} · ${capability.accessLabel}',
                description: capability.capability == mcpTrashSubmitCapability
                    ? '${capability.description} 勾选只代表可提交已在本界面批准的计划：外部调用永远返回 '
                          'APPROVAL_REQUIRED（本协议没有批准帧），永久删除不在可发布范围。'
                    : capability.description,
                value: _selectedCapabilities.contains(capability.capability),
                enabled: !disabled,
                onChanged: (bool next) {
                  setState(() {
                    if (next) {
                      _selectedCapabilities.add(capability.capability);
                    } else {
                      _selectedCapabilities.remove(capability.capability);
                    }
                    _createValidation = null;
                  });
                },
              ),
            ),
          if (_createValidation != null)
            SettingsHint(_createValidation!, tone: SettingsHintTone.danger),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: TeaButton(
              key: const ValueKey<String>('mcp-create-button'),
              label: _creating ? '创建中…' : '创建连接',
              variant: TeaButtonVariant.primary,
              onPressed: disabled
                  ? null
                  : () => _createPairing(publishable, status),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectionsCard(
    BuildContext context,
    TeaThemeExtension tea,
    McpBridgeStatus? status,
    List<McpCapability> publishable,
    bool unsupported,
  ) {
    final List<McpPairing> connections =
        status?.connections ?? const <McpPairing>[];
    return SettingsCard(
      key: const ValueKey<String>('mcp-connections-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '配对连接（${connections.length}）',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: tea.text,
              height: 1.3,
            ),
          ),
          if (connections.isEmpty)
            const SettingsHint('还没有本机接入连接。创建后会在这里看到 connectionId 和权限范围。')
          else
            for (final McpPairing pairing in connections)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: _buildPairing(
                  context,
                  tea,
                  pairing,
                  publishable,
                  status,
                  unsupported,
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildPairing(
    BuildContext context,
    TeaThemeExtension tea,
    McpPairing pairing,
    List<McpCapability> publishable,
    McpBridgeStatus? status,
    bool unsupported,
  ) {
    final bool disabled = unsupported || widget.writesLocked || status == null;
    final bool hasTrash = pairing.capabilities.contains(
      mcpTrashSubmitCapability,
    );
    return Container(
      key: ValueKey<String>('mcp-pairing-${pairing.connectionId}'),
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
                pairing.label,
                key: ValueKey<String>(
                  'mcp-pairing-label-${pairing.connectionId}',
                ),
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: tea.text,
                  height: 1.3,
                ),
              ),
              _McpTag(label: pairing.revoked ? '已撤销' : '有效'),
              if (pairing.principalId.isNotEmpty)
                _McpTag(label: pairing.principalId),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'connectionId：${pairing.connectionId}',
            style: TextStyle(
              fontSize: 11.5,
              color: tea.textSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: <Widget>[
              for (final String capability in pairing.capabilities)
                _McpTag(label: capability),
              if (pairing.capabilities.isEmpty) const _McpTag(label: '无能力'),
            ],
          ),
          if (hasTrash)
            const SettingsHint(
              '含 assets.trash.submit：外部调用永远返回 APPROVAL_REQUIRED（本协议没有批准帧）；只代表可提交已在本界面批准的计划。',
              tone: SettingsHintTone.status,
            ),
          if (pairing.revoked)
            const SettingsHint(
              '该连接已撤销（PAIRING_REVOKED）：不能再握手，已建立会话下一帧被拒；已入队任务不回滚不重放；重新启用需新建配对。保留在这里只为查看历史。',
              tone: SettingsHintTone.danger,
            )
          else ...<Widget>[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                TeaButton(
                  key: ValueKey<String>('mcp-edit-${pairing.connectionId}'),
                  label: '编辑名称/权限',
                  size: TeaButtonSize.small,
                  onPressed: disabled
                      ? null
                      : () => _editPairing(pairing, publishable, status),
                ),
                TeaButton(
                  key: ValueKey<String>('mcp-revoke-${pairing.connectionId}'),
                  label: '撤销',
                  size: TeaButtonSize.small,
                  variant: TeaButtonVariant.danger,
                  onPressed: disabled ? null : () => _revokePairing(pairing),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _McpTag extends StatelessWidget {
  const _McpTag({required this.label});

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

class _McpPairingEditDialog extends StatefulWidget {
  const _McpPairingEditDialog({
    required this.pairing,
    required this.publishable,
  });

  final McpPairing pairing;
  final List<McpCapability> publishable;

  @override
  State<_McpPairingEditDialog> createState() => _McpPairingEditDialogState();
}

class _McpPairingEditDialogState extends State<_McpPairingEditDialog> {
  late final TextEditingController _labelController = TextEditingController(
    text: widget.pairing.label,
  );
  late final Set<String> _selected = widget.pairing.capabilities
      .where(
        (String capability) => widget.publishable.any(
          (McpCapability item) => item.capability == capability,
        ),
      )
      .toSet();
  String? _validation;

  @override
  void dispose() {
    _labelController.dispose();
    super.dispose();
  }

  void _submit() {
    final String label = _labelController.text.trim();
    if (label.isEmpty) {
      setState(() => _validation = '请填写连接名称。');
      return;
    }
    if (_selected.isEmpty) {
      setState(() => _validation = '请至少勾选一个可发布能力。');
      return;
    }
    final List<String> ordered = <String>[
      for (final McpCapability item in widget.publishable)
        if (_selected.contains(item.capability)) item.capability,
    ];
    Navigator.of(context).pop((label: label, capabilities: ordered));
  }

  @override
  Widget build(BuildContext context) {
    return TeaDialog(
      title: '编辑配对连接',
      description: '修改名称后外部计划的发起方显示会立即同步为新名字。权限范围变更从下一帧调用起生效。',
      maxWidth: 500,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TeaInput(
            key: const ValueKey<String>('mcp-edit-label-input'),
            controller: _labelController,
            label: '连接名称',
            onChanged: (_) {
              if (_validation != null) setState(() => _validation = null);
            },
          ),
          const SizedBox(height: 8),
          for (final McpCapability item in widget.publishable)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: SettingsCheckOption(
                key: ValueKey<String>('mcp-edit-capability-${item.capability}'),
                label: '${item.capability} · ${item.accessLabel}',
                description: item.capability == mcpTrashSubmitCapability
                    ? '外部调用永远返回 APPROVAL_REQUIRED；本协议没有批准帧。'
                    : item.description,
                value: _selected.contains(item.capability),
                onChanged: (bool next) {
                  setState(() {
                    if (next) {
                      _selected.add(item.capability);
                    } else {
                      _selected.remove(item.capability);
                    }
                    _validation = null;
                  });
                },
              ),
            ),
          if (_validation != null)
            SettingsHint(_validation!, tone: SettingsHintTone.danger),
        ],
      ),
      actions: <Widget>[
        TeaButton(
          key: const ValueKey<String>('mcp-edit-cancel-button'),
          label: '取消',
          onPressed: () => Navigator.of(context).pop(),
        ),
        TeaButton(
          key: const ValueKey<String>('mcp-edit-save-button'),
          label: '保存',
          variant: TeaButtonVariant.primary,
          onPressed: _submit,
        ),
      ],
    );
  }
}
