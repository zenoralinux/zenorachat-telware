import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/theme/zenora_avatar_accent.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_list_typing_indicator.dart';
import 'package:telware_cross_platform/features/chat/view/widget/saved_messages_avatar.dart';

class ChatHeaderWidget extends ConsumerWidget {
  final String title;
  final String subtitle;
  final String? photo;
  final Uint8List? imageBytes;
  final String? avatarIdentity;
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
    this.avatarIdentity,
    this.isSavedMessages = false,
    this.isTyping = false,
    this.isOnline = false,
    this.subtitleColor,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeColors = ZenoraThemeColors.of(context);
    final typingColor = Theme.of(context).colorScheme.primary;
    final identityKey = avatarIdentity?.trim() ?? '';
    final avatarColor = identityKey.isEmpty
        ? getRandomColor(title)
        : ZenoraAvatarAccent.forIdentityKey(identityKey);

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
            backgroundColor: imageBytes == null ? avatarColor : null,
            child: imageBytes == null
                ? Text(
                    getInitials(title),
                    style: TextStyle(
                      fontWeight: FontWeight.w500,
                      color: themeColors.drawerText,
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
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: themeColors.drawerText,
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
                          fontSize: 12,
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
                    fontSize: 12,
                    color: subtitleColor ??
                        (isOnline ? Palette.active : themeColors.drawerSecondaryText),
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
