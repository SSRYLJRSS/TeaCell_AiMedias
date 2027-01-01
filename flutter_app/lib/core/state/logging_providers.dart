import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:teacell_ai_media_manager/core/logging/frontend_logger.dart';
import 'package:teacell_ai_media_manager/core/logging/uncaught_error_forwarder.dart';
import 'package:teacell_ai_media_manager/core/state/bridge_client_api.dart';
import 'package:teacell_ai_media_manager/core/state/event_bus_providers.dart';

final Provider<FrontendLogger> frontendLoggerProvider =
    Provider<FrontendLogger>((Ref ref) {
      final BridgeClientApi client = ref.watch(bridgeClientProvider);
      return FrontendLogger(bridge: client);
    });

final Provider<UncaughtErrorForwarder> uncaughtErrorForwarderProvider =
    Provider<UncaughtErrorForwarder>((Ref ref) {
      final UncaughtErrorForwarder forwarder = UncaughtErrorForwarder(
        logger: ref.watch(frontendLoggerProvider),
      );
      ref.onDispose(forwarder.dispose);
      return forwarder;
    });
