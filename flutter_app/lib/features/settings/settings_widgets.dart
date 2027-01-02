import 'package:material_ui/material_ui.dart';

import '../../core/theme/tea_theme.dart';
import '../../core/widgets/tea_banner.dart';
import '../../core/widgets/tea_focus.dart';

import 'settings_models.dart';

/// Section title + spacing used by every settings zone.
class SettingsSection extends StatelessWidget {
  const SettingsSection({
    super.key,
    required this.title,
    required this.child,
    this.description,
  });

  final String title;
  final String? description;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: tea.textTertiary,
                  height: 1.2,
                ),
              ),
            ),
          ),
          if (description != null && description!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text(
                description!,
                style: TextStyle(
                  fontSize: 12,
                  color: tea.textSecondary,
                  height: 1.5,
                ),
              ),
            ),
          child,
        ],
      ),
    );
  }
}

/// Bordered raised card matching the existing settings surface.
class SettingsCard extends StatelessWidget {
  const SettingsCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tea.surfaceRaised,
        border: Border.all(color: tea.border),
        borderRadius: BorderRadius.circular(tea.radiusCard),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(tea.radiusCard),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class SettingsRows extends StatelessWidget {
  const SettingsRows({super.key, required this.rows});

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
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

class SettingsRow extends StatelessWidget {
  const SettingsRow({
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
    final TeaThemeExtension tea = context.tea;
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
              maxLines: 2,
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

/// Small helper copy under a control.
class SettingsHint extends StatelessWidget {
  const SettingsHint(
    this.text, {
    super.key,
    this.tone = SettingsHintTone.muted,
  });

  final String text;
  final SettingsHintTone tone;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final Color color = switch (tone) {
      SettingsHintTone.muted => tea.textTertiary,
      SettingsHintTone.danger => tea.danger,
      SettingsHintTone.success => tea.success,
      SettingsHintTone.status => tea.status,
    };
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        text,
        style: TextStyle(fontSize: 11.5, color: color, height: 1.45),
      ),
    );
  }
}

enum SettingsHintTone { muted, danger, success, status }

/// Token-driven selectable chip (used for migration kind, bindings and
/// capability scopes). Keyboard focus + selected semantics included.
class SettingsChoiceChip extends StatelessWidget {
  const SettingsChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.enabled = true,
    this.semanticLabel,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final bool enabled;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final bool active = enabled && onTap != null;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      enabled: active,
      label: semanticLabel ?? label,
      onTap: active ? onTap : null,
      excludeSemantics: true,
      child: TeaPressable(
        enabled: active,
        onActivate: onTap,
        builder: (BuildContext context, TeaPressableState state) {
          final Color background = selected
              ? tea.accent
              : state.hovered
              ? tea.surfaceHover
              : tea.surface;
          final Color foreground = selected
              ? tea.onAccent
              : active
              ? tea.text
              : tea.textTertiary;
          final Color border = selected || state.focused
              ? tea.accent
              : tea.border;
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(tea.radiusControl),
              border: Border.all(color: border, width: 1),
              boxShadow: state.focused ? teaFocusRing(tea) : null,
            ),
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: foreground,
                height: 1.3,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Square checkbox row with token-driven indicator and keyboard activation.
class SettingsCheckOption extends StatelessWidget {
  const SettingsCheckOption({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.description,
    this.enabled = true,
  });

  final String label;
  final String? description;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final bool active = enabled && onChanged != null;
    void toggle() {
      if (active) onChanged!(!value);
    }

    return Semantics(
      container: true,
      checked: value,
      enabled: active,
      label: label,
      onTap: active ? toggle : null,
      excludeSemantics: true,
      child: TeaPressable(
        enabled: active,
        onActivate: toggle,
        builder: (BuildContext context, TeaPressableState state) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(tea.radiusControl),
              color: state.hovered && active ? tea.surfaceHover : null,
              boxShadow: state.focused ? teaFocusRing(tea) : null,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  width: 16,
                  height: 16,
                  margin: const EdgeInsets.only(top: 1),
                  decoration: BoxDecoration(
                    color: value
                        ? (active ? tea.accent : tea.borderStrong)
                        : tea.surfaceRaised,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                      color: active ? tea.borderStrong : tea.border,
                    ),
                  ),
                  child: value
                      ? Icon(
                          Icons.check,
                          size: 12,
                          color: active ? tea.onAccent : tea.surfaceRaised,
                        )
                      : null,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: active ? tea.text : tea.textTertiary,
                          height: 1.3,
                        ),
                      ),
                      if (description != null && description!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            description!,
                            style: TextStyle(
                              fontSize: 11,
                              color: tea.textTertiary,
                              height: 1.35,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Static token progress track. When [fraction] is null the track stays empty
/// (no indeterminate animation) so idle/unknown states never spin forever.
class SettingsProgressBar extends StatelessWidget {
  const SettingsProgressBar({super.key, this.fraction, this.height = 6});

  final double? fraction;
  final double height;

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    final double? value = fraction;
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: Container(
        height: height,
        color: tea.surfaceHover,
        alignment: Alignment.centerLeft,
        child: value == null
            ? const SizedBox.shrink()
            : FractionallySizedBox(
                widthFactor: value.isFinite ? value.clamp(0.0, 1.0) : 0,
                heightFactor: 1,
                child: ColoredBox(color: tea.accent),
              ),
      ),
    );
  }
}

/// Uniform error banner that branches on `TeaAppError.code`.
class SettingsErrorBanner extends StatelessWidget {
  const SettingsErrorBanner({
    super.key,
    required this.error,
    this.title = '操作未完成',
    this.onRetry,
    this.retryLabel = '重试',
  });

  final Object error;
  final String title;
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    return TeaBanner(
      tone: TeaBannerTone.danger,
      title: title,
      message: describeSettingsError(error),
      actionLabel: onRetry == null ? null : retryLabel,
      onAction: onRetry,
    );
  }
}

class SettingsSuccessBanner extends StatelessWidget {
  const SettingsSuccessBanner({super.key, required this.message, this.title});

  final String message;
  final String? title;

  @override
  Widget build(BuildContext context) {
    return TeaBanner(
      tone: TeaBannerTone.success,
      title: title,
      message: message,
    );
  }
}

class SettingsNoticeBanner extends StatelessWidget {
  const SettingsNoticeBanner({
    super.key,
    required this.message,
    this.title,
    this.tone = TeaBannerTone.info,
  });

  final String message;
  final String? title;
  final TeaBannerTone tone;

  @override
  Widget build(BuildContext context) {
    return TeaBanner(tone: tone, title: title, message: message);
  }
}

/// Horizontal hairline divider.
class SettingsDivider extends StatelessWidget {
  const SettingsDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(height: 1, color: context.tea.hairline);
  }
}
