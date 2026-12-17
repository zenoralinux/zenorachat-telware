import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';

/// The unread Mention & Reply jump shortcut is a group-only feature.
/// Normal message replies are handled separately and remain available in DMs.
bool shouldShowMentionReplyJump(ChatType chatType) =>
    chatType == ChatType.group;
