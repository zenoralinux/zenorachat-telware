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
