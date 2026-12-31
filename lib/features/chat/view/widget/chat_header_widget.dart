import 'dart:typed_data';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/core/theme/zenora_avatar_accent.dart';
import 'package:telware_cross_platform/core/utils.dart';
import 'package:telware_cross_platform/features/chat/view/widget/chat_list_typing_indicator.dart';
import 'package:telware_cross_platform/features/chat/view/widget/saved_messages_avatar.dart';

const double zenoraChatHeaderPillMinWidth = 112;
const double zenoraChatHeaderPillHeight = 48;
const double zenoraChatHeaderAvatarSize = 36;
const double zenoraChatHeaderAvatarTextGap = 6;
const double _zenoraChatHeaderPillHorizontalPadding = 8;
const ValueKey<String> zenoraChatHeaderPillKey =
    ValueKey<String>('zenora-chat-header-pill');
const ValueKey<String> zenoraChatHeaderAvatarGapKey =
    ValueKey<String>('zenora-chat-header-avatar-gap');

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
    final isLight = themeColors.isLight;

    final titleStyle = DefaultTextStyle.of(context).style.merge(
      TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: themeColors.drawerText,
      ),
    );
    final subtitleStyle = DefaultTextStyle.of(context).style.merge(
      TextStyle(
        fontSize: 12,
        color: subtitleColor ??
            (isOnline ? Palette.active : themeColors.drawerSecondaryText),
      ),
    );
    final capsuleGradient = isLight
        ? const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0xD9FFFFFF), Color(0xB7E2EDF5)],
          )
        : const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[Color(0xB83D5D78), Color(0x83283F56)],
          );
    final capsuleBorderColor =
        isLight ? const Color(0x88FFFFFF) : const Color(0x3FFFFFFF);

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.hasBoundedWidth &&
                constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 360.0;
        final maxTextWidth = math.max(
          0.0,
          availableWidth -
              (_zenoraChatHeaderPillHorizontalPadding * 2) -
              zenoraChatHeaderAvatarSize -
              zenoraChatHeaderAvatarTextGap,
        );
        final minimumTextWidth = math.min(
          maxTextWidth,
          zenoraChatHeaderPillMinWidth -
              (_zenoraChatHeaderPillHorizontalPadding * 2) -
              zenoraChatHeaderAvatarSize -
              zenoraChatHeaderAvatarTextGap,
        );

        final titlePainter = TextPainter(
          text: TextSpan(text: title, style: titleStyle),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
          ellipsis: '…',
        )..layout(maxWidth: maxTextWidth);
        final textColumnWidth = math.max(
          minimumTextWidth,
          math.min(titlePainter.width, maxTextWidth),
        );
        final minimumPillWidth =
            math.min(zenoraChatHeaderPillMinWidth, availableWidth);

        return ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: minimumPillWidth,
            maxWidth: availableWidth,
            minHeight: zenoraChatHeaderPillHeight,
            maxHeight: zenoraChatHeaderPillHeight,
          ),
          child: DecoratedBox(
            key: zenoraChatHeaderPillKey,
            decoration: BoxDecoration(
              gradient: capsuleGradient,
              borderRadius: BorderRadius.circular(zenoraChatHeaderPillHeight / 2),
              border: Border.all(color: capsuleBorderColor, width: 1),
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Color(0x1B000000),
                  blurRadius: 10,
                  offset: Offset(0, 3),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: _zenoraChatHeaderPillHorizontalPadding,
              ),
              child: SizedBox(
                height: zenoraChatHeaderPillHeight,
                child: Center(
                  widthFactor: 1,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      SizedBox(
                        width: zenoraChatHeaderAvatarSize,
                        height: zenoraChatHeaderAvatarSize,
                        child: isSavedMessages
                            ? const SavedMessagesAvatar(
                                size: zenoraChatHeaderAvatarSize,
                              )
                            : CircleAvatar(
                                radius: zenoraChatHeaderAvatarSize / 2,
                                backgroundImage: imageBytes != null
                                    ? MemoryImage(imageBytes!)
                                    : null,
                                backgroundColor:
                                    imageBytes == null ? avatarColor : null,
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
                      ),
                      const SizedBox(
                        key: zenoraChatHeaderAvatarGapKey,
                        width: zenoraChatHeaderAvatarTextGap,
                      ),
                      SizedBox(
                        width: textColumnWidth,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              title,
                              style: titleStyle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (isTyping)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Flexible(
                                    fit: FlexFit.loose,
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
                                style: subtitleStyle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
