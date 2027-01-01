import 'package:material_ui/material_ui.dart';

import '../../core/contracts/platform_capabilities.dart';
import '../../core/theme/tea_theme.dart';
import '../widgets/tea_back_button.dart';

/// 超级搜索入口（F3a 占位）：由双击底栏「素材库」或主修饰键 + Shift + F 进入。
class SuperSearchEntryPage extends StatelessWidget {
  const SuperSearchEntryPage({
    super.key,
    required this.capabilities,
    required this.onBack,
  });

  final PlatformCapabilities capabilities;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final tea = context.tea;
    final shortcut = capabilities.superSearchShortcutLabel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
          child: Row(
            children: <Widget>[
              TeaBackButton(
                key: const ValueKey<String>('super-search-back'),
                onPressed: onBack,
              ),
              const SizedBox(width: 6),
              Text(
                '超级搜索',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: tea.text,
                  height: 1.2,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: tea.surface,
                  border: Border.all(color: tea.border),
                  borderRadius: BorderRadius.circular(tea.radiusControl),
                ),
                child: Text(
                  shortcut,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: tea.textTertiary,
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Container(
                      height: 40,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: tea.surfaceRaised,
                        border: Border.all(color: tea.border),
                        borderRadius:
                            BorderRadius.circular(tea.radiusControl),
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(Icons.search, size: 16, color: tea.textTertiary),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '搜索素材、标签或画面描述…',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                color: tea.textTertiary,
                                height: 1.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                      decoration: BoxDecoration(
                        color: tea.surface,
                        border: Border.all(color: tea.border),
                        borderRadius: BorderRadius.circular(tea.radiusCard),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.travel_explore_outlined,
                            size: 28,
                            color: tea.textTertiary,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '超级搜索入口已就绪',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: tea.text,
                              height: 1.3,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '双击底栏「素材库」或按 $shortcut 可随时进入；'
                            '三区条件、诊断提示与结果网格将在后续批次接入。',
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
