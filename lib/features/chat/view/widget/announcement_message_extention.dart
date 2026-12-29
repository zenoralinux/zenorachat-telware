import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:go_router/go_router.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/routes/routes.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_avatar_accent.dart';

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
    Palette.bind(context);
    // The Web client only exposes discussion actions for posts that have a
    // real channel-to-discussion-group mirror mapping.
    if (message.channelCommentsRootMessageId <= 0 ||
        message.channelCommentsGroupRoomId <= 0) {
      return const SizedBox.shrink();
    }

    final participants = message.channelCommentParticipants.take(3).toList();
    final count = message.channelCommentsCount;
    final accent = Palette.primary;
    final label = count == 0
        ? 'Leave a comment'
        : count == 1
            ? '1 comment'
            : '$count comments';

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
                      key: const ValueKey('channel-comment-participants'),
                      width: 25.0 + ((participants.length - 1) * 12.0),
                      height: 25,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          for (var index = 0; index < participants.length; index++)
                            Positioned(
                              left: index * 12.0,
                              child: _CommentAvatar(
                                key: ValueKey('channel-comment-avatar-${participants[index]['user_id'] ?? index}'),
                                participant: participants[index],
                              ),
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

class _CommentAvatar extends StatefulWidget {
  const _CommentAvatar({super.key, required this.participant});

  final Map<String, dynamic> participant;

  @override
  State<_CommentAvatar> createState() => _CommentAvatarState();
}

class _CommentAvatarState extends State<_CommentAvatar> {
  late Future<Uint8List?> _avatarFuture;

  String get _avatarUrl =>
      (widget.participant['avatar_url'] ?? '').toString().trim();

  String get _displayName =>
      (widget.participant['display_name'] ??
              widget.participant['username'] ??
              'User')
          .toString()
          .trim();

  @override
  void initState() {
    super.initState();
    _avatarFuture = _loadAvatar(_avatarUrl);
  }

  @override
  void didUpdateWidget(covariant _CommentAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldUrl = (oldWidget.participant['avatar_url'] ?? '').toString().trim();
    if (oldUrl != _avatarUrl) {
      _avatarFuture = _loadAvatar(_avatarUrl);
    }
  }

  Future<Uint8List?> _loadAvatar(String rawUrl) async {
    if (rawUrl.isEmpty) return null;
    try {
      // API avatar URLs are relative (api/avatar_thumbnail.php?...).
      // The shared client resolves them, sends the persisted PHP session
      // cookie, coalesces in-flight requests and caches decoded bytes.
      return await ZenoraApiClient.instance.downloadAvatarBytes(rawUrl);
    } catch (error) {
      debugPrint('Channel comment avatar load failed: $error');
      return null;
    }
  }

  Widget _fallbackAvatar() {
    final name = _displayName;
    final initial = name.isEmpty ? '?' : String.fromCharCode(name.runes.first);
    final userId = (widget.participant['user_id'] ?? '').toString().trim();
    final avatarColor = userId.isEmpty || userId == '0'
        ? Palette.trinary
        : ZenoraAvatarAccent.forUserId(userId);
    return ColoredBox(
      color: avatarColor,
      child: Center(
        child: Text(
          initial.toUpperCase(),
          style:  TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: Palette.primaryText,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Palette.bind(context);
    return Container(
      width: 25,
      height: 25,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: Palette.background, width: 2),
      ),
      clipBehavior: Clip.antiAlias,
      child: FutureBuilder<Uint8List?>(
        future: _avatarFuture,
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes == null || bytes.isEmpty) return _fallbackAvatar();
          return Image.memory(
            bytes,
            width: 25,
            height: 25,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (context, error, stackTrace) => _fallbackAvatar(),
          );
        },
      ),
    );
  }
}
