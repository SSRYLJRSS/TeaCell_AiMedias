import 'package:teacell_ai_media_manager/core/bridge/bridge_invoker.dart';
import 'package:teacell_ai_media_manager/src/rust/api/conversations.dart'
    as rust;

/// `conversations` domain adapter: 12 bridged commands.
class ConversationsBridge {
  Future<Object?> createConversation([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.createConversation, args);

  Future<Object?> listConversations([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.listConversations, args);

  Future<Object?> getConversation([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getConversation, args);

  Future<Object?> renameConversation([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.renameConversation, args);

  Future<Object?> setConversationArchived([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.setConversationArchived, args);

  Future<Object?> deleteConversation([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.deleteConversation, args);

  Future<Object?> setConversationPinned([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.setConversationPinned, args);

  Future<Object?> touchConversationActivity([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.touchConversationActivity, args);

  Future<Object?> saveConversationDraft([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.saveConversationDraft, args);

  Future<Object?> attachConversationAsset([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.attachConversationAsset, args);

  Future<Object?> linkConversation([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.linkConversation, args);

  Future<Object?> getConversationWork([
    Map<String, Object?> args = const <String, Object?>{},
  ]) => invokeBridgeJson(rust.getConversationWork, args);
}
