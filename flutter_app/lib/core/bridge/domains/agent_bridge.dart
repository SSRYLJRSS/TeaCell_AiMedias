import 'package:teacell_ai_media_manager/core/bridge/bridge_invoker.dart';
import 'package:teacell_ai_media_manager/src/rust/api/agent.dart' as rust;

/// `agent` domain adapter: 8 bridged commands.
class AgentBridge {
  Future<Object?> agentHostStart([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.agentHostStart, args);

  Future<Object?> agentHostOpenConversation([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.agentHostOpenConversation, args);

  Future<Object?> agentHostSend([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.agentHostSend, args);

  Future<Object?> agentHostCancelRun([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.agentHostCancelRun, args);

  Future<Object?> agentHostCloseConversation([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.agentHostCloseConversation, args);

  Future<Object?> agentHostConversationHistory([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.agentHostConversationHistory, args);

  Future<Object?> getAgentModelProxy([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getAgentModelProxy, args);

  Future<Object?> setAgentModelProxy([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.setAgentModelProxy, args);
}
