import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/core/utils/message_text_direction.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sender_name_widget.dart';

class ParentMessage extends StatelessWidget {
  const ParentMessage({
    super.key,
    required this.parentMessage,
    this.replyPreview,
    this.onTap,
    this.accentColor,
    this.isOutgoing = false,
    this.useIdentityAccent = true,
  });

  final MessageModel? parentMessage;
  final Map<String, dynamic>? replyPreview;
  final VoidCallback? onTap;
  final Color? accentColor;
  final bool isOutgoing;
  final bool useIdentityAccent;

  String get _status => (replyPreview?['status'] ?? '').toString().trim();

  String get _mediaKind {
    final serverKind = (replyPreview?['media_kind'] ?? '').toString().trim().toLowerCase();
    if (serverKind.isNotEmpty) return serverKind;

    switch (parentMessage?.messageContentType) {
      case MessageContentType.audio:
        final content = parentMessage?.content;
        return content is AudioContent && content.isMusic == true ? 'music' : 'voice';
      case MessageContentType.video:
        final content = parentMessage?.content;
        return content is VideoContent && content.isVideoNote ? 'video_note' : 'video';
      case MessageContentType.image:
        return 'photo';
      case MessageContentType.GIF:
        return 'gif';
      case MessageContentType.sticker:
        return 'sticker';
      case MessageContentType.file:
        return 'document';
      default:
        return '';
    }
  }

  String get _mediaLabel {
    switch (_mediaKind) {
      case 'voice':
        return 'Voice message';
      case 'video_note':
        return 'Video message';
      case 'video':
        return 'Video';
      case 'photo':
      case 'image':
        return 'Photo';
      case 'music':
        final title = (replyPreview?['audio_title'] ??
                (replyPreview?['audio'] is Map
                    ? (replyPreview?['audio'] as Map)['title']
                    : null) ??
                (parentMessage?.content is AudioContent
                    ? (parentMessage!.content as AudioContent).title
                    : null) ??
                '')
            .toString()
            .trim();
        return title.isNotEmpty ? title : 'Music';
      case 'gif':
        return 'GIF';
      case 'sticker':
        return 'Sticker';
      case 'document':
      case 'file':
        return 'Document';
      case 'album':
        return 'Album';
      default:
        return '';
    }
  }

  IconData get _mediaIcon {
    switch (_mediaKind) {
      case 'voice':
        return Icons.mic_rounded;
      case 'video_note':
      case 'video':
        return Icons.videocam_rounded;
      case 'photo':
      case 'image':
        return Icons.photo_rounded;
      case 'music':
        return Icons.music_note_rounded;
      case 'gif':
        return Icons.movie_creation_outlined;
      case 'sticker':
        return Icons.emoji_emotions_outlined;
      case 'document':
      case 'file':
        return Icons.insert_drive_file_outlined;
      case 'album':
        return Icons.photo_library_outlined;
      default:
        return Icons.reply_rounded;
    }
  }

  String _durationLabel() {
    final rawDuration = replyPreview?['duration'] ??
        (parentMessage?.content is AudioContent
            ? (parentMessage!.content as AudioContent).duration
            : null) ??
        (parentMessage?.content is VideoContent
            ? (parentMessage!.content as VideoContent).duration
            : null);
    final seconds = (double.tryParse(rawDuration?.toString() ?? '') ?? 0)
        .round()
        .clamp(0, 86400);
    if (seconds <= 0) return '';
    return "${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}";
  }

  @override
  Widget build(BuildContext context) {
    final themeColors = ZenoraThemeColors.of(context);
    final foregroundColor =
        isOutgoing ? themeColors.outgoingBubbleText : themeColors.incomingText;
    final metadataColor =
        isOutgoing ? themeColors.outgoingMetadata : themeColors.incomingMetadata;
    final unavailable = _status == 'unavailable';
    final previewText = (replyPreview?['text'] ?? '').toString().trim();
    final parentText = parentMessage?.content?.getContent().trim() ?? '';
    final text = previewText.isNotEmpty ? previewText : parentText;
    final mediaLabel = _mediaLabel;
    final duration = _durationLabel();
    final senderId = (replyPreview?['sender_id'] ??
            parentMessage?.senderId ??
            '')
        .toString();
    final senderDisplayName =
        (replyPreview?['sender_display_name'] ?? '').toString().trim();
    final replyId = (replyPreview?['message_id'] ??
            parentMessage?.id ??
            '')
        .toString();

    // The reply strip follows the same contrast tokens as the surrounding
    // incoming/outgoing bubble instead of forcing white text in every theme.
    final accent = useIdentityAccent
        ? (accentColor ?? (isOutgoing
            ? themeColors.outgoingReplyAccent
            : themeColors.incomingReplyAccent))
        : (isOutgoing
            ? themeColors.outgoingReplyAccent
            : themeColors.incomingReplyAccent);
    final replySurface = isOutgoing
        ? themeColors.outgoingReplySurface
        : themeColors.incomingReplySurface;
    final showMediaSummary = !unavailable && mediaLabel.isNotEmpty;
    final showBody = !unavailable &&
        text.isNotEmpty &&
        (!showMediaSummary || text.toLowerCase() != mediaLabel.toLowerCase());

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: unavailable ? null : onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
      decoration: BoxDecoration(
        color: replySurface,
        borderRadius: BorderRadius.circular(6),
        border: Border(
          left: BorderSide(color: accent, width: 4.0),
        ),
        shape: BoxShape.rectangle,
      ),
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 7),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!unavailable)
            SenderNameWidget(
              replyId.isEmpty ? 'reply-parent' : 'reply-parent-$replyId',
              accent,
              showInfo: true,
              isSentByMe: false,
              userId: senderId,
              senderDisplayName:
                  senderDisplayName.isEmpty ? null : senderDisplayName,
              physicalLeftAlignment: true,
            ),
          if (showMediaSummary)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(_mediaIcon, color: accent, size: 15),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    mediaLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: foregroundColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (duration.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Text(
                    duration,
                    style: TextStyle(
                      color: metadataColor,
                      fontSize: 11,
                    ),
                  ),
                ],
              ],
            ),
          if (showBody)
            Padding(
              padding: EdgeInsets.only(top: showMediaSummary ? 2 : 0),
              child: Text(
                text,
                textDirection: resolveMessageTextDirection(
                  text,
                  Directionality.of(context),
                ),
                textAlign: TextAlign.start,
                style: TextStyle(color: foregroundColor, fontSize: 12),
                overflow: TextOverflow.ellipsis,
                maxLines: 2,
              ),
            ),
          if (unavailable)
            const Text(
              'Original message is unavailable',
              style: TextStyle(color: metadataColor, fontSize: 12),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          if (!unavailable && !showMediaSummary && !showBody)
            const Text(
              'Message',
              style: TextStyle(color: Colors.white70, fontSize: 12),
            ),
        ],
      ),
        ),
      ),
    );
  }
}
