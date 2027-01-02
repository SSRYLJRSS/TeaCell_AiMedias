import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:teacell_ai_media_manager/app/tea_app.dart';
import 'package:teacell_ai_media_manager/app/tea_title_bar.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';
import 'package:teacell_ai_media_manager/core/widgets/tea_banner.dart';
import 'package:teacell_ai_media_manager/features/assistant/chat/assistant_providers.dart'
    show assistantGatewayProvider, assistantRetryDelayProvider;
import 'package:teacell_ai_media_manager/features/maintenance/maintenance_gateway.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_events.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_gateway.dart';
import 'package:teacell_ai_media_manager/features/settings/settings_models.dart';

import '../../helpers/pump_tea_app.dart';
import '../assistant/chat/assistant_test_support.dart';
import '../settings/settings_test_support.dart';

const LibraryMaintenanceStatus _inactive = LibraryMaintenanceStatus(
  active: false,
  reason: null,
  migration: null,
);

LibraryMaintenanceStatus _active([String? reason]) {
  return LibraryMaintenanceStatus(
    active: true,
    reason: reason ?? '正在迁移素材到新磁盘',
    migration: null,
  );
}

class _FakeMaintenanceGateway implements MaintenanceGateway {
  _FakeMaintenanceGateway(this.results);

  final List<Object> results;
  int calls = 0;

  @override
  Future<LibraryMaintenanceStatus> loadStatus() async {
    calls += 1;
    final int index = calls - 1;
    if (index < results.length) {
      final Object result = results[index];
      if (result is LibraryMaintenanceStatus) return result;
      throw result;
    }
    return _inactive;
  }
}

