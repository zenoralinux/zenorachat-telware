import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';

/// Mirrors the Web client's message-delete visibility rules.
///
/// The server remains authoritative and rechecks every Delete for Everyone
/// request. This helper only prevents unavailable actions from being shown.
bool canDeleteZenoraMessage({
  required bool isOwnMessage,
  required ChatType? chatType,
  bool isSavedMessages = false,
  bool isSiteAdmin = false,
  bool isRoomOwner = false,
  bool canDeleteMessages = false,
}) {
  if (isOwnMessage) return true;
  if (isSavedMessages || chatType == null) return false;

  // The Web client permits either DM participant to request shared deletion.
  if (chatType == ChatType.private) return true;

  if (chatType == ChatType.group || chatType == ChatType.channel) {
    return isSiteAdmin || isRoomOwner || canDeleteMessages;
  }

  return false;
}

/// Whether Edit should be offered for this message.
///
/// Own messages remain editable. In groups/channels, editing another member's
/// message requires the room's explicit can_edit_messages capability.
bool canEditZenoraMessage({
  required bool isOwnMessage,
  required ChatType? chatType,
  bool isSavedMessages = false,
  bool isSiteAdmin = false,
  bool isRoomOwner = false,
  bool canEditMessages = false,
}) {
  if (isOwnMessage) return true;
  if (isSavedMessages || chatType == null) return false;

  if (chatType == ChatType.private) return isSiteAdmin;

  if (chatType == ChatType.group || chatType == ChatType.channel) {
    return isSiteAdmin || isRoomOwner || canEditMessages;
  }

  return false;
}

/// Whether Pin/Unpin should be offered for a persisted message.
///
/// Private conversations retain their existing participant-level behavior.
/// In groups/channels, a user needs the explicit can_pin_messages permission
/// or an elevated room/site role; merely being listed as an admin is not enough.
bool canPinZenoraMessage({
  required ChatType? chatType,
  bool isSiteAdmin = false,
  bool isRoomOwner = false,
  bool canPinMessages = false,
}) {
  if (chatType == null) return false;
  if (chatType == ChatType.private) return true;

  if (chatType == ChatType.group || chatType == ChatType.channel) {
    return isSiteAdmin || isRoomOwner || canPinMessages;
  }

  return false;
}
