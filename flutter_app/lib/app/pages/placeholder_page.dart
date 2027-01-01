import 'package:material_ui/material_ui.dart';

import '../../core/theme/tea_theme.dart';

/// 页面容器占位：F3a 只交付导航壳，各业务页由 Batch 2/3 替换本占位。
class TeaPlaceholderPage extends StatelessWidget {
  const TeaPlaceholderPage({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.caption,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: tea.text,
              height: 1.25,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 12.5,
              color: tea.textSecondary,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 24,
                  ),
                  decoration: BoxDecoration(
                    color: tea.surface,
                    border: Border.all(color: tea.border),
                    borderRadius: BorderRadius.circular(tea.radiusCard),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(icon, size: 26, color: tea.textTertiary),
                      const SizedBox(height: 10),
                      Text(
                        caption,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: tea.textTertiary,
                          height: 1.6,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
