import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';

/// Determines message alignment using room semantics, not author identity alone.
/// Telegram channel posts are incoming/read-only publications for every viewer,
/// including the channel owner who created the post.
bool isZenoraMessageOutgoing({
  required ChatType roomType,
  required String senderId,
  required String currentUserId,
  bool isChannelGroupMirror = false,
}) {
  if (roomType == ChatType.channel || isChannelGroupMirror) return false;
  return currentUserId.isNotEmpty && senderId.isNotEmpty && senderId == currentUserId;
}

/// Room sender avatars follow Telegram-style semantics:
/// member avatars belong to groups, never to broadcast channel posts.
bool shouldShowMessageSenderAvatar({
  required ChatType roomType,
  required bool isSystemMessage,
  required String currentUserId,
  required bool isOutgoingMessage,
}) {
  return roomType == ChatType.group &&
      !isSystemMessage &&
      currentUserId.isNotEmpty &&
      !isOutgoingMessage;
}
