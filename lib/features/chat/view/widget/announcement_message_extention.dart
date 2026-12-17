import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';

class AnnouncementExtenstion extends StatelessWidget {
  const AnnouncementExtenstion({
    super.key,
    required this.isSentByMe,
    required this.message,
    required this.thread,
    this.chatModel,
    required this.chatId,
  });

  final bool isSentByMe;
  final MessageModel message;
  final List<MessageModel>? thread;
  final ChatModel? chatModel;
  final String chatId;

  @override
  Widget build(BuildContext context) {
    // The Web client only exposes discussion actions for posts that have a
    // real channel-to-discussion-group mirror mapping.
    if (message.channelCommentsRootMessageId <= 0 ||
        message.channelCommentsGroupRoomId <= 0) {
      return const SizedBox.shrink();
    }

    final participants = message.channelCommentParticipants.take(3).toList();
    final count = message.channelCommentsCount;
    final accent = Palette.primary;
    final label = count > 0 ? '$count دیدگاه' : 'ثبت اولین دیدگاه';

    return Padding(
      padding: const EdgeInsets.only(top: 7),
      child: Column(
        children: [
          Divider(thickness: 1, height: 10, color: Palette.primary.withValues(alpha: .22)),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              final channel = chatModel;
              if (channel == null || chatId.trim().isEmpty) return;
              context.push(Routes.threadScreen, extra: {
                'announcement': message,
                'thread': const <MessageModel>[],
                'chatModel': channel,
                'chatId': chatId,
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  if (participants.isNotEmpty)
                    SizedBox(
                      width: participants.length == 1 ? 25 : 41,
                      height: 25,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          for (var index = 0; index < participants.length; index++)
                            Positioned(
                              left: index * 12.0,
                              child: _CommentAvatar(participant: participants[index]),
                            ),
                        ],
                      ),
                    ),
                  if (participants.isNotEmpty) const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: accent,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(Icons.chevron_right, size: 17, color: accent.withValues(alpha: .8)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CommentAvatar extends StatelessWidget {
  const _CommentAvatar({required this.participant});
  final Map<String, dynamic> participant;

  @override
  Widget build(BuildContext context) {
    final name = (participant['display_name'] ?? participant['username'] ?? 'کاربر').toString();
    final url = (participant['avatar_url'] ?? '').toString().trim();
    return Container(
      width: 25,
      height: 25,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Palette.background, width: 2),
      ),
      child: CircleAvatar(
        backgroundColor: Palette.trinary,
        backgroundImage: url.isEmpty ? null : NetworkImage(url),
        onBackgroundImageError: url.isEmpty ? null : (_, __) {},
        child: url.isEmpty
            ? Text(name.trim().isEmpty ? '؟' : String.fromCharCode(name.trim().runes.first),
                style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700))
            : null,
      ),
    );
  }
}