Finder _banner() =>
    find.byKey(const ValueKey<String>('library-maintenance-banner'));

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  test(
    'maintenanceErrorText 保留 BridgeFailure/TeaAppError 文案并去掉 Exception 前缀',
    () {
      expect(
        maintenanceErrorText(
          const BridgeFailure(code: 'X', message: '无法连接总仓状态'),
        ),
        '无法连接总仓状态',
      );
      expect(
        maintenanceErrorText(
          const TeaAppError(
            code: 'X',
            message: '  ',
            requestId: 'req',
            durationMs: 1,
          ),
        ),
        'X',
      );
      expect(maintenanceErrorText(Exception('桥接未启动')), '桥接未启动');
      expect(maintenanceErrorText(null), '操作未完成，请稍后重试。');
    },
  );

  testWidgets('总仓维护横幅：active 显示在标题栏下方，说明只挡写入、素材可浏览且跨页可见', (
    WidgetTester tester,
  ) async {
    final _FakeMaintenanceGateway gateway = _FakeMaintenanceGateway(<Object>[
      _active(),
    ]);
    await pumpTeaApp(
      tester,
      overrides: <Override>[
        maintenanceGatewayProvider.overrideWithValue(gateway),
      ],
    );
    final Finder banner = _banner();
    expect(banner, findsOneWidget);
    expect(gateway.calls, 1);
    expect(find.textContaining('总仓维护中：正在迁移素材到新磁盘。'), findsOneWidget);
    expect(find.textContaining('素材可以浏览'), findsOneWidget);
    expect(find.textContaining('新的写入操作会等维护结束后再进行'), findsOneWidget);
    expect(find.textContaining('只挡写入'), findsOneWidget);
    expect(find.textContaining('搜索与读取仍可用'), findsOneWidget);
    expect(tester.widget(banner), isA<TeaBanner>());
    expect(tester.widget<TeaBanner>(banner).tone, TeaBannerTone.status);

    // 位于标题栏下方、页面内容上方。
    final Rect bannerRect = tester.getRect(banner);
    final Rect titleRect = tester.getRect(find.byType(TeaTitleBar));
    expect(bannerRect.top, greaterThanOrEqualTo(titleRect.bottom - 0.1));
    expect(find.text('暂无进行中的任务'), findsOneWidget);
    // 切到设置页仍可见（全局横幅）。
    await _tap(tester, find.byKey(const ValueKey<String>('settings-button')));
    expect(find.byKey(const ValueKey<String>('page-settings')), findsOneWidget);
    expect(banner, findsOneWidget);
  });

  testWidgets('总仓维护横幅：inactive 时隐藏，不占布局', (WidgetTester tester) async {
    final _FakeMaintenanceGateway gateway = _FakeMaintenanceGateway(<Object>[
      _inactive,
    ]);
    await pumpTeaApp(
      tester,
      overrides: <Override>[
        maintenanceGatewayProvider.overrideWithValue(gateway),
      ],
    );
    expect(gateway.calls, 1);
    expect(_banner(), findsNothing);
    expect(find.textContaining('总仓维护中'), findsNothing);
  });

  testWidgets('总仓维护横幅：读取失败明确提示未确认且可重试，不假装已解锁', (WidgetTester tester) async {
    final _FakeMaintenanceGateway gateway = _FakeMaintenanceGateway(<Object>[
      const BridgeFailure(code: 'MAINTENANCE_READ', message: '无法连接总仓状态'),
      _active(),
    ]);
    await pumpTeaApp(
      tester,
      overrides: <Override>[
        maintenanceGatewayProvider.overrideWithValue(gateway),
      ],
    );
    expect(_banner(), findsOneWidget);
    expect(find.textContaining('无法读取总仓维护状态：无法连接总仓状态'), findsOneWidget);
    expect(find.textContaining('写入是否受限尚未确认'), findsOneWidget);
    expect(find.textContaining('总仓维护中'), findsNothing);

    await _tap(
      tester,
      find.byKey(const ValueKey<String>('library-maintenance-retry')),
    );
    expect(gateway.calls, 2);
    expect(find.textContaining('无法读取总仓维护状态'), findsNothing);
    expect(find.textContaining('总仓维护中：正在迁移素材到新磁盘。'), findsOneWidget);
  });

  testWidgets('总仓维护横幅：已确认维护中后刷新失败保留上次维护态，不回退成正常', (WidgetTester tester) async {
    final _FakeMaintenanceGateway gateway = _FakeMaintenanceGateway(<Object>[
      _active(),
      const BridgeFailure(code: 'MAINTENANCE_READ', message: '无法连接总仓状态'),
    ]);
    await pumpTeaApp(
      tester,
      overrides: <Override>[
        maintenanceGatewayProvider.overrideWithValue(gateway),
      ],
    );
    expect(find.textContaining('总仓维护中：正在迁移素材到新磁盘。'), findsOneWidget);
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(TeaApp)),
    );
    await container.read(maintenanceStatusProvider.notifier).refresh();
    await tester.pumpAndSettle();
    expect(gateway.calls, 2);
    expect(container.read(maintenanceStatusProvider).status?.active, isTrue);
    expect(find.textContaining('总仓维护中：正在迁移素材到新磁盘。'), findsOneWidget);
    expect(find.textContaining('无法读取总仓维护状态'), findsNothing);
    expect(find.text('重新检查'), findsOneWidget);
    expect(find.textContaining('只挡写入'), findsOneWidget);
  });

  testWidgets('总仓维护横幅：此前为正常但刷新失败时显式告警，不假装正常', (WidgetTester tester) async {
    final _FakeMaintenanceGateway gateway = _FakeMaintenanceGateway(<Object>[
      _inactive,
      const BridgeFailure(code: 'MAINTENANCE_READ', message: '无法连接总仓状态'),
    ]);
    await pumpTeaApp(
      tester,
      overrides: <Override>[
        maintenanceGatewayProvider.overrideWithValue(gateway),
      ],
    );
    expect(_banner(), findsNothing);
    final ProviderContainer container = ProviderScope.containerOf(
      tester.element(find.byType(TeaApp)),
    );
    await container.read(maintenanceStatusProvider.notifier).refresh();
    await tester.pumpAndSettle();
    expect(_banner(), findsOneWidget);
    expect(find.textContaining('无法读取总仓维护状态：无法连接总仓状态'), findsOneWidget);
    expect(find.textContaining('写入是否受限尚未确认'), findsOneWidget);
    expect(find.textContaining('总仓维护中'), findsNothing);
  });

  testWidgets('总仓维护横幅：离开设置页后重新读取维护状态', (WidgetTester tester) async {
    final _FakeMaintenanceGateway gateway = _FakeMaintenanceGateway(<Object>[
      _inactive,
      _active('迁移收尾'),
    ]);
    final FakeSettingsEvents events = FakeSettingsEvents();
    addTearDown(events.disposeAll);
    await pumpTeaApp(
      tester,
      overrides: <Override>[
        maintenanceGatewayProvider.overrideWithValue(gateway),
        settingsGatewayProvider.overrideWithValue(FakeSettingsGateway()),
        settingsEventsProvider.overrideWithValue(events),
        assistantGatewayProvider.overrideWithValue(FakeAssistantGateway()),
        assistantRetryDelayProvider.overrideWithValue(Duration.zero),
      ],
    );
    expect(gateway.calls, 1);
    expect(_banner(), findsNothing);
    await _tap(tester, find.byKey(const ValueKey<String>('settings-button')));
    expect(find.byKey(const ValueKey<String>('page-settings')), findsOneWidget);
    await _tap(
      tester,
      find.byKey(const ValueKey<String>('settings-back-button')),
    );
    expect(gateway.calls, 2);
    expect(find.textContaining('总仓维护中：迁移收尾。'), findsOneWidget);
  });

  testWidgets('总仓维护横幅：未注入真实桥接时不读取也不误报故障', (WidgetTester tester) async {
    await pumpTeaApp(tester);
    expect(_banner(), findsNothing);
    expect(find.textContaining('无法读取总仓维护状态'), findsNothing);
  });
}
