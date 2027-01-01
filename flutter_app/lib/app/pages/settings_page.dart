import 'package:material_ui/material_ui.dart';

import '../../core/contracts/platform_capabilities.dart';
import '../../core/theme/tea_theme.dart';
import '../app_identity.dart';
import '../widgets/tea_back_button.dart';

/// 设置页：外观浅深色切换 + 平台能力消费（由后端 `PlatformCapabilities` 驱动）。
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.capabilities,
    required this.isDark,
    required this.onThemeModeChanged,
    required this.onBack,
  });

  final PlatformCapabilities capabilities;
  final bool isDark;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final capabilityRows = <Widget>[
      _SettingsRow(label: '当前平台', trailing: capabilities.osLabel),
      _SettingsRow(
        label: '主修饰键',
        trailing: capabilities.primaryModifierLabel,
      ),
      _SettingsRow(
        label: '首选视频代理',
        trailing: capabilities.videoProxyLabel,
      ),
      if (capabilities.managedOllama)
        _SettingsRow(
          key: const ValueKey<String>('capability-managed-ollama'),
          label: '托管 Ollama',
          trailing: '可用',
          trailingColor: tea.success,
        ),
      if (capabilities.agentHost)
        _SettingsRow(
          key: const ValueKey<String>('capability-agent-host-enabled'),
          label: '本机 AI 助手',
          trailing: '可用',
          trailingColor: tea.success,
        )
      else
        const _SettingsRow(
          key: ValueKey<String>('capability-agent-host-disabled'),
          label: '本机 AI 助手',
          trailing: '当前平台不可用',
        ),
    ];
    final aboutRows = <Widget>[
      const _SettingsRow(label: '名称', trailing: AppIdentity.displayName),
      const _SettingsRow(label: '版本', trailing: AppIdentity.version),
      const _SettingsRow(
        label: '可执行文件',
        trailing: AppIdentity.binaryName,
      ),
      const _SettingsRow(
        label: '应用标识',
        trailing: AppIdentity.bundleIdentifier,
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
          child: Row(
            children: <Widget>[
              TeaBackButton(
                key: const ValueKey<String>('settings-back-button'),
                onPressed: onBack,
              ),
              const SizedBox(width: 6),
              Text(
                '设置',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: tea.text,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const _SectionTitle('外观'),
                    _SettingsCard(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    '主题',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: tea.text,
                                      height: 1.3,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '浅色为暖米白，深色为 Notion 暗色系；舞台始终固定。',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: tea.textTertiary,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            _ThemeSegmentedControl(
                              isDark: isDark,
                              onChanged: onThemeModeChanged,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const _SectionTitle('平台能力'),
                    _SettingsCard(
                      child: _RowsWithHairline(rows: capabilityRows),
                    ),
                    const SizedBox(height: 16),
                    const _SectionTitle('关于'),
                    _SettingsCard(child: _RowsWithHairline(rows: aboutRows)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.6,
          color: tea.textTertiary,
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tea.surfaceRaised,
        border: Border.all(color: tea.border),
        borderRadius: BorderRadius.circular(tea.radiusCard),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(tea.radiusCard),
        child: child,
      ),
    );
  }
}

class _RowsWithHairline extends StatelessWidget {
  const _RowsWithHairline({required this.rows});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (var index = 0; index < rows.length; index++) ...<Widget>[
          if (index > 0) Container(height: 1, color: tea.hairline),
          rows[index],
        ],
      ],
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    super.key,
    required this.label,
    required this.trailing,
    this.trailingColor,
  });

  final String label;
  final String trailing;
  final Color? trailingColor;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: <Widget>[
          Text(
            label,
            style: TextStyle(fontSize: 12.5, color: tea.text, height: 1.3),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              trailing,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: trailingColor ?? tea.textSecondary,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemeSegmentedControl extends StatelessWidget {
  const _ThemeSegmentedControl({required this.isDark, required this.onChanged});

  final bool isDark;
  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: tea.surfaceHover,
        borderRadius: BorderRadius.circular(tea.radiusControl),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _ThemeChoice(
            key: const ValueKey<String>('settings-theme-light'),
            label: '浅色',
            selected: !isDark,
            onTap: () => onChanged(ThemeMode.light),
          ),
          const SizedBox(width: 2),
          _ThemeChoice(
            key: const ValueKey<String>('settings-theme-dark'),
            label: '深色',
            selected: isDark,
            onTap: () => onChanged(ThemeMode.dark),
          ),
        ],
      ),
    );
  }
}

class _ThemeChoice extends StatelessWidget {
  const _ThemeChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            height: 26,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? tea.surfaceRaised : null,
              borderRadius: BorderRadius.circular(6),
              border: selected ? Border.all(color: tea.hairline) : null,
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                height: 1.2,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? tea.text : tea.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
