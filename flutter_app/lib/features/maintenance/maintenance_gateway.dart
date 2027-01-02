import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/bridge/bridge_failure.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_adapter.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_api.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart';
import 'package:teacell_ai_media_manager/core/state/tea_app_error.dart';

import '../settings/settings_models.dart'
    show LibraryMaintenanceStatus, settingsJsonMap;

/// 总仓维护状态读取接缝：生产走 `library_maintenance.libraryMaintenanceStatus`，
/// 测试可注入 fake 驱动 active / inactive / 读取失败场景。
abstract interface class MaintenanceGateway {
  Future<LibraryMaintenanceStatus> loadStatus();
}

class BridgeMaintenanceGateway implements MaintenanceGateway {
  BridgeMaintenanceGateway(this.adapter);

  final BridgeClientAdapter adapter;

  @override
  Future<LibraryMaintenanceStatus> loadStatus() async {
    final Map<String, Object?>? map = settingsJsonMap(
      await adapter.client.libraryMaintenanceBridge.libraryMaintenanceStatus(),
    );
    if (map == null) {
      throw const BridgeFailure(
        code: TeaErrorCodes.invalidResponse,
        message: 'library_maintenance.libraryMaintenanceStatus 返回了非对象结果。',
      );
    }
    return LibraryMaintenanceStatus.fromJson(map);
  }
}

class UnavailableMaintenanceGateway implements MaintenanceGateway {
  const UnavailableMaintenanceGateway();

  @override
  Future<LibraryMaintenanceStatus> loadStatus() async {
    throw const BridgeFailure(
      code: TeaErrorCodes.unsupported,
      message: '总仓维护状态桥接不可用：请通过 BridgeClientAdapter 或注入 MaintenanceGateway。',
    );
  }
}

final Provider<MaintenanceGateway> maintenanceGatewayProvider =
    Provider<MaintenanceGateway>((Ref ref) {
      try {
        if (!ref.watch(bridgeClientProvider.exists)) {
          return const UnavailableMaintenanceGateway();
        }
        final BridgeClientApi api = ref.watch(bridgeClientProvider);
        if (api is BridgeClientAdapter) {
          return BridgeMaintenanceGateway(api);
        }
      } catch (_) {
        // Bridge not mounted / unsupported test double.
      }
      return const UnavailableMaintenanceGateway();
    });

String maintenanceErrorText(Object? error) {
  if (error is BridgeFailure) {
    return error.message.trim().isEmpty ? error.code : error.message.trim();
  }
  if (error is TeaAppError) {
    return error.message.trim().isEmpty ? error.code : error.message.trim();
  }
  final String text = error?.toString().trim() ?? '';
  if (text.startsWith('Exception: ')) {
    return text.substring('Exception: '.length).trim();
  }
  return text.isEmpty ? '操作未完成，请稍后重试。' : text;
}

@immutable
class MaintenanceState {
  const MaintenanceState({
    this.status,
    this.error,
    this.loading = false,
    this.loaded = false,
  });

  /// 最近一次成功读取的状态；读取失败时保留，不假装已解锁。
  final LibraryMaintenanceStatus? status;
  final String? error;
  final bool loading;
  final bool loaded;

  MaintenanceState copyWith({
    LibraryMaintenanceStatus? status,
    String? error,
    bool clearError = false,
    bool? loading,
    bool? loaded,
  }) {
    return MaintenanceState(
      status: status ?? this.status,
      error: clearError ? null : (error ?? this.error),
      loading: loading ?? this.loading,
      loaded: loaded ?? this.loaded,
    );
  }
}

class MaintenanceStatusNotifier extends Notifier<MaintenanceState> {
  @override
  MaintenanceState build() => const MaintenanceState();

  Future<void> refresh() async {
    if (state.loading) return;
    state = state.copyWith(loading: true);
    try {
      final LibraryMaintenanceStatus status = await ref
          .read(maintenanceGatewayProvider)
          .loadStatus();
      state = MaintenanceState(status: status, loading: false, loaded: true);
    } catch (error) {
      state = MaintenanceState(
        status: state.status,
        error: maintenanceErrorText(error),
        loading: false,
        loaded: true,
      );
    }
  }
}

final NotifierProvider<MaintenanceStatusNotifier, MaintenanceState>
maintenanceStatusProvider =
    NotifierProvider<MaintenanceStatusNotifier, MaintenanceState>(
      MaintenanceStatusNotifier.new,
    );
