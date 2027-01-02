import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tea_theme.dart';
import '../../../core/widgets/tea_banner.dart';
import '../../../core/widgets/tea_button.dart';
import '../settings_gateway.dart';
import '../settings_models.dart';
import '../settings_widgets.dart';

/// 总仓迁移 / 重新定位向导（A4-05 / A4-06；I-16 / I-17）。
///
/// - 两条入口互不替代，文案与说明不同；
/// - 目标位置只来自原生目录选择器，界面没有可编辑并提交的路径文本框；
/// - 任务影响阻塞时「开始迁移」禁用，且不会静默取消任何任务；
/// - `switched` / `cleaning` 只允许 `resume_library_migration` 收尾，不新建迁移，
///   `outcome_unknown` 项永远不重跑，只列为需人工核对。
class MigrationSection extends StatefulWidget {
  const MigrationSection({
    super.key,
    required this.gateway,
    required this.status,
    required this.impact,
    required this.writesLocked,
    required this.onRefreshMaintenance,
  });

  final SettingsGateway gateway;
  final LibraryMaintenanceStatus? status;
  final MigrationTaskImpact? impact;
  final bool writesLocked;
  final Future<void> Function() onRefreshMaintenance;

  @override
  State<MigrationSection> createState() => _MigrationSectionState();
}

class _MigrationSectionState extends State<MigrationSection> {
  MigrationKind _kind = MigrationKind.migrate;
  String? _targetRoot;
  MigrationPreflight? _preflight;
  MigrationReport? _report;
  bool _picking = false;
  bool _preflighting = false;
  bool _starting = false;
  bool _cancelling = false;
  bool _resuming = false;
  Object? _error;
  String _errorTitle = '迁移操作未完成';
  String? _notice;

  @override
  void initState() {
    super.initState();
    _report = widget.status?.migration;
  }

  @override
  void didUpdateWidget(covariant MigrationSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final MigrationReport? next = widget.status?.migration;
    if (next != null &&
        (oldWidget.status?.migration == null ||
            oldWidget.status!.migration!.runId != next.runId ||
            oldWidget.status!.migration!.phase != next.phase ||
            oldWidget.status!.migration!.verifiedItems != next.verifiedItems)) {
      _report = next;
    }
  }

  bool get _busy =>
      _picking || _preflighting || _starting || _cancelling || _resuming;

  bool get _reportResumable => _report?.isResumable ?? false;

  bool get _reportInProgress => _report?.isInProgress ?? false;

  MigrationTaskImpact? get _effectiveImpact =>
      _preflight?.impact ?? widget.impact;

  bool get _canPick => !_busy && !_reportResumable && !_reportInProgress;

  bool get _canPreflight =>
      _canPick && !widget.writesLocked && _targetRoot != null;

  bool get _canStart =>
      _canPreflight &&
      _preflight != null &&
      !(_effectiveImpact?.blocking ?? false);

  void _clearFeedback() {
    _error = null;
    _notice = null;
  }

  void _fail(String title, Object error) {
    if (!mounted) return;
    setState(() {
      _error = error;
      _errorTitle = title;
      _notice = null;
    });
    if (isMaintenanceActiveError(error)) {
      unawaited(widget.onRefreshMaintenance());
    }
  }

  void _selectKind(MigrationKind kind) {
    if (!_canPick || kind == _kind) return;
    setState(() {
      _kind = kind;
      // 切换操作类型后旧预检立即作废，不能拿另一份计划去按开始。
      _preflight = null;
      _clearFeedback();
    });
  }

