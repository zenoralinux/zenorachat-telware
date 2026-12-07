import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';

/// Compact, media-aware preview shared by the chat pin banner and pin list.
class ZenoraPinnedMessagePreview extends StatelessWidget {
  final MessageModel message;
  final String? senderName;
  final int? position;
  final int? total;
  final double thumbnailSize;

  const ZenoraPinnedMessagePreview({
    super.key,
    required this.message,
    this.senderName,
    this.position,
    this.total,
    this.thumbnailSize = 46,
  });

  String _text(MessageContent? content) {
    if (content is ImageContent) {
      final caption = (content.caption ?? '').trim();
      return caption.isNotEmpty ? caption : 'Photo';
    }
    if (content is VideoContent) {
      final caption = (content.caption ?? '').trim();
      return caption.isNotEmpty
          ? caption
          : (content.isVideoNote ? 'Video message' : 'Video');
    }
    if (content is AudioContent) {
      final title = (content.title ?? '').trim();
      if (title.isNotEmpty) return title;
      return content.isMusic == true ? 'Music' : 'Voice message';
    }
    if (content is StickerContent) return 'Sticker';
    if (content is GIFContent) return 'GIF';
    if (content is DocumentContent) {
      final name = (content.fileName ?? '').trim();
      return name.isNotEmpty ? name : 'File';
    }
    final value = (content?.getContent() ?? '').trim();
    return value.isNotEmpty ? value : 'Message';
  }

  String _thumbnailUrl(MessageContent? content) {
    if (content is ImageContent) {
      final items = content.mediaItems;
      if (items != null && items.isNotEmpty) {
        final first = items.first;
        final url = (first['thumbnailUrl'] ??
                first['thumbnail_url'] ??
                first['message_thumbnail_url'] ??
                first['chat_thumbnail_url'] ??
                first['fileUrl'] ??
                '')
            .toString()
            .trim();
        if (url.isNotEmpty) return url;
      }
      return (content.thumbnailUrl ?? content.mediaUrl ?? '').trim();
    }
    if (content is VideoContent) {
      return (content.thumbnailUrl ?? '').trim();
    }
    if (content is AudioContent) {
      return (content.artworkUrl ?? '').trim();
    }
    if (content is StickerContent || content is GIFContent) {
      return (content?.getMediaURL() ?? '').trim();
    }
    return '';
  }

  IconData _fallbackIcon(MessageContent? content) {
    if (content is VideoContent) return Icons.play_circle_outline_rounded;
    if (content is AudioContent) {
      return content.isMusic == true ? Icons.music_note_rounded : Icons.mic_rounded;
    }
    if (content is DocumentContent) return Icons.insert_drive_file_outlined;
    if (content is StickerContent) return Icons.emoji_emotions_outlined;
    if (content is GIFContent) return Icons.gif;
    if (content is ImageContent) return Icons.image_outlined;
    return Icons.push_pin_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final content = message.content;
    final thumbnail = _thumbnailUrl(content);
    final imageCacheDimension = (thumbnailSize *
            MediaQuery.of(context).devicePixelRatio)
        .round()
        .clamp(64, 256)
        .toInt();
    final isVideoNote = content is VideoContent && content.isVideoNote;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(isVideoNote ? thumbnailSize / 2 : 9),
          child: SizedBox(
            width: thumbnailSize,
            height: thumbnailSize,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: thumbnail.isEmpty
                      ? Icon(_fallbackIcon(content), size: 23, color: Theme.of(context).colorScheme.onSurfaceVariant)
                      : Image.network(
                          thumbnail,
                          fit: BoxFit.cover,
                          cacheWidth: imageCacheDimension,
                          cacheHeight: imageCacheDimension,
                          gaplessPlayback: true,
                          errorBuilder: (_, __, ___) => Icon(
                            _fallbackIcon(content),
                            size: 23,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                ),
                if (content is VideoContent)
                  const Align(
                    alignment: Alignment.center,
                    child: Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 22),
                  ),
                if (content is ImageContent &&
                    (content.mediaItems?.length ?? 0) > 1)
                  Positioned(
                    right: 3,
                    bottom: 3,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                        child: Text(
                          '${content.mediaItems!.length}',
                          style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      (senderName ?? '').trim().isNotEmpty ? senderName! : 'Pinned message',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (position != null && total != null)
                    Text(
                      '$position/$total',
                      style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                _text(content),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
