import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/core/theme/tea_theme.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_focus.dart';

import '../assistant_providers.dart';

/// 右栏空态：W3-A 只预留 slot；W3-B 注入待审计划、任务卡与工作台面板。
class AssistantRightPanelEmptyState extends StatelessWidget {
  const AssistantRightPanelEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    final TeaThemeExtension tea = context.tea;
    return Center(
      key: const Key('assistant-right-panel-empty'),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: tea.surfaceRaised,
                borderRadius: BorderRadius.circular(tea.radiusCard),
                border: Border.all(color: tea.border),
              ),
              child: Icon(
                Icons.view_sidebar_outlined,
                size: 22,
                color: tea.textTertiary,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '右栏工作区',
              textAlign: TextAlign.center,
              style: teaTextStyle(
                context,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: tea.text,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '待审计划、任务卡与工作台将在此显示。',
              textAlign: TextAlign.center,
              style: teaTextStyle(
                context,
                fontSize: 12,
                color: tea.textSecondary,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 右栏 slot：未传 builder 时显示空态；传入后由 W3-B 负责渲染。
class AssistantRightPanelSlot extends ConsumerWidget {
  const AssistantRightPanelSlot({super.key, this.builder});

  final AssistantRightPanelBuilder? builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TeaThemeExtension tea = context.tea;
    final AssistantRightPanelSlotContext slot = ref.watch(
      assistantRightPanelSlotContextProvider,
    );
    final AssistantRightPanelBuilder? panel = builder;
    return Container(
      key: const Key('assistant-right-panel'),
      width: 300,
      height: double.infinity,
      decoration: BoxDecoration(
        color: tea.bg,
        border: Border(left: BorderSide(color: tea.border)),
      ),
      child: panel == null
          ? const AssistantRightPanelEmptyState()
          : panel(context, slot),
    );
  }
}

/// 左栏固定宽度（与 Codex 三栏根壳一致；960 紧凑视口仍可完整容纳）。
const double assistantSidebarWidth = 248;
