import 'package:material_ui/material_ui.dart';

import '../../core/contracts/platform_capabilities.dart';
import '../../features/super_search/super_search_page.dart';

/// 应用壳层到超级搜索页的委托入口：保留既有页面 key 约定
/// （`page-super-search` / `super-search-back`），真实实现位于
/// `features/super_search/super_search_page.dart`。
class SuperSearchEntryPage extends StatelessWidget {
  const SuperSearchEntryPage({
    super.key,
    required this.capabilities,
    required this.onBack,
    this.onOpenSettings,
  });

  final PlatformCapabilities capabilities;
  final VoidCallback onBack;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return SuperSearchPage(
      capabilities: capabilities,
      onBack: onBack,
      onOpenSettings: onOpenSettings,
    );
  }
}
