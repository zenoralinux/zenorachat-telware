import 'package:telware_cross_platform/features/chat/enum/chatting_enums.dart';

/// Presentation rules for message reaction pills. Aggregate data remains in
/// the message model for every room type; only the numeric badge is channel-only.
class ZenoraReactionDisplayPolicy {
  ZenoraReactionDisplayPolicy._();

  static bool showsCounter(ChatType? chatType) =>
      chatType == ChatType.channel;
}
