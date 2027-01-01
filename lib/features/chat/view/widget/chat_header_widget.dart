import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/theme/zenora_avatar_accent.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_list_typing_indicator.dart';
import 'package:telware_cross_platform/features/chat/view/widget/saved_messages_avatar.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_chat_glass_surface.dart';
import 'package:telware_cross_platform/features/chat/view/widget/zenora_chat_visual_tokens.dart';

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

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 124, maxWidth: 280),
      child: ZenoraChatGlassSurface(
        radius: ZenoraChatGlassTokens.headerRadius,
        blurSigma: 18,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        fillColor: themeColors.composerSurface.withOpacity(.78),
        strokeColor: themeColors.composerSecondaryText.withOpacity(.16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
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
                          fontWeight: FontWeight.w600,
                          color: themeColors.drawerText,
                        ),
                      )
                    : null,
              ),
            const SizedBox(width: ZenoraChatSpacing.compact),
            Flexible(
              fit: FlexFit.loose,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 196),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: ZenoraChatTypeScale.body,
                        height: 1.1,
                        fontWeight: FontWeight.w700,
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
                                fontSize: ZenoraChatTypeScale.caption,
                                height: 1.1,
                                color: typingColor,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: ZenoraChatSpacing.micro),
                          ChatListTypingIndicator(color: typingColor),
                        ],
                      )
                    else
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: ZenoraChatTypeScale.caption,
                          height: 1.1,
                          color: subtitleColor ??
                              (isOnline
                                  ? Palette.active
                                  : themeColors.drawerSecondaryText),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
