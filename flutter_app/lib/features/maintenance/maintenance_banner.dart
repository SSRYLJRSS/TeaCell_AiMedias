import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_banner.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_button.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';

import '../settings/settings_models.dart' show LibraryMaintenanceStatus;
import 'maintenance_gateway.dart';

/// 全局总仓维护横幅（TitleBar 下、页面主内容上方）。
///
/// 只挡写入，读取/浏览仍可用；读取失败时明确提示「写入是否受限尚未确认」，
/// 不显示为已解锁；此前已确认维护中时保留维护态。
class MaintenanceBanner extends ConsumerStatefulWidget {
  const MaintenanceBanner({super.key});

  @override
  ConsumerState<MaintenanceBanner> createState() => _MaintenanceBannerState();
}

class _MaintenanceBannerState extends ConsumerState<MaintenanceBanner> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // 测试/未注入真实桥接时没有可读来源：不发起读取，也不把不可用误报成故障。
      if (ref.read(maintenanceGatewayProvider) is UnavailableMaintenanceGateway) {
        return;
      }
      final MaintenanceState state = ref.read(maintenanceStatusProvider);
      if (!state.loading && !state.loaded) {
        unawaited(ref.read(maintenanceStatusProvider.notifier).refresh());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final MaintenanceState state = ref.watch(maintenanceStatusProvider);
    final LibraryMaintenanceStatus? status = state.status;
    final TeaThemeExtension tea = context.tea;

    Widget wrap(Widget banner) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: banner,
      );
    }

    if (status != null && status.active) {
      return wrap(
        TeaBanner(
          key: const ValueKey<String>('library-maintenance-banner'),
          tone: TeaBannerTone.status,
          title: '维护期间只挡写入，搜索与读取仍可用',
          message:
              '总仓维护中：${status.reasonLabel}。素材可以浏览，新的写入操作会等维护结束后再进行。',
          actionLabel: state.error == null ? null : '重新检查',
          onAction: state.error == null
              ? null
              : () => unawaited(
                  ref.read(maintenanceStatusProvider.notifier).refresh(),
                ),
        ),
      );
    }

    if (state.error != null) {
      return wrap(
        Container(
          key: const ValueKey<String>('library-maintenance-banner'),
          padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
          decoration: BoxDecoration(
            color: tea.danger.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(tea.radiusControl),
            border: Border.all(
              color: tea.danger.withValues(alpha: 0.45),
              width: 1,
            ),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '无法读取总仓维护状态：${state.error}。写入是否受限尚未确认，请稍后重试。',
                  style: teaTextStyle(
                    context,
                    fontSize: 12,
                    color: tea.danger,
                    height: 1.45,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TeaButton(
                key: const ValueKey<String>('library-maintenance-retry'),
                label: '重试',
                size: TeaButtonSize.small,
                onPressed: () => unawaited(
                  ref.read(maintenanceStatusProvider.notifier).refresh(),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return const SizedBox.shrink();
  }
}
