import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';

/// Pure rules for the operations exposed by the chat-list Action Mode.
class ChatBulkActionPlan {
  const ChatBulkActionPlan._();

  static bool isDirectMessage(ChatModel chat) =>
      chat.type == ChatType.private && !chat.isSavedMessages;

  static bool isSavedMessages(ChatModel chat) => chat.isSavedMessages;

  static List<ChatModel> deletableChats(Iterable<ChatModel> chats) =>
      chats.where((chat) => !chat.isOwner).toList(growable: false);

  /// DMs can be hidden for both participants. Groups/channels are always
  /// left for the current account, and Saved Messages only clears locally.
  static Map<String, String> deleteScopes(
    Iterable<ChatModel> chats, {
    required bool deleteDirectMessagesForBoth,
  }) {
    final scopes = <String, String>{};
    for (final chat in chats) {
      final id = int.tryParse(chat.id ?? '') ?? 0;
      if (id <= 0 || chat.isOwner) continue;
      scopes[id.toString()] = isDirectMessage(chat) &&
              deleteDirectMessagesForBoth
          ? 'both'
          : 'me';
    }
    return scopes;
  }

  static String pinAction(Iterable<ChatModel> chats) {
    final selected = chats.toList(growable: false);
    return selected.isNotEmpty && selected.every((chat) => chat.isPinned)
        ? 'unpin'
        : 'pin';
  }

  static String muteAction(Iterable<ChatModel> chats) {
    final selected = chats.toList(growable: false);
    return selected.isNotEmpty && selected.every((chat) => chat.isMuted)
        ? 'unmute'
        : 'mute';
  }
}