  Future<void> _pickTarget() async {
    if (!_canPick || _picking) return;
    setState(() {
      _picking = true;
      _clearFeedback();
    });
    try {
      final String? picked = await widget.gateway.pickFolderForMigration(
        title: '选择新的总仓位置',
      );
      if (!mounted) return;
      setState(() {
        _picking = false;
        if (picked == null || picked.isEmpty) {
          _notice = '已取消选择目录。';
        } else {
          _targetRoot = picked;
          _preflight = null;
          _notice = '已选择目标位置，请点击「检查目标」进行预检。';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _picking = false);
      _fail('选择目录失败', error);
    }
  }

  Future<void> _runPreflight() async {
    if (!_canPreflight || _preflighting) return;
    final String target = _targetRoot!;
    final String kind = _kind.wireValue;
    setState(() {
      _preflighting = true;
      _clearFeedback();
    });
    try {
      final MigrationPreflight result = await widget.gateway
          .preflightLibraryMigration(targetRoot: target, kind: kind);
      if (!mounted) return;
      setState(() {
        _preflighting = false;
        _preflight = result;
        _notice = result.warnings.isEmpty
            ? '预检通过，可以开始。'
            : '预检完成，但有需要你先确认的提示（见下方）。';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _preflighting = false);
      _fail('预检未通过', error);
    }
  }

  Future<void> _start() async {
    if (!_canStart || _starting) return;
    final MigrationPreflight preflight = _preflight!;
    final String target = preflight.targetRoot;
    final String kind = preflight.kind;
    setState(() {
      _starting = true;
      _clearFeedback();
    });
    try {
      final MigrationReport report = await widget.gateway.startLibraryMigration(
        targetRoot: target,
        kind: kind,
      );
      if (!mounted) return;
      setState(() {
        _starting = false;
        _report = report;
        _preflight = null;
        _notice = report.phase == 'completed'
            ? '总仓迁移已完成。源目录仍然完整保留。'
            : '迁移已开始；迁移期间会暂停写入，浏览、搜索与读取不受影响。';
      });
      await widget.onRefreshMaintenance();
    } catch (error) {
      if (!mounted) return;
      setState(() => _starting = false);
      _fail('迁移未完成', error);
      await widget.onRefreshMaintenance();
    }
  }

  Future<void> _cancel() async {
    if (_cancelling || _starting || _resuming) return;
    final String? target = _report?.targetRoot ?? _targetRoot;
    if (target == null || target.isEmpty) {
      setState(() {
        _error = null;
        _notice = '当前没有可停止的迁移目标。';
      });
      return;
    }
    setState(() {
      _cancelling = true;
      _clearFeedback();
    });
    try {
      final bool requested = await widget.gateway.cancelLibraryMigration(
        targetRoot: target,
      );
      if (!mounted) return;
      setState(() {
        _cancelling = false;
        _notice = requested
            ? '已请求停止：正在复制的那一个文件会写完再停，不会留下半截文件。'
            : '当前没有正在执行本次目标的迁移。';
      });
      await widget.onRefreshMaintenance();
    } catch (error) {
      if (!mounted) return;
      setState(() => _cancelling = false);
      _fail('停止失败', error);
    }
  }

  /// 只调用 `resume_library_migration` 收尾，绝不调用 `startLibraryMigration`；
  /// `outcome_unknown` 步骤由后端对账处理，界面绝不重放。
  Future<void> _resume() async {
    if (_resuming || _starting || _cancelling) return;
    setState(() {
      _resuming = true;
      _clearFeedback();
    });
    try {
      final List<String> handled = await widget.gateway
          .resumeLibraryMigration();
      MigrationReport? refreshed;
      final String runId = _report?.runId ?? '';
      if (runId.isNotEmpty) {
        try {
          refreshed = await widget.gateway.libraryMigrationReport(runId: runId);
        } catch (_) {
          refreshed = null;
        }
      }
      if (!mounted) return;
      setState(() {
        _resuming = false;
        if (refreshed != null) _report = refreshed;
        _notice = handled.isEmpty
            ? '没有需要收尾的迁移。'
            : '已收尾 ${handled.length} 次未完成的迁移（不会重跑结果未知的步骤）。';
      });
      await widget.onRefreshMaintenance();
    } catch (error) {
      if (!mounted) return;
      setState(() => _resuming = false);
      _fail('收尾失败', error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final MigrationReport? report = _report;
    final MigrationTaskImpact? impact = _effectiveImpact;
    return SettingsSection(
      key: const ValueKey<String>('settings-migration-section'),
      title: '总仓迁移',
      description:
          '把已登记的总仓复制并核验到新位置，或核验您已经搬好的总仓后切换定位。'
          '源目录始终保留，本应用不会自动删除；切换定位前的任何时刻都不会半迁移。',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SettingsNoticeBanner(
                key: const ValueKey<String>('migration-notice'),
                message: _notice!,
                tone: TeaBannerTone.info,
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SettingsErrorBanner(
                key: const ValueKey<String>('migration-error'),
                error: _error!,
                title: _errorTitle,
              ),
            ),
          if (report != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _buildReport(context, tea, report),
            ),
          SettingsCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  '选择要做的事',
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
                  children: <Widget>[
                    for (final MigrationKind kind in MigrationKind.values)
                      SettingsChoiceChip(
                        key: ValueKey<String>(
                          'migration-kind-${kind.wireValue}',
                        ),
                        label: kind.title,
                        selected: _kind == kind,
                        enabled: _canPick,
                        onTap: () => _selectKind(kind),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _kind.hint,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tea.textSecondary,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '目标位置',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: tea.textTertiary,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: Text(
                        _targetRoot ?? '尚未选择目录',
                        key: const ValueKey<String>('migration-target-value'),
                        style: TextStyle(
                          fontSize: 12.5,
                          color: _targetRoot == null
                              ? tea.textTertiary
                              : tea.text,
                          height: 1.4,
                        ),
                      ),
                    ),
                    TeaButton(
                      key: const ValueKey<String>('migration-pick-button'),
                      label: _picking ? '选择中…' : '选择目录…',
                      size: TeaButtonSize.small,
                      onPressed: _canPick && !_picking ? _pickTarget : null,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const SettingsHint('目标位置只能由原生目录选择器产生；本页没有可编辑并提交的路径输入框。'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    TeaButton(
                      key: const ValueKey<String>('migration-preflight-button'),
                      label: _preflighting ? '检查中…' : '检查目标',
                      variant: TeaButtonVariant.secondary,
                      onPressed: _canPreflight && !_preflighting
                          ? _runPreflight
                          : null,
                    ),
                    TeaButton(
                      key: const ValueKey<String>('migration-start-button'),
                      label: _starting ? '开始中…' : '开始迁移',
                      variant: TeaButtonVariant.primary,
                      onPressed: _canStart && !_starting ? _start : null,
                    ),
                  ],
                ),
                if (_startDisabledReason() != null)
                  SettingsHint(_startDisabledReason()!),
              ],
            ),
          ),
          if (impact != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: _buildImpact(context, tea, impact),
            ),
          if (_preflight != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: _buildPreflight(context, tea, _preflight!),
            ),
        ],
      ),
    );
  }

  String? _startDisabledReason() {
    if (_reportResumable) {
      return '定位已经切换，只剩收尾：请点上方「继续收尾」，不能新建一次迁移。';
    }
    if (_reportInProgress) {
      return '迁移仍在进行中：可等待完成或请求停止；不会留下半截文件。';
    }
    if (widget.writesLocked) {
      return '总仓维护中：暂停检查目标与开始新的迁移；迁移期间只挡写入，浏览、搜索与读取照常可用。';
    }
    if (_effectiveImpact?.blocking ?? false) {
      return '存在未结束的任务，不能开始迁移。本向导不会替你取消这些任务；请先结束或取消它们后再重新检查。';
    }
    if (_preflight == null) {
      return '请先选择目标目录并点击「检查目标」；预检通过前不能开始。';
    }
    return null;
  }

  Widget _buildImpact(
    BuildContext context,
    TeaThemeExtension tea,
    MigrationTaskImpact impact,
  ) {
    return SettingsCard(
      key: const ValueKey<String>('migration-impact-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '任务影响',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: tea.text,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '当前代次未结束的操作 ${impact.runningOperations} 个 · '
            '待处理打标批次 ${impact.pendingAiBatches} 个 · '
            '入库${impact.importRunning ? '进行中' : '空闲'} · '
            '回填${impact.refillRunning ? '进行中' : '空闲'} · '
            '导出 ${impact.runningExports} 个',
            key: const ValueKey<String>('migration-impact-summary'),
            style: TextStyle(
              fontSize: 12,
              color: tea.textSecondary,
              height: 1.5,
            ),
          ),
          if (impact.runningByCapability.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final MigrationCapabilityCount item
                    in impact.runningByCapability)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: tea.surface,
                      borderRadius: BorderRadius.circular(tea.radiusControl),
                      border: Border.all(color: tea.border),
                    ),
                    child: Text(
                      '${item.capability} × ${item.count}',
                      style: TextStyle(
                        fontSize: 11,
                        color: tea.textSecondary,
                        height: 1.3,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          if (impact.blocking)
            const TeaBanner(
              key: ValueKey<String>('migration-impact-blocking'),
              tone: TeaBannerTone.danger,
              title: '存在未结束的任务，暂不能开始迁移',
              message: '本向导不会静默取消这些任务。请先在任务列表结束或取消它们，再重新检查维护状态与任务影响。',
            ),
          for (var index = 0; index < impact.messages.length; index++)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: TeaBanner(
                tone: impact.isBlockerMessage(index)
                    ? TeaBannerTone.danger
                    : TeaBannerTone.info,
                message: impact.messages[index],
              ),
            ),
          if (!impact.blocking && impact.messages.isEmpty)
            const SettingsHint(
              '当前没有阻塞迁移的未结束任务。',
              tone: SettingsHintTone.success,
            ),
        ],
      ),
    );
  }

  Widget _buildPreflight(
    BuildContext context,
    TeaThemeExtension tea,
    MigrationPreflight preflight,
  ) {
    return SettingsCard(
      key: const ValueKey<String>('migration-preflight-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            '预检结果',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: tea.text,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '共 ${preflight.totalItems} 个文件 · 合计 ${formatBytes(preflight.totalBytes)} · '
            '目标可用空间 ${preflight.targetFreeBytes == null ? '未知' : formatBytes(preflight.targetFreeBytes)}',
            key: const ValueKey<String>('migration-preflight-summary'),
            style: TextStyle(
              fontSize: 12,
              color: tea.textSecondary,
              height: 1.5,
            ),
          ),
          for (final MigrationWarning warning in preflight.warnings)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TeaBanner(
                tone: TeaBannerTone.status,
                title: '预检提示 · ${warning.code}',
                message: warning.message,
              ),
            ),
          for (final String note in preflight.notes) SettingsHint('· $note'),
          if (preflight.impact.blocking)
            const SettingsHint(
              '预检发现未结束的任务：开始迁移已禁用，直到这些任务结束或取消。',
              tone: SettingsHintTone.danger,
            ),
        ],
      ),
    );
  }

  Widget _buildReport(
    BuildContext context,
    TeaThemeExtension tea,
    MigrationReport report,
  ) {
    final List<MigrationItem> unknown = report.unresolvedItems;
    final List<MigrationItem> failed = report.failed.isNotEmpty
        ? report.failed
        : report.items
              .where((MigrationItem item) => item.isFailed)
              .toList(growable: false);
    final double? fraction = report.totalItems > 0
        ? report.verifiedItems / report.totalItems
        : null;
    return SettingsCard(
      key: const ValueKey<String>('migration-report-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              Text(
                '迁移报告',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: tea.text,
                  height: 1.3,
                ),
              ),
              Text(
                migrationPhaseLabel(report.phase),
                key: const ValueKey<String>('migration-phase'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: report.phase == 'failed'
                      ? tea.danger
                      : report.phase == 'completed'
                      ? tea.success
                      : tea.status,
                  height: 1.3,
                ),
              ),
              if (report.runId.isNotEmpty)
                Text(
                  'runId ${report.runId}',
                  style: TextStyle(
                    fontSize: 11,
                    color: tea.textTertiary,
                    height: 1.3,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (report.errorCode != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TeaBanner(
                key: const ValueKey<String>('migration-report-error'),
                tone: TeaBannerTone.danger,
                title: '迁移未完成 · ${report.errorCode}',
                message: report.errorMessage ?? '请查看失败项并重新检查后再处理。',
              ),
            ),
          if (report.totalItems > 0) ...<Widget>[
            Text(
              '已核验 ${report.verifiedItems} / ${report.totalItems} 个文件 · 失败 ${report.failedItems}',
              style: TextStyle(
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 6),
            SettingsProgressBar(fraction: fraction),
            const SizedBox(height: 8),
          ],
          Text(
            migrationNextStepHint(report, report.failedItems),
            key: const ValueKey<String>('migration-next-step'),
            style: TextStyle(
              fontSize: 12,
              color: tea.textSecondary,
              height: 1.5,
            ),
          ),
          if (unknown.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TeaBanner(
                key: const ValueKey<String>('migration-outcome-unknown'),
                tone: TeaBannerTone.danger,
                title: '结果未知的步骤（不会自动重跑）',
                message:
                    '下列步骤上次执行结果未知：继续收尾（resume_library_migration）不会重新执行它们，'
                    '也不会上报为已成功；请人工核对目标目录中的这些文件：\n'
                    '${unknown.map((MigrationItem item) => '· ${item.relativePath}').join('\n')}',
              ),
            ),
          if (failed.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              '未通过核验的文件',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: tea.text,
                height: 1.3,
              ),
            ),
            for (final MigrationItem item in failed)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '· ${item.relativePath} — ${migrationItemErrorLabel(item)}'
                  '${item.errorCode == null ? '' : '（${item.errorCode}）'}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tea.danger,
                    height: 1.4,
                  ),
                ),
              ),
          ],
          if (report.isResumable) ...<Widget>[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                TeaButton(
                  key: const ValueKey<String>('migration-resume-button'),
                  label: _resuming ? '收尾中…' : '继续收尾',
                  variant: TeaButtonVariant.primary,
                  onPressed: _resuming || _starting || _cancelling
                      ? null
                      : _resume,
                ),
              ],
            ),
            const SettingsHint(
              '定位已经切换，只剩收尾。继续收尾只调用 resume_library_migration，不会新建迁移，也不会重跑结果未知的步骤。',
            ),
          ],
          if (report.isInProgress) ...<Widget>[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                TeaButton(
                  key: const ValueKey<String>('migration-cancel-button'),
                  label: _cancelling ? '请求停止中…' : '停止迁移',
                  variant: TeaButtonVariant.danger,
                  onPressed: _cancelling || _starting || _resuming
                      ? null
                      : _cancel,
                ),
              ],
            ),
            const SettingsHint('正在写的那一个文件会写完再停，不会留下半截文件。'),
          ],
        ],
      ),
    );
  }
}
