import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/contracts/contracts.dart';
import 'viewer_launcher.dart';
import 'viewer_page.dart';

/// 查看器宿主：打开时用 [ViewerPage] 替换 [child]（连续打开 = 全屏覆盖），
/// 关闭后恢复 [child]。
///
/// 外壳集成（W2-D）：把应用主体（含底部导航栏 / 标题栏下方内容区）放进
/// [child]。查看器打开时整个 [child]（包括底部导航栏）随替换一起卸载，
/// 满足「打开查看器时隐藏底部导航栏」；沉浸浏览另外通过
/// [viewerImmersiveProvider] 暴露，供外壳在需要时联动隐藏外层 chrome。
class ViewerHost extends ConsumerWidget {
  const ViewerHost({
    super.key,
    required this.child,
    this.pageBuilder,
  });

  final Widget child;

  /// 测试或外壳自定义查看器页时的构造钩子；默认构造 [ViewerPage]。
  final Widget Function(
    BuildContext context,
    ViewerOpenRequest request,
    VoidCallback onClose,
  )?
  pageBuilder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<ViewerOpenRequest?>(
      viewerOpenRequestProvider,
      (ViewerOpenRequest? previous, ViewerOpenRequest? next) {
        if (next == null && previous != null) {
          ref.read(viewerImmersiveProvider.notifier).reset();
        }
      },
    );
    final ViewerOpenRequest? request = ref.watch(viewerOpenRequestProvider);
    if (request == null) return child;
    final ViewerLauncher launcher = ref.read(viewerLauncherProvider);
    return pageBuilder?.call(
          context,
          request,
          () {
            unawaited(launcher.close());
          },
        ) ??
        ViewerPage(
          request: request,
          onClose: () {
            unawaited(launcher.close());
          },
        );
  }
}
