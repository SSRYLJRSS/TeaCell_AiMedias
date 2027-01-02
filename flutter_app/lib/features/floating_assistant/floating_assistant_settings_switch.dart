import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_switch.dart';

import 'floating_assistant_models.dart';
import 'floating_assistant_providers.dart';

/// 设置页「悬浮助手」区块开关：读取并持久化 `Settings.floatingAssistant`。
///
/// 自包含卡片行，可直接放进 `SettingsSection(title: '悬浮助手', child: ...)`；
/// 保存失败时开关回退到原值并显示按 `TeaAppError.code` 映射后的错误。
class FloatingAssistantSettingsSwitch extends ConsumerStatefulWidget {
  const FloatingAssistantSettingsSwitch({
    super.key,
    this.enabled = true,
    this.semanticLabel = '显示悬浮助手',
  });

  /// 是否允许操作（例如维护锁定期间由设置页传 false）。
  final bool enabled;

  final String semanticLabel;

  @override
  ConsumerState<FloatingAssistantSettingsSwitch> createState() =>
      _FloatingAssistantSettingsSwitchState();
}

class _FloatingAssistantSettingsSwitchState
    extends ConsumerState<FloatingAssistantSettingsSwitch> {
  bool _saving = false;

  Future<void> _toggle(bool next) async {
    if (_saving || !widget.enabled) return;
    setState(() => _saving = true);
    try {
      await ref.read(floatingAssistantEnabledProvider.notifier).setEnabled(next);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final bool value = ref.watch(floatingAssistantEnabledProvider);
    final String? error = ref.watch(floatingAssistantSettingsErrorProvider);
    final bool interactive = widget.enabled && !_saving;

    return Container(
      key: const Key('floating-assistant-settings-card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tea.surfaceRaised,
        borderRadius: BorderRadius.circular(tea.radiusCard),
        border: Border.all(color: tea.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      widget.semanticLabel,
                      style: teaTextStyle(
                        context,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: tea.text,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '在页面右下角显示一个小 Logo，点开可继续最近的对话；'
                      '切换页面不会中断。关掉只隐藏入口，正在执行的任务不受影响。',
                      style: teaTextStyle(
                        context,
                        fontSize: 11.5,
                        color: tea.textSecondary,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: TeaSwitch(
                  key: FloatingAssistantKeys.settingsSwitch,
                  value: value,
                  enabled: interactive,
                  onChanged: interactive ? _toggle : null,
                  semanticLabel: widget.semanticLabel,
                ),
              ),
            ],
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                error,
                key: FloatingAssistantKeys.settingsError,
                style: teaTextStyle(
                  context,
                  fontSize: 11.5,
                  color: tea.danger,
                  height: 1.45,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
