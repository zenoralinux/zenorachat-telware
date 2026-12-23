import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_list_typing_indicator.dart';
import 'package:telware_cross_platform/features/chat/view/widget/saved_messages_avatar.dart';

class ChatHeaderWidget extends ConsumerWidget {
  final String title;
  final String subtitle;
  final String? photo;
  final Uint8List? imageBytes;
  final bool isSavedMessages;
  final bool isTyping;
  final bool isOnline;
  final Color? subtitleColor;

  const ChatHeaderWidget({
    super.key,
    required this.title,
    required this.subtitle,
    this.photo,
    this.imageBytes,
    this.isSavedMessages = false,
    this.isTyping = false,
    this.isOnline = false,
    this.subtitleColor,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final typingColor = Theme.of(context).colorScheme.primary;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      mainAxisAlignment: MainAxisAlignment.start,
      children: [
        if (isSavedMessages)
          const SavedMessagesAvatar(size: 40)
        else
          CircleAvatar(
            radius: 20,
            backgroundImage:
                imageBytes != null ? MemoryImage(imageBytes!) : null,
            backgroundColor: imageBytes == null ? Palette.primary : null,
            child: imageBytes == null
                ? Text(
                    getInitials(title),
                    style: const TextStyle(
                      fontWeight: FontWeight.w500,
                      color: Palette.primaryText,
                    ),
                  )
                : null,
          ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: Palette.primaryText,
                ),
              ),
              if (isTyping)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 10,
                          color: typingColor,
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 5),
                    ChatListTypingIndicator(color: typingColor),
                  ],
                )
              else
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 10,
                    color: subtitleColor ??
                        (isOnline ? Palette.active : Palette.accentText),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
      ],
    );
  }
}
